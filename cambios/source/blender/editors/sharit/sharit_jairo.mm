/* SPDX-FileCopyrightText: 2026 Jairo, adaptado por Claude
 *
 * SPDX-License-Identifier: GPL-2.0-or-later */

/** \file
 * \ingroup edsharit
 *
 * iPhone de Jairo (sobre -=S=-): lo nativo de su Blender del iPhone.
 *
 * - Ajustes «iPhone» (una hoja como las de -=S=-): FPS, calor, nitidez, bordes, dedos, Claude,
 *   ventanita, copias, contador y pantalla encendida. Se guardan en
 *   `Library/Application Support/jairo/ajustes.json`, que también lee Python (`zz_jairo`).
 * - En la fila de arriba, dentro del mismo cristal que los demás botones: Claude (su color dice
 *   cómo está el puente), Minimizar a ventanita y el contador de FPS y calor.
 * - La ventanita flotante (Picture in Picture): Blender sigue trabajando solo mientras está
 *   abierta; sin tarjeta gráfica (iOS no la deja usar desde atrás), así que cada vuelta del bucle
 *   no dibuja (#GHOST_jairoTurnoSegundoPlano) y las imágenes las hace Python con el procesador.
 *   Cerrar la ventanita o la app lo detiene todo, como siempre.
 *
 * Compilado con ARC.
 */

#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <UIKit/UIKit.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstring>

#import "SKButton.h"

#include "BLT_lang.hh"
#include "BLT_translation.hh"

#if !__has_feature(objc_arc)
#  error "sharit_jairo.mm must be compiled with -fobjc-arc"
#endif

/* GHOST (`GHOST_SystemIOS.mm`, `GHOST_WindowIOS.mm`). */
extern "C" void GHOST_iosPerfWake();
extern "C" void GHOST_jairoTurnoSegundoPlano(void);
extern "C" void GHOST_jairoAplicarEscala(void);

/* -------------------------------------------------------------------- */
/** \name Español: las palabras propias de -=S=-
 *
 * Los botones, menús, avisos y ayudas del kit de -=S=- tienen sus textos en inglés. Con la
 * interfaz de Blender en español, el kit los muestra con esta lista (`SKLocalized`, `SKTheme.m`):
 * los términos del catálogo de Blender (los mismos de sus paneles) y los propios de -=S=-. Solo
 * se cambian los textos exactos de la lista: los nombres de tus objetos y archivos se quedan.
 * \{ */

/* Kit (`SKTheme.m`). */
extern "C" NSString *_Nonnull (*_Nullable SKLocalizeHook)(NSString *_Nonnull text);

