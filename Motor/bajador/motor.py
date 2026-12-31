# -*- coding: utf-8 -*-
"""Lo que la app le pide al motor: analizar un enlace, bajar lo elegido y buscar."""

import json
import math
import os
import re
import shutil
import sys
import threading
import time
import traceback
import urllib.error
import urllib.parse
import uuid

from . import facebook, fotos, general, instagram, red, sitios, tiktok

try:
    import puente
except ImportError:   # en las pruebas de la computadora se pone uno de mentira
    puente = None

GUARDADO = {}
_llave = threading.Lock()
TOPE_ORIGINAL = 400 * 1000 * 1000


# ---------------------------------------------------------------- analizar

def analizar(p):
    enlace = sitios.buscar_enlace(p.get("enlace"))
    if not enlace:
        raise red.Falla("Eso no parece un enlace.")
    sesiones = p.get("sesiones") or {}
    sitio, dominio = sitios.de(enlace)
    cookies = sesiones.get(dominio)
    cerrado = (lambda: puente.cancelado(p["id"])) if p.get("id") and puente else (lambda: False)
    red.vigilar(cerrado)
    try:
        g = _leer(enlace, sitio, dominio, cookies)
    except red.Cancelado:
        raise
    except red.Falla as e:
        if cerrado():
            raise red.Cancelado() from None
        if e.sesion == "":
            e.sesion = dominio
        if e.sesion and cookies:   # ya había sesión y tampoco: no es eso
            e.texto = "Ni con tu cuenta de %s se puede ver. Puede ser privado o ya no existir." % sitio
            e.args = (e.texto,)
        raise
    except Exception as e:  # noqa: BLE001
        if cerrado():
            raise red.Cancelado() from None
        raise general.motivo(e, sitio, dominio) from e
    finally:
        red.vigilar(None)
    clave = uuid.uuid4().hex[:12]
    g.update(clave=clave, enlace=enlace, sitio=sitio, dominio=dominio, cookies=cookies, hora=time.time())
    with _llave:
        GUARDADO[clave] = g
        for vieja in sorted(GUARDADO, key=lambda k: GUARDADO[k]["hora"])[:-60]:
            del GUARDADO[vieja]
    return _para_la_app(g)


def _leer(enlace, sitio, dominio, cookies):
    if sitio == "TikTok":
        try:
            return _de_tiktok(tiktok.analizar(enlace))
        except Exception as e:  # noqa: BLE001
            if red.sin_internet(e):
                raise
            try:   # si TikWM no pudo, la copia normal que da la página
                return _con_ytdlp(enlace, sitio, dominio, cookies)
            except Exception:  # noqa: BLE001
                raise e from None
    if sitio == "Instagram":
        if "/share/" in enlace:
            enlace = red.destino_final(enlace)
        r = instagram.analizar(enlace, cookies)
        if r:
            return _de_elementos(r)
        try:
            return _con_ytdlp(enlace, sitio, dominio, cookies)
        except Exception as e:  # noqa: BLE001
            f = general.motivo(e, sitio, dominio)
            if not cookies and not red.sin_internet(e):
                f = red.Falla("Instagram pide iniciar sesión para ver esta publicación.", sesion=dominio,
                              detalle=f.detalle)
            raise f from e
    if sitio == "Facebook":
        return _de_facebook(enlace, sitio, dominio, cookies)
    if sitio in ("X", "Pinterest", "Tumblr", "Reddit"):
        return _fotos_o_video(enlace, sitio, dominio, cookies)
    return _con_ytdlp(enlace, sitio, dominio, cookies, buscar_fotos=True)


def _de_facebook(enlace, sitio, dominio, cookies):
    enlace = facebook.resolver(enlace)
    fallo = None
    if facebook.parece_video(enlace):
        try:
            return _con_ytdlp(enlace, sitio, dominio, cookies)
        except Exception as e:  # noqa: BLE001
            fallo = e
    for galletas in ([None, cookies] if cookies else [None]):
        try:
            r = facebook.fotos(enlace, galletas)
            if not r["elementos"] and not r["_videos"]:   # a veces responde una página vacía: se le pide como otro navegador
                r = facebook.fotos(enlace, galletas, red.FIREFOX)
        except red.Falla as e:
            fallo = fallo or e
            continue
        if r["_videos"] or not r["elementos"]:
            try:
                return _con_ytdlp(enlace, sitio, dominio, cookies)
            except Exception as e:  # noqa: BLE001
                fallo = fallo or e
        if r["elementos"]:
            if r["aviso"] and cookies and galletas is None:
                continue
            return _de_elementos(r)
    if cookies:
        elementos, datos = fotos.analizar(enlace, cookies)
        if elementos:
            return _de_elementos(dict(datos, elementos=elementos))
    raise fallo or red.Falla("En ese enlace no encontré nada para bajar.")


def _fotos_o_video(enlace, sitio, dominio, cookies):
    """Páginas donde una publicación puede traer fotos, videos o las dos cosas."""
    elementos, datos, fallo = [], {}, None
    try:
        if fotos.conoce(enlace):
            elementos, datos = fotos.analizar(enlace)
    except Exception as e:  # noqa: BLE001
        if red.sin_internet(e):
            raise
        fallo = e
    if elementos and all(e["tipo"] == "foto" for e in elementos):
        return _de_elementos(dict(datos, elementos=elementos))
    if len(elementos) > 1:
        return _de_elementos(dict(datos, elementos=elementos))
    try:
        return _con_ytdlp(enlace, sitio, dominio, cookies)
    except Exception as e:  # noqa: BLE001
        if elementos:
            return _de_elementos(dict(datos, elementos=elementos))
        if cookies:
            elementos, datos = fotos.analizar(enlace, cookies)
            if elementos:
                return _de_elementos(dict(datos, elementos=elementos))
        f = general.motivo(e, sitio, dominio)
        if isinstance(fallo, red.Falla) and fallo.sesion is not None and not f.sesion:
            f = red.Falla("%s pide iniciar sesión para ver esto." % sitio, sesion=dominio, detalle=f.detalle)
        raise f from e


