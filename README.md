# Blender para iPhone (de -=S=-)

Versión personal de **-=S=-** (Blender 5.3 hecho para iPad, de
[arshlevon/-S-](https://github.com/arshlevon/-S-)) adaptada al **iPhone 13 Pro Max** de Jairo.

Aquí no está todo el código de Blender: está la receta para armarlo.

- `cambios/`: archivos nuevos o que reemplazan a los de -=S=-.
- `parches/`: cambios pequeños sobre archivos de -=S=-.
- `.github/workflows/armar.yml`: arma la app en una Mac de GitHub (Xcode 27) y la publica
  en *Releases* como `Blender-iPhone.ipa`, sin firmar, para instalar con siboot.
- `herramientas/`: scripts que ponen los cambios y revisan la app antes de publicarla.

## Qué cambia frente a -=S=-

- Hecho para iPhone: pantalla completa, acostado, compilado para el chip A15.
- Nombre «Blender» e ícono nuevo (un cubo de cristal naranja).
- Interfaz más pequeña y en español la primera vez.
- (En camino) 40 FPS estables, menos calor, gestos como en Android, puente con Claude,
  modo segundo plano, ventanita flotante, copias automáticas y botones en español.

## Licencia y aviso

Como Blender y -=S=-, todo es **GNU GPL versión 3 o posterior**. El código fuente completo es el
de -=S=- en la versión indicada en `armar.yml` (`S_COMMIT`) más los cambios de esta carpeta.

No es una versión oficial: no la hace ni la respalda la Blender Foundation ni el autor de -=S=-.
Blender es una marca registrada de la Blender Foundation.
