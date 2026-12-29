/* SPDX-License-Identifier: GPL-2.0-or-later
 *
 * Modo Actor: lo nativo (cámara, lector de cuerpo, botones y chat) para el Blender del iPhone.
 * Va en un framework aparte: Blender no se vuelve a compilar. Python (zz_actor) lo abre con ctypes
 * y se hablan con estas funciones; los avisos van y vienen como texto JSON.
 */
#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ACTOR_API __attribute__((visibility("default")))
#define ACTOR_VERSION 1

/* Lo que vio la cámara en un instante. Mismo orden que `lib.py`. Ejes de la imagen ya derecha:
 * x a la derecha, y hacia abajo, z alejándose de la cámara. */
typedef struct {
  uint32_t version;
  uint32_t cuadro; /* sube de uno en uno; 0 = todavía nada */
  double t;        /* segundos */
  int32_t ancho, alto;
  float foco; /* en píxeles */
  int32_t hay_cuerpo, hay_mano_i, hay_mano_d, hay_cara, hay_cabeza, hay_gravedad;
  int32_t fuente; /* 0 adelante con Face ID, 1 adelante, 2 atrás, 3 video o foto */
  float cuerpo[33 * 4];   /* metros desde la cadera, y cuánto se ve (0 a 1) */
  float cuerpo2d[33 * 2]; /* píxeles */
  float mano_i[21 * 3], mano_d[21 * 3];
  float cara[52];   /* en el orden de ARKit (nucleo.GESTOS) */
  float cabeza[9];  /* giro 3x3 por filas: x derecha, y arriba, z hacia la cámara */
  float gravedad[3];
} ActorLectura;

ACTOR_API int actor_version(void);
/** Pone el botón flotante. Se puede llamar desde cualquier hilo; repetirla no hace nada. */
ACTOR_API void actor_iniciar(void);
/** Copia la última lectura si es más nueva que `ultimo`. 1 = hay nueva. */
ACTOR_API int actor_leer(ActorLectura *salida, uint32_t ultimo);
/** La siguiente orden de los botones (JSON), o NULL. El texto vale hasta la próxima llamada. */
ACTOR_API const char *actor_orden(void);
/** Un aviso de Python para la pantalla (JSON). */
ACTOR_API void actor_decir(const char *json);
/** Una clave guardada en el llavero del iPhone. Devuelve su largo (0 = no hay). */
ACTOR_API int actor_clave(const char *nombre, char *salida, int cabe);
/** Junta las fotos 0001.jpg, 0002.jpg… de una carpeta en un MP4 (H.264). 0 = bien. */
ACTOR_API int actor_video(const char *carpeta, int fps, const char *salida);
/** Guarda una foto o un video en Fotos, en el álbum «Modo Actor». */
ACTOR_API void actor_a_fotos(const char *ruta, int es_video);
/** Solo para las pruebas: usa un video o una foto como si fuera la cámara. */
ACTOR_API void actor_probar_con(const char *ruta);

#ifdef __cplusplus
}
#endif