def _con_ytdlp(enlace, sitio, dominio, cookies, buscar_fotos=False):
    navegador = red.FIREFOX if sitio == "Facebook" else None   # así Facebook da 1080p que se puede convertir
    info = None
    try:
        usadas = None
        try:
            y, info = general.leer(enlace, navegador)
        except Exception as e:  # noqa: BLE001
            f = general.motivo(e, sitio, dominio)
            if not cookies or f.sesion is None:
                raise
            usadas = cookies
            y, info = general.leer(enlace, navegador, cookies)
    except Exception as e:  # noqa: BLE001
        f = general.motivo(e, sitio, dominio)
        if buscar_fotos and not red.sin_internet(e) and f.sesion is None and "protegido" not in f.texto:
            r = _rescate(enlace, cookies)
            if r:
                return r
        raise
    if not info:
        raise red.Falla("En ese enlace no encontré nada para bajar.")
    if info.get("_type") in ("playlist", "multi_video"):
        entradas = []
        for e in info.get("entries") or []:
            if e:
                entradas.append(e)
            if len(entradas) >= 50:
                break
        if not entradas:
            raise red.Falla("En ese enlace no encontré nada para bajar.")
        if all(e.get("_type") in ("url", "url_transparent") for e in entradas) and len(entradas) > 1:
            return {"tipo": "lista", "titulo": info.get("title") or "", "autor": info.get("uploader") or "",
                    "entradas": [general.ficha(e) for e in entradas]}
        if len(entradas) == 1:
            info = entradas[0]
            if info.get("_type") in ("url", "url_transparent"):
                y, info = general.leer(info["url"], navegador, usadas)
        else:
            return _varios_videos(info, entradas, usadas, navegador)
    return _un_video(info, usadas, navegador)


def _rescate(enlace, cookies):
    """Si yt-dlp no conoce la página: gallery-dl, o la foto o el video que anuncia la propia página."""
    try:
        if fotos.conoce(enlace):
            elementos, datos = fotos.analizar(enlace, cookies)
            if elementos:
                return _de_elementos(dict(datos, elementos=elementos))
    except Exception:  # noqa: BLE001
        pass
    try:
        with red.abrir(enlace, red.COMO_NAVEGADOR) as r:
            tipo = (r.headers.get("Content-Type") or "").lower()
            if tipo.startswith(("image/", "video/")):
                return _de_elementos({"elementos": [{"tipo": "foto" if tipo.startswith("image/") else "video",
                                                     "url": r.geturl(), "miniatura": r.geturl()}]})
            t = r.read(3 << 20).decode("utf-8", "replace")
    except Exception:  # noqa: BLE001
        return None
    import html

    def meta(*nombres):
        for n in nombres:
            m = re.search(r'<meta[^>]+(?:property|name)="%s"[^>]+content="([^"]+)"' % re.escape(n), t) or \
                re.search(r'<meta[^>]+content="([^"]+)"[^>]+(?:property|name)="%s"' % re.escape(n), t)
            if m:
                return html.unescape(m.group(1))
        return None

    video, foto = meta("og:video:secure_url", "og:video:url", "og:video"), meta("og:image:secure_url", "og:image")
    base = {"titulo": meta("og:title", "twitter:title") or "", "autor": meta("og:site_name") or "", "miniatura": foto}
    if video and re.search(r"\.(mp4|mov|m4v)(\?|$)", video):
        return _de_elementos(dict(base, elementos=[{"tipo": "video", "url": urllib.parse.urljoin(enlace, video),
                                                    "miniatura": foto}]))
    if foto and not video and not (meta("og:type") or "").startswith("video"):   # la portada de un video no es una foto
        return _de_elementos(dict(base, elementos=[{"tipo": "foto", "url": urllib.parse.urljoin(enlace, foto),
                                                    "miniatura": foto}]))
    return None


def _autor(info):
    return info.get("artist") or info.get("channel") or info.get("uploader") or info.get("creator") or ""


def _miniatura(info):
    if info.get("thumbnail"):
        return info["thumbnail"]
    minis = [t for t in info.get("thumbnails") or [] if t.get("url")]
    # Las .webp y las gigantes sobran: alcanza con una de tamaño mediano.
    return min(minis, key=lambda t: (abs((t.get("width") or 480) - 720), ".webp" in t["url"]))["url"] if minis else None


