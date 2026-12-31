// Lo que la galería del iPhone ya entiende (H.264, HEVC, AAC) se copia tal cual, sin perder nada.
// Lo demás (VP9, Opus…) se convierte: la imagen a HEVC con el chip del iPhone y el sonido a AAC.
// Una canción puede salir en su formato original (Opus) o en M4A, ALAC, MP3, FLAC o WAV.
#include "Convertir.h"

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/audio_fifo.h>
#include <libavutil/channel_layout.h>
#include <libavutil/imgutils.h>
#include <libavutil/opt.h>
#include <libavutil/pixdesc.h>
#include <libavutil/time.h>
#include <libswresample/swresample.h>
#include <libswscale/swscale.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    AVFormatContext *f;
    int64_t inicio;      // microsegundos
    double visto;        // por dónde va, en segundos
    int fin;
} Entrada;

typedef struct {
    Entrada *e;
    AVStream *de, *a;
    AVCodecContext *lee, *escribe;   // NULL si solo se copia
    struct SwsContext *escala;
    SwrContext *suena;
    AVAudioFifo *cola;
    int64_t muestras;                // sonido: cuántas van
    int64_t ultimo;                  // último tiempo escrito
    int exacto;                      // Opus copiado: el tiempo se cuenta por muestras, no por los milisegundos del archivo
    int empezo;
    int64_t anterior;                // imagen: tiempo del cuadro anterior
    int cuadros;
    int dados, listos, tope;         // imagen: cuadros entregados al chip, ya convertidos, y cuántos pueden esperar
} Pista;

typedef struct {
    AVFormatContext *sale;
    AVPacket *paquete;
    AVFrame *cuadro, *otro;
    AvisosConvertir avisos;
    const char *formato;             // de la canción; vacío si es un video
    double dura;
    char *error;
    int largo;
} Obra;

static int falla(Obra *o, int r, const char *que) {
    char t[128] = "";
    if (r < 0) av_strerror(r, t, sizeof t);
    snprintf(o->error, o->largo, "%s: %s", que, t);
    return r < 0 ? r : AVERROR(EINVAL);
}

static int abrirEntrada(Obra *o, Entrada *e, const char *ruta) {
    int r = avformat_open_input(&e->f, ruta, NULL, NULL);
    if (r < 0) return falla(o, r, "no pude abrir");
    if ((r = avformat_find_stream_info(e->f, NULL)) < 0) return falla(o, r, "no entiendo el archivo");
    e->inicio = e->f->start_time != AV_NOPTS_VALUE ? e->f->start_time : 0;
    if (e->f->duration > 0) o->dura = FFMAX(o->dura, e->f->duration / 1e6);
    return 0;
}

static int mejorPista(Entrada *e, enum AVMediaType tipo) {
    if (!e->f) return -1;
    int n = av_find_best_stream(e->f, tipo, -1, -1, NULL, 0);
    if (n >= 0 && (e->f->streams[n]->disposition & AV_DISPOSITION_ATTACHED_PIC)) return -1;
    return n;
}

static int abrirLector(Obra *o, Pista *p) {
    const AVCodec *c = avcodec_find_decoder(p->de->codecpar->codec_id);
    if (!c) return falla(o, 0, avcodec_get_name(p->de->codecpar->codec_id));
    p->lee = avcodec_alloc_context3(c);
    int r = avcodec_parameters_to_context(p->lee, p->de->codecpar);
    if (r < 0) return falla(o, r, "lector");
    p->lee->pkt_timebase = p->de->time_base;
    p->lee->thread_count = 0;
    if ((r = avcodec_open2(p->lee, c, NULL)) < 0) return falla(o, r, "lector");
    return 0;
}

static int copiar(Obra *o, Pista *p) {
    int r = avcodec_parameters_copy(p->a->codecpar, p->de->codecpar);
    if (r < 0) return falla(o, r, "copiar");
    enum AVCodecID c = p->de->codecpar->codec_id;
    p->a->codecpar->codec_tag = c == AV_CODEC_ID_HEVC ? MKTAG('h', 'v', 'c', '1')
                              : c == AV_CODEC_ID_H264 ? MKTAG('a', 'v', 'c', '1') : 0;
    p->a->time_base = p->de->time_base;
    p->a->avg_frame_rate = p->de->avg_frame_rate;
    return 0;
}

