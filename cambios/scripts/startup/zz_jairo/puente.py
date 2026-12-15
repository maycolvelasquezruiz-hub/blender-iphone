"""Puente con Claude dentro del Blender del iPhone de Jairo.

Un hilo aparte pregunta al servidor del puente (Cloudflare) si hay órdenes, sin trabar la
pantalla. Las órdenes se ejecutan en el hilo principal de Blender (lo exige bpy) desde un
temporizador, y el hilo aparte devuelve el resultado.

La dirección y la clave las pone la app (panel «iPhone» o el botón «Conectar mi Blender del
iPhone» de la página del puente) en ajustes.json. La clave nunca está en el código.
"""
import base64
import contextlib
import io
import json
import os
import queue
import ssl
import threading
import time
import traceback
import urllib.error
import urllib.parse
import urllib.request

import bpy

from . import comun, imagenes

VERSION = "iphone-2.0"
SALIDA_MAX = 60_000  # caracteres de print() que vuelven a Claude

_ordenes = queue.Queue()
_resultados = queue.Queue()
_despertar = threading.Event()
_parar = threading.Event()
_hilo = {"t": None}
_estado = {"estado": "", "texto": "", "ultima_actividad": 0.0, "ultima_orden": 0.0, "frame_pendiente": False}


# ---------------------------------------------------------------- estado para la app (la pastilla)
def poner_estado(estado, texto=""):
    if _estado["estado"] == estado and _estado["texto"] == texto:
        return
    _estado["estado"], _estado["texto"] = estado, texto
    comun.escribir_json(comun.ESTADO_PUENTE, {"estado": estado, "texto": texto, "t": time.time()})


def poner_ventanita(texto):
    comun.escribir_json(comun.VENTANITA_TXT, {"texto": texto, "t": time.time()})


# ---------------------------------------------------------------- red (solo en el hilo aparte)
def _contexto_ssl():
    try:
        import certifi  # Blender lo trae para las extensiones.
        return ssl.create_default_context(cafile=certifi.where())
    except Exception:
        return ssl.create_default_context()


_SSL = None


def _http(metodo, url, cuerpo=None, timeout=25):
    global _SSL
    if _SSL is None:
        _SSL = _contexto_ssl()
    datos = json.dumps(cuerpo).encode("utf-8") if cuerpo is not None else None
    req = urllib.request.Request(url, data=datos, method=metodo,
                                 headers={"content-type": "application/json",
                                          "user-agent": "BlenderJairo/" + VERSION})
    try:
        with urllib.request.urlopen(req, timeout=timeout,
                                    context=_SSL if url.startswith("https") else None) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()


def _base(a):
    url = (a.get("puente_url") or "").strip().rstrip("/")
    clave = (a.get("puente_clave") or "").strip()
    if not url or not clave:
        return None
    if not url.startswith("http"):
        url = "https://" + url
    return "%s/b/%s" % (url, urllib.parse.quote(clave, safe=""))


def _entregar_resultados(base):
    while True:
        try:
            res = _resultados.get_nowait()
        except queue.Empty:
            return
        for intento in range(4):
            try:
                st, _ = _http("POST", base + "/resultado", res, timeout=40)
                if st == 200:
                    break
            except Exception as error:
                print("iPhone Jairo: puente: resultado no entregado (%s), reintento" % error)
            time.sleep(1.5 * (intento + 1))