static NSDictionary<NSString *, NSString *> *jairo_palabras()
{
  static NSDictionary<NSString *, NSString *> *palabras = nil;
  if (palabras == nil) {
    palabras = @{
      @"2D Animation" : @"Animación 2D",
      @"Active Point" : @"Punto activo",
      @"Active stop color" : @"Color de la parada activa",
      @"Active stop position" : @"Posición de la parada activa",
      @"Add" : @"Agregar",
      @"Add Color" : @"Agregar color",
      @"Add Driver" : @"Agregar controlador",
      @"Add Preset..." : @"Agregar preajuste…",
      @"Add-on Tabs" : @"Pestañas de complementos",
      @"Add-ons" : @"Complementos",
      @"Adjust Last Operation" : @"Ajustar última operación",
      @"All Types" : @"Todos los tipos",
      @"Allow Online Access" : @"Permitir acceso en línea",
      @"Always Visible" : @"Siempre visible",
      @"Amount in US dollars" : @"Monto en dólares",
      @"Animation" : @"Animación",
      @"Any Editor" : @"Cualquier editor",
      @"Apply" : @"Aplicar",
      @"Apply Preset" : @"Aplicar preajuste",
      @"Apply as Shape Key" : @"Aplicar como forma clave",
      @"Asset Shelf" : @"Banco de recursos",
      @"Asset shelf" : @"Banco de recursos",
      @"Auto Clamped" : @"Automática limitada",
      @"Auto-Save Preferences" : @"Auto-guardar preferencias",
      @"Available" : @"Disponibles",
      @"Battery level not supported" : @"Nivel de batería no disponible",
      @"Battery: " : @"Batería: ",
      @"Blender's Asset Shelf" : @"Banco de recursos de Blender",
      @"Blender's Own" : @"El de Blender",
      @"Blender's Sidebar" : @"Barra lateral de Blender",
      @"Blender's Toolbar" : @"Barra de herramientas de Blender",
      @"Blocked" : @"Bloqueada",
      @"Built-in" : @"Integrado",
      @"Cancel" : @"Cancelar",
      @"Catalogs" : @"Catálogos",
      @"Choose File" : @"Elegir archivo",
      @"Choose Folder" : @"Elegir carpeta",
      @"Choose a Template" : @"Elegir una plantilla",
      @"Choose a file" : @"Elegir un archivo",
      @"Choose a folder" : @"Elegir una carpeta",
      @"Choose an amount to give to this app's development." : @"Elige un monto para apoyar el desarrollo de esta app.",
      @"Clear Keyframe" : @"Limpiar clave",
      @"Clear Keyframes" : @"Limpiar claves",
      @"Clear Theme" : @"Quitar tema",
      @"Collapsed" : @"Contraído",
      @"Color Ramp" : @"Rampa de color",
      @"Compositing" : @"Componer",
      @"Confirm" : @"Confirmar",
      @"Connected: " : @"Conectado: ",
      @"Constraint Name" : @"Nombre de la restricción",
      @"Constraint Options" : @"Opciones de la restricción",
      @"Continue Offline" : @"Continuar sin conexión",
      @"Copies the object being sculpted" : @"Copia el objeto que estás esculpiendo",
      @"Copy All to Selected" : @"Copiar a seleccionados (todo)",
      @"Copy Data Path" : @"Copiar ruta de datos de la propiedad",
      @"Copy Full Data Path" : @"Copiar ruta de datos completa",
      @"Copy to Selected" : @"Copiar a seleccionados",
      @"Cornice Molding" : @"Moldura de cornisa",
      @"Crown Molding" : @"Moldura de coronamiento",
      @"Custom Profile" : @"Perfil personalizado",
      @"Delete" : @"Borrar",
      @"Delete Driver" : @"Borrar controlador",
      @"Delete Higher" : @"Borrar superiores",
      @"Delete Keyframe" : @"Borrar clave",
      @"Delete Keyframes" : @"Borrar claves",
      @"Delete Lower" : @"Borrar inferiores",
      @"Delete Points" : @"Borrar puntos",
      @"Delete Single Driver" : @"Borrar controlador (individual)",
      @"Deletes the object being sculpted" : @"Borra el objeto que estás esculpiendo",
      @"Developer Tools" : @"Herramientas para desarrolladores",
      @"Dismiss" : @"Cerrar",
      @"Display Mode" : @"Modo de visualización",
      @"Drag to resize the drawer; drag down to hide it" : @"Arrastra para cambiar el tamaño del cajón; arrastra hacia abajo para ocultarlo",
      @"Drawer" : @"Cajón",
      @"Drawer divider" : @"Divisor del cajón",
      @"Duplicate" : @"Duplicar",
      @"Edit" : @"Editar",
      @"Edit Mode" : @"Modo Edición",
      @"Editing" : @"Edición",
      @"Editors" : @"Editores",
      @"Effect Name" : @"Nombre del efecto",
      @"Enabled" : @"Habilitado",
      @"Exit Full Screen" : @"Salir de pantalla completa",
      @"Expanded" : @"Expandido",
      @"Experimental" : @"Experimental",
      @"Export" : @"Exportar",
      @"Extensions" : @"Extensiones",
      @"Eyedropper" : @"Cuentagotas",
      @"Fake User" : @"Usuario ficticio",
      @"File" : @"Archivo",
      @"File Paths" : @"Rutas de archivo",
      @"File not found" : @"Archivo no encontrado",
      @"Files" : @"Archivos",
      @"Fill Screen" : @"Llenar la pantalla",
      @"Filter" : @"Filtrar",
      @"Filter by Type" : @"Filtrar por tipo",
      @"Fingers" : @"Dedos",
      @"Frame Rate" : @"Velocidad",
      @"From" : @"Origen",
      @"Full Screen" : @"Pantalla completa",
      @"Game Controller" : @"Mando de juego",
      @"Geometry Nodes" : @"Nodos de geometría",
      @"Get Extensions" : @"Administrar extensiones",
      @"Handle Type" : @"Tipo de asa",
      @"Help" : @"Ayuda",
      @"Hidden" : @"Ocultos",
      @"Hide" : @"Ocultar",
      @"Import" : @"Importar",
      @"Incompatible output node" : @"Nodo de salida incompatible",
      @"Input" : @"Entrada",
      @"Insert Keyframe" : @"Insertar clave",
      @"Insert Keyframes" : @"Insertar claves",
      @"Insert Single Keyframe" : @"Insertar clave (individual)",
      @"Install" : @"Instalar",
      @"Installed" : @"Instaladas",
      @"Installing Extensions" : @"Instalando extensiones",
      @"Interface" : @"Interfaz",
      @"Internet access is required to install and update online extensions. " : @"Se necesita acceso a internet para instalar y actualizar extensiones. ",
      @"Keep typing to narrow the results" : @"Sigue escribiendo para afinar los resultados",
      @"Keymap" : @"Mapa de teclado",
      @"Layout" : @"Genérico",
      @"Lights" : @"Luces",
      @"Load Factory Preferences" : @"Cargar preferencias de fábrica",
      @"Locked" : @"Bloqueado",
      @"Menus" : @"Menús",
      @"Mesh Options" : @"Opciones de malla",
      @"Mode" : @"Modo",
      @"Mode Options" : @"Opciones del modo",
      @"Mode Overlays" : @"Sobreimpresos del modo",
      @"Modeling" : @"Modelar",
      @"Modifier Name" : @"Nombre del modificador",
      @"Modifier Options" : @"Opciones del modificador",
      @"Modifiers" : @"Modificadores",
      @"Modifiers Off" : @"Modificadores apagados",
      @"More" : @"Más",
      @"More tools above" : @"Más herramientas arriba",
      @"More tools above and below" : @"Más herramientas arriba y abajo",
      @"More tools below" : @"Más herramientas abajo",
      @"Move Down" : @"Mover abajo",
      @"Move Up" : @"Mover arriba",
      @"Move to First" : @"Mover al inicio",
      @"Move to Last" : @"Mover al final",
      @"Muted" : @"Deshabilitado",
      @"NOT enabled" : @"NO activado",
      @"Navigation" : @"Navegación",
      @"New" : @"Nuevo",
      @"New (a copy of the current one when there is one)" : @"Nuevo (una copia del actual, si hay uno)",
      @"New File" : @"Nuevo archivo",
      @"New Folder" : @"Nueva carpeta",
      @"Next Value" : @"Siguiente valor",
      @"No Quick Favorites Yet" : @"Aún no hay favoritos rápidos",
      @"No Recent Files" : @"No hay archivos recientes",
      @"No Results" : @"Sin resultados",
      @"No Tool Settings" : @"Sin opciones de herramientas",
      @"No add-ons" : @"Sin complementos",
      @"No controller connected" : @"No hay mando conectado",
      @"No custom properties" : @"Sin propiedades personalizadas",
      @"No inputs" : @"Sin entradas",
      @"No mirror" : @"Sin simetría",
      @"No node group" : @"Sin grupo de nodos",
      @"No output node" : @"Sin nodo de salida",
      @"No presets" : @"Sin preajustes",
      @"No reports yet" : @"Aún no hay reportes",
      @"No statistics for this scene" : @"No hay estadísticas para esta escena",
      @"No subdivision" : @"Sin subdivisión",
      @"No textures in context" : @"No hay texturas en este contexto",
      @"No visible tags." : @"Ninguna etiqueta visible.",
      @"None" : @"Ninguno",
      @"Not used with the current settings" : @"No se usa con los ajustes actuales",
      @"Nothing to adjust" : @"Nada que ajustar",
      @"On Cage" : @"Sobre superficie",
      @"On My iPad" : @"En mi iPhone",
      @"Online Extensions" : @"Extensiones en línea",
      @"Open" : @"Abrir",
      @"Open a file" : @"Abrir un archivo",
      @"Opens in Blender's Preferences" : @"Se abre en las Preferencias de Blender",
      @"Open…" : @"Abrir…",
      @"Options" : @"Opciones",
      @"Orphan" : @"Huérfano",
      @"Outliner" : @"Listado",
      @"Outside the image" : @"Fuera de la imagen",
      @"Paints with this color; hold to edit it" : @"Pinta con este color; mantén presionado para editarlo",
      @"Parent Node Tree" : @"Árbol de nodos superior",
      @"Pencil mode" : @"Modo lápiz",
      @"Pinned" : @"Fijo",
      @"Pivot Point" : @"Punto de pivote",
      @"Pixel sample" : @"Muestra de píxel",
      @"Preferences" : @"Preferencias",
      @"Preferences, Input, Touch." : @"Preferencias, Entrada, Táctil.",
      @"Preferences…" : @"Preferencias…",
      @"Presets" : @"Preajustes",
      @"Properties" : @"Propiedades",
      @"Properties isn't in the dock" : @"Propiedades no está en el dock",
      @"Proportional Editing" : @"Edición proporcional",
      @"Proportional Editing Falloff" : @"Decaimiento de edición proporcional",
      @"Puck Size" : @"Tamaño del joystick",
      @"Puck Size..." : @"Tamaño del joystick…",
      @"Push Down" : @"Empujar hacia abajo",
      @"Push Down available" : @"Se puede empujar hacia abajo",
      @"Realtime" : @"Tiempo real",
      @"Rebuild Subdivisions" : @"Reconstruir subdivisiones",
      @"Recent Files" : @"Archivos recientes",
      @"Reconnect the controller" : @"Vuelve a conectar el mando",
      @"Reconstruct" : @"Reconstruir",
      @"Recover Last Session" : @"Recuperar última sesión",
      @"Redo" : @"Rehacer",
      @"Remove" : @"Eliminar",
      @"Remove Color" : @"Quitar color",
      @"Rename" : @"Renombrar",
      @"Render" : @"Procesar",
      @"Rendering" : @"Procesamiento",
      @"Replace" : @"Reemplazar",
      @"Reports" : @"Reportes",
      @"Reports and progress" : @"Reportes y progreso",
      @"Reports..." : @"Reportes…",
      @"Repository Alert:" : @"Alerta del repositorio:",
      @"Reset All to Default Values" : @"Restablecer a valores predefinidos (todo)",
      @"Reset Single to Default Value" : @"Restablecer a valor predefinido (individual)",
      @"Reset View" : @"Restablecer vista",
      @"Reset to Default Value" : @"Restablecer a valor predefinido",
      @"Reverse Path" : @"Invertir curva",
      @"Revert to Saved Preferences" : @"Revertir a preferencias guardadas",
      @"Running tool" : @"Herramienta en uso",
      @"Save" : @"Guardar",
      @"Save & Load" : @"Guardar y cargar",
      @"Save Preferences" : @"Guardar preferencias",
      @"Save as Shape Key" : @"Guardar como forma clave",
      @"Scene Effect Options" : @"Opciones del efecto de escena",
      @"Scripting" : @"Scripts",
      @"Sculpting" : @"Esculpir",
      @"Search" : @"Buscar",
      @"Search Outliner" : @"Buscar en el listado",
      @"Selectability & Visibility" : @"Seleccionabilidad y visibilidad",
      @"Selectability & Visibility, Gizmos, Overlays, X-Ray, Shading" : @"Seleccionabilidad y visibilidad, Manipuladores, Sobreimpresos, Rayos X, Sombreado",
      @"Separate" : @"Separar",
      @"Set Active Scene Effect" : @"Definir efecto de escena activo",
      @"Set Theme" : @"Usar tema",
      @"Shading" : @"Sombreado",
      @"Show" : @"Mostrar",
      @"Show Gizmo" : @"Mostrar manipuladores",
      @"Show Node Group Selector" : @"Mostrar selector de grupo de nodos",
      @"Show Overlays" : @"Mostrar sobreimpresos",
      @"Show as Tabs" : @"Mostrar como pestañas",
      @"Show in Blender's Layout" : @"Mostrar como lo ordena Blender",
      @"Show in the Drawer" : @"Mostrar en el cajón",
      @"Show the recent reports" : @"Mostrar los reportes recientes",
      @"Show this tab as Blender lays it out, with these add-ons' panels" : @"Mostrar esta pestaña como la ordena Blender, con los paneles de estos complementos",
      @"Sidebar" : @"Barra lateral",
      @"Snap" : @"Adherir",
      @"Splits the object being sculpted into its loose parts" : @"Separa el objeto que estás esculpiendo en sus partes sueltas",
      @"Statistics" : @"Estadísticas",
      @"Statistics..." : @"Estadísticas…",
      @"Stop This Job" : @"Detener esta tarea",
      @"Stop this job" : @"Detener este trabajo",
      @"Subdivide" : @"Subdividir",
      @"Subdivision" : @"Subdivisión",
      @"Support Loops" : @"Bucles de soporte",
      @"Switches to Touch mode." : @"Cambia al modo táctil.",
      @"Symmetry" : @"Simetría",
      @"Symmetry Options" : @"Opciones de simetría",
      @"System" : @"Sistema",
      @"Tap what to pick" : @"Toca lo que quieras elegir",
      @"Tap with Apple Pencil to switch to Pencil mode" : @"Toca con el Apple Pencil para cambiar al modo lápiz",
      @"Texture Paint" : @"Pintar texturas",
      @"Texture User" : @"Usuario de la textura",
      @"Themes" : @"Temas",
      @"Toggle X-Ray" : @"Rayos X",
      @"Tools" : @"Herramientas",
      @"Touch and hold for options." : @"Mantén presionado para ver opciones.",
      @"Touch mode" : @"Modo táctil",
      @"Transform Orientation" : @"Orientación de transformación",
      @"UV Editing" : @"Editar UV",
      @"Undo" : @"Deshacer",
      @"Uninstall" : @"Desinstalar",
      @"Unlocked" : @"Desbloqueado",
      @"Untitled" : @"Sin título",
      @"Update" : @"Actualizar",
      @"Update All" : @"Actualizar todas",
      @"Video Editing" : @"Editar video",
      @"View Details" : @"Ver detalles",
      @"View, Select, Add, Object" : @"Vista, Seleccionar, Agregar, Objeto",
      @"Viewport" : @"Vista",
      @"Viewport Shading" : @"Sombreado de la vista",
      @"Visit Website" : @"Visitar sitio web",
      @"Warning" : @"Advertencia",
      @"Website" : @"Sitio web",
      @"Where" : @"Dónde",
      @"Window" : @"Ventana",
      @"Work With" : @"Trabajar con",
      @"Workspace" : @"Espacio de trabajo",
      @"Zoom In" : @"Ampliar",
      @"Zoom Out" : @"Reducir",
    };
  }
  return palabras;
}

