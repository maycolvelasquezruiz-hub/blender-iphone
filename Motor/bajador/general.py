# -*- coding: utf-8 -*-
"""Todas las demás páginas (y los videos de Facebook y YouTube) con yt-dlp, de código abierto."""

import copy
import os
import re
import sys
import threading

from . import red

_llave = threading.Lock()
_listo = [None]


class Mudo:
    def debug(self, m):
        pass

    info = warning = error = debug


def motor():
    """Carga yt-dlp una sola vez. YouTube necesita ejecutar JavaScript: se usa el del iPhone."""
    with _llave:
        if _listo[0] is None:
            import yt_dlp
            try:
                _javascript_del_iphone()
            except Exception as e:  # noqa: BLE001  (sin esto, YouTube da menos calidades)
                print("javascript:", repr(e), file=sys.stderr)

            class Vigilado(yt_dlp.YoutubeDL):
                def urlopen(self, req):
                    red.seguir()
                    return super().urlopen(req)

            yt_dlp.YoutubeDL = Vigilado
            _listo[0] = yt_dlp
    return _listo[0]


def _javascript_del_iphone():
    try:
        import puente
    except ImportError:
        return
    from yt_dlp.extractor.youtube.jsc._builtin.ejs import EJSBaseJCP
    from yt_dlp.extractor.youtube.jsc.provider import (JsChallengeProviderError, register_preference,
                                                       register_provider)
    from yt_dlp.extractor.youtube.pot._provider import BuiltinIEContentProvider

    @register_provider
    class IPhoneJCP(EJSBaseJCP, BuiltinIEContentProvider):
        PROVIDER_NAME = "iphone"
        JS_RUNTIME_NAME = "iphone"

        def is_available(self):
            return self._available

        def _run_js_runtime(self, codigo):
            salida = puente.js(codigo)
            if not salida or salida.startswith("ERROR:"):
                raise JsChallengeProviderError(salida or "sin respuesta")
            return salida

    @register_preference(IPhoneJCP)
    def _preferencia(proveedor, pedidos):
        return 5000


def opciones(navegador=None, cookies=None, **mas):
    o = {"quiet": True, "no_warnings": True, "noprogress": True, "noplaylist": True, "logger": Mudo(),
         "socket_timeout": 20, "retries": 3, "extractor_retries": 1, "fragment_retries": 8, "fixup": "never",
         "cachedir": os.environ.get("BAJADOR_CACHE") or False, "color": "no_color",
         "ignore_no_formats_error": False, "js_runtimes": {}}
    if navegador:
        o["http_headers"] = {"User-Agent": navegador}
    if cookies:
        o["cookiefile"] = cookies
    o.update(mas)
    return o


def leer(enlace, navegador=None, cookies=None):
    """Lee la página y sigue las redirecciones hasta llegar al video o a la lista."""
    y = motor().YoutubeDL(opciones(navegador, cookies))
    # process=False: se leen los formatos tal cual; con lo ya procesado Facebook responde 403.
    info = y.extract_info(enlace, download=False, process=False)
    for _ in range(8):
        if not info or info.get("_type") not in ("url", "url_transparent") or not info.get("url"):
            break
        padre = info
        info = y.extract_info(info["url"], download=False, process=False, ie_key=info.get("ie_key"))
        if padre.get("_type") == "url_transparent" and info:
            info = dict(info, **{k: v for k, v in padre.items()
                                 if v is not None and k not in ("_type", "url", "id", "ie_key", "extractor",
                                                                "extractor_key", "formats")})
    return y, info


# ---------------------------------------------------------------- formatos

def compatible(v):
    return (v or "").lower().startswith(("avc", "h264", "hvc", "hev", "hevc", "h265", "dvh"))


def aac(a):
    return (a or "").lower().startswith(("mp4a", "aac"))


def aplastado(f):
    """El «volumen estable» de YouTube: deja lo suave y lo fuerte casi iguales y la canción suena aplastada."""
    return "drc" in ("%s %s" % (f.get("format_id") or "", f.get("format_note") or "")).lower()