def _un_video(info, cookies, navegador):
    formatos = [f for f in (info.get("formats") or ([info] if info.get("url") else [])) if f.get("url") or f.get("fragments")]
    if not formatos:
        raise red.Falla("En ese enlace no encontré nada para bajar.")
    general.completar(formatos, red.frasco(cookies) if cookies else None)
    duracion = info.get("duration") or 0
    lista, audio = general.calidades(formatos, duracion)
    titulo = info.get("track") or info.get("title") or ""
    g = {"tipo": "video", "titulo": titulo, "autor": _autor(info), "duracion": duracion, "miniatura": _miniatura(info),
         "vista": general.vista(formatos, lista), "calidades": lista, "audio": audio, "info": info,
         "sonidos": general.sonidos(formatos),
         "navegador": navegador, "galletas": cookies, "directo": bool(info.get("is_live"))}
    if g["directo"]:
        raise red.Falla("Es una transmisión en vivo. Se puede bajar cuando termine.")
    if not lista:
        if not audio:
            raise red.Falla("Este video solo viene en un formato que tu iPhone no lee.")
        g["tipo"] = "audio"
        g["vista"] = {"url": audio["url"], "cabeceras": audio.get("http_headers") or {}} if audio.get("url") else None
    return g


def _varios_videos(info, entradas, cookies, navegador):
    elementos = []
    for e in entradas[:20]:
        try:
            if e.get("_type") in ("url", "url_transparent"):
                _, e = general.leer(e["url"], navegador, cookies)
            v = _un_video(e, cookies, navegador)
        except Exception:  # noqa: BLE001
            continue
        if v["tipo"] != "video":
            continue
        m = v["calidades"][0]["_video"]
        elementos.append({"tipo": "video", "url": (v["vista"] or {}).get("url"), "miniatura": v["miniatura"],
                          "ancho": m.get("width") or 0, "alto": m.get("height") or 0, "duracion": v["duracion"],
                          "cabeceras": (v["vista"] or {}).get("cabeceras") or {}, "peso": v["calidades"][0]["peso"],
                          "_g": v})
    if not elementos:
        raise red.Falla("En ese enlace no encontré nada para bajar.")
    if len(elementos) == 1:
        return elementos[0]["_g"]
    return {"tipo": "fotos", "titulo": info.get("title") or "", "autor": _autor(info), "elementos": elementos,
            "miniatura": elementos[0]["miniatura"]}


def _de_tiktok(x):
    g = {k: x.get(k) for k in ("titulo", "autor", "usuario", "miniatura", "duracion", "cancion")}
    if x.get("elementos"):
        g.update(tipo="fotos", elementos=x["elementos"])
        return g
    lista = [{"id": "original", "medida": 9999, "nombre": "Original", "peso": 0, "convierte": False, "fps": 0,
              "detalle": "Tal como lo subieron", "_original": x["enlace_original"]}]
    for c in x["copias"]:
        medida = min(c["ancho"], c["alto"])
        lista.append({"medida": medida, "nombre": "%dp" % medida if medida else "Normal", "peso": c["peso"],
                      "convierte": False, "fps": 0, "detalle": "liviano" if medida >= 1000 else "",
                      "_video": {"url": c["url"], "vcodec": c["video"], "acodec": c["audio"], "ext": "mp4",
                                 "width": c["ancho"], "height": c["alto"]}, "_audio": None})
    liviana = min(x["copias"], key=lambda c: c["peso"] or 1 << 40)
    g.update(tipo="video", calidades=lista, audio=None,
             vista={"url": liviana["url"], "cabeceras": {"User-Agent": red.IPHONE}})
    return g


def _de_elementos(r):
    e = r["elementos"]
    g = {k: r.get(k) for k in ("titulo", "autor", "usuario", "miniatura", "duracion", "aviso")}
    g["miniatura"] = g["miniatura"] or e[0].get("miniatura")
    if len(e) == 1 and e[0]["tipo"] == "video":
        v = e[0]
        f = {"url": v["url"], "ext": "mp4", "width": v.get("ancho") or 0, "height": v.get("alto") or 0,
             "http_headers": v.get("cabeceras") or {}}
        general.completar([f])
        lista, audio = general.calidades([f], v.get("duracion") or 0)
        g.update(tipo="video", calidades=lista, audio=audio, duracion=v.get("duracion") or g.get("duracion") or 0,
                 vista={"url": v["url"], "cabeceras": f["http_headers"]})
        return g
    red.medir_fotos(e)
    g.update(tipo="fotos", elementos=e)
    return g


def _titulo(t):
    t = re.sub(r"\s+", " ", t or "").strip()
    # Facebook pone delante las vistas y las reacciones.
    t = re.sub(r"^[\d.,]+\s*[KMB]?\s+(?:views|reactions|vistas|reproducciones)[^|]*\|\s*", "", t)
    return t[:400]


def _para_la_app(g):
    """Solo lo que la pantalla necesita: sin datos internos."""
    s = {k: g.get(k) for k in ("clave", "enlace", "sitio", "dominio", "tipo", "titulo", "autor", "duracion",
                               "miniatura", "vista", "aviso", "entradas")}
    s["titulo"] = _titulo(s["titulo"])
    s["duracion"] = round(float(s["duracion"] or 0), 1)
    s["opciones"] = [{"id": c.setdefault("id", "c%d" % i), "nombre": c["nombre"], "peso": int(c["peso"] or 0),
                      "convierte": bool(c["convierte"]), "detalle": c.get("detalle") or "", "fps": c.get("fps") or 0}
                     for i, c in enumerate(g.get("calidades") or [])]
    # La que sale marcada: la más grande sin pasar de 1080p (más que eso pesa mucho y en el iPhone no se nota).
    s["elegida"] = next((o["id"] for o, c in zip(s["opciones"], g.get("calidades") or [])
                         if c.get("_original") or c["medida"] <= 1100), s["opciones"][0]["id"] if s["opciones"] else "")
    s["elementos"] = [{"i": i, "tipo": e["tipo"], "url": e.get("url"), "miniatura": e.get("miniatura"),
                       "movimiento": e.get("movimiento"), "ancho": e.get("ancho") or 0, "alto": e.get("alto") or 0,
                       "peso": e.get("peso") or 0, "duracion": e.get("duracion") or 0,
                       "cabeceras": e.get("cabeceras") or {}} for i, e in enumerate(g.get("elementos") or [])]
    s["musica"] = g["tipo"] in ("video", "audio") or bool(g.get("cancion"))
    if g.get("sonidos"):   # qué tan buena es la mejor pista de sonido
        m = g["sonidos"][0]
        s["sonido"] = {"formato": _nombre_de_sonido(m.get("acodec") or m.get("ext")), "kbps": round(m.get("abr") or m.get("tbr") or 0),
                       "peso": general.peso(m, g.get("duracion"))}
    return s