static bool jairo_en_espanol()
{
  if (!blender::BLT_translate_iface()) {
    return false;
  }
  const char *idioma = blender::BLT_lang_get();
  return idioma != nullptr && strncmp(idioma, "es", 2) == 0;
}

static NSString *jairo_traducir(NSString *texto)
{
  if (texto.length == 0 || !jairo_en_espanol()) {
    return texto;
  }
  NSDictionary<NSString *, NSString *> *palabras = jairo_palabras();
  NSString *traducido = palabras[texto];
  if (traducido != nil) {
    return traducido;
  }
  /* «Batería: 80 %»: un comienzo de la lista que termina en «: » y lo que sigue. */
  const NSRange dos_puntos = [texto rangeOfString:@": "];
  if (dos_puntos.location != NSNotFound) {
    NSString *comienzo = [texto substringToIndex:NSMaxRange(dos_puntos)];
    NSString *t = palabras[comienzo];
    if (t != nil) {
      return [t stringByAppendingString:[texto substringFromIndex:NSMaxRange(dos_puntos)]];
    }
  }
  return texto;
}

/* Antes de que se cree cualquier botón. */
__attribute__((constructor)) static void jairo_traducir_poner()
{
  SKLocalizeHook = jairo_traducir;
}

/** \} */

/* -------------------------------------------------------------------- */
/** \name Ajustes (ajustes.json)
 * \{ */

static NSString *jairo_carpeta()
{
  static NSString *carpeta = nil;
  if (carpeta == nil) {
    NSString *soporte = NSSearchPathForDirectoriesInDomains(
                            NSApplicationSupportDirectory, NSUserDomainMask, YES)
                            .firstObject;
    carpeta = [soporte stringByAppendingPathComponent:@"jairo"];
    [[NSFileManager defaultManager] createDirectoryAtPath:carpeta
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
  }
  return carpeta;
}

static NSString *jairo_ruta(NSString *nombre)
{
  return [jairo_carpeta() stringByAppendingPathComponent:nombre];
}

static NSDictionary *jairo_predeterminados()
{
  return @{
    @"version" : @1,
    @"fps" : @40,
    @"bajar_fps_calor" : @YES,
    @"nitidez" : @"normal",
    @"bordes" : @"rapido",
    @"dedos" : @"samsung",
    @"contador" : @YES,
    @"claude" : @YES,
    @"puente_url" : @"",
    @"puente_clave" : @"",
    @"ventanita" : @"boton",
    @"ventanita_calidad" : @"rapida",
    @"copias_min" : @5,
    @"pantalla_encendida" : @NO,
  };
}

static NSMutableDictionary *g_ajustes = nil;
/* Lo que se lee en cada cuadro, sin tocar el diccionario. */
static long g_fps = 40;
static bool g_bajar_calor = true;
static bool g_nitidez_maxima = false;

static void jairo_cache()
{
  g_fps = long([g_ajustes[@"fps"] integerValue]);
  if (g_fps <= 0) {
    g_fps = 40;
  }
  g_bajar_calor = [g_ajustes[@"bajar_fps_calor"] boolValue];
  g_nitidez_maxima = [g_ajustes[@"nitidez"] isEqual:@"maxima"];
}

static void jairo_cargar()
{
  g_ajustes = [jairo_predeterminados() mutableCopy];
  NSData *datos = [NSData dataWithContentsOfFile:jairo_ruta(@"ajustes.json")];
  if (datos) {
    id leidos = [NSJSONSerialization JSONObjectWithData:datos options:0 error:nil];
    if ([leidos isKindOfClass:[NSDictionary class]]) {
      for (NSString *k in jairo_predeterminados()) {
        id v = ((NSDictionary *)leidos)[k];
        if (v != nil && v != [NSNull null]) {
          g_ajustes[k] = v;
        }
      }
    }
  }
  jairo_cache();
}

static NSMutableDictionary *jairo_ajustes()
{
  if (g_ajustes == nil) {
    jairo_cargar();
  }
  return g_ajustes;
}

static void jairo_guardar()
{
  NSData *datos = [NSJSONSerialization dataWithJSONObject:jairo_ajustes()
                                                  options:NSJSONWritingPrettyPrinted |
                                                          NSJSONWritingSortedKeys
                                                    error:nil];
  [datos writeToFile:jairo_ruta(@"ajustes.json") atomically:YES];
}

static id jairo_valor(NSString *clave)
{
  return jairo_ajustes()[clave];
}

static bool jairo_si(NSString *clave)
{
  return [jairo_valor(clave) boolValue];
}

static NSString *jairo_texto(NSString *clave)
{
  id v = jairo_valor(clave);
  return [v isKindOfClass:[NSString class]] ? (NSString *)v : @"";
}

static void jairo_aplicar_cambio(NSString *clave);

static void jairo_poner(NSString *clave, id valor)
{
  jairo_ajustes()[clave] = valor;
  jairo_cache();
  jairo_guardar();
  jairo_aplicar_cambio(clave);
}

/** \} */

/* -------------------------------------------------------------------- */
/** \name FPS, calor y nitidez (llamado desde GHOST)
 * \{ */

/** FPS mientras algo se mueve: los del ajuste, menos con calor (iOS: 0 normal, 1 tibio,
 * 2 caliente, 3 muy caliente). 40, 30 y 20 dividen los 120 Hz de la pantalla: cuadros parejos. */
extern "C" long jairo_fps_activos(const long max_rate, const int calor)
{
  jairo_ajustes();
  long fps = std::clamp<long>(g_fps, 10, max_rate > 0 ? max_rate : 60);
  if (g_bajar_calor) {
    if (calor >= 3) {
      fps = std::min<long>(fps, 20);
    }
    else if (calor >= 2) {
      fps = std::min<long>(fps, 30);
    }
  }
  return fps;
}

/** FPS en reposo (antes de que el bucle se detenga del todo). */
extern "C" long jairo_fps_reposo(const long activos)
{
  return std::min<long>(activos, 20);
}

/** Puntos por píxel de la vista de Blender: «Normal» dibuja a 2x en una pantalla de 3x (casi la
 * mitad de píxeles: menos calor); «Máxima», a la escala de la pantalla. */
extern "C" double jairo_escala_contenido(const double pantalla)
{
  jairo_ajustes();
  if (g_nitidez_maxima || pantalla <= 2.0) {
    return pantalla;
  }
  return 2.0;
}

static std::atomic<int> g_turnos{0};

/** Una vuelta del bucle de Blender (para el contador de FPS). */
extern "C" void jairo_contar_turno(void)
{
  g_turnos.fetch_add(1, std::memory_order_relaxed);
}

/** \} */

/* -------------------------------------------------------------------- */
/** \name Archivos que comparte con Python
 * \{ */

static NSDate *jairo_fecha(NSString *ruta)
{
  NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:ruta error:nil];
  return a ? a.fileModificationDate : nil;
}

static NSDictionary *jairo_leer_json(NSString *ruta)
{
  NSData *datos = [NSData dataWithContentsOfFile:ruta];
  if (datos == nil) {
    return nil;
  }
  id d = [NSJSONSerialization JSONObjectWithData:datos options:0 error:nil];
  return [d isKindOfClass:[NSDictionary class]] ? d : nil;
}

static void jairo_marca(NSString *nombre, bool puesta)
{
  NSString *ruta = jairo_ruta(nombre);
  if (puesta) {
    [[NSData data] writeToFile:ruta atomically:YES];
  }
  else {
    [[NSFileManager defaultManager] removeItemAtPath:ruta error:nil];
  }
}

/** \} */

/* -------------------------------------------------------------------- */
/** \name La ventanita (Picture in Picture)
 * \{ */

static UIViewController *jairo_vc_arriba()
{
  UIWindow *ventana = nil;
  for (UIScene *escena in UIApplication.sharedApplication.connectedScenes) {
    if (![escena isKindOfClass:[UIWindowScene class]]) {
      continue;
    }
    for (UIWindow *w in ((UIWindowScene *)escena).windows) {
      if (w.isKeyWindow) {
        ventana = w;
      }
    }
    if (ventana == nil) {
      ventana = ((UIWindowScene *)escena).windows.firstObject;
    }
  }
  UIViewController *vc = ventana.rootViewController;
  while (vc.presentedViewController != nil && !vc.presentedViewController.isBeingDismissed) {
    vc = vc.presentedViewController;
  }
  return vc;
}