SIN_PERDIDA = ("flac", "alac", "pcm", "wav", "aiff", "aif")


def valor(f):
    """Qué tan bien suena una pista: sus kbps llevados a los que necesitaría un MP3, para comparar formatos distintos."""
    a, k = (f.get("acodec") or f.get("ext") or "").lower(), f.get("abr") or f.get("tbr") or 0
    if a.startswith(SIN_PERDIDA):
        return 5000 + k
    if f.get("format_id") == "download":   # el archivo que el propio autor deja bajar (SoundCloud)
        return 5000 if (f.get("ext") or "").startswith(SIN_PERDIDA) else 700
    if not k and not f.get("acodec"):   # no dice ni qué es: solo si no hay otra
        return 1
    veces = 1.65 if a.startswith("opus") else 1.3 if a.startswith("vorbis") else 1.25 if aac(a) else 1
    return (k or 64) * veces


def idioma(f):
    """El idioma original va primero que los doblajes."""
    n = f.get("language_preference")
    return -1 if n is None else n


def sonidos(formatos):
    """Las pistas que son solo sonido, de la mejor a la peor. La de volumen estable queda para el final."""
    r = [f for f in formatos if tiene_audio(f) and not tiene_video(f) and not f.get("has_drm")]
    return sorted(r, key=lambda f: (not aplastado(f), idioma(f), valor(f), directo(f)), reverse=True)


def directo(f):
    """Se puede bajar tal cual, con varias conexiones."""
    return (f.get("protocol") or red.urllib.parse.urlsplit(f.get("url") or "").scheme) in ("http", "https") \
        and not f.get("fragments") and not set(f.get("downloader_options") or {}) - {"http_chunk_size"}


def pieza(f):
    """Facebook y YouTube no dejan pedir pedazos más grandes que esto."""
    return (f.get("downloader_options") or {}).get("http_chunk_size") or 0


def tiene_video(f):
    v, a = f.get("vcodec"), f.get("acodec")
    if v == "none" or f.get("ext") in ("mhtml", "jpg", "png", "webp") or f.get("has_drm"):
        return False
    if v:
        return True
    return bool(f.get("height") or f.get("width")) or (
        a in (None, "none") and f.get("ext") in ("mp4", "mov", "webm", "m4v", "ts", "flv", None)) or (
        f.get("ext") in ("mp4", "mov", "m4v"))


def tiene_audio(f):
    if f.get("acodec") == "none":
        return False
    if f.get("acodec"):
        return True
    return f.get("vcodec") is None or f.get("vcodec") == "none" or f.get("audio_ext") not in (None, "none")


def lado(f):
    ancho, alto = f.get("width") or 0, f.get("height") or 0
    return min(ancho, alto) if ancho and alto else (alto or ancho)


def peso(f, duracion):
    return int(f.get("filesize") or f.get("filesize_approx") or 0) or \
        int((f.get("tbr") or 0) * 125 * (duracion or 0))


def completar(formatos, galletas=None):
    """A los que no dicen su tamaño (los «hd» y «sd» de Facebook) se les mira la cabecera."""
    faltan = [f for f in formatos if tiene_video(f) and directo(f) and f.get("url")
              and (not lado(f) or f.get("vcodec") is None or not peso(f, 1))][:8]
    for f, m in zip(faltan, red.a_la_vez(lambda f: red.sondear(f["url"], f.get("http_headers"), cookies=galletas),
                                        faltan)):
        if not isinstance(m, dict):
            continue
        if m["ancho"] and not lado(f):
            f["width"], f["height"] = m["ancho"], m["alto"]
        if m["video"]:
            if f.get("vcodec") is None:
                f["vcodec"] = m["video"]
            if f.get("acodec") is None:
                f["acodec"] = m["audio"] or "mp4a"
        if m["peso"] > 65536 and not f.get("filesize"):
            f["filesize"] = m["peso"]