def _nombre_de_sonido(c):
    c = (c or "").lower()
    return "opus" if c.startswith("opus") else "m4a" if general.aac(c) or c == "m4a" else "mp3" if c.startswith("mp3") else \
        "vorbis" if c.startswith("vorbis") else "sin pérdida" if c.startswith(general.SIN_PERDIDA) else ""


# ---------------------------------------------------------------- bajar

class Avance:
    """Reparte la barra entre los pasos y avisa a la app."""

    def __init__(self, quien):
        self.quien = quien
        self.partes = {}
        self.desde, self.hasta, self.tope = 0.0, 1.0, 0.0
        self.texto = "Preparando"
        self.reloj, self.antes, self.rapidez = time.time(), 0, 0.0
        self.llave = threading.Lock()

    def cancelado(self):
        return bool(puente and puente.cancelado(self.quien))

    def tramo(self, desde, hasta, texto):
        with self.llave:
            self.desde, self.hasta, self.texto, self.partes = desde, hasta, texto, {}
            self.antes = 0
        self.decir(0)

    def parte(self, nombre, tamano=1):
        def avisar(bajado, total, rapidez=0):
            with self.llave:
                self.partes[nombre] = (bajado, total or 0, tamano)
                suma = sum(b for b, _, _ in self.partes.values())
                falta = sum(t or b * 2 or 1 for b, t, _ in self.partes.values())
                ahora = time.time()
                if ahora - self.reloj > 0.8:
                    v = max(0, suma - self.antes) / (ahora - self.reloj)
                    self.rapidez = v if not self.rapidez else self.rapidez * 0.6 + v * 0.4
                    self.reloj, self.antes = ahora, suma
            self.decir(min(1, suma / falta) if falta else 0, rapidez or self.rapidez)
        self.partes[nombre] = (0, 0, tamano)
        return avisar

    def decir(self, f, rapidez=0):
        self.tope = max(self.tope, self.desde + (self.hasta - self.desde) * f)   # la barra nunca retrocede
        if puente:
            puente.avance(self.quien, self.tope, self.texto, float(rapidez or 0))


    def esperar(self, hasta):
        """YouTube entrega el enlace unos segundos antes de dejar usarlo; si se pide antes, lo rechaza."""
        texto = self.texto
        while True:
            falta = (hasta or 0) - time.time() + 0.4
            if falta <= 0 or falta > 120:
                break
            if self.cancelado():
                raise red.Cancelado()
            self.texto = "La página lo entrega en %d s" % math.ceil(falta)
            self.decir(0)
            time.sleep(min(falta, 0.25))
        self.texto = texto


def bajar(p):
    with _llave:
        g = GUARDADO.get(p.get("clave"))
    if g is None or time.time() - g["hora"] > 1800:   # los enlaces directos caducan: se lee otra vez
        clave = analizar({"enlace": p["enlace"], "sesiones": p.get("sesiones"), "id": p["id"]})["clave"]
        g = GUARDADO[clave]
    a = Avance(p["id"])
    carpeta = p["carpeta"]
    os.makedirs(carpeta, exist_ok=True)
    try:
        try:
            return _hacer(g, p, a, carpeta)
        except (urllib.error.HTTPError, red.Falla) as e:
            codigo = getattr(e, "code", None) or (re.search(r"HTTP Error (\d+)", getattr(e, "detalle", "") or "") or [0, 0])[1]
            if int(codigo) not in (403, 404, 410):
                raise
            # El enlace directo caducó: se vuelve a leer la publicación y se intenta una vez más.
            clave = analizar({"enlace": g["enlace"], "sesiones": p.get("sesiones"), "id": p["id"]})["clave"]
            return _hacer(GUARDADO[clave], p, a, carpeta)
    except red.Cancelado:
        raise
    except Exception as e:  # noqa: BLE001
        if a.cancelado():
            raise red.Cancelado() from None
        raise general.motivo(e, g["sitio"], g["dominio"]) from e


def _hacer(g, p, a, carpeta):
    opcion = p.get("opcion") or ""
    if opcion == "musica":
        archivos = [_musica(g, a, carpeta, p.get("formato"))]
    elif g["tipo"] == "video":
        lista = g["calidades"]
        c = next((c for c in lista if c.get("id") == opcion), None)
        if c is None:   # se volvió a leer y las opciones cambiaron: la de nombre igual, o la mejor
            c = next((c for c in lista if c["nombre"] == p.get("nombre")), lista[0])
        archivos = [_video(g, c, a, carpeta, "video")]
    elif g["tipo"] == "audio":
        archivos = [_musica(g, a, carpeta, p.get("formato"))]
    else:
        archivos = _elementos(g, p.get("elementos"), a, carpeta)
    return {"archivos": archivos, "titulo": _titulo(g.get("titulo")),
            "autor": g.get("autor") or "", "sitio": g["sitio"], "enlace": g["enlace"], "miniatura": g.get("miniatura")}