static int prepararImagen(Obra *o, Pista *p, long long bitrate) {
    enum AVCodecID c = p->de->codecpar->codec_id;
    if (c == AV_CODEC_ID_H264 || c == AV_CODEC_ID_HEVC) return copiar(o, p);
    int r = abrirLector(o, p);
    if (r < 0) return r;
    const char *nombres[] = {"hevc_videotoolbox", "h264_videotoolbox", "mpeg4"};   // el último, solo en las pruebas
    AVRational cuadros = av_guess_frame_rate(p->e->f, p->de, NULL);
    if (cuadros.num <= 0 || cuadros.den <= 0 || av_q2d(cuadros) > 125) cuadros = (AVRational){30, 1};
    const AVPixFmtDescriptor *d = av_pix_fmt_desc_get(p->lee->pix_fmt);
    int diez = d && d->comp[0].depth > 8;
    r = AVERROR_ENCODER_NOT_FOUND;
    for (int i = 0; i < 3; i++) {
        const AVCodec *e = avcodec_find_encoder_by_name(nombres[i]);
        if (!e) continue;
        AVCodecContext *x = p->escribe = avcodec_alloc_context3(e);
        x->width = p->lee->width & ~1;
        x->height = p->lee->height & ~1;
        x->sample_aspect_ratio = p->lee->sample_aspect_ratio;
        x->time_base = i == 2 ? av_inv_q(cuadros) : p->de->time_base;
        x->framerate = cuadros;
        x->bit_rate = bitrate > 0 ? bitrate : 6000000;
        x->gop_size = (int)(av_q2d(cuadros) * 2 + 0.5);
        x->max_b_frames = 0;
        x->pix_fmt = i == 0 && diez ? AV_PIX_FMT_P010 : i == 2 ? AV_PIX_FMT_YUV420P
                   : p->lee->pix_fmt == AV_PIX_FMT_YUV420P ? AV_PIX_FMT_YUV420P : AV_PIX_FMT_NV12;
        x->color_range = p->lee->color_range;
        x->color_primaries = p->lee->color_primaries;
        x->color_trc = p->lee->color_trc;
        x->colorspace = p->lee->colorspace;
        x->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;
        if (i == 0) x->codec_tag = MKTAG('h', 'v', 'c', '1');
        AVDictionary *op = NULL;
        if (i < 2) av_dict_set(&op, "allow_sw", "1", 0);
        r = avcodec_open2(x, e, &op);
        av_dict_free(&op);
        if (r >= 0) break;
        avcodec_free_context(&p->escribe);
    }
    if (r < 0) return falla(o, r, "convertidor de imagen");
    if ((r = avcodec_parameters_from_context(p->a->codecpar, p->escribe)) < 0) return falla(o, r, "imagen");
    p->a->time_base = p->escribe->time_base;
    p->a->avg_frame_rate = cuadros;
    return 0;
}

static int es(Obra *o, const char *f) { return !strcmp(o->formato, f); }

/// Lo que ya viene en el formato pedido se copia tal cual: así no pierde nada.
static int yaSirve(Obra *o, const AVCodecParameters *c) {
    if (c->ch_layout.nb_channels <= 0 || c->sample_rate <= 0) return 0;
    switch (c->codec_id) {
        case AV_CODEC_ID_AAC: return !o->formato[0] || es(o, "m4a");
        case AV_CODEC_ID_ALAC: return !o->formato[0] || es(o, "alac");
        case AV_CODEC_ID_OPUS: return es(o, "opus");
        case AV_CODEC_ID_MP3: return es(o, "mp3");
        case AV_CODEC_ID_FLAC: return es(o, "flac");
        case AV_CODEC_ID_PCM_S16LE: return es(o, "wav");
        default: return 0;
    }
}