NOMBRES = {2160: "4K", 1440: "2K", 1080: "1080p", 720: "720p", 480: "480p"}


def calidades(formatos, duracion):
    """Una opción por tamaño, de mayor a menor, prefiriendo lo que el iPhone acepta sin convertir."""
    audio = max(sonidos(formatos), key=lambda f: (aac(f.get("acodec")), directo(f), not aplastado(f),
                                                  idioma(f), f.get("abr") or f.get("tbr") or 0),
                default=None)   # en un video, el que se une sin convertir
    grupos = {}
    for f in formatos:
        v = (f.get("vcodec") or "").lower()
        if not tiene_video(f) or v.startswith("av01") or lado(f) > 2200:   # AV1: este iPhone no lo lee
            continue
        grupos.setdefault(lado(f), []).append(f)
    salida = []
    for medida in sorted(grupos, reverse=True):
        mejor = max(grupos[medida], key=lambda f: (compatible(f.get("vcodec")) or f.get("vcodec") is None,
                                                   f.get("fps") or 0, directo(f), tiene_audio(f),
                                                   f.get("vbr") or f.get("tbr") or 0))
        suelto = None if tiene_audio(mejor) else audio
        convierte = not (compatible(mejor.get("vcodec")) or mejor.get("vcodec") is None)
        total = peso(mejor, duracion)
        if suelto and total:
            total += peso(suelto, duracion)
        salida.append({"medida": medida, "nombre": NOMBRES.get(medida) or ("%dp" % medida if medida else "Video"),
                       "peso": total, "convierte": convierte, "fps": round(mejor.get("fps") or 0),
                       "_video": mejor, "_audio": suelto})
    # Convertir solo vale la pena para verlo más grande que lo que ya viene listo.
    lista = max([c["medida"] for c in salida if not c["convierte"]], default=0)
    salida = [c for c in salida if not c["convierte"] or c["medida"] > lista]
    # Las muy chicas solo estorban si hay algo mejor.
    buenas = [c for c in salida if c["medida"] >= 360] or salida
    return buenas[:6], audio


def vista(formatos, lista):
    """La copia más liviana que el iPhone puede mostrar sin bajar nada."""
    juntos = [f for f in formatos if tiene_video(f) and tiene_audio(f) and directo(f) and f.get("url")
              and (compatible(f.get("vcodec")) or f.get("vcodec") is None) and f.get("ext") in ("mp4", "mov", "m4v", None)]
    if juntos:
        f = min(juntos, key=lambda f: abs((lado(f) or 400) - 540))
        return {"url": f["url"], "cabeceras": f.get("http_headers") or {}, "cookies": f.get("cookies"),
                "desde": f.get("available_at")}
    for f in formatos:
        if (f.get("protocol") or "").startswith("m3u8") and not (f.get("vcodec") or "").startswith("av01"):
            return {"url": f.get("manifest_url") or f.get("url"), "cabeceras": f.get("http_headers") or {}}
    mudos = [f for f in formatos if tiene_video(f) and directo(f) and compatible(f.get("vcodec"))]
    if mudos:
        f = min(mudos, key=lambda f: abs((lado(f) or 400) - 480))
        pistas = [a for a in formatos if tiene_audio(a) and not tiene_video(a) and directo(a) and aac(a.get("acodec"))]
        v = {"url": f["url"], "cabeceras": f.get("http_headers") or {}, "desde": f.get("available_at")}
        if pistas:
            v["audio"] = min(pistas, key=lambda a: (aplastado(a), a.get("abr") or a.get("tbr") or 999))["url"]
        return v
    return None


# ---------------------------------------------------------------- bajar lo que viene en pedacitos