static void jairo_avisar(NSString *titulo, NSString *mensaje)
{
  UIViewController *vc = jairo_vc_arriba();
  if (vc == nil) {
    return;
  }
  UIAlertController *a = [UIAlertController alertControllerWithTitle:titulo
                                                             message:mensaje
                                                      preferredStyle:UIAlertControllerStyleAlert];
  [a addAction:[UIAlertAction actionWithTitle:@"Entendido"
                                        style:UIAlertActionStyleDefault
                                      handler:nil]];
  [vc presentViewController:a animated:YES completion:nil];
}

@interface JairoVentanita : NSObject <AVPictureInPictureControllerDelegate,
                                      AVPictureInPictureSampleBufferPlaybackDelegate>
+ (instancetype)shared;
- (void)alojarEn:(UIView *)vista;
- (void)minimizar;
- (void)revisarCuadro;
- (BOOL)activa;
- (void)ajustarAutomatica;
- (void)entroSegundoPlano;
- (void)volvioPrimerPlano;
- (void)vaASalir;
@end

@implementation JairoVentanita {
  UIView *_anfitrion;
  AVSampleBufferDisplayLayer *_capa;
  AVPictureInPictureController *_pip;
  AVAudioEngine *_motor;
  AVAudioPlayerNode *_reproductor;
  AVAudioPCMBuffer *_silencio;
  NSTimer *_turnos;
  NSDate *_cuadro_fecha;
  NSDate *_texto_fecha;
  NSString *_texto;
  UIImage *_imagen;
  BOOL _pausada;
  BOOL _activa;
  BOOL _esperando_captura;
  BOOL _ir_al_inicio;
}

+ (instancetype)shared
{
  static JairoVentanita *una = nil;
  if (una == nil) {
    una = [[JairoVentanita alloc] init];
  }
  return una;
}

- (BOOL)activa
{
  return _activa;
}

/** La capa que la ventanita copia, diminuta y casi transparente, dentro de la fila de arriba. */
- (void)alojarEn:(UIView *)vista
{
  if (vista == nil) {
    return;
  }
  if (_anfitrion != nil) {
    /* La fila de arriba se volvió a armar: la capa va con ella. */
    [_anfitrion removeFromSuperview];
    [vista addSubview:_anfitrion];
    return;
  }
  _anfitrion = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 2, 2)];
  _anfitrion.userInteractionEnabled = NO;
  _anfitrion.alpha = 0.02;
  _capa = [[AVSampleBufferDisplayLayer alloc] init];
  _capa.frame = _anfitrion.bounds;
  _capa.videoGravity = AVLayerVideoGravityResizeAspect;
  [_anfitrion.layer addSublayer:_capa];
  [vista addSubview:_anfitrion];
  [self ponerImagen:nil texto:@"Blender"];
  [self ajustarAutomatica];
}

- (void)prepararControlador
{
  if (_pip != nil || _capa == nil) {
    return;
  }
  if (![AVPictureInPictureController isPictureInPictureSupported]) {
    return;
  }
  AVPictureInPictureControllerContentSource *fuente = [[AVPictureInPictureControllerContentSource
      alloc] initWithSampleBufferDisplayLayer:_capa
                             playbackDelegate:self];
  _pip = [[AVPictureInPictureController alloc] initWithContentSource:fuente];
  _pip.delegate = self;
  _pip.requiresLinearPlayback = YES;
  [self ajustarAutomatica];
}

/** «Al salir de Blender: minimizar a ventanita» (o no). */
- (void)ajustarAutomatica
{
  const BOOL sola = [jairo_texto(@"ventanita") isEqualToString:@"sola"];
  if (sola) {
    [self sesionDeAudio:YES];
    [self prepararControlador];
  }
  if (_pip != nil) {
    _pip.canStartPictureInPictureAutomaticallyFromInline = sola;
  }
}

/* --- Audio: la sesión que pide la ventanita, y un silencio mientras está abierta --- */

- (void)sesionDeAudio:(BOOL)activa
{
  AVAudioSession *s = [AVAudioSession sharedInstance];
  if (activa) {
    /* Se mezcla con la música de otras apps: no la corta. */
    [s setCategory:AVAudioSessionCategoryPlayback
              mode:AVAudioSessionModeDefault
           options:AVAudioSessionCategoryOptionMixWithOthers
             error:nil];
    [s setActive:YES error:nil];
  }
}

- (void)silencio:(BOOL)sonar
{
  if (sonar) {
    [self sesionDeAudio:YES];
    if (_motor == nil) {
      _motor = [[AVAudioEngine alloc] init];
      _reproductor = [[AVAudioPlayerNode alloc] init];
      [_motor attachNode:_reproductor];
      AVAudioFormat *formato = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100.0
                                                                              channels:1];
      [_motor connect:_reproductor to:_motor.mainMixerNode format:formato];
      _silencio = [[AVAudioPCMBuffer alloc] initWithPCMFormat:formato frameCapacity:44100];
      _silencio.frameLength = 44100;
      if (_silencio.floatChannelData != nullptr) {
        memset(_silencio.floatChannelData[0], 0, sizeof(float) * 44100); /* Silencio. */
      }
    }
    if (!_motor.isRunning) {
      [_motor startAndReturnError:nil];
    }
    if (!_reproductor.isPlaying) {
      [_reproductor scheduleBuffer:_silencio
                            atTime:nil
                           options:AVAudioPlayerNodeBufferLoops
                 completionHandler:nil];
      [_reproductor play];
    }
  }
  else if (_motor != nil) {
    [_reproductor stop];
    [_motor stop];
  }
}

/* --- Cuadros --- */

static CGRect jairo_rect_lleno(CGSize img, CGSize caja)
{
  if (img.width <= 0 || img.height <= 0) {
    return CGRectMake(0, 0, caja.width, caja.height);
  }
  const CGFloat s = std::max(caja.width / img.width, caja.height / img.height);
  const CGFloat w = img.width * s, h = img.height * s;
  return CGRectMake((caja.width - w) * 0.5, (caja.height - h) * 0.5, w, h);
}

