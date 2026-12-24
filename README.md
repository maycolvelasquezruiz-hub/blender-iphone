# Bajador

App personal para iPhone: pegas un enlace, ves la foto o el video antes de bajarlo y eliges la calidad, las fotos o solo la música.

- **App:** Swift y SwiftUI (iOS 26 o más nuevo).
- **Motor:** `Motor/bajador`, en Python, sobre [yt-dlp](https://github.com/yt-dlp/yt-dlp) y [gallery-dl](https://github.com/mikf/gallery-dl).
- **Python para iOS:** [Python-Apple-support](https://github.com/beeware/Python-Apple-support).
- **Convertidor:** FFmpeg (LGPL), armado desde su código con `Guiones/ffmpeg.sh`.

Se arma sola en GitHub (`.github/workflows/bajador.yml`) y sale un archivo para instalar. No lleva claves ni datos de nadie.
Las sesiones que inicias en su navegador se quedan en tu iPhone.

Licencia: GPL-2.0 o posterior, por las piezas que usa.
