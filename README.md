# Galería

Galería personal para iPhone con todo en una sola app: tus fotos y videos, un editor, un bajador de videos y tu música. Usa el vidrio líquido oficial de Apple (iOS 26.1 o más nuevo).

- **Fotos:** abre al instante en tus fotos. Cuadrícula, álbumes, colecciones y buscador.
- **Visor:** mantener presionado recorta a una persona, un animal o un objeto. En un video, mantener presionado lo pone lento, fluido y con su sonido.
- **Editor (el lápiz):** luz, filtros, girar y recortar, texto, stickers, dibujo y borrar objetos. También edita videos: cortar, velocidad, música y todo lo anterior. La original siempre se puede recuperar.
- **Crear (las estrellas):** collage, GIF y película con música.
- **Bajar:** pegas un enlace, ves la foto o el video antes de bajarlo y eliges la calidad, las fotos o solo la música.
- **Música:** lo que bajas suena aquí, también con la pantalla apagada. Formato original (Opus o M4A), ALAC, MP3 320 y M4A, y un ecualizador con «Nítido».

## Privacidad

La app no tiene servidores, cuentas, anuncios ni estadísticas. Tus fotos no salen del iPhone: editar, recortar y borrar objetos se hace dentro del teléfono. Solo usa internet cuando tú bajas algo, buscas o abres su navegador, y habla directo con la página que elegiste. La excepción es TikTok: para traer el video original y sin marca de agua, el enlace (y nada más) pasa por TikWM, una página externa. Las sesiones que inicias en su navegador se quedan en tu iPhone.

## Cómo está hecha

- `App`: Swift, UIKit y SwiftUI. Los colores del editor y la cámara lenta usan Metal.
- `Motor/bajador`: el motor de descargas, en Python, sobre yt-dlp y gallery-dl. Se carga recién cuando se usa, para no demorar la apertura.
- `MotorNativo`: el puente con Python y el convertidor (FFmpeg y LAME).
- `Compartir`: el botón «Bajar» en el menú de compartir de otras apps.
- `Guiones/armar.sh`: arma el archivo para instalar y revisa lo que lleva dentro. GitHub lo hace solo con `.github/workflows/galeria.yml`.
- `taller` y `Pruebas`: para probar cambios en un iPhone simulado. Con una rama `galeria-taller`, cada cambio de `taller/encender.txt` prende una máquina de Apple que corre `taller/orden.sh` y deja las capturas en la rama `taller-sal`.

Las fotos, los videos y las canciones de `Pruebas` son de ejemplo: paisajes y sonidos hechos por cálculo, y fotos de uso libre (de las librerías scikit-image y SciPy).

Las piezas de otras personas y sus licencias están en [LICENCIAS.md](LICENCIAS.md).