/** Una muestra nueva (quien la pide la libera con CFRelease). */
- (CMSampleBufferRef)muestraConImagen:(UIImage *)imagen texto:(NSString *)texto
{
  const size_t W = 960, H = 540;
  NSDictionary *atributos = @{
    (id)kCVPixelBufferIOSurfacePropertiesKey : @{},
    (id)kCVPixelBufferCGImageCompatibilityKey : @YES,
    (id)kCVPixelBufferCGBitmapContextCompatibilityKey : @YES,
  };
  CVPixelBufferRef pb = nullptr;
  if (CVPixelBufferCreate(kCFAllocatorDefault,
                          W,
                          H,
                          kCVPixelFormatType_32BGRA,
                          (__bridge CFDictionaryRef)atributos,
                          &pb) != kCVReturnSuccess)
  {
    return nullptr;
  }
  CVPixelBufferLockBaseAddress(pb, 0);
  CGColorSpaceRef espacio = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(CVPixelBufferGetBaseAddress(pb),
                                           W,
                                           H,
                                           8,
                                           CVPixelBufferGetBytesPerRow(pb),
                                           espacio,
                                           kCGImageAlphaPremultipliedFirst |
                                               kCGBitmapByteOrder32Little);
  CGColorSpaceRelease(espacio);
  if (ctx != nullptr) {
    /* Coordenadas de UIKit (y hacia abajo). */
    CGContextTranslateCTM(ctx, 0, H);
    CGContextScaleCTM(ctx, 1, -1);
    UIGraphicsPushContext(ctx);
    const CGSize caja = CGSizeMake(W, H);
    [[UIColor colorWithRed:0.07 green:0.06 blue:0.06 alpha:1.0] setFill];
    UIRectFill(CGRectMake(0, 0, W, H));
    if (imagen != nil) {
      [imagen drawInRect:jairo_rect_lleno(imagen.size, caja)];
    }
    else {
      NSDictionary *grande = @{
        NSFontAttributeName : [UIFont systemFontOfSize:64 weight:UIFontWeightBold],
        NSForegroundColorAttributeName : [UIColor colorWithRed:1.0 green:0.6 blue:0.24 alpha:1.0],
      };
      NSString *nombre = @"Blender";
      const CGSize t = [nombre sizeWithAttributes:grande];
      [nombre drawAtPoint:CGPointMake((W - t.width) * 0.5, H * 0.38 - t.height * 0.5)
           withAttributes:grande];
    }
    if (texto.length > 0) {
      /* La línea de abajo: lo que hace Claude. */
      const CGFloat alto = 72.0;
      [[UIColor colorWithWhite:0.06 alpha:0.66] setFill];
      UIRectFillUsingBlendMode(CGRectMake(0, H - alto, W, alto), kCGBlendModeNormal);
      NSMutableParagraphStyle *p = [[NSMutableParagraphStyle alloc] init];
      p.lineBreakMode = NSLineBreakByTruncatingTail;
      NSDictionary *letra = @{
        NSFontAttributeName : [UIFont systemFontOfSize:34 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName : UIColor.whiteColor,
        NSParagraphStyleAttributeName : p,
      };
      [texto drawInRect:CGRectMake(28, H - alto + 15, W - 56, alto - 20) withAttributes:letra];
    }
    UIGraphicsPopContext();
    CGContextRelease(ctx);
  }
  CVPixelBufferUnlockBaseAddress(pb, 0);

  CMVideoFormatDescriptionRef formato = nullptr;
  CMVideoFormatDescriptionCreateForImageBuffer(kCFAllocatorDefault, pb, &formato);
  CMSampleTimingInfo tiempo = {kCMTimeInvalid, CMClockGetTime(CMClockGetHostTimeClock()), kCMTimeInvalid};
  CMSampleBufferRef muestra = nullptr;
  if (formato != nullptr) {
    CMSampleBufferCreateReadyWithImageBuffer(kCFAllocatorDefault, pb, formato, &tiempo, &muestra);
    CFRelease(formato);
  }
  CVPixelBufferRelease(pb);
  if (muestra != nullptr) {
    CFArrayRef adjuntos = CMSampleBufferGetSampleAttachmentsArray(muestra, YES);
    if (adjuntos != nullptr && CFArrayGetCount(adjuntos) > 0) {
      CFMutableDictionaryRef d = (CFMutableDictionaryRef)CFArrayGetValueAtIndex(adjuntos, 0);
      CFDictionarySetValue(d, kCMSampleAttachmentKey_DisplayImmediately, kCFBooleanTrue);
    }
  }
  return muestra;
}

- (void)ponerImagen:(UIImage *)imagen texto:(NSString *)texto
{
  if (_capa == nil) {
    return;
  }
  if (imagen != nil) {
    _imagen = imagen;
  }
  if (texto != nil) {
    _texto = texto;
  }
  CMSampleBufferRef muestra = [self muestraConImagen:_imagen texto:_texto];
  if (muestra == nullptr) {
    return;
  }
  if (@available(iOS 17.0, *)) {
    AVSampleBufferVideoRenderer *r = _capa.sampleBufferRenderer;
    if (r.status == AVQueuedSampleBufferRenderingStatusFailed) {
      [r flush];
    }
    [r enqueueSampleBuffer:muestra];
  }
  else {
    if (_capa.status == AVQueuedSampleBufferRenderingStatusFailed) {
      [_capa flush];
    }
    [_capa enqueueSampleBuffer:muestra];
  }
  CFRelease(muestra);
}

/** Una imagen o un texto nuevos de Python (`ventanita.jpg`, `ventanita.json`). */
- (void)revisarCuadro
{
  if (_capa == nil) {
    return;
  }
  BOOL cambio = NO;
  UIImage *imagen = nil;
  NSString *texto = nil;
  NSDate *f = jairo_fecha(jairo_ruta(@"ventanita.jpg"));
  if (f != nil && (_cuadro_fecha == nil || [f compare:_cuadro_fecha] == NSOrderedDescending)) {
    _cuadro_fecha = f;
    imagen = [UIImage imageWithContentsOfFile:jairo_ruta(@"ventanita.jpg")];
    cambio = imagen != nil;
  }
  NSDate *ft = jairo_fecha(jairo_ruta(@"ventanita.json"));
  if (ft != nil && (_texto_fecha == nil || [ft compare:_texto_fecha] == NSOrderedDescending)) {
    _texto_fecha = ft;
    NSString *t = jairo_leer_json(jairo_ruta(@"ventanita.json"))[@"texto"];
    if ([t isKindOfClass:[NSString class]]) {
      texto = t;
      cambio = YES;
    }
  }
  if (cambio && !_pausada) {
    [self ponerImagen:imagen texto:texto];
  }
}

/* --- Minimizar --- */

- (void)minimizar
{
  if (_capa == nil) {
    jairo_avisar(@"Ventanita", @"La ventanita todavía no está lista. Prueba de nuevo en un momento.");
    return;
  }
  if (![AVPictureInPictureController isPictureInPictureSupported]) {
    jairo_avisar(@"Ventanita", @"Este iPhone no tiene ventanitas flotantes (Imagen dentro de imagen).");
    return;
  }
  if (_pip.isPictureInPictureActive) {
    [self irAlInicio];
    return;
  }
  [self sesionDeAudio:YES];
  [self prepararControlador];
  /* Primero una foto de la vista 3D como se ve (la hace Python con la app delante). */
  _esperando_captura = YES;
  NSDate *pedida = [NSDate date];
  jairo_marca(@"pedir_captura", true);
  __block int vueltas = 0;
  [NSTimer scheduledTimerWithTimeInterval:0.1
                                  repeats:YES
                                    block:^(NSTimer *t) {
                                      vueltas++;
                                      NSDate *f = jairo_fecha(jairo_ruta(@"ventanita.jpg"));
                                      const BOOL lista = f != nil &&
                                                         [f compare:pedida] == NSOrderedDescending;
                                      if (lista || vueltas >= 20) {
                                        [t invalidate];
                                        jairo_marca(@"pedir_captura", false);
                                        self->_esperando_captura = NO;
                                        [self revisarCuadro];
                                        [self empezar];
                                      }
                                    }];
}

- (void)empezar
{
  if (_pip == nil) {
    jairo_avisar(@"Ventanita", @"No se pudo preparar la ventanita.");
    return;
  }
  [self ponerImagen:nil texto:nil];
  _ir_al_inicio = YES;
  if (_pip.isPictureInPicturePossible) {
    [_pip startPictureInPicture];
    return;
  }
  /* iOS tarda un momento en dejarla lista la primera vez. */
  __block int vueltas = 0;
  [NSTimer scheduledTimerWithTimeInterval:0.15
                                  repeats:YES
                                    block:^(NSTimer *t) {
                                      vueltas++;
                                      if (self->_pip.isPictureInPicturePossible) {
                                        [t invalidate];
                                        [self->_pip startPictureInPicture];
                                      }
                                      else if (vueltas >= 20) {
                                        [t invalidate];
                                        self->_ir_al_inicio = NO;
                                        jairo_avisar(@"Ventanita",
                                                     @"iOS no dejó abrir la ventanita. Revisa en "
                                                     @"Ajustes del iPhone › General › Imagen "
                                                     @"dentro de imagen que esté activado.");
                                      }
                                    }];
}

/** A la pantalla de inicio, con la ventanita abierta (como deslizar hacia arriba). */
- (void)irAlInicio
{
  UIApplication *app = UIApplication.sharedApplication;
  SEL suspender = NSSelectorFromString(@"suspend");
  if ([app respondsToSelector:suspender]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [app performSelector:suspender];
#pragma clang diagnostic pop
  }
}

/* --- Con la app detrás --- */

- (void)entroSegundoPlano
{
  if (!_activa) {
    return;
  }
  jairo_marca(@"en_segundo_plano", true);
  [self silencio:YES];
  if (_turnos == nil) {
    /* Blender sigue: sus temporizadores (el puente con Claude, las copias) en vueltas sin dibujo. */
    _turnos = [NSTimer timerWithTimeInterval:0.25
                                     repeats:YES
                                       block:^(NSTimer *) {
                                         GHOST_jairoTurnoSegundoPlano();
                                       }];
    [NSRunLoop.mainRunLoop addTimer:_turnos forMode:NSRunLoopCommonModes];
  }
}

- (void)volvioPrimerPlano
{
  jairo_marca(@"pedir_captura", false);
  [_turnos invalidate];
  _turnos = nil;
  jairo_marca(@"en_segundo_plano", false);
  if (_pip.isPictureInPictureActive) {
    /* De vuelta en Blender: la ventanita ya no hace falta. */
    [_pip stopPictureInPicture];
  }
  else {
    [self silencio:NO];
  }
  GHOST_iosPerfWake();
}

/** «Al salir de Blender: Minimizar»: una foto de la vista justo antes de salir. */
- (void)vaASalir
{
  if ([jairo_texto(@"ventanita") isEqualToString:@"sola"] && !_activa) {
    jairo_marca(@"pedir_captura", true);
  }
}

/* --- AVPictureInPictureControllerDelegate --- */

- (void)pictureInPictureControllerDidStartPictureInPicture:(AVPictureInPictureController *)c
{
  _activa = YES;
  [self silencio:YES];
  if (UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) {
    [self entroSegundoPlano];
  }
  if (_ir_al_inicio) {
    _ir_al_inicio = NO;
    [self irAlInicio];
  }
}

- (void)pictureInPictureControllerDidStopPictureInPicture:(AVPictureInPictureController *)c
{
  /* Se cerró la ventanita: todo como siempre (al salir de Blender, se pausa). */
  _activa = NO;
  [_turnos invalidate];
  _turnos = nil;
  jairo_marca(@"en_segundo_plano", false);
  [self silencio:NO];
}

- (void)pictureInPictureController:(AVPictureInPictureController *)c
    failedToStartPictureInPictureWithError:(NSError *)error
{
  _ir_al_inicio = NO;
  jairo_avisar(@"Ventanita", [NSString stringWithFormat:@"No se pudo abrir: %@",
                                                         error.localizedDescription]);
}

- (void)pictureInPictureController:(AVPictureInPictureController *)c
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:(void (^)(BOOL))completion
{
  completion(YES);
}

/* --- AVPictureInPictureSampleBufferPlaybackDelegate --- */

- (void)pictureInPictureController:(AVPictureInPictureController *)c setPlaying:(BOOL)playing
{
  _pausada = !playing;
  if (playing) {
    [self revisarCuadro];
  }
}

- (CMTimeRange)pictureInPictureControllerTimeRangeForPlayback:(AVPictureInPictureController *)c
{
  /* En vivo: sin barra de tiempo. */
  return CMTimeRangeMake(kCMTimeNegativeInfinity, kCMTimePositiveInfinity);
}

- (BOOL)pictureInPictureControllerIsPlaybackPaused:(AVPictureInPictureController *)c
{
  return _pausada;
}

- (void)pictureInPictureController:(AVPictureInPictureController *)c
         didTransitionToRenderSize:(CMVideoDimensions)newRenderSize
{
}

- (void)pictureInPictureController:(AVPictureInPictureController *)c
                    skipByInterval:(CMTime)skipInterval
                 completionHandler:(void (^)(void))completionHandler
{
  completionHandler();
}

@end

/** \} */

/* -------------------------------------------------------------------- */
/** \name Hoja de ajustes «iPhone»
 * \{ */

@interface JairoFila : NSObject
@property(nonatomic, copy) NSString *titulo;
@property(nonatomic, copy) NSString *clave; /* El ajuste que cambia (nil: un botón). */
@property(nonatomic, copy) NSArray<NSString *> *nombres;  /* Opciones del selector. */
@property(nonatomic, copy) NSArray *valores;              /* Sus valores (nil: interruptor). */
@property(nonatomic, copy) void (^accion)(UIView *desde); /* Fila-botón. */
@property(nonatomic) BOOL peligrosa;
@property(nonatomic) BOOL estado; /* La fila de estado de Claude. */
@end

@implementation JairoFila
@end

@interface JairoSeccion : NSObject
@property(nonatomic, copy) NSString *titulo;
@property(nonatomic, copy) NSString *pie;
@property(nonatomic, copy) NSArray<JairoFila *> *filas;
@end

@implementation JairoSeccion
@end

static JairoFila *jairo_selector(NSString *titulo, NSString *clave, NSArray *nombres, NSArray *valores)
{
  JairoFila *f = [[JairoFila alloc] init];
  f.titulo = titulo;
  f.clave = clave;
  f.nombres = nombres;
  f.valores = valores;
  return f;
}

static JairoFila *jairo_interruptor(NSString *titulo, NSString *clave)
{
  JairoFila *f = [[JairoFila alloc] init];
  f.titulo = titulo;
  f.clave = clave;
  return f;
}

static JairoFila *jairo_boton(NSString *titulo, void (^accion)(UIView *))
{
  JairoFila *f = [[JairoFila alloc] init];
  f.titulo = titulo;
  f.accion = accion;
  return f;
}

static JairoSeccion *jairo_seccion(NSString *titulo, NSString *pie, NSArray<JairoFila *> *filas)
{
  JairoSeccion *s = [[JairoSeccion alloc] init];
  s.titulo = titulo;
  s.pie = pie;
  s.filas = filas;
  return s;
}

static NSString *jairo_estado_puente_texto(NSDictionary *estado);
static bool jairo_pegar_puente(NSString *texto);

@interface JairoAjustesController : UITableViewController
@end

@implementation JairoAjustesController {
  NSArray<JairoSeccion *> *_secciones;
  NSTimer *_reloj;
}

- (instancetype)init
{
  self = [super initWithStyle:UITableViewStyleInsetGrouped];
  if (self) {
    self.title = @"iPhone";
    [self armar];
  }
  return self;
}

- (void)armar
{
  __weak JairoAjustesController *debil = self;
  JairoFila *estado = [[JairoFila alloc] init];
  estado.titulo = @"Claude";
  estado.estado = YES;
  JairoFila *pegar = jairo_boton(@"Pegar enlace o clave del puente", ^(UIView *desde) {
    NSString *texto = UIPasteboard.generalPasteboard.string ?: @"";
    if (jairo_pegar_puente(texto)) {
      jairo_avisar(@"Puente", @"Listo: Blender quedó conectado al puente.");
    }
    else {
      jairo_avisar(@"Puente",
                   @"Lo copiado no es un enlace del puente. En la página del puente, toca "
                   @"«Conectar mi Blender del iPhone» o copia el link del conector.");
    }
    [debil.tableView reloadData];
  });
  JairoFila *minimizar = jairo_boton(@"Minimizar a ventanita", ^(UIView *desde) {
    JairoAjustesController *c = debil;
    [c dismissViewControllerAnimated:YES
                          completion:^{
                            [[JairoVentanita shared] minimizar];
                          }];
  });
  JairoFila *restablecer = jairo_boton(@"Restablecer ajustes", ^(UIView *desde) {
    UIAlertController *a = [UIAlertController
        alertControllerWithTitle:@"¿Restablecer?"
                         message:@"Todos los ajustes vuelven a como venían. La conexión con "
                                 @"Claude se queda."
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancelar" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Restablecer"
                                          style:UIAlertActionStyleDestructive
                                        handler:^(UIAlertAction *) {
                                          NSString *url = jairo_texto(@"puente_url");
                                          NSString *clave = jairo_texto(@"puente_clave");
                                          g_ajustes = [jairo_predeterminados() mutableCopy];
                                          g_ajustes[@"puente_url"] = url;
                                          g_ajustes[@"puente_clave"] = clave;
                                          jairo_cache();
                                          jairo_guardar();
                                          for (NSString *k in jairo_predeterminados()) {
                                            jairo_aplicar_cambio(k);
                                          }
                                          [debil.tableView reloadData];
                                        }]];
    [debil presentViewController:a animated:YES completion:nil];
  });
  restablecer.peligrosa = YES;

  _secciones = @[
    jairo_seccion(@"Claude",
                  @"Si lo apagas, Claude no puede tocar tu Blender.",
                  @[ estado, jairo_interruptor(@"Conectar con Claude", @"claude"), pegar ]),
    jairo_seccion(@"Ventanita",
                  @"Mientras la ventanita está abierta, Blender sigue trabajando. Si la cierras o "
                  @"cierras la app, Blender se detiene como siempre.",
                  @[
                    minimizar,
                    jairo_selector(@"Al salir de Blender",
                                   @"ventanita",
                                   @[ @"Minimizar", @"Pausar" ],
                                   @[ @"sola", @"boton" ]),
                    jairo_selector(@"Imagen", @"ventanita_calidad", @[ @"Rápida", @"Mejor" ], @[ @"rapida", @"mejor" ]),
                  ]),
    jairo_seccion(@"Fluidez",
                  @"Más FPS, más calor. Si se calienta baja a 30, y a 20 si se calienta mucho.",
                  @[
                    jairo_selector(@"FPS", @"fps", @[ @"30", @"40", @"60", @"120" ], @[ @30, @40, @60, @120 ]),
                    jairo_interruptor(@"Bajar FPS si se calienta", @"bajar_fps_calor"),
                  ]),
    jairo_seccion(@"Imagen",
                  @"«Normal» calienta menos; las letras se ven un poquito menos finas.",
                  @[
                    jairo_selector(@"Nitidez", @"nitidez", @[ @"Normal", @"Máxima" ], @[ @"normal", @"maxima" ]),
                    jairo_selector(@"Bordes suaves", @"bordes", @[ @"Rápido", @"Alta calidad" ], @[ @"rapido", @"alta" ]),
                  ]),
    jairo_seccion(@"Dedos",
                  @"Como Samsung: un dedo gira la vista, dos dedos la mueven y pellizcar acerca o "
                  @"aleja. Donde se esculpe o pinta, un dedo esculpe o pinta.",
                  @[ jairo_selector(@"Gestos", @"dedos", @[ @"Como Samsung", @"Como antes" ], @[ @"samsung", @"antes" ]) ]),
    jairo_seccion(@"Copias",
                  @"Solo si hubo cambios. En tu iPhone: Archivos › En mi iPhone › Blender › Copias. "
                  @"Las 10 últimas de cada proyecto.",
                  @[
                    jairo_selector(@"Copias automáticas",
                                   @"copias_min",
                                   @[ @"5 min", @"10 min", @"15 min", @"No" ],
                                   @[ @5, @10, @15, @0 ]),
                  ]),
    jairo_seccion(@"Otros",
                  nil,
                  @[
                    jairo_interruptor(@"Contador de FPS y calor", @"contador"),
                    jairo_interruptor(@"Pantalla siempre encendida", @"pantalla_encendida"),
                    restablecer,
                  ]),
  ];
}