def bajar(info, formato, base, avisar, cancelado, navegador=None, cookies=None):
    """Para HLS, DASH y YouTube. Devuelve la ruta del archivo."""
    def progreso(d):
        if cancelado():
            raise red.Cancelado()
        if d.get("status") == "downloading":
            total = d.get("total_bytes") or d.get("total_bytes_estimate") or 0
            if not total and d.get("fragment_count"):
                avisar(d.get("fragment_index") or 0, d["fragment_count"], d.get("speed") or 0)
            else:
                avisar(d.get("downloaded_bytes") or 0, total, d.get("speed") or 0)

    info = copy.deepcopy({k: v for k, v in info.items() if not k.startswith("__")})
    info["formats"] = [copy.deepcopy(formato)]
    for k in ("requested_formats", "requested_downloads"):
        info.pop(k, None)
    o = opciones(navegador, cookies, format=formato.get("format_id") or "best", progress_hooks=[progreso],
                 outtmpl=base + ".%(ext)s", concurrent_fragment_downloads=6, hls_prefer_native=True,
                 overwrites=True, continuedl=False, nopart=True)
    carpeta, prefijo = os.path.split(base)
    with motor().YoutubeDL(o) as y:
        y.process_ie_result(info, download=True)
    hechos = [n for n in os.listdir(carpeta) if n.startswith(prefijo + ".") and not n.endswith((".part", ".ytdl"))]
    if not hechos:
        raise red.Falla("La página no entregó el archivo.")
    return os.path.join(carpeta, max(hechos, key=lambda n: os.path.getsize(os.path.join(carpeta, n))))


def buscar(texto, donde="youtube", cuantos=20):
    prefijo = {"youtube": "ytsearch", "musica": "ytsearch", "soundcloud": "scsearch"}.get(donde, "ytsearch")
    y = motor().YoutubeDL(opciones(extract_flat=True))
    info = y.extract_info("%s%d:%s" % (prefijo, cuantos, texto), download=False)
    return [ficha(e) for e in info.get("entries") or [] if e]


def ficha(e):
    """Una fila para mostrar en una lista (búsquedas y listas de reproducción)."""
    minis = [t for t in e.get("thumbnails") or [] if t.get("url")]
    mini = e.get("thumbnail") or (min(minis, key=lambda t: abs((t.get("width") or 360) - 480))["url"] if minis else None)
    return {"enlace": e.get("webpage_url") or e.get("url"), "titulo": e.get("title") or "Sin título",
            "autor": e.get("channel") or e.get("uploader") or "", "duracion": e.get("duration") or 0,
            "vistas": e.get("view_count") or 0, "miniatura": mini}


def motivo(e, sitio, dominio):
    """Pasa un error técnico a algo que se entienda."""
    if isinstance(e, red.Falla):
        return e
    t = re.sub(r"\x1b\[[0-9;]*m", "", str(e))
    b = t.lower()
    if red.sin_internet(getattr(e, "cause", None) or e) or "failed to resolve" in b or "timed out" in b:
        return red.Falla("No hay internet o la página no respondió. Prueba otra vez.", detalle=t[:300])
    if any(p in b for p in ("login", "log in", "logged", "cookies", "authentication", "age-restricted", "sign in",
                            "account", "rate-limit", "private", "confirm your age", "not a bot")):
        return red.Falla("%s pide iniciar sesión para ver esto." % sitio, sesion=dominio, detalle=t[:300])
    if "unsupported url" in b or "no suitable" in b:
        return red.Falla("En ese enlace no encontré nada para bajar.", detalle=t[:300])
    if any(p in b for p in ("404", "410", "not available", "unavailable", "removed", "deleted", "no longer",
                            "does not exist", "not found")):
        return red.Falla("Esa publicación ya no existe o no se puede ver.", detalle=t[:300])
    if "drm" in b:
        return red.Falla("Ese video está protegido por la página y no se puede bajar.", detalle=t[:300])
    if "no video" in b or "no media" in b or "no formats" in b:
        return red.Falla("En ese enlace no encontré nada para bajar.", detalle=t[:300])
    return red.Falla("%s no dejó leer esa publicación." % sitio, detalle=t[:300])