def _bucle():
    espera_error = 2.0
    while not _parar.is_set():
        a = comun.ajustes()
        if not a.get("claude", True):
            poner_estado("apagado")
            _despertar.wait(2.0)
            _despertar.clear()
            continue
        base = _base(a)
        if base is None:
            poner_estado("sin_clave", "Falta conectar el puente")
            _despertar.wait(3.0)
            _despertar.clear()
            continue
        try:
            _entregar_resultados(base)
            fondo = comun.en_segundo_plano()
            q = urllib.parse.urlencode({"d": "iphone", "v": VERSION, "espera": 0,
                                        "e": "segundo plano" if fondo else "primer plano"})
            st, cuerpo = _http("GET", base + "/cola?" + q, timeout=20)
            if st == 200 and cuerpo:
                orden = json.loads(cuerpo)
                _estado["ultima_orden"] = time.time()
                _ordenes.put(orden)
                poner_estado("trabajando", "Recibí una orden")
            elif st == 204:
                if _ordenes.empty() and _resultados.empty() and _estado["estado"] != "trabajando":
                    poner_estado("conectado")
            elif st == 403:
                poner_estado("error", "La clave del puente no coincide")
                _despertar.wait(15.0)
                _despertar.clear()
                continue
            else:
                poner_estado("error", "El puente respondió %s" % st)
                _despertar.wait(espera_error)
                _despertar.clear()
                espera_error = min(espera_error * 2, 30.0)
                continue
            espera_error = 2.0
        except Exception as error:
            poner_estado("sin_conexion", "Sin conexión con el puente")
            print("iPhone Jairo: puente sin conexión:", error)
            _despertar.wait(espera_error)
            _despertar.clear()
            espera_error = min(espera_error * 2, 30.0)
            continue
        # Cada cuánto preguntar: rápido mientras Claude trabaja, despacio si nada pasa.
        reciente = time.time() - _estado["ultima_orden"] < 120
        if reciente:
            pausa = 0.7
        elif comun.en_segundo_plano():
            pausa = 4.0
        else:
            pausa = 2.0
        _despertar.wait(pausa)
        _despertar.clear()


def arrancar():
    if _hilo["t"] is not None and _hilo["t"].is_alive():
        return
    _parar.clear()
    t = threading.Thread(target=_bucle, name="puente-claude", daemon=True)
    _hilo["t"] = t
    t.start()


def parar():
    _parar.set()
    _despertar.set()


# ---------------------------------------------------------------- órdenes (hilo principal)
def _resumen_escena():
    scene = bpy.context.scene
    lineas = []
    archivo = bpy.data.filepath or "(sin guardar)"
    lineas.append("Blender %s en iPhone (%s)." % (
        bpy.app.version_string, "segundo plano: sin tarjeta grafica" if comun.en_segundo_plano() else "primer plano"))
    lineas.append("Archivo: %s%s" % (archivo, " (con cambios sin guardar)" if bpy.data.is_dirty else ""))
    try:
        modo = bpy.context.mode
    except Exception:
        modo = "?"
    lineas.append("Escena: %s | modo: %s | motor: %s | cuadro: %d (%d-%d)" % (
        scene.name, modo, scene.render.engine, scene.frame_current, scene.frame_start, scene.frame_end))
    lineas.append("Camara activa: %s" % (scene.camera.name if scene.camera else "ninguna"))
    activo = bpy.context.view_layer.objects.active
    lineas.append("Objeto activo: %s" % (activo.name if activo else "ninguno"))
    objetos = list(scene.objects)
    lineas.append("Objetos (%d):" % len(objetos))
    for ob in objetos[:120]:
        loc = ob.matrix_world.translation
        lineas.append("  - %s [%s] en (%.2f, %.2f, %.2f)%s" % (
            ob.name, ob.type, loc.x, loc.y, loc.z, "" if ob.visible_get() else " (oculto)"))
    if len(objetos) > 120:
        lineas.append("  ... y %d mas" % (len(objetos) - 120))
    return "\n".join(lineas)


def _texto_de_codigo(codigo):
    """La primera línea de comentario del código es lo que se muestra en la ventanita."""
    for linea in codigo.splitlines():
        s = linea.strip()
        if s.startswith("#") and len(s) > 1:
            return s.lstrip("#").strip()[:80]
        if s:
            break
    return "trabajando"


def _ejecutar_codigo(codigo):
    salida = io.StringIO()
    espacio = {
        "__name__": "__claude__",
        "bpy": bpy,
        "C": bpy.context,
        "D": bpy.data,
        "contexto_3d": imagenes.contexto_3d,
        "EN_SEGUNDO_PLANO": comun.en_segundo_plano(),
    }
    ok, error = True, ""
    with contextlib.redirect_stdout(salida), contextlib.redirect_stderr(salida):
        try:
            exec(compile(codigo, "<codigo de Claude>", "exec"), espacio)
        except Exception:
            ok = False
            error = traceback.format_exc(limit=6)
    try:
        bpy.ops.ed.undo_push(message="Claude")
    except Exception:
        pass
    texto = salida.getvalue()
    if len(texto) > SALIDA_MAX:
        texto = texto[:SALIDA_MAX] + "\n... (salida recortada)"
    return {"ok": ok, "salida": texto, "error": error}


