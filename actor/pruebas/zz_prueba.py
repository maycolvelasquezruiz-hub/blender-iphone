# SPDX-License-Identifier: GPL-2.0-or-later
"""Prueba automática del Modo Actor dentro del iPhone simulado. No va en la app que se entrega.

Toca los botones de verdad (por el sistema de Objective-C), usa un video como cámara y servicios de internet
de mentira que corren aquí mismo. Anota lo que pasa en Documents/prueba.txt."""
import base64
import ctypes as C
import http.server
import json
import math
import os
import threading
import time
import traceback

import bpy

DOC = os.path.join(os.path.expanduser("~"), "Documents")
T0 = time.time()
_o = C.CDLL("/usr/lib/libobjc.A.dylib")
_o.objc_getClass.restype = _o.sel_registerName.restype = C.c_void_p
_o.objc_getClass.argtypes = _o.sel_registerName.argtypes = [C.c_char_p]


def anotar(*a):
    s = "%6.1f  %s" % (time.time() - T0, " ".join(str(x) for x in a))
    print("PRUEBA", s, flush=True)
    with open(os.path.join(DOC, "prueba.txt"), "a", encoding="utf-8") as f:
        f.write(s + "\n")


def msg(obj, sel, *args, tipos=(), res=C.c_void_p):
    f = C.CFUNCTYPE(res, C.c_void_p, C.c_void_p, *tipos)(("objc_msgSend", _o))
    return f(obj, _o.sel_registerName(sel.encode()), *args)


def panel():
    return msg(_o.objc_getClass(b"AMPanel"), "uno")


def tocar(sel):
    """Toca un botón. Blender no puede quedarse esperando: si se traba, la prueba falla."""
    anotar("toco", sel)
    t = time.time()
    msg(panel(), sel, res=None)
    t = time.time() - t
    if t > .5:
        anotar("%s%s tardó %.1f s" % ("MAL: " if t > 40 else "LENTO: " if t > 6 else "", sel, t))


# ---------------------------------------------------------------- internet de mentira
PEDIDOS = []
GUION = []   # lo que responderá «Venice», en orden