static int prepararSonido(Obra *o, Pista *p, long long bitrate) {
    if (yaSirve(o, p->de->codecpar)) {
        p->exacto = es(o, "opus");
        int r = copiar(o, p);
        if (p->exacto) p->a->time_base = (AVRational){1, 48000};
        return r;
    }
    if (es(o, "opus")) return falla(o, 0, "el sonido no viene en Opus");
    int r = abrirLector(o, p);
    if (r < 0) return r;
    const AVCodec *e = es(o, "alac") ? avcodec_find_encoder(AV_CODEC_ID_ALAC)
                     : es(o, "flac") ? avcodec_find_encoder(AV_CODEC_ID_FLAC)
                     : es(o, "wav") ? avcodec_find_encoder(AV_CODEC_ID_PCM_S16LE)
                     : es(o, "mp3") ? avcodec_find_encoder_by_name("libmp3lame") : avcodec_find_encoder(AV_CODEC_ID_AAC);
    if (!e) return falla(o, AVERROR_ENCODER_NOT_FOUND, "convertidor de sonido");
    int entero = es(o, "alac") || es(o, "flac") || es(o, "wav");
    AVCodecContext *x = p->escribe = avcodec_alloc_context3(e);
    int canales = p->lee->ch_layout.nb_channels > 1 ? 2 : 1;
    av_channel_layout_default(&x->ch_layout, canales);
    int hz = p->lee->sample_rate;
    int comun = hz == 44100 || hz == 48000 || hz == 32000 || hz == 24000 || hz == 22050;
    x->sample_rate = entero || comun ? hz : 48000;
    x->sample_fmt = es(o, "alac") ? AV_SAMPLE_FMT_S16P : es(o, "flac") || es(o, "wav") ? AV_SAMPLE_FMT_S16 : AV_SAMPLE_FMT_FLTP;
    if (!entero) x->bit_rate = es(o, "mp3") ? (bitrate > 0 ? bitrate : 320000) : canales == 1 ? 112000 : bitrate > 0 ? bitrate : 192000;
    if (es(o, "mp3")) x->compression_level = 2;   // la búsqueda más cuidadosa de LAME que sigue siendo rápida
    x->time_base = (AVRational){1, x->sample_rate};
    if (o->sale->oformat->flags & AVFMT_GLOBALHEADER) x->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;
    if ((r = avcodec_open2(x, e, NULL)) < 0) return falla(o, r, "convertidor de sonido");
    if ((r = avcodec_parameters_from_context(p->a->codecpar, x)) < 0) return falla(o, r, "sonido");
    p->a->time_base = x->time_base;
    p->cola = av_audio_fifo_alloc(x->sample_fmt, canales, FFMAX(x->frame_size, 1024) * 4);
    return p->cola ? 0 : falla(o, AVERROR(ENOMEM), "sonido");
}

/// Cuántas muestras (a 48 kHz) trae un paquete de Opus: lo dice su primer byte.
static int muestrasOpus(const uint8_t *b, int n) {
    static const int silk[4] = {480, 960, 1920, 2880}, celt[4] = {120, 240, 480, 960};
    if (n < 1) return 0;
    int modo = b[0] >> 3, cuantos = (b[0] & 3) == 0 ? 1 : (b[0] & 3) < 3 ? 2 : n > 1 ? b[1] & 63 : 0;
    return cuantos * (modo < 12 ? silk[modo & 3] : modo < 16 ? 480 << (modo & 1) : celt[modo & 3]);
}

static int escribir(Obra *o, Pista *p, AVPacket *k, AVRational base) {
    av_packet_rescale_ts(k, base, p->a->time_base);
    k->stream_index = p->a->index;
    k->pos = -1;
    if (k->dts != AV_NOPTS_VALUE) {   // el tiempo nunca puede ir hacia atrás
        if (p->empezo && k->dts <= p->ultimo) k->dts = p->ultimo + 1;
        if (k->pts != AV_NOPTS_VALUE && k->pts < k->dts) k->pts = k->dts;
        p->ultimo = k->dts;
        p->empezo = 1;
    }
    int r = av_interleaved_write_frame(o->sale, k);
    return r < 0 ? falla(o, r, "guardar") : 0;
}

static int cancelado(Obra *o) { return o->avisos.cancelado && o->avisos.cancelado(o->avisos.yo); }

static int sacar(Obra *o, Pista *p, AVFrame *f) {
    int r = avcodec_send_frame(p->escribe, f), imagen = p->escribe->codec_type == AVMEDIA_TYPE_VIDEO;
    if (r < 0 && r != AVERROR_EOF) return falla(o, r, "convertir");
    if (f) p->dados++;
    if (!p->tope) p->tope = 16;
    AVPacket *k = av_packet_alloc();
    for (int espera = 0;;) {
        while ((r = avcodec_receive_packet(p->escribe, k)) >= 0) {
            p->listos++;
            espera = 0;
            if (k->duration <= 0 && imagen)
                k->duration = av_rescale_q(1, av_inv_q(p->escribe->framerate), p->escribe->time_base);
            int w = escribir(o, p, k, p->escribe->time_base);
            if (w < 0) { av_packet_free(&k); return w; }
        }
        // El chip recibe sin límite y cada cuadro en espera ocupa varios megas: se le da tiempo de ponerse al día.
        if (r != AVERROR(EAGAIN) || !imagen || !f || p->dados - p->listos <= p->tope) break;
        if (cancelado(o)) { r = AVERROR_EXIT; break; }
        if (++espera > 750) { p->tope += 16; break; }   // 3 s sin que salga nada: necesita más cuadros para seguir
        av_usleep(4000);
    }
    av_packet_free(&k);
    return r == AVERROR(EAGAIN) || r == AVERROR_EOF ? 0 : falla(o, r, "convertir");
}