def _archivo(url, ruta, a, avisar, cabeceras=None, cookies=None, pieza=0):
    red.Bajada(url, ruta, cabeceras, cookies=red.frasco(cookies) if cookies else None, cancelado=a.cancelado,
               pieza=pieza).hacer(avisar)
    return ruta


def _formato(g, f, base, a, avisar):
    a.esperar(f.get("available_at"))
    if general.directo(f):
        return _archivo(f["url"], base + "." + (f.get("ext") or "mp4"), a, avisar, f.get("http_headers"),
                        g.get("galletas"), general.pieza(f))
    return general.bajar(g["info"], f, base, avisar, a.cancelado, g.get("navegador"), g.get("galletas"))


def _video(g, c, a, carpeta, nombre, desde=0.0, hasta=1.0):
    ancho = hasta - desde
    if c.get("_original"):
        a.tramo(desde, desde + 0.03 * ancho, "Buscando el original")
        try:
            o = tiktok.original(c["_original"], a.cancelado)
            if o["peso"] > TOPE_ORIGINAL:
                raise red.Falla("El original pesa demasiado.")
            v = {"url": o["url"], "ext": "mp4"}
        except red.Cancelado:
            raise
        except Exception as e:  # noqa: BLE001
            otras = [x for x in g["calidades"] if x.get("_video")]
            if red.sin_internet(e) or not otras:
                raise
            v = otras[0]["_video"]   # sin original, la mejor copia
        s = None
    else:
        v, s = c["_video"], c["_audio"]
    corte = desde + (0.5 if c["convierte"] else 0.94) * ancho
    a.tramo(desde + (0.03 * ancho if c.get("_original") else 0), corte, "Bajando")
    base = os.path.join(carpeta, nombre)
    avisos = [a.parte("video"), a.parte("sonido") if s else None]
    if s:
        r = red.a_la_vez(lambda x: _formato(g, x[0], x[1], a, x[2]),
                         [(v, base + "_v", avisos[0]), (s, base + "_a", avisos[1])], 2)
        for x in r:
            if isinstance(x, Exception):
                raise x
        ruta, sonido = r
    else:
        ruta, sonido = _formato(g, v, base + "_v", a, avisos[0]), None
    final = base + ".mp4"
    d = red.revisar(ruta)
    listo = not sonido and d["video"] in ("avc1", "avc3", "hvc1", "dvh1") and not c["convierte"]
    if listo:
        os.replace(ruta, final)
    else:
        a.tramo(corte, hasta, "Convirtiendo" if c["convierte"] else "Uniendo")
        convertir(a, ruta, sonido, final, "", _bitrate(v))
        d = red.revisar(final)
        for r in (ruta, sonido):
            if r and os.path.exists(r):
                os.remove(r)
    a.tramo(hasta, hasta, "Guardando")
    return {"tipo": "video", "ruta": final, "ancho": d["ancho"], "alto": d["alto"], "peso": os.path.getsize(final)}


def _bitrate(f):
    """Suficiente para que al convertir no se note la diferencia."""
    m = general.lado(f)
    piso = 1500 if m <= 480 else 2500 if m <= 720 else 4500 if m <= 1080 else 9000 if m <= 1440 else 16000
    if (f.get("fps") or 0) > 40:
        piso = piso * 3 // 2
    return int(min(max((f.get("vbr") or f.get("tbr") or 0) * 1.9, piso), 45000)) * 1000


def convertir(a, video, audio, salida, formato, bitrate=0):
    """`formato` va vacío para un video; para una canción es m4a, alac, mp3, flac, wav u opus."""
    texto = a.texto
    for intento in range(4):
        if os.path.exists(salida):
            os.remove(salida)
        antes = puente.salidas()
        r = puente.convertir(json.dumps({"video": video, "audio": audio or "", "salida": salida, "formato": formato,
                                         "bitrate": bitrate, "id": a.quien, "desde": a.desde, "hasta": a.hasta,
                                         "texto": texto}))
        if a.cancelado():
            raise red.Cancelado()
        if not r and os.path.exists(salida) and os.path.getsize(salida) > 1000:
            return
        if intento == 3 or puente.salidas() == antes >= 0:
            raise red.Falla("No pude preparar el archivo.", detalle=str(r))
        # El iPhone le quita el chip de video a la app cuando sales: se espera a que vuelvas y se hace otra vez.
        a.texto = "Vuelve a la app para terminar"
        a.decir(0)
        while puente.salidas() < 0:
            if a.cancelado():
                raise red.Cancelado()
            time.sleep(0.4)
        a.texto = texto


