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

/// `video` y `audio` pueden ir vacíos. Con `soloAudio` sale un .m4a. Devuelve 0 si salió bien.
int convertirArchivo(const char *video, const char *audio, const char *salida, int soloAudio,
                     long long bitrate, AvisosConvertir avisos, char *error, int largoError);

#ifdef __cplusplus
}
#endif