- (void)viewDidLoad
{
  [super viewDidLoad];
  self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
      initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                           target:self
                           action:@selector(listo)];
}

- (void)viewWillAppear:(BOOL)animated
{
  [super viewWillAppear:animated];
  __weak JairoAjustesController *debil = self;
  _reloj = [NSTimer scheduledTimerWithTimeInterval:1.0
                                           repeats:YES
                                             block:^(NSTimer *) {
                                               [debil.tableView reloadRowsAtIndexPaths:@[ [NSIndexPath indexPathForRow:0 inSection:0] ]
                                                                      withRowAnimation:UITableViewRowAnimationNone];
                                             }];
}

- (void)viewWillDisappear:(BOOL)animated
{
  [super viewWillDisappear:animated];
  [_reloj invalidate];
  _reloj = nil;
}

- (void)listo
{
  [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
  return NSInteger(_secciones.count);
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
  return NSInteger(_secciones[NSUInteger(section)].filas.count);
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
  return _secciones[NSUInteger(section)].titulo;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
  return _secciones[NSUInteger(section)].pie;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)ip
{
  JairoFila *fila = _secciones[NSUInteger(ip.section)].filas[NSUInteger(ip.row)];
  UITableViewCell *celda = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
                                                  reuseIdentifier:nil];
  celda.textLabel.text = fila.titulo;
  celda.selectionStyle = UITableViewCellSelectionStyleNone;
  if (fila.estado) {
    celda.detailTextLabel.text = jairo_estado_puente_texto(
        jairo_leer_json(jairo_ruta(@"puente_estado.json")));
    return celda;
  }
  if (fila.accion != nil) {
    celda.textLabel.textColor = fila.peligrosa ? UIColor.systemRedColor : self.view.tintColor;
    celda.selectionStyle = UITableViewCellSelectionStyleDefault;
    return celda;
  }
  if (fila.valores != nil) {
    UISegmentedControl *s = [[UISegmentedControl alloc] initWithItems:fila.nombres];
    id actual = jairo_valor(fila.clave);
    NSUInteger i = [fila.valores indexOfObject:actual];
    s.selectedSegmentIndex = i == NSNotFound ? UISegmentedControlNoSegment : NSInteger(i);
    NSArray *valores = fila.valores;
    NSString *clave = fila.clave;
    [s addAction:[UIAction actionWithHandler:^(UIAction *a) {
         UISegmentedControl *sc = (UISegmentedControl *)a.sender;
         if (sc.selectedSegmentIndex >= 0) {
           jairo_poner(clave, valores[NSUInteger(sc.selectedSegmentIndex)]);
         }
       }]
        forControlEvents:UIControlEventValueChanged];
    [s sizeToFit];
    celda.accessoryView = s;
    return celda;
  }
  UISwitch *sw = [[UISwitch alloc] init];
  sw.on = jairo_si(fila.clave);
  NSString *clave = fila.clave;
  [sw addAction:[UIAction actionWithHandler:^(UIAction *a) {
        jairo_poner(clave, @(((UISwitch *)a.sender).isOn));
      }]
       forControlEvents:UIControlEventValueChanged];
  celda.accessoryView = sw;
  return celda;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)ip
{
  [tableView deselectRowAtIndexPath:ip animated:YES];
  JairoFila *fila = _secciones[NSUInteger(ip.section)].filas[NSUInteger(ip.row)];
  if (fila.accion != nil) {
    fila.accion([tableView cellForRowAtIndexPath:ip]);
  }
}

