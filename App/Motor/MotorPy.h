// La puerta entre la app y su motor, que está escrito en Python.
#pragma once
#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    void (*avance)(const char *quien, double fraccion, const char *texto, double rapidez);
    int (*cancelado)(const char *quien);
    /// Cuántas veces se salió de la app; en negativo si ahora mismo no está en pantalla.
    int (*salidas)(void);
} AvisosMotor;

/// Prende Python una sola vez. Devuelve NULL si salió bien, o el error (se libera con free).
char *motorPrender(const char *app, const char *recursos, const char *datos, AvisosMotor avisos);
/// Llama una función del motor. Recibe y devuelve JSON (se libera con free).
char *motorLlamar(const char *funcion, const char *json);

#ifdef __cplusplus
}
#endif
