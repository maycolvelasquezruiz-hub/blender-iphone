# -*- coding: utf-8 -*-
"""Solo va en la app de prueba: comprueba que el JavaScript del iPhone resuelve los retos de YouTube."""

import json
import time


def probar_js(p):
    import puente
    from importlib.resources import files

    from . import red
    with red.abrir(p["jugador"], tiempo=40) as r:
        jugador = r.read().decode("utf-8")
    s = files("yt_dlp_ejs.yt.solver")
    datos = {"type": "player", "player": jugador, "output_preprocessed": False,
             "requests": [{"type": "n", "challenges": p["n"]}, {"type": "sig", "challenges": p["sig"]}]}
    # Armado igual que lo arma yt-dlp (EJSBaseJCP._construct_stdin).
    codigo = """%s
        function require(name) { return (lib?.lib ?? lib)[name]; }
        if (typeof structuredClone !== "function") { function structuredClone(x) { return JSON.parse(JSON.stringify(x)); } }
        %s
        console.log(JSON.stringify(jsc.default(%s)));""" % (
        (s / "lib.min.js").read_text("utf-8"), (s / "core.min.js").read_text("utf-8"), json.dumps(datos))
    t = time.time()
    salida = puente.js(codigo)
    return {"respuesta": salida.strip()[:1500], "segundos": time.time() - t, "tamano": len(jugador)}


def probar_convertir(p):
    """Un video corto en VP9 pasa por el chip de video y queda como lo pide la galería."""
    from importlib.resources import files

    from . import motor
    entra, sale = p["carpeta"] + "/" + p["cual"], p["carpeta"] + "/" + p["cual"] + ".mp4"
    with open(entra, "wb") as f:
        f.write((files("bajador") / p["cual"]).read_bytes())
    a = motor.Avance("prueba")
    a.tramo(0, 1, "Convirtiendo")
    t = time.time()
    motor.convertir(a, entra, "", sale, "video", 4000000)
    return {"respuesta": sale, "segundos": time.time() - t, "tamano": 0}


FUNCIONES = {"probar_js": probar_js, "probar_convertir": probar_convertir}
