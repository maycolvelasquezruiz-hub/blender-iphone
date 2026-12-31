#ifndef RELLENO_H
#define RELLENO_H
#include <stdint.h>

/// Junta lo que pintó el modelo (en chico) con la foto grande y le da textura de verdad.
typedef struct {
    int n;                      ///< lado de las imágenes chicas
    const uint8_t *hecho;       ///< n·n BGRA: lo que devolvió el modelo
    const uint8_t *antes;       ///< n·n BGRA: lo que había
    const uint8_t *hueco;       ///< n·n: 255 donde se borra
    int t;                      ///< lado de la imagen grande
    const float *grande;        ///< t·t RGBA de la foto, de 0 a 1
    int m;                      ///< lado del mapa de brillo HDR, o 0
    const float *brillo;        ///< m·m: cuántas veces más brilla el HDR
    int textura;                ///< 1 para copiar textura de otras zonas
    float *sale;                ///< t·t RGBA premultiplicado
    float *saleHdr;             ///< igual, en luz lineal, o NULL
} Relleno;

int rellenar(const Relleno *r);
#endif
