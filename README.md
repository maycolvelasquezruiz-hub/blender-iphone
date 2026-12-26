# Xash3D FWGS + CS16Client para iPhone

Las dos apps de Android con las que se juega Counter-Strike 1.6 y Condition Zero, juntas en una sola app de iPhone:
en iPhone una app no puede cargar el código de otra, así que CS16Client va dentro de Xash3D.
Los menús, los botones y el ícono son los mismos de Android.

**No lleva archivos del juego.** Hay que poner los propios (`valve`, `cstrike` y, para Condition Zero, `czero`) en
Archivos › En mi iPhone › Xash3D FWGS.

## Qué cambia respecto del código original

Todo está en `cambios/`; lo demás se trae tal cual, siempre en la misma versión (`guiones/traer.sh`).

| Archivo | Para qué |
|---|---|
| `xash3d-fwgs.patch` | Abre CS16Client con sus bots en `cstrike` y `czero`, como lo hace la app de Android. Condition Zero encuentra la carpeta de Counter-Strike aunque sus archivos no lo digan. No pide permiso de rastreo ni muestra un error por no tener internet. La carpeta de la app se ve en Archivos. |
| `cs16-client.patch` | El teclado de números para los menús, que solo salía en Android. |
| `regamedll.patch` | El juego encuentra sus piezas dentro de la app. |
| `yapb.patch`, `ystl.patch` | Los bots funcionan en iPhone igual que en Android, y no cierran el juego si faltan las calcomanías. |
| `app/icono.png` | El ícono de la app de Android en el tamaño de iPhone. |

## Cómo se arma

GitHub lo arma solo al subir un cambio a esta rama: el archivo para instalar queda un día en la ejecución y además se prueba
en un iPhone simulado con datos inventados (`pruebas/datos_prueba.py`).

## Créditos y licencias

- [Xash3D FWGS](https://github.com/FWGS/xash3d-fwgs), GPL v3 (la app de iPhone y el motor)
- [CS16Client](https://github.com/Velaron/cs16-client), de Velaron, Vladislav4KZ, a1batross y más, con la licencia de su repositorio
- [ReGameDLL_CS](https://github.com/rehlds/ReGameDLL_CS), GPL v3 · [YaPB](https://github.com/yapb/yapb), Unlicense
- [hlsdk-portable](https://github.com/FWGS/hlsdk-portable), licencia del SDK de Half-Life 1 · [SDL](https://github.com/libsdl-org/SDL), zlib

Half-Life, Counter-Strike y Condition Zero son de Valve; este proyecto no tiene relación con Valve.