def tipo_de_archivo(ruta):
    with open(ruta, "rb") as f:
        b = f.read(64)
        if b[:3] == b"ID3":   # la etiqueta va delante de un MP3 o de un AAC suelto: se mira qué hay después
            f.seek(10 + (b[6] << 21 | b[7] << 14 | b[8] << 7 | b[9]))
            b = f.read(64)
            if len(b) < 2 or b[0] != 0xFF:
                return "mp3"
    if len(b) < 12:
        return ""
    if b[:3] == b"\xff\xd8\xff":
        return "jpg"
    if b[:8] == b"\x89PNG\r\n\x1a\n":
        return "png"
    if b[:4] == b"RIFF" and b[8:12] == b"WEBP":
        return "webp"
    if b[:6] in (b"GIF87a", b"GIF89a"):
        return "gif"
    if b[4:8] == b"ftyp":
        marca = b[8:12]
        if marca in (b"heic", b"heix", b"mif1", b"msf1", b"hevc"):
            return "heic"
        if marca in (b"avif", b"avis"):
            return "avif"
        return "m4a" if marca in (b"M4A ", b"M4B ") else "mp4"
    if b[0] == 0xFF and b[1] & 0xF6 == 0xF0:
        return "aac"
    if b[0] == 0xFF and b[1] & 0xE0 == 0xE0 and b[1] & 0x06:
        return "mp3"
    if b[:4] == b"OggS":
        return "ogg"
    if b[:4] == b"\x1aE\xdf\xa3":
        return "webm"
    if b[:4] == b"fLaC":
        return "flac"
    if b[:4] == b"RIFF" and b[8:12] == b"WAVE":
        return "wav"
    if b[:4] == b"FORM" and b[8:11] == b"AIF":
        return "aiff"
    return ""


def codec_de_sonido(ruta):
    """El formato del sonido de un archivo ya bajado: opus, m4a, mp3, flac, wav… o vacío si no se sabe."""
    ext = tipo_de_archivo(ruta)
    if ext in ("mp4", "m4a"):
        return {"mp4a": "m4a", "alac": "alac", "Opus": "opus", "fLaC": "flac", ".mp3": "mp3"}.get(red.revisar(ruta)["audio"], "")
    if ext in ("webm", "ogg"):
        with open(ruta, "rb") as f:
            b = f.read(1 << 14)
        return "opus" if b"A_OPUS" in b or b"OpusHead" in b else "vorbis" if b"A_VORBIS" in b or b"\x01vorbis" in b else ""
    return "m4a" if ext == "aac" else ext if ext in ("mp3", "flac", "wav", "aiff") else ""


def _elementos(g, cuales, a, carpeta):
    todos = g["elementos"]
    cuales = [i for i in (cuales if cuales is not None else range(len(todos))) if 0 <= i < len(todos)]
    if not cuales:
        raise red.Falla("Elige al menos una foto.")
    a.tramo(0, 0.97, "Bajando")
    trabajos = []
    for i in cuales:
        e = todos[i]
        if not e.get("_g"):
            trabajos.append((i, "a", e["url"], e, a.parte("%da" % i)))
            if e.get("movimiento"):
                trabajos.append((i, "b", e["movimiento"], e, a.parte("%db" % i)))
            a.partes["%da" % i] = (0, e.get("peso") or 200000, 1)

    def uno(t):
        i, parte, url, e, avisar = t
        ruta = os.path.join(carpeta, "%03d%s" % (i + 1, parte))
        red.Bajada(url, ruta, e.get("cabeceras"), conexiones=2, cancelado=a.cancelado).hacer(avisar)
        return ruta

    rutas = {}
    for t, r in zip(trabajos, red.a_la_vez(uno, trabajos, 5)):
        if isinstance(r, Exception):
            if t[1] == "b":   # sin el movimiento, queda la foto
                continue
            raise r
        rutas[t[0], t[1]] = r
    archivos = []
    for n, i in enumerate(cuales):
        e = todos[i]
        if e.get("_g"):
            v = _video(e["_g"], e["_g"]["calidades"][0], a, carpeta, "%03d" % (i + 1),
                       0.97 * n / len(cuales), 0.97 * (n + 1) / len(cuales))
            archivos.append(v)
            continue
        ruta = rutas[i, "a"]
        ext = tipo_de_archivo(ruta) or ("mp4" if e["tipo"] == "video" else "jpg")
        nueva = ruta[:-1] + "." + ext
        os.replace(ruta, nueva)
        x = {"tipo": "video" if ext in ("mp4", "webm") else "foto", "ruta": nueva, "ancho": e.get("ancho") or 0,
             "alto": e.get("alto") or 0, "peso": os.path.getsize(nueva)}
        if x["tipo"] == "video":
            d = red.revisar(nueva)
            x["ancho"], x["alto"] = d["ancho"] or x["ancho"], d["alto"] or x["alto"]
        if (i, "b") in rutas:
            mov = rutas[i, "b"][:-1] + ".mov.mp4"
            os.replace(rutas[i, "b"], mov)
            x.update(tipo="viva", movimiento=mov)
        archivos.append(x)
    a.tramo(0.97, 0.97, "Guardando")
    return archivos


FORMATOS = {"opus": "opus", "m4a": "m4a", "alac": "m4a", "mp3": "mp3", "flac": "flac", "wav": "wav"}   # y su terminación
RITMO = {"m4a": 256000, "mp3": 320000}