static int unCuadro(Obra *o, Pista *p, AVFrame *f) {
    int64_t t = f->best_effort_timestamp;
    AVCodecContext *x = p->escribe;
    if (t != AV_NOPTS_VALUE) {
        t -= av_rescale_q(p->e->inicio, AV_TIME_BASE_Q, p->de->time_base);
        t = av_rescale_q(t, p->de->time_base, x->time_base);
    } else {
        t = p->anterior + 1;
    }
    if (p->cuadros++ && t <= p->anterior) t = p->anterior + 1;
    p->anterior = t;
    AVFrame *g = f;
    if (f->format != x->pix_fmt || f->width != x->width || f->height != x->height) {
        p->escala = sws_getCachedContext(p->escala, f->width, f->height, f->format, x->width, x->height, x->pix_fmt,
                                         SWS_BICUBIC, NULL, NULL, NULL);
        if (!p->escala) return falla(o, AVERROR(ENOSYS), "imagen");
        g = o->otro;
        av_frame_unref(g);
        g->format = x->pix_fmt;
        g->width = x->width;
        g->height = x->height;
        int r = av_frame_get_buffer(g, 0);
        if (r < 0) return falla(o, r, "imagen");
        sws_scale(p->escala, (const uint8_t *const *)f->data, f->linesize, 0, f->height, g->data, g->linesize);
        av_frame_copy_props(g, f);
    }
    g->pts = t;
    g->pict_type = AV_PICTURE_TYPE_NONE;
    return sacar(o, p, g);
}

static int vaciarCola(Obra *o, Pista *p, int todo) {
    AVCodecContext *x = p->escribe;
    int cabe = x->frame_size > 0 ? x->frame_size : 4096;
    while (av_audio_fifo_size(p->cola) >= cabe || (todo && av_audio_fifo_size(p->cola) > 0)) {
        AVFrame *g = o->otro;
        av_frame_unref(g);
        g->nb_samples = FFMIN(av_audio_fifo_size(p->cola), cabe);
        g->format = x->sample_fmt;
        g->sample_rate = x->sample_rate;
        av_channel_layout_copy(&g->ch_layout, &x->ch_layout);
        int r = av_frame_get_buffer(g, 0);
        if (r < 0) return falla(o, r, "sonido");
        av_audio_fifo_read(p->cola, (void **)g->data, g->nb_samples);
        g->pts = p->muestras;
        p->muestras += g->nb_samples;
        if ((r = sacar(o, p, g)) < 0) return r;
    }
    return 0;
}

static int unSonido(Obra *o, Pista *p, AVFrame *f) {
    AVCodecContext *x = p->escribe;
    int r;
    if (!p->suena) {
        if ((r = swr_alloc_set_opts2(&p->suena, &x->ch_layout, x->sample_fmt, x->sample_rate, &f->ch_layout, f->format,
                                     f->sample_rate, 0, NULL)) < 0) return falla(o, r, "sonido");
        // Al pasar a 16 bits, un ruidito inaudible evita que los pasajes suaves se ensucien.
        if (av_get_bytes_per_sample(x->sample_fmt) == 2 && av_get_bytes_per_sample(f->format) > 2)
            av_opt_set_int(p->suena, "dither_method", SWR_DITHER_TRIANGULAR_HIGHPASS, 0);
        if ((r = swr_init(p->suena)) < 0) return falla(o, r, "sonido");
        // El silencio del comienzo (el sonido a veces empieza después que la imagen).
        if (f->best_effort_timestamp != AV_NOPTS_VALUE) {
            int64_t t = f->best_effort_timestamp - av_rescale_q(p->e->inicio, AV_TIME_BASE_Q, p->de->time_base);
            p->muestras = FFMAX(0, av_rescale_q(t, p->de->time_base, x->time_base));
        }
    }
    int cabe = (int)av_rescale_rnd(swr_get_delay(p->suena, f->sample_rate) + f->nb_samples, x->sample_rate,
                                   f->sample_rate, AV_ROUND_UP) + 64;
    uint8_t **datos = NULL;
    if ((r = av_samples_alloc_array_and_samples(&datos, NULL, x->ch_layout.nb_channels, cabe, x->sample_fmt, 0)) < 0)
        return falla(o, r, "sonido");
    int n = swr_convert(p->suena, datos, cabe, (const uint8_t **)f->extended_data, f->nb_samples);
    if (n > 0) av_audio_fifo_write(p->cola, (void **)datos, n);
    av_freep(&datos[0]);
    av_freep(&datos);
    return n < 0 ? falla(o, n, "sonido") : vaciarCola(o, p, 0);
}

