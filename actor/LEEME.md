# Modo Actor

Tú actúas frente al iPhone y un personaje de Blender te copia en vivo: cuerpo, manos y cara. Va dentro del
Blender del iPhone sin compilarlo de nuevo.

- `nativo/`: la cámara (ARKit y AVFoundation), el lector de cuerpo (MediaPipe, dentro del teléfono), los botones,
  la voz, el chat y los ajustes. Se arma como `ModoActor.framework` y solo muestra las funciones de `actor.h`.
- `python/zz_actor/`: lo que mueve a Blender. `nucleo.py` pasa de puntos a huesos, `vivo.py` copia en vivo y guarda
  poses y tomas, `escena.py` pone cámara, luces y gestos, `agente.py` es la IA y `medios.py` habla con los servicios.
- `personajes/`: cómo se hicieron Damián y Sondra (MakeHuman/MPFB, piezas CC0).
- `herramientas/`: compilar el módulo, juntar los modelos, armar la app y abrirla en un iPhone simulado.
- `pruebas/`: la prueba automática, con un video hecho en Blender y servicios de mentira.

Privacidad: lo que ve la cámara se lee en el teléfono y se descarta. Las estadísticas de uso que MediaPipe le manda
a Google quedan anuladas al compilar (`herramientas/compilar.sh`, paso 4). La IA y los servicios de fotos y videos
reciben solo la imagen de Blender, cuando la persona lo pide; las claves viven en el llavero del iPhone.

Licencias: este código, GPL-2.0-or-later como Blender. MediaPipe y sus modelos, Apache 2.0 (Google).
Los personajes, CC0 (MakeHuman y MPFB).