def _musica(g, a, carpeta, formato=None):
    """La canción en su mejor versión. `formato`: original (tal como viene, sin perder nada) o uno de FORMATOS."""
    formato = formato if formato in FORMATOS else "original"
    a.tramo(0, 0.9 if formato in ("original", "m4a") else 0.75, "Bajando la música")
    base = os.path.join(carpeta, "musica")
    cancion = g.get("cancion")
    titulo, autor, mini = g.get("titulo"), g.get("autor"), g.get("miniatura")
    if cancion:
        ruta = _archivo(cancion["url"], base + "_c", a, a.parte("sonido"), {"User-Agent": red.IPHONE})
        titulo, autor, mini = cancion["titulo"] or titulo, cancion["autor"] or autor, cancion["miniatura"] or mini
    elif g.get("sonidos"):
        ruta = _la_mejor(g, a, base, formato)
    elif g.get("calidades"):   # sin sonido aparte: se saca del video más liviano
        con = [c["_video"] for c in g["calidades"] if c.get("_video") and general.tiene_audio(c["_video"])]
        if not con:
            raise red.Falla("Este video no trae sonido.")
        ruta = _formato(g, min(con, key=lambda f: general.peso(f, g.get("duracion")) or 1 << 40), base + "_c", a,
                        a.parte("sonido"))
    else:
        raise red.Falla("Esta publicación no trae música.")
    viene = codec_de_sonido(ruta)
    if formato == "original":   # lo que el iPhone no lee tal cual pasa al más parecido
        formato = viene if viene in ("opus", "m4a", "alac", "mp3", "flac") else "alac" if viene in ("wav", "aiff") else "m4a"
    final = base + "." + FORMATOS[formato]
    entero = tipo_de_archivo(ruta) in ("mp3", "flac") or (tipo_de_archivo(ruta) in ("mp4", "m4a")
                                                          and not red.revisar(ruta)["video"] and not _en_pedazos(ruta))
    if viene == formato and formato != "opus" and entero:
        os.replace(ruta, final)
    else:
        a.tramo(a.tope, 0.99, "Preparando la música")
        convertir(a, "", ruta, final, formato, RITMO.get(formato, 0))
        os.remove(ruta)
    titulo = red.nombre_seguro(titulo, "Música de " + g["sitio"])
    portada = _portada(mini, base + "_p")
    _etiquetar(final, titulo, autor or g["sitio"], portada)
    return {"tipo": "audio", "ruta": final, "ext": FORMATOS[formato], "formato": formato, "titulo": titulo,
            "autor": autor or g["sitio"], "portada": portada, "peso": os.path.getsize(final),
            "duracion": g.get("duracion") or 0}


def _la_mejor(g, a, base, formato):
    """Baja la mejor pista de sonido. Para M4A, la que ya viene en AAC: así no se convierte."""
    lista = g["sonidos"]
    if formato == "m4a":
        lista = [f for f in lista if general.aac(f.get("acodec"))] or lista
    for n, f in enumerate(lista[:3]):
        try:
            return _formato(g, f, base + "_c%d" % n, a, a.parte("sonido"))
        except red.Cancelado:
            raise
        except Exception as e:  # noqa: BLE001
            if n + 1 >= min(3, len(lista)) or red.sin_internet(e) or a.cancelado():
                raise
            a.partes = {}


def convertir_cancion(p):
    """Una copia de una canción guardada, en otro formato."""
    a = Avance(p["id"])
    a.tramo(0, 0.97, "Convirtiendo")
    os.makedirs(p["carpeta"], exist_ok=True)
    final = os.path.join(p["carpeta"], "cancion." + FORMATOS[p["formato"]])
    convertir(a, "", p["ruta"], final, p["formato"], RITMO.get(p["formato"], 0))
    _etiquetar(final, p["titulo"], p["autor"], p.get("portada"))
    return {"tipo": "audio", "ruta": final, "ext": FORMATOS[p["formato"]], "formato": p["formato"], "titulo": p["titulo"],
            "autor": p["autor"], "portada": p.get("portada"), "peso": os.path.getsize(final), "duracion": p.get("duracion") or 0}


def etiquetas(p):
    """Título, artista, carátula y formato de una canción que alguien trajo de otro lado."""
    ruta, titulo, autor, imagen = p["ruta"], "", "", None
    ext = tipo_de_archivo(ruta)
    try:
        import mutagen
        m = mutagen.File(ruta)
        t = (m.tags if m is not None else None) or {}

        def uno(*claves):
            for c in claves:
                try:   # cada formato acepta solo sus propios nombres
                    v = t.get(c)
                except (KeyError, ValueError):
                    continue
                v = getattr(v, "text", v)
                if v:
                    return str(v[0] if isinstance(v, (list, tuple)) else v).strip()
            return ""

        titulo, autor = uno("\xa9nam", "TIT2", "title"), uno("\xa9ART", "TPE1", "artist", "albumartist")
        if ext in ("mp4", "m4a"):
            imagen = bytes(t["covr"][0]) if t.get("covr") else None
        elif ext in ("mp3", "wav", "aiff", "aac"):
            x = t.getall("APIC") if hasattr(t, "getall") else []
            imagen = x[0].data if x else None
        elif ext == "flac":
            imagen = m.pictures[0].data if m.pictures else None
        elif ext == "ogg" and t.get("metadata_block_picture"):
            import base64
            from mutagen.flac import Picture
            imagen = Picture(base64.b64decode(t["metadata_block_picture"][0])).data
    except Exception:  # noqa: BLE001
        pass
    portada = None
    if imagen:
        os.makedirs(p["carpeta"], exist_ok=True)
        portada = os.path.join(p["carpeta"], "caratula-%d.jpg" % (abs(hash(ruta)) % 10 ** 9))
        with open(portada, "wb") as f:
            f.write(imagen)
    return {"titulo": titulo or None, "autor": autor or None, "portada": portada, "formato": codec_de_sonido(ruta) or None,
            "peso": os.path.getsize(ruta)}