@end

/** La hoja «iPhone», abajo y con Blender visible a los lados (como las hojas de -=S=-). */
extern "C" void jairo_ajustes_mostrar(void)
{
  UIViewController *vc = jairo_vc_arriba();
  if (vc == nil) {
    return;
  }
  JairoAjustesController *c = [[JairoAjustesController alloc] init];
  c.preferredContentSize = CGSizeMake(540, 700);
  UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:c];
  nav.modalPresentationStyle = UIModalPresentationFormSheet;
  nav.preferredContentSize = CGSizeMake(540, 700);
  UISheetPresentationController *hoja = nav.sheetPresentationController;
  if (hoja) {
    hoja.detents = @[
      [UISheetPresentationControllerDetent mediumDetent],
      [UISheetPresentationControllerDetent largeDetent],
    ];
    hoja.prefersGrabberVisible = YES;
    hoja.prefersEdgeAttachedInCompactHeight = YES;
    hoja.widthFollowsPreferredContentSizeWhenEdgeAttached = YES;
    hoja.largestUndimmedDetentIdentifier = UISheetPresentationControllerDetentIdentifierMedium;
  }
  [vc presentViewController:nav animated:YES completion:nil];
}

/** \} */

/* -------------------------------------------------------------------- */
/** \name Puente: enlace, estado
 * \{ */

static NSString *jairo_estado_puente_texto(NSDictionary *estado)
{
  if (!jairo_si(@"claude")) {
    return @"Apagado";
  }
  NSString *e = estado[@"estado"];
  if ([e isEqual:@"conectado"]) {
    return @"Conectado";
  }
  if ([e isEqual:@"trabajando"]) {
    NSString *t = estado[@"texto"];
    return ([t isKindOfClass:[NSString class]] && t.length) ? [@"Trabajando: " stringByAppendingString:t] :
                                                              @"Trabajando…";
  }
  if ([e isEqual:@"sin_clave"] || jairo_texto(@"puente_clave").length == 0) {
    return @"Falta conectar el puente";
  }
  if ([e isEqual:@"sin_conexion"]) {
    return @"Sin conexión";
  }
  if ([e isEqual:@"error"]) {
    NSString *t = estado[@"texto"];
    return [t isKindOfClass:[NSString class]] ? t : @"Error";
  }
  return @"Conectando…";
}

/** Acepta `blenderjairo://puente?url=…&clave=…`, el link del conector (`https://…/mcp/CLAVE`) o
 * la clave sola (si ya hay dirección). */