static int leerPista(Obra *o, Pista *p, AVPacket *k) {
    int r = avcodec_send_packet(p->lee, k);
    if (r < 0 && r != AVERROR_EOF && r != AVERROR_INVALIDDATA) return falla(o, r, "leer");
    while ((r = avcodec_receive_frame(p->lee, o->cuadro)) >= 0) {
        int w = p->lee->codec_type == AVMEDIA_TYPE_VIDEO ? unCuadro(o, p, o->cuadro) : unSonido(o, p, o->cuadro);
        av_frame_unref(o->cuadro);
        if (w < 0) return w;
    }
    return r == AVERROR(EAGAIN) || r == AVERROR_EOF || r == AVERROR_INVALIDDATA ? 0 : falla(o, r, "leer");
}

static void soltar(Pista *p) {
    avcodec_free_context(&p->lee);
    avcodec_free_context(&p->escribe);
    sws_freeContext(p->escala);
    swr_free(&p->suena);
    if (p->cola) av_audio_fifo_free(p->cola);
}

int convertirArchivo(const char *video, const char *audio, const char *salida, const char *formato,
                     long long bitrate, AvisosConvertir avisos, char *error, int largoError) {
    av_log_set_level(AV_LOG_QUIET);
    Obra o = {.avisos = avisos, .error = error, .largo = largoError, .formato = formato ? formato : ""};
    int soloAudio = o.formato[0] != 0;
    const char *caja = !soloAudio ? "mp4" : es(&o, "mp3") || es(&o, "flac") || es(&o, "wav") || es(&o, "opus") ? o.formato : "ipod";
    Entrada en[2] = {{0}, {0}};
    Pista pi[2] = {{0}, {0}};
    int r = 0, pistas = 0, abierto = 0;
    error[0] = 0;
    if (video && video[0] && (r = abrirEntrada(&o, &en[0], video)) < 0) goto fin;
    if (audio && audio[0] && (r = abrirEntrada(&o, &en[1], audio)) < 0) goto fin;
    if ((r = avformat_alloc_output_context2(&o.sale, NULL, caja, salida)) < 0) {
        falla(&o, r, "salida");
        goto fin;
    }
    if (!soloAudio) {
        int n = mejorPista(&en[0], AVMEDIA_TYPE_VIDEO);
        if (n < 0) { r = falla(&o, AVERROR_STREAM_NOT_FOUND, "no trae imagen"); goto fin; }
        pi[pistas].e = &en[0];
        pi[pistas].de = en[0].f->streams[n];
        pi[pistas].a = avformat_new_stream(o.sale, NULL);
        if ((r = prepararImagen(&o, &pi[pistas++], bitrate)) < 0) goto fin;
    }
    for (int i = 1; i >= 0; i--) {   // el sonido aparte manda; si no hay, el del video
        int n = mejorPista(&en[i], AVMEDIA_TYPE_AUDIO);
        if (n < 0) continue;
        pi[pistas].e = &en[i];
        pi[pistas].de = en[i].f->streams[n];
        pi[pistas].a = avformat_new_stream(o.sale, NULL);
        if ((r = prepararSonido(&o, &pi[pistas++], soloAudio ? bitrate : 0)) < 0) goto fin;
        break;
    }
    if (!pistas) { r = falla(&o, AVERROR_STREAM_NOT_FOUND, "no trae sonido"); goto fin; }
    if ((r = avio_open(&o.sale->pb, salida, AVIO_FLAG_WRITE)) < 0) { falla(&o, r, "salida"); goto fin; }
    abierto = 1;
    AVDictionary *op = NULL;
    av_dict_set(&op, "movflags", "+faststart", 0);
    r = avformat_write_header(o.sale, &op);
    av_dict_free(&op);
    if (r < 0) { falla(&o, r, "cabecera"); goto fin; }
    o.paquete = av_packet_alloc();
    o.cuadro = av_frame_alloc();
    o.otro = av_frame_alloc();
    for (int i = 0; i < 2; i++) {   // un archivo del que no se usa nada ya terminó
        int usado = 0;
        for (int j = 0; j < pistas; j++) usado |= pi[j].e == &en[i];
        en[i].fin = !usado;
        if (en[i].f)
            for (unsigned s = 0; s < en[i].f->nb_streams; s++) {
                int va = 0;
                for (int j = 0; j < pistas; j++) va |= pi[j].e == &en[i] && pi[j].de == en[i].f->streams[s];
                if (!va) en[i].f->streams[s]->discard = AVDISCARD_ALL;
            }
    }
    double dicho = -1;
    while (!en[0].fin || !en[1].fin) {
        if (cancelado(&o)) { r = AVERROR_EXIT; snprintf(error, largoError, "cancelado"); goto fin; }
        Entrada *e = en[0].fin ? &en[1] : en[1].fin ? &en[0] : en[0].visto <= en[1].visto ? &en[0] : &en[1];
        r = av_read_frame(e->f, o.paquete);
        if (r == AVERROR(EAGAIN)) continue;
        if (r < 0) {   // se acabó (o el final vino dañado: se guarda lo que hay)
            e->fin = 1;
            continue;
        }
        Pista *p = NULL;
        for (int j = 0; j < pistas; j++)
            if (pi[j].e == e && pi[j].de->index == o.paquete->stream_index) p = &pi[j];
        if (p) {
            int64_t t = o.paquete->dts != AV_NOPTS_VALUE ? o.paquete->dts : o.paquete->pts;
            if (t != AV_NOPTS_VALUE) e->visto = t * av_q2d(p->de->time_base) - e->inicio / 1e6;
            if (p->lee) {
                r = leerPista(&o, p, o.paquete);
            } else if (p->exacto) {
                int n = muestrasOpus(o.paquete->data, o.paquete->size);
                o.paquete->pts = o.paquete->dts = p->muestras - p->de->codecpar->initial_padding;
                o.paquete->duration = n;
                p->muestras += n;
                r = n > 0 ? escribir(&o, p, o.paquete, (AVRational){1, 48000}) : 0;
            } else {
                int64_t quita = av_rescale_q(e->inicio, AV_TIME_BASE_Q, p->de->time_base);
                if (o.paquete->pts != AV_NOPTS_VALUE) o.paquete->pts -= quita;
                if (o.paquete->dts != AV_NOPTS_VALUE) o.paquete->dts -= quita;
                if (o.paquete->pts == AV_NOPTS_VALUE) o.paquete->pts = o.paquete->dts;
                r = escribir(&o, p, o.paquete, p->de->time_base);
            }
            double f = o.dura > 0 ? av_clipd(e->visto / o.dura, 0, 1) : 0;
            if (avisos.avance && f > dicho + 0.01) avisos.avance(avisos.yo, dicho = f);
        }
        av_packet_unref(o.paquete);
        if (r < 0) goto fin;
    }
    for (int j = 0; j < pistas; j++) {   // lo que quedó adentro
        if (!pi[j].lee) continue;
        if ((r = leerPista(&o, &pi[j], NULL)) < 0) goto fin;
        if (pi[j].cola && (r = vaciarCola(&o, &pi[j], 1)) < 0) goto fin;
        if ((r = sacar(&o, &pi[j], NULL)) < 0) goto fin;
    }
    if ((r = av_write_trailer(o.sale)) < 0) falla(&o, r, "cerrar");
    else if (avisos.avance) avisos.avance(avisos.yo, 1);
fin:
    for (int j = 0; j < 2; j++) soltar(&pi[j]);
    av_packet_free(&o.paquete);
    av_frame_free(&o.cuadro);
    av_frame_free(&o.otro);
    if (abierto) avio_closep(&o.sale->pb);
    avformat_free_context(o.sale);
    avformat_close_input(&en[0].f);
    avformat_close_input(&en[1].f);
    if (r < 0 && !error[0]) snprintf(error, largoError, "error %d", r);
    return r < 0 ? r : 0;
}