def _en_pedazos(ruta):
    """Los m4a de YouTube y Facebook vienen en pedacitos: hay que rearmarlos para que se puedan adelantar."""
    with open(ruta, "rb") as f:
        b = f.read(1 << 16)
    return b"moof" in b or b"mvex" in b or b"sidx" in b


def _portada(url, ruta):
    if not url:
        return None
    if "ytimg.com/vi_webp/" in url:   # la misma carátula en JPG, que sí se puede meter dentro de la canción
        base = url.split("?")[0].replace("/vi_webp/", "/vi/")
        for u in (base[:-5] + ".jpg", base.rsplit("/", 1)[0] + "/hqdefault.jpg"):
            r = _portada(u, ruta)
            if r:
                return r
    try:
        with red.abrir(url, tiempo=8) as r, open(ruta, "wb") as f:
            shutil.copyfileobj(r, f)
        ext = tipo_de_archivo(ruta)
        if ext not in ("jpg", "png", "webp", "heic"):
            os.remove(ruta)
            return None
        os.replace(ruta, ruta + "." + ext)
        return ruta + "." + ext
    except Exception:  # noqa: BLE001
        return None


def _etiquetar(ruta, titulo, autor, portada):
    """Título, artista y carátula dentro del archivo, para que salgan en cualquier reproductor."""
    try:
        imagen = open(portada, "rb").read() if portada and portada.endswith((".jpg", ".png")) else None
        if ruta.endswith(".m4a"):
            from mutagen.mp4 import MP4, MP4Cover
            m = MP4(ruta)
            m["\xa9nam"], m["\xa9ART"] = [titulo], [autor]
            if imagen:
                m["covr"] = [MP4Cover(imagen, MP4Cover.FORMAT_PNG if portada.endswith(".png") else MP4Cover.FORMAT_JPEG)]
            m.save()
        elif ruta.endswith(".mp3"):
            from mutagen.id3 import APIC, ID3, TIT2, TPE1
            from mutagen.id3 import ID3NoHeaderError
            try:
                t = ID3(ruta)
            except ID3NoHeaderError:
                t = ID3()
            t.setall("TIT2", [TIT2(encoding=3, text=titulo)])
            t.setall("TPE1", [TPE1(encoding=3, text=autor)])
            if imagen:
                t.setall("APIC", [APIC(encoding=3, mime="image/png" if portada.endswith(".png") else "image/jpeg",
                                       type=3, desc="", data=imagen)])
            t.save(ruta, v2_version=3)
        elif ruta.endswith((".opus", ".flac")):
            import base64

            from mutagen.flac import FLAC, Picture
            from mutagen.oggopus import OggOpus
            m = (OggOpus if ruta.endswith(".opus") else FLAC)(ruta)
            m["title"], m["artist"] = [titulo], [autor]
            if imagen:
                d = Picture()
                d.type, d.data = 3, imagen
                d.mime = "image/png" if portada.endswith(".png") else "image/jpeg"
                if ruta.endswith(".opus"):
                    m["metadata_block_picture"] = [base64.b64encode(d.write()).decode("ascii")]
                else:
                    m.clear_pictures()
                    m.add_picture(d)
            m.save()
    except Exception as e:  # noqa: BLE001
        print("etiquetas:", repr(e), file=sys.stderr)


# ---------------------------------------------------------------- lo demás

def buscar(p):
    try:
        return {"entradas": general.buscar(p["texto"], p.get("donde") or "youtube", p.get("cuantos") or 20)}
    except Exception as e:  # noqa: BLE001
        raise general.motivo(e, "La búsqueda", None) from e


def calentar(p):
    """Se llama al abrir la app: así el primer enlace no espera a que cargue todo."""
    red.contexto()
    general.motor()
    v = versiones(p)
    if p.get("piezas"):
        from . import nuevo
        nuevo.confirmar(p["piezas"])
    return v


def versiones(p):
    s = {"python": sys.version.split()[0]}
    for n in ("yt_dlp", "gallery_dl"):
        try:
            m = __import__(n + ".version", fromlist=["__version__"])
            s[n] = m.__version__
        except Exception as e:  # noqa: BLE001
            s[n] = "falta: %r" % e
    return s


def actualizar(p):
    from . import nuevo
    return nuevo.actualizar(p)


def viva(p):
    from . import viva as v
    return v.etiquetar(p["foto"], p["identidad"])


FUNCIONES = {f.__name__: f for f in (analizar, bajar, buscar, calentar, versiones, actualizar, viva, convertir_cancion, etiquetas)}
try:   # solo en la app de prueba
    from . import pruebas
    FUNCIONES.update(pruebas.FUNCIONES)
except ImportError:
    pass


def llamar(nombre, texto):
    """La única puerta de entrada: recibe y devuelve texto JSON."""
    try:
        r = FUNCIONES[nombre](json.loads(texto or "{}"))
        r["ok"] = True
    except red.Cancelado:
        r = {"ok": False, "cancelado": True}
    except red.Falla as e:
        r = {"ok": False, "error": e.texto, "sesion": e.sesion or None, "detalle": e.detalle or ""}
    except Exception as e:  # noqa: BLE001
        f = general.motivo(e, "La página", None) if nombre in ("analizar", "bajar", "buscar") else red.Falla(str(e))
        r = {"ok": False, "error": f.texto, "sesion": f.sesion or None, "detalle": traceback.format_exc()[-900:]}
    return json.dumps(r, ensure_ascii=False)
