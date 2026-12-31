// Une imagen y sonido, o convierte a un formato que acepta la galería, con las librerías de FFmpeg.
#pragma once
#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    void *yo;
    int (*cancelado)(void *yo);
    void (*avance)(void *yo, double fraccion);
} AvisosConvertir;

/// `video` y `audio` pueden ir vacíos. `formato` va vacío para un video; para una canción: m4a, alac, mp3, flac, wav u
/// opus (que solo se copia, no se fabrica). Devuelve 0 si salió bien.
int convertirArchivo(const char *video, const char *audio, const char *salida, const char *formato,
                     long long bitrate, AvisosConvertir avisos, char *error, int largoError);

#ifdef __cplusplus
}
#endif