def _con_imagen(res, ruta):
    with open(ruta, "rb") as f:
        res["imagen"] = base64.b64encode(f.read()).decode("ascii")
    res["mime"] = "image/jpeg"
    return res


def ejecutar(orden):
    """Ejecuta una orden del puente y devuelve el diccionario de resultado."""
    tipo = orden.get("tipo")
    codigo = orden.get("codigo") or ""
    res = {"id": orden.get("id")}
    try:
        if tipo == "estado":
            res.update(ok=True, salida=_resumen_escena())
        elif tipo == "codigo":
            texto = _texto_de_codigo(codigo)
            poner_estado("trabajando", texto)
            poner_ventanita("Claude: %s…" % texto)
            res.update(_ejecutar_codigo(codigo))
            poner_ventanita("Claude: listo" if res.get("ok") else "Claude: hubo un error, lo reviso")
            _estado["frame_pendiente"] = True
        elif tipo == "captura":
            ruta, nota = imagenes.captura()
            res.update(ok=True, salida=nota)
            _con_imagen(res, ruta)
            if comun.en_segundo_plano():
                _copiar_a_ventanita(ruta)
        elif tipo == "render":
            p = json.loads(codigo or "{}")
            ancho, alto = imagenes.tamano_valido(p.get("ancho", 1280), p.get("alto", 720))
            ruta, nota = imagenes.render(os.path.join(imagenes.TMP, "jairo_render.jpg"), ancho, alto,
                                         p.get("motor") or "BLENDER_EEVEE", p.get("camara") or "")
            res.update(ok=True, salida=nota)
            _con_imagen(res, ruta)
        else:
            res.update(ok=False, error="Tipo de orden desconocido: %s" % tipo)
    except Exception:
        res.update(ok=False, error=traceback.format_exc(limit=6))
    return res


# ---------------------------------------------------------------- ventanita
def _copiar_a_ventanita(ruta):
    try:
        comun.asegurar_carpeta()
        tmp = comun.VENTANITA_IMG + ".tmp"
        with open(ruta, "rb") as f, open(tmp, "wb") as g:
            g.write(f.read())
        os.replace(tmp, comun.VENTANITA_IMG)
    except OSError as error:
        print("iPhone Jairo: ventanita:", error)


def _actualizar_ventanita():
    """Después de los cambios de Claude, en segundo plano: una imagen nueva hecha por el procesador."""
    a = comun.ajustes()
    if a.get("ventanita") == "nunca" or not comun.en_segundo_plano():
        return
    try:
        ruta, _ = imagenes.captura(para_claude=False)
        _copiar_a_ventanita(ruta)
    except Exception as error:
        print("iPhone Jairo: ventanita sin imagen nueva:", error)


def _foto_pedida():
    """La app va a abrir la ventanita: primero una foto de la vista 3D tal como se ve."""
    try:
        marca = os.path.getmtime(comun.PEDIR_FOTO)
    except OSError:
        return
    if marca == _estado.get("foto_atendida") or comun.en_segundo_plano():
        return
    _estado["foto_atendida"] = marca
    try:
        _copiar_a_ventanita(imagenes.captura_pantalla())
    except Exception as error:
        print("iPhone Jairo: foto para la ventanita:", error)


# ---------------------------------------------------------------- temporizador principal
def _tick():
    _foto_pedida()
    a = comun.ajustes()
    activo = a.get("claude", True)
    try:
        orden = _ordenes.get_nowait()
    except queue.Empty:
        orden = None
    if orden is not None:
        res = ejecutar(orden)
        _resultados.put(res)
        _despertar.set()
        _estado["ultima_actividad"] = time.time()
        if _ordenes.empty():
            poner_estado("conectado")
        return 0.05
    # Imagen nueva para la ventanita cuando Claude deja de mandar órdenes unos segundos.
    if _estado["frame_pendiente"] and time.time() - _estado["ultima_actividad"] > 2.5:
        _estado["frame_pendiente"] = False
        _actualizar_ventanita()
    if not activo:
        return 0.5
    return 0.25 if time.time() - _estado["ultima_actividad"] < 120 else 0.5


def register():
    arrancar()
    bpy.app.timers.register(_tick, first_interval=2.0, persistent=True)


def unregister():
    parar()
    if bpy.app.timers.is_registered(_tick):
        bpy.app.timers.unregister(_tick)