class Falso(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def _r(self, d, st=200, tipo="application/json"):
        b = d if isinstance(d, bytes) else json.dumps(d).encode()
        self.send_response(st)
        self.send_header("Content-Type", tipo)
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def do_GET(self):
        p = self.path
        PEDIDOS.append(("GET", p, None))
        base = "http://127.0.0.1:%d" % self.server.server_port
        if "/models" in p and "type=text" in p:
            self._r({"data": [{"id": "modelo-prueba", "context_length": 200000, "model_spec": {"name": "Modelo de prueba", "traits": ["function_calling_default"],
                     "capabilities": {"supportsFunctionCalling": True, "supportsVision": True}, "pricing": {"input": {"usd": 1}, "output": {"usd": 3}}}}]})
        elif p.endswith("/status"):
            Falso.n = getattr(Falso, "n", 0) + 1
            self._r({"status": "COMPLETED" if Falso.n > 1 else "IN_PROGRESS"})
        elif p.endswith("/resultado"):
            self._r({"video": {"url": base + "/video.mp4"}})
        elif p.endswith("/video.mp4"):
            with open(os.environ["MODO_ACTOR_VIDEO"], "rb") as f:
                self._r(f.read(), tipo="video/mp4")
        else:
            self._r({})

    def do_PUT(self):
        n = int(self.headers.get("Content-Length") or 0)
        PEDIDOS.append(("PUT", self.path, len(self.rfile.read(n))))
        self._r({})

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        c = self.rfile.read(n)
        p = self.path
        j = json.loads(c) if c[:1] in b"{[" else {}
        PEDIDOS.append(("POST", p, j))
        base = "http://127.0.0.1:%d" % self.server.server_port
        if p.endswith("/chat/completions"):
            time.sleep(.6)
            m = GUION.pop(0) if GUION else {"role": "assistant", "content": "Listo."}
            self._r({"choices": [{"message": m}], "usage": {"prompt_tokens": 3000, "completion_tokens": 120}})
        elif ":generateContent" in p:
            time.sleep(1.5)
            d = next(x["inlineData"]["data"] for x in j["contents"][0]["parts"] if "inlineData" in x)
            self._r({"candidates": [{"finishReason": "STOP", "content": {"parts": [{"text": "ok"}, {"inlineData": {"mimeType": "image/jpeg", "data": d}}]}}]})
        elif "/storage/upload/initiate" in p:
            self._r({"upload_url": base + "/subir/" + j["file_name"], "file_url": base + "/archivo/" + j["file_name"]})
        elif "motion-control" in p:
            self._r({"request_id": "1", "status_url": base + "/q/status", "response_url": base + "/q/resultado", "cancel_url": base + "/q/cancelar"})
        else:
            self._r({"token": "x"})


def usar(que_, **a):
    usar.n = getattr(usar, "n", 0) + 1
    return {"id": "u%d" % usar.n, "type": "function", "function": {"name": que_, "arguments": json.dumps(a)}}


def responde(texto="", *usos):
    return {"role": "assistant", "content": texto, **({"tool_calls": list(usos)} if usos else {})}


# ---------------------------------------------------------------- guion de la prueba
def prueba():
    from zz_actor import agente, escena, fotos, lib, medios, vivo
    V = vivo.V
    dichos = []
    decir = lib.decir

    def oir(**a):
        dichos.append(a)
        if a.get("que") in ("chat", "aviso"):
            anotar("dice", json.dumps({k: v for k, v in a.items()}, ensure_ascii=False)[:260])
        decir(**a)
    lib.decir = oir
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Falso)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = "http://127.0.0.1:%d" % srv.server_port
    medios.VENICE, medios.GEMINI, medios.FAL_COLA, medios.FAL_REST = base + "/v", base + "/g", base + "/q", base + "/r"
    claves = {"venice": "k", "gemini": "k", "fal": "k"}
    lib.clave = lambda n: claves.get(n, "")
    escena.VER_LUCES = False  # Metal simulado no acepta EEVEE
    anotar("módulo", lib._l is not None, "| versión", bpy.app.version_string, "| despertar", lib._despierta["f"] is not None)

    def esperar(que, cond, tope):
        t = time.time()
        while time.time() - t < tope:
            if cond():
                anotar("bien:", que, "(%.1f s)" % (time.time() - t))
                return True
            yield .1
        anotar("MAL: no pasó:", que)
        return False

    def foto(n):
        """Avisa a la máquina que tome la pantalla y espera a que lo haga."""
        p = os.path.join(DOC, "foto_" + n)
        open(p, "w").close()
        t = time.time()
        while os.path.exists(p) and time.time() - t < 60:
            yield .2
        anotar("pantalla", n, "(%.1f s)" % (time.time() - t))
    def marco(chat):
        """Dónde quedó en la pantalla el cuadro de la cámara: tiene que caber donde nada lo tapa."""
        from bpy_extras.view3d_utils import location_3d_to_region_2d as a2d
        c, s = vivo.contexto_3d(), vivo.escena()
        r, v = c["region"], c["space_data"].region_3d
        P, H = max(a.x + a.width for a in c["screen"].areas), max(a.y + a.height for a in c["screen"].areas)
        e = [a2d(r, v, s.camera.matrix_world @ (p * 3)) for p in s.camera.data.view_frame(scene=s)]
        if v.view_perspective != "CAMERA" or None in e:
            anotar("MAL: no está mirando por la cámara", v.view_perspective)
            return
        q = min((p.x + r.x) / P for p in e), 1 - max((p.y + r.y) / H for p in e), max((p.x + r.x) / P for p in e), 1 - min((p.y + r.y) / H for p in e)
        h = vivo.HUECO_CHAT if chat else vivo.HUECO
        bien = q[0] > h[0] - .01 and q[1] > h[1] - .01 and q[2] < h[2] + .01 and q[3] < h[3] + .01 and max((q[2] - q[0]) / (h[2] - h[0]), (q[3] - q[1]) / (h[3] - h[1])) > .95
        anotar("bien:" if bien else "MAL:", "el cuadro de la cámara entra donde nada lo tapa", [round(x, 3) for x in q], "hueco", h, "vista", r.width, r.height)
    yield 6
    ventanas()
    yield from foto("01_boton")
    tocar("abrir")
    yield 4
    # el aviso de bienvenida
    yield from foto("02_bienvenida")
    cerrar_aviso()
    yield 2
    yield from esperar("lecturas de la cámara", lambda: V.cuadro > 5, 40)
    yield from foto("03_elegir")
    lib_orden = [{"que": "traer", "cual": "Sondra"}]
    ordenes = lib.ordenes
    lib.ordenes = lambda: ordenes() + [lib_orden.pop(0) for _ in range(len(lib_orden))]
    yield from esperar("traer a Sondra", lambda: "Sondra" in vivo.personajes(), 20)
    yield 2
    c0, t0 = V.cuadro, time.time()
    yield 6
    anotar("lecturas por segundo: %.1f" % ((V.cuadro - c0) / (time.time() - t0)), "| estado", V.actor.estado, "| fuente", V.historia[-1].ancho if V.historia else None)
    yield from foto("04_copiando")
    tocar("calibrar")
    yield from esperar("calibrado", lambda: any("ya te tengo" in str(d.get("texto")) for d in dichos), 120)
    anotar("inclinación", {k: round(math.degrees(v), 1) for k, v in V.actor.inclina.items()})
    yield 1.5
    yield from foto("05_calibrado")
    tocar("pose")
    yield 3
    yield from foto("06_cuenta")
    yield from esperar("pose guardada", lambda: len(vivo.guardadas("pose")) == 1, 15)
    yield 1
    yield from foto("07_pose")
    tocar("grabar")
    yield from esperar("grabando", lambda: V.modo == "grabando", 15)
    yield 5
    yield from foto("08_grabando")
    tocar("grabar")
    yield from esperar("toma guardada", lambda: len(vivo.guardadas("toma")) == 1, 20)
    if vivo.guardadas("toma"):
        a = vivo.guardadas("toma")[0]
        anotar("toma", a.name, tuple(a.frame_range), "curvas", len(list(vivo.curvas(a))), "reproduciendo", vivo.reproduciendo())
    yield 1.5
    yield from foto("09_toma")
    # ............ la IA
    tocar("alternarChat")
    yield 1.5
    yield from foto("10_chat")
    anotar("vista de actuar:", vivo.vista_mia(), "| chat", V.chat)
    GUION[:] = [responde("", usar("foto_blender")), responde("Guardé la foto.")]
    agente.A.recibir("Guarda una foto de Blender")
    yield from esperar("foto de Blender", lambda: not agente.A.hilo.is_alive(), 40)
    anotar("la vista volvió a su sitio:", vivo.vista_mia(), "| cámaras", [o.name for o in bpy.data.objects if o.type == "CAMERA"])
    GUION[:] = [responde("", usar("camara", encuadre="cuerpo_entero", lado=20, altura=4), usar("luz", ambiente="atardecer")), responde("", usar("mirar")),
                responde("", usar("gesto", emocion="feliz"), usar("programar", codigo="import bpy\nbpy.ops.mesh.primitive_plane_add(size=12)\nprint(len(bpy.data.objects))", para_que="Pongo un piso"),
                         usar("programar", codigo="import os\nos.remove('x')", para_que="algo prohibido")),
                responde("Puse la cámara de cuerpo entero, luz de atardecer, un piso y una sonrisa.")]
    decir(que="chat", tipo="yo", texto="Pon luz de atardecer, un piso, y que sonría")
    agente.A.recibir("Pon luz de atardecer, un piso, y que sonría")
    yield from esperar("la IA terminó", lambda: not agente.A.hilo.is_alive(), 60)
    for m in agente.A.mensajes:
        if m["role"] == "tool":
            anotar("herramienta", m["name"], m["content"][:200])
    yield 2
    yield from foto("11_ia_escena")
    anotar("caben en la cámara:", dentro())
    marco(True)
    # ............ la IA arma un lugar y hace actuar al personaje
    def pide(texto, guion, tope=90):
        GUION[:] = guion
        decir(que="chat", tipo="yo", texto=texto)
        n = len(agente.A.mensajes)
        agente.A.recibir(texto)
        t = time.time()
        yield from esperar("la IA hizo: " + texto, lambda: not agente.A.hilo.is_alive(), tope)
        for m in agente.A.mensajes[n:]:
            if m["role"] == "tool":
                anotar("herramienta", m["name"], ("MAL: " if '"error"' in m["content"] else "") + m["content"][:330])
        anotar("tardó %.1f s, de los que %.1f fueron del Venice de mentira" % (time.time() - t, .6 * len(guion)))
    yield from pide("Que Sondra tome un café en la mesa, pensativa", [
        responde("", usar("cuarto", ancho=4, fondo=4, ventana="izquierda"), usar("poner_objeto", que="mesa", x=0, y=0),
                 usar("poner_objeto", que="silla", junto_a="Mesa", lado="atras"), usar("poner_objeto", que="taza", encima_de="Mesa")),
        responde("", usar("actuar", personaje="Sondra", modo="foto", pasos=[{"haz": "sentarse", "en": "Silla"}, {"haz": "beber"}, {"haz": "cara", "emocion": "pensativo"}]),
                 usar("camara", encuadre="medio_cuerpo", lado=-25, altura=6, personaje="Sondra")),
        responde("", usar("escena_guardada", accion="guardar", nombre="Café"), usar("memoria", accion="anotar", texto="Sondra toma café sola.")),
        responde("Sondra ya está tomando su café, pensativa.")])
    yield 1
    yield from foto("11b_cafe")
    n = sum(isinstance(m["content"], list) for m in agente.A.mensajes)
    anotar("imágenes para la IA:", n or "MAL: ninguna")
    yield from pide("Ahora un video: deja la taza, se para, camina y saluda", [
        responde("", usar("actuar", personaje="Sondra", modo="video", nombre="Saludo", pasos=[{"haz": "dejar", "en": "Mesa"}, {"haz": "pararse"}, {"haz": "caminar", "a": {"x": 1.2, "y": -1.2}}, {"haz": "girar", "a": "camara"}, {"haz": "saludar"}]),
                 usar("camara", encuadre="general", lado=10, altura=10, personaje="Sondra")),
        responde("Ahí va.")])
    yield 3
    yield from foto("11c_camina")
    anotar("reproduciendo", vivo.reproduciendo(), "| tomas", [a.name for a in vivo.guardadas("toma")])
    vivo.reproducir(False)
    yield from pide("Vuelve a la escena del café", [responde("", usar("escena_guardada", accion="poner", nombre="café")), responde("Listo.")])
    yield 1
    yield from foto("11d_vuelve")
    # ............ crea a alguien nuevo con lo que se le describe, y le cambia la ropa a otra
    yield from pide("Crea a Valeria: 28 años, trigueña, pelo negro largo, vestido rojo, mirando a Sondra con desconfianza", [
        responde("", usar("crear_personaje", nombre="Valeria", sexo="mujer", edad=28, estatura=1.68, cuerpo="delgada, cintura fina", cara="bonita, ojos verdes grandes, labios gruesos", piel="trigueña",
                          pelo="largo negro lacio", ropa="vestido rojo ajustado", x=1.0, y=.45)),
        responde("", usar("actuar", personaje="Valeria", modo="foto", pasos=[{"haz": "girar", "a": "Sondra"}, {"haz": "brazos", "como": "cruzados"}, {"haz": "mirar", "a": "Sondra"}, {"haz": "cara", "emocion": "desconfiada"}]),
                 usar("crear_personaje", nombre="Sondra", ropa="blusa celeste, pantalón negro", accesorios="lentes")),
        responde("", usar("camara", encuadre="medio_cuerpo", personaje="todos", lado=-8, altura=6)), responde("Ya están las dos.")], 200)
    yield 1
    yield from foto("11e_nueva")
    import resource
    anotar("personajes", vivo.personajes(), "| memoria más alta: %d MB" % (resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1048576))
    yield from pide("Su cara de cerca", [responde("", usar("camara", encuadre="primer_plano", personaje="Valeria", lado=12, altura=2)), responde("Listo.")])
    yield 1
    yield from foto("11f_cara")
    marco(True)
    tocar("alternarChat")  # sin el chat, la escena se agranda
    yield 1.5
    yield from foto("11g_sin_chat")
    marco(False)
    tocar("alternarChat")
    yield 1.5
    yield from pide("Quita a Valeria y sigue con Sondra", [responde("", usar("personaje", accion="borrar", nombre="Valeria"), usar("personaje", accion="actuar_con", nombre="Sondra")), responde("Listo.")])
    vivo.aplicar_toma(vivo.guardadas("toma")[0])
    yield 1
    GUION[:] = [responde("", usar("foto_realista", descripcion="Sala de una casa en Lima al atardecer", formato="16:9")), responde("Aquí está tu foto.")]
    decir(que="chat", tipo="yo", texto="Hazme una foto realista en una sala")
    agente.A.recibir("Hazme una foto realista en una sala")
    yield from esperar("pide permiso", lambda: bool(agente.A.permisos), 40)
    yield 1
    yield from foto("12_permiso")
    agente.A.atender({"que": "confirmar", "id": next(iter(agente.A.permisos), ""), "si": True})
    yield from esperar("foto lista", lambda: not agente.A.hilo.is_alive(), 60)
    yield 1.5
    yield from foto("13_foto")
    GUION[:] = [responde("", usar("video_realista", descripcion="Sala de una casa", segundos=3)), responde("Tu video está listo.")]
    decir(que="chat", tipo="yo", texto="Ahora un video")
    agente.A.recibir("Ahora un video")
    t = time.time()
    while agente.A.hilo.is_alive() and time.time() - t < 240:
        for i in list(agente.A.permisos):
            agente.A.atender({"que": "confirmar", "id": i, "si": True})
        yield .5
    anotar("video:", "terminó" if not agente.A.hilo.is_alive() else "MAL: sigue", "%.0f s" % (time.time() - t))
    yield 1.5
    yield from foto("14_video")
    p = [x for x in PEDIDOS if "motion-control" in x[1]]
    anotar("pedido a Kling", json.dumps(p[-1][2], ensure_ascii=False)[:400] if p else "MAL: ninguno")
    g = [x for x in PEDIDOS if ":generateContent" in x[1]]
    anotar("pedido a Google", g[-1][1], json.dumps(g[-1][2]["generationConfig"]), g[-1][2]["contents"][0]["parts"][0]["text"][:300]) if g else anotar("MAL: ninguno a Google")
    for r, _, fs in os.walk(lib.SALIDAS):
        for f in fs:
            anotar("archivo", os.path.relpath(os.path.join(r, f), DOC), os.path.getsize(os.path.join(r, f)))
    tocar("alternarChat")
    yield 1
    # ............ ajustes
    tocar("mostrarAjustes")
    yield 2
    yield from foto("15_ajustes")
    cerrar_aviso()
    yield 1.5
    # ............ segundo personaje
    lib_orden.append({"que": "traer", "cual": "Damian"})
    yield 3
    lib_orden.append({"que": "seguir"})
    yield 4
    yield from foto("16_dos")
    anotar("personajes", vivo.personajes(), "actúa", V.nombre, V.modo)
    lib_orden.append({"que": "de_frente"})
    yield 1
    anotar("de frente:", vivo.vista_mia())
    tocar("cerrar")
    yield 2
    yield from foto("17_cerrado")
    anotar("la cámara volvió a su sitio:", V.marco is None)
    # el seguro de las luces: como si la app se hubiera cerrado mientras las mostraba
    open(os.path.join(lib.CARPETA, "probando_luces"), "w").close()
    tocar("cuidarPruebas")
    yield 6
    yield from foto("18_seguro")
    anotar("luces apagadas en la vista:", lib.ajustes().get("ver_luces") is False or "MAL")
    cerrar_aviso()
    anotar("fallas", V.fallas, "| modo abierto", V.abierto)
    anotar("FIN")
    open(os.path.join(DOC, "fin"), "w").close()