static bool jairo_pegar_puente(NSString *texto)
{
  texto = [texto stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if (texto.length == 0) {
    return false;
  }
  NSURLComponents *c = [NSURLComponents componentsWithString:texto];
  if (c != nil && [c.scheme isEqualToString:@"blenderjairo"]) {
    NSString *url = nil, *clave = nil;
    for (NSURLQueryItem *q in c.queryItems) {
      if ([q.name isEqualToString:@"url"]) {
        url = q.value;
      }
      else if ([q.name isEqualToString:@"clave"]) {
        clave = q.value;
      }
    }
    if (url.length && clave.length >= 16) {
      jairo_ajustes()[@"puente_url"] = url;
      jairo_poner(@"puente_clave", clave);
      jairo_poner(@"claude", @YES);
      return true;
    }
    return false;
  }
  if (c != nil && [c.scheme hasPrefix:@"http"] && c.host.length) {
    NSArray<NSString *> *partes = [c.path componentsSeparatedByString:@"/"];
    NSUInteger i = [partes indexOfObject:@"mcp"];
    if (i != NSNotFound && i + 1 < partes.count && partes[i + 1].length >= 16) {
      NSString *base = [NSString stringWithFormat:@"%@://%@", c.scheme, c.host];
      if (c.port) {
        base = [base stringByAppendingFormat:@":%@", c.port];
      }
      jairo_ajustes()[@"puente_url"] = base;
      jairo_poner(@"puente_clave", partes[i + 1]);
      jairo_poner(@"claude", @YES);
      return true;
    }
    return false;
  }
  /* La clave sola: 32 letras y números. */
  NSCharacterSet *no_validas = [[NSCharacterSet alphanumericCharacterSet] invertedSet];
  if (texto.length >= 16 && texto.length <= 128 &&
      [texto rangeOfCharacterFromSet:no_validas].location == NSNotFound &&
      jairo_texto(@"puente_url").length > 0)
  {
    jairo_poner(@"puente_clave", texto);
    return true;
  }
  return false;
}

/** El botón «Conectar mi Blender del iPhone» de la página del puente abre la app con
 * `blenderjairo://puente?url=…&clave=…`. */
extern "C" bool GHOST_jairoAbrirURL(void *nsurl)
{
  NSURL *url = (__bridge NSURL *)nsurl;
  if (![url.scheme isEqualToString:@"blenderjairo"]) {
    return false;
  }
  const bool ok = jairo_pegar_puente(url.absoluteString);
  dispatch_async(dispatch_get_main_queue(), ^{
    jairo_avisar(@"Puente con Claude",
                 ok ? @"Listo: tu Blender quedó conectado. El botón de Claude se pondrá verde." :
                      @"El enlace no traía la dirección y la clave del puente.");
  });
  return true;
}

/** \} */

/* -------------------------------------------------------------------- */
/** \name Botones de la fila de arriba: Claude, ventanita y contador
 * \{ */

static SKButton *g_boton_claude = nil;
static UIButton *g_contador = nil;
static NSTimer *g_reloj = nil;
static double g_reloj_t = 0.0;
static int g_reloj_turnos = 0;

static UIColor *jairo_color_estado()
{
  if (!jairo_si(@"claude")) {
    return UIColor.systemGrayColor;
  }
  NSString *e = jairo_leer_json(jairo_ruta(@"puente_estado.json"))[@"estado"];
  if ([e isEqual:@"conectado"]) {
    return UIColor.systemGreenColor;
  }
  if ([e isEqual:@"trabajando"]) {
    return UIColor.systemOrangeColor;
  }
  if ([e isEqual:@"error"] || [e isEqual:@"sin_conexion"]) {
    return UIColor.systemRedColor;
  }
  return UIColor.systemGrayColor;
}

static void jairo_actualizar_contador()
{
  if (g_contador == nil) {
    return;
  }
  g_contador.hidden = !jairo_si(@"contador");
  const double ahora = CACurrentMediaTime();
  const int turnos = g_turnos.load(std::memory_order_relaxed);
  const double dt = ahora - g_reloj_t;
  if (dt < 0.4) {
    return;
  }
  const double fps = (turnos - g_reloj_turnos) / dt;
  g_reloj_t = ahora;
  g_reloj_turnos = turnos;
  const NSProcessInfoThermalState calor = NSProcessInfo.processInfo.thermalState;
  UIColor *color = calor == NSProcessInfoThermalStateNominal ? UIColor.systemGreenColor :
                   calor == NSProcessInfoThermalStateFair    ? UIColor.systemYellowColor :
                   calor == NSProcessInfoThermalStateSerious ? UIColor.systemOrangeColor :
                                                               UIColor.systemRedColor;
  NSString *calor_texto = calor == NSProcessInfoThermalStateNominal ? @"Normal" :
                          calor == NSProcessInfoThermalStateFair    ? @"Tibio" :
                          calor == NSProcessInfoThermalStateSerious ? @"Caliente" :
                                                                      @"Muy caliente";
  NSString *texto = fps < 2.0 ? @"reposo" : [NSString stringWithFormat:@"%.0f fps", fps];
  UIButtonConfiguration *conf = g_contador.configuration;
  conf.attributedTitle = [[NSAttributedString alloc]
      initWithString:texto
          attributes:@{
            NSFontAttributeName : [UIFont monospacedDigitSystemFontOfSize:12
                                                                   weight:UIFontWeightSemibold],
            NSForegroundColorAttributeName : UIColor.labelColor,
          }];
  conf.attributedSubtitle = [[NSAttributedString alloc]
      initWithString:calor_texto
          attributes:@{
            NSFontAttributeName : [UIFont systemFontOfSize:9 weight:UIFontWeightSemibold],
            NSForegroundColorAttributeName : color,
          }];
  g_contador.configuration = conf;
  g_contador.accessibilityLabel = [NSString stringWithFormat:@"%@, calor %@", texto, calor_texto];
}

static void jairo_reloj_tick()
{
  if (g_boton_claude != nil) {
    g_boton_claude.iconColor = jairo_color_estado();
  }
  jairo_actualizar_contador();
  [[JairoVentanita shared] revisarCuadro];
}

/** Los botones nuevos de la fila de arriba (los pone `sharit_touch_layout.mm` al final de su
 * grupo de la derecha, dentro del mismo cristal). */
extern "C" NSArray<UIView *> *jairo_barra_controles(const double ancho, const double alto)
{
  SKButton *claude = [SKButton buttonWithTitle:nil icon:nil style:SKButtonStyleBareIcon];
  claude.symbol = @"sparkles";
  claude.accessibilityLabel = @"Claude";
  claude.tooltip = @"Claude";
  claude.iconScale = 26.0 / 18.0;
  claude.iconColor = jairo_color_estado();
  [claude addAction:[UIAction actionWithHandler:^(UIAction *) { jairo_ajustes_mostrar(); }]
      forControlEvents:UIControlEventPrimaryActionTriggered];

  SKButton *ventanita = [SKButton buttonWithTitle:nil icon:nil style:SKButtonStyleBareIcon];
  ventanita.symbol = @"pip.enter";
  ventanita.accessibilityLabel = @"Minimizar a ventanita";
  ventanita.tooltip = @"Minimizar a ventanita";
  ventanita.iconScale = 26.0 / 18.0;
  [ventanita addAction:[UIAction actionWithHandler:^(UIAction *) {
               [[JairoVentanita shared] minimizar];
             }]
      forControlEvents:UIControlEventPrimaryActionTriggered];

  UIButtonConfiguration *conf = [UIButtonConfiguration plainButtonConfiguration];
  conf.contentInsets = NSDirectionalEdgeInsetsMake(0, 2, 0, 2);
  conf.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
  conf.titlePadding = 0.0;
  conf.titleLineBreakMode = NSLineBreakByClipping;
  conf.subtitleLineBreakMode = NSLineBreakByClipping;
  conf.title = @"—";
  UIButton *contador = [UIButton buttonWithConfiguration:conf
                                           primaryAction:[UIAction actionWithHandler:^(UIAction *) {
                                             jairo_ajustes_mostrar();
                                           }]];
  contador.accessibilityLabel = @"Contador de FPS y calor";

  for (UIView *v in @[ claude, ventanita, contador ]) {
    v.translatesAutoresizingMaskIntoConstraints = NO;
    [v.heightAnchor constraintEqualToConstant:alto].active = YES;
  }
  [claude.widthAnchor constraintEqualToConstant:ancho].active = YES;
  [ventanita.widthAnchor constraintEqualToConstant:ancho].active = YES;
  [contador.widthAnchor constraintEqualToConstant:60].active = YES;

  g_boton_claude = claude;
  g_contador = contador;
  /* La capa de la ventanita vive dentro del botón de Claude, que siempre está (diminuta, casi
   * transparente). */
  [[JairoVentanita shared] alojarEn:claude];
  jairo_actualizar_contador();
  return @[ claude, ventanita, contador ];
}

/** Las opciones nuevas del menú ••• de la fila de arriba. */
extern "C" bool jairo_menu(const char *que)
{
  NSString *s = @(que ? que : "");
  const bool ventanita = [s isEqualToString:@"jairo:ventanita"];
  if (!ventanita && ![s isEqualToString:@"jairo:iphone"]) {
    return false;
  }
  /* La lista del menú se está cerrando: lo elegido, cuando ya se cerró. */
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, int64_t(0.35 * NSEC_PER_SEC)),
                 dispatch_get_main_queue(),
                 ^{
                   if (ventanita) {
                     [[JairoVentanita shared] minimizar];
                   }
                   else {
                     jairo_ajustes_mostrar();
                   }
                 });
  return true;
}

/** \} */

/* -------------------------------------------------------------------- */
/** \name Al arrancar, y cuando cambia un ajuste
 * \{ */

static void jairo_aplicar_cambio(NSString *clave)
{
  if ([clave isEqualToString:@"fps"] || [clave isEqualToString:@"bajar_fps_calor"]) {
    GHOST_iosPerfWake(); /* Los FPS nuevos, al momento. */
  }
  else if ([clave isEqualToString:@"nitidez"]) {
    GHOST_jairoAplicarEscala();
    GHOST_iosPerfWake();
  }
  else if ([clave isEqualToString:@"pantalla_encendida"]) {
    UIApplication.sharedApplication.idleTimerDisabled = jairo_si(@"pantalla_encendida");
  }
  else if ([clave isEqualToString:@"ventanita"]) {
    [[JairoVentanita shared] ajustarAutomatica];
  }
  else if ([clave isEqualToString:@"contador"] || [clave isEqualToString:@"claude"]) {
    jairo_reloj_tick();
  }
}

/** Una vez, cuando Blender ya arrancó (`GHOST_iosfinalize`). */
extern "C" void GHOST_jairoIniciar(void)
{
  static bool hecho = false;
  if (hecho) {
    return;
  }
  hecho = true;
  jairo_cargar();
  jairo_guardar(); /* Así Python ve todos los ajustes desde el principio. */
  jairo_marca(@"en_segundo_plano", false);
  jairo_marca(@"pedir_captura", false);
  UIApplication.sharedApplication.idleTimerDisabled = jairo_si(@"pantalla_encendida");

  NSNotificationCenter *centro = NSNotificationCenter.defaultCenter;
  [centro addObserverForName:UIApplicationDidEnterBackgroundNotification
                      object:nil
                       queue:NSOperationQueue.mainQueue
                  usingBlock:^(NSNotification *) {
                    [[JairoVentanita shared] entroSegundoPlano];
                  }];
  [centro addObserverForName:UIApplicationWillResignActiveNotification
                      object:nil
                       queue:NSOperationQueue.mainQueue
                  usingBlock:^(NSNotification *) {
                    [[JairoVentanita shared] vaASalir];
                  }];
  [centro addObserverForName:UIApplicationWillEnterForegroundNotification
                      object:nil
                       queue:NSOperationQueue.mainQueue
                  usingBlock:^(NSNotification *) {
                    [[JairoVentanita shared] volvioPrimerPlano];
                  }];
  /* Una llamada o una alarma corta el audio: al terminar, el silencio vuelve si la ventanita
   * sigue abierta. */
  [centro addObserverForName:AVAudioSessionInterruptionNotification
                      object:nil
                       queue:NSOperationQueue.mainQueue
                  usingBlock:^(NSNotification *nota) {
                    const NSUInteger tipo = [nota.userInfo[AVAudioSessionInterruptionTypeKey]
                        unsignedIntegerValue];
                    if (tipo == AVAudioSessionInterruptionTypeEnded &&
                        [[JairoVentanita shared] activa])
                    {
                      [[JairoVentanita shared] entroSegundoPlano];
                    }
                  }];

  g_reloj = [NSTimer timerWithTimeInterval:0.5
                                   repeats:YES
                                     block:^(NSTimer *) {
                                       jairo_reloj_tick();
                                     }];
  [NSRunLoop.mainRunLoop addTimer:g_reloj forMode:NSRunLoopCommonModes];
}

/** \} */