def dentro():
    """Qué parte de la cámara ocupa el personaje a lo largo de su toma: de 0 a 1, a lo ancho y a lo alto."""
    from bpy_extras.object_utils import world_to_camera_view
    from zz_actor import escena, vivo
    s, rig, x = vivo.escena(), vivo.objeto(), []
    antes = s.frame_current
    for f in range(s.frame_start, s.frame_end, 15):
        s.frame_set(f)
        x += [world_to_camera_view(s, s.camera, p) for p in escena.puntos(rig).values()]
    s.frame_set(antes)
    r = [round(v, 2) for v in (min(p.x for p in x), max(p.x for p in x), min(p.y for p in x), max(p.y for p in x))]
    return r if r[0] >= 0 and r[1] <= 1 and r[2] >= 0 and r[3] <= 1 else "MAL: se sale %s" % r


def ventanas():
    """Las ventanas de la app, para saber sobre cuál quedaron los botones."""
    def texto(o):
        return C.string_at(msg(o, "UTF8String")).decode() if o else None
    app = msg(_o.objc_getClass(b"UIApplication"), "sharedApplication")
    es = msg(msg(app, "connectedScenes"), "allObjects")
    for i in range(msg(es, "count", res=C.c_ulong)):
        e = msg(es, "objectAtIndex:", i, tipos=(C.c_ulong,))
        ws = msg(e, "windows")
        for j in range(msg(ws, "count", res=C.c_ulong)):
            w = msg(ws, "objectAtIndex:", j, tipos=(C.c_ulong,))
            anotar("ventana", texto(msg(msg(w, "class"), "description")), "nivel", msg(w, "windowLevel", res=C.c_double), "escondida", msg(w, "isHidden", res=C.c_bool),
                   "llave", msg(w, "isKeyWindow", res=C.c_bool), "raíz", bool(msg(w, "rootViewController")), "vistas", msg(msg(w, "subviews"), "count", res=C.c_ulong))


def cerrar_aviso():
    """Cierra el aviso o la hoja que esté arriba."""
    vc = msg(panel(), "raiz")
    p = msg(vc, "presentedViewController") if vc else None
    anotar("aviso arriba:", bool(p))
    if p:
        msg(vc, "dismissViewControllerAnimated:completion:", False, None, tipos=(C.c_bool, C.c_void_p), res=None)


_g = None


def _paso():
    global _g
    try:
        if _g is None:
            _g = prueba()
        return max(.05, next(_g) or .05)
    except StopIteration:
        return None
    except Exception:
        anotar("MAL: la prueba se cayó\n" + traceback.format_exc())
        open(os.path.join(DOC, "fin"), "w").close()
        return None


def register():
    for f in ("prueba.txt", "fin"):
        try:
            os.remove(os.path.join(DOC, f))
        except OSError:
            pass
    bpy.context.preferences.view.show_splash = False  # en el teléfono se cierra al tocar cualquier botón
    bpy.app.timers.register(_paso, first_interval=3.0, persistent=True)


def unregister():
    pass
