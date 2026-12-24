# -*- coding: utf-8 -*-
"""Internet: pedir páginas, mirar un archivo antes de bajarlo y bajar con varias conexiones."""

import http.cookiejar
import json
import os
import re
import ssl
import struct
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

# Cada página entrega algo distinto según el navegador que uno dice ser.
IPHONE = ("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 "
          "(KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1")
IPAD = ("Mozilla/5.0 (iPad; CPU OS 17_4 like Mac OS X) AppleWebKit/605.1.15 "
        "(KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1")
CHROME = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
          "(KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36")
FIREFOX = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:60.0) Gecko/20100101 Firefox/60.0"

COMO_NAVEGADOR = {
    "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
    "Accept-Language": "es-PE,es;q=0.9,en;q=0.7",
    "Sec-Fetch-Mode": "navigate", "Sec-Fetch-Dest": "document", "Sec-Fetch-Site": "none",
}


class Cancelado(Exception):
    """La persona tocó cancelar."""


class Falla(Exception):
    """Algo que se le puede explicar a la persona. `sesion` es la página que pide iniciar sesión."""

    def __init__(self, texto, sesion=None, detalle=""):
        super().__init__(texto)
        self.texto = texto
        self.sesion = sesion
        self.detalle = detalle


_hilo = threading.local()


def vigilar(cancelado):
    """Todo lo que este hilo pida a internet desde ahora se corta si `cancelado()` dice que sí."""
    _hilo.cancelado = cancelado


def seguir():
    """Se llama antes de cada pedido: si ya nadie espera el resultado, no se sigue."""
    c = getattr(_hilo, "cancelado", None)
    if c and c():
        raise Cancelado()


_contexto = None


def contexto():
    global _contexto
    if _contexto is None:
        archivo = os.environ.get("SSL_CERT_FILE")
        if not archivo or not os.path.exists(archivo):
            import certifi
            archivo = certifi.where()
        _contexto = ssl.create_default_context(cafile=archivo)
    return _contexto


def frasco(ruta):
    """Lee un archivo de cookies (la sesión que la persona inició en el navegador de la app)."""
    galletas = http.cookiejar.MozillaCookieJar()
    if ruta and os.path.exists(ruta):
        galletas.load(ruta, ignore_discard=True, ignore_expires=True)
    return galletas


def abrir(url, cabeceras=None, datos=None, rango=None, tiempo=20, metodo=None, cookies=None):
    seguir()
    c = {"User-Agent": IPHONE}
    c.update(cabeceras or {})
    if rango:
        c["Range"] = "bytes=%s-%s" % (rango[0], "" if rango[1] is None else rango[1])
    cuerpo = urllib.parse.urlencode(datos).encode() if isinstance(datos, dict) else datos
    pedido = urllib.request.Request(url, data=cuerpo, headers=c, method=metodo)
    if cookies is None:
        return urllib.request.urlopen(pedido, timeout=tiempo, context=contexto())
    abridor = urllib.request.build_opener(urllib.request.HTTPSHandler(context=contexto()),
                                          urllib.request.HTTPCookieProcessor(cookies))
    return abridor.open(pedido, timeout=tiempo)


def leer(url, cabeceras=None, datos=None, tiempo=20, cookies=None):
    """Devuelve (dirección final, texto)."""
    with abrir(url, cabeceras, datos, tiempo=tiempo, cookies=cookies) as r:
        return r.geturl(), r.read().decode("utf-8", "replace")


def pedir(url, cabeceras=None, datos=None, tiempo=20, cookies=None):
    r = json.loads(leer(url, cabeceras, datos, tiempo, cookies)[1])
    return r if isinstance(r, dict) else {}


def destino_final(url, navegador=CHROME, tiempo=12):
    """A dónde lleva un enlace corto (los de Compartir)."""
    try:
        with abrir(url, {"User-Agent": navegador}, metodo="HEAD", tiempo=tiempo) as r:
            return r.geturl()
    except urllib.error.HTTPError as e:
        return e.geturl() or url
    except Exception:  # noqa: BLE001
        return url


def sin_internet(e):
    """¿El problema fue la señal y no la página?"""
    t = repr(e).lower()
    return isinstance(e, urllib.error.URLError) and not isinstance(e, urllib.error.HTTPError) and any(
        p in t for p in ("nodename", "name or service", "network is", "unreachable", "timed out",
                         "temporary failure", "no route", "connection was lost", "not connected"))


# ---------------------------------------------------------------- mirar un MP4 sin bajarlo entero

VIDEOS = ("avc1", "avc3", "hvc1", "hev1", "dvh1", "dvhe", "vp09", "av01")
AUDIOS = ("mp4a", "sowt", "lpcm", "alac", "ac-3", "ec-3", ".mp3", "Opus", "fLaC")


def datos_mp4(pedazo):
    """Formato y tamaño de imagen que dice la cabecera de un MP4 (aunque venga cortada)."""
    d = {"video": "", "audio": "", "ancho": 0, "alto": 0}
    i = pedazo.find(b"stsd")
    while i > 0:
        formato = pedazo[i + 16:i + 20].decode("latin-1")
        if formato in VIDEOS and not d["video"]:
            ancho, alto = struct.unpack(">HH", (pedazo[i + 44:i + 48] + b"\0" * 4)[:4])
            d.update(video=formato, ancho=ancho, alto=alto)
        elif formato in AUDIOS:
            d["audio"] = d["audio"] or formato
        i = pedazo.find(b"stsd", i + 4)
    return d


def revisar(ruta):
    """Igual, con un archivo ya bajado: busca la cabecera aunque esté al final."""
    peso = os.path.getsize(ruta)
    with open(ruta, "rb") as f:
        pos = 0
        while pos + 8 <= peso:
            f.seek(pos)
            cabeza = f.read(16)
            largo, tipo = struct.unpack(">I4s", cabeza[:8])
            if largo == 1 and len(cabeza) == 16:
                largo = struct.unpack(">Q", cabeza[8:])[0]
            elif largo == 0:
                largo = peso - pos
            if largo < 8 or (pos == 0 and tipo not in (b"ftyp", b"wide", b"moov", b"mdat", b"free", b"skip")):
                break
            if tipo == b"moov":
                f.seek(pos)
                return datos_mp4(f.read(min(largo, 64 << 20)))
            pos += largo
    return datos_mp4(b"")


def sondear(url, cabeceras=None, tiempo=6, cookies=None):
    """Peso, tipo y tamaño de imagen de un archivo de internet, leyendo solo el comienzo."""
    d = {"peso": 0, "tipo": "", "video": "", "audio": "", "ancho": 0, "alto": 0, "partes": False}
    try:
        with abrir(url, cabeceras, rango=(0, 65535), tiempo=tiempo, cookies=cookies) as r:
            d["tipo"] = (r.headers.get("Content-Type") or "").split(";")[0].strip().lower()
            d["partes"] = r.status == 206
            if d["partes"]:
                d["peso"] = int((r.headers.get("Content-Range") or "/0").rsplit("/", 1)[1] or 0)
            else:
                d["peso"] = int(r.headers.get("Content-Length") or 0)
            d.update(datos_mp4(r.read(65536)))
    except Exception:  # noqa: BLE001
        pass
    return d


def a_la_vez(funcion, lista, cuantos=6):
    """Hace lo mismo con varios a la vez y devuelve los resultados en orden."""
    lista = list(lista)
    salida = [None] * len(lista)
    turno = iter(range(len(lista)))
    llave = threading.Lock()
    cancelado = getattr(_hilo, "cancelado", None)

    def trabajar():
        vigilar(cancelado)
        while True:
            with llave:
                i = next(turno, None)
            if i is None:
                return
            try:
                salida[i] = funcion(lista[i])
            except Exception as e:  # noqa: BLE001
                salida[i] = e

    hilos = [threading.Thread(target=trabajar, daemon=True) for _ in range(min(cuantos, len(lista)))]
    for h in hilos:
        h.start()
    for h in hilos:
        h.join()
    return salida


# ---------------------------------------------------------------- bajar

PACIENCIA = 90   # segundos sin recibir nada antes de rendirse (por si se va la señal un rato)


class Bajada:
    """Baja un archivo con varias conexiones. Si se corta la señal, sigue desde donde se quedó."""

    def __init__(self, url, ruta, cabeceras=None, conexiones=6, cookies=None, cancelado=None, pieza=0):
        self.url, self.ruta, self.cabeceras = url, ruta, cabeceras
        self.pieza = pieza or 8 << 20
        self.conexiones, self.cookies = conexiones, cookies
        self.cancelado = cancelado or (lambda: False)
        self.total = self.bajado = 0
        self.error = None
        self.ultimo = time.time()
        self.llave = threading.Lock()
        self.pendientes = []
        self.hilos = []
        self.fd = None

    def _abrir(self, rango=None):
        return abrir(self.url, self.cabeceras, rango=rango, tiempo=20, cookies=self.cookies)

    def _recibir(self, r, desde, hasta):
        """Copia lo que llega al archivo. Devuelve hasta dónde llegó."""
        while hasta is None or desde <= hasta:
            if self.error or self.cancelado():
                break
            bloque = r.read(1 << 16)
            if not bloque:
                break
            if hasta is not None:
                bloque = bloque[:hasta - desde + 1]
            os.pwrite(self.fd, bloque, desde)
            desde += len(bloque)
            with self.llave:
                self.bajado += len(bloque)
                self.ultimo = time.time()
        return desde

    def _trabajar(self):
        while not self.error and not self.cancelado():
            with self.llave:
                if not self.pendientes:
                    return
                desde, hasta = self.pendientes.pop(0)
            espera = 0.5
            while desde <= hasta and not self.error and not self.cancelado():
                try:
                    with self._abrir((desde, hasta)) as r:
                        if r.status != 206:
                            raise Falla("La página no deja bajar por partes.")
                        nuevo = self._recibir(r, desde, hasta)
                    espera = 0.5 if nuevo > desde else min(espera * 2, 6)
                    desde = nuevo
                except Falla as e:
                    self.error = e
                except urllib.error.HTTPError as e:
                    if e.code in (401, 403, 404, 410):
                        self.error = e
                    else:
                        time.sleep(espera)
                        espera = min(espera * 2, 6)
                except Exception as e:  # noqa: BLE001
                    if time.time() - self.ultimo > PACIENCIA:
                        self.error = e
                    else:
                        time.sleep(espera)
                        espera = min(espera * 2, 6)

    def hacer(self, avisar=None):
        """Devuelve el peso del archivo. `avisar(bajado, total)` se llama varias veces por segundo."""
        avisar = avisar or (lambda bajado, total: None)
        self.fd = os.open(self.ruta, os.O_RDWR | os.O_CREAT | os.O_TRUNC, 0o644)
        try:
            primero = 1 << 19
            with self._abrir((0, primero - 1)) as r:
                total = (r.headers.get("Content-Range") or "").rpartition("/")[2]
                if r.status != 206 or not total.isdigit():   # servidor sencillo: una sola conexión
                    return self._seguido(r, avisar)
                self.total = int(total)
                llego = self._recibir(r, 0, min(primero, self.total) - 1)
            if self.total > llego:
                pieza = min(self.pieza, max(1 << 20, min(8 << 20, self.total // (self.conexiones * 3))))
                d = llego
                while d < self.total:
                    self.pendientes.append((d, min(d + pieza, self.total) - 1))
                    d += pieza
                self.hilos = [threading.Thread(target=self._trabajar, daemon=True)
                              for _ in range(min(self.conexiones, len(self.pendientes)))]
                for h in self.hilos:
                    h.start()
                while any(h.is_alive() for h in self.hilos):
                    time.sleep(0.12)
                    avisar(self.bajado, self.total)
                    if self.cancelado():
                        raise Cancelado()
                    if self.error:
                        break
            if self.cancelado():
                raise Cancelado()
            if self.error or self.bajado < self.total:
                raise Falla("Se cortó la descarga. Revisa tu internet y prueba otra vez.",
                            detalle=repr(self.error))
            avisar(self.total, self.total)
            return self.total
        except Exception as e:
            self.error = self.error or e
            raise
        finally:
            self._cerrar()

    def _seguido(self, r, avisar):
        """De principio a fin con una sola conexión."""
        if r.status == 206:   # no dijo cuánto pesa: se pide entero
            r = abrir(self.url, self.cabeceras, tiempo=20, cookies=self.cookies)
        self.total = int(r.headers.get("Content-Length") or 0)

        def trabajar():
            try:
                self._recibir(r, 0, None)
            except Exception as e:  # noqa: BLE001
                self.error = e

        self.hilos = [threading.Thread(target=trabajar, daemon=True)]
        self.hilos[0].start()
        while self.hilos[0].is_alive():
            self.hilos[0].join(0.15)
            avisar(self.bajado, self.total)
            if self.cancelado():
                raise Cancelado()
        if self.error or not self.bajado or self.bajado < self.total:
            raise Falla("Se cortó la descarga. Revisa tu internet y prueba otra vez.",
                        detalle=repr(self.error))
        return self.bajado

    def _cerrar(self):
        """El archivo se cierra cuando ya nadie escribe en él."""
        fd, vivos = self.fd, [h for h in self.hilos if h.is_alive()]
        if not vivos:
            os.close(fd)
            return

        def esperar():
            for h in vivos:
                h.join()
            os.close(fd)

        threading.Thread(target=esperar, daemon=True).start()


def medida_de_foto(b):
    """Ancho y alto de una foto leyendo solo el comienzo."""
    if b[:3] == b"\xff\xd8\xff":
        i = 2
        while i + 9 < len(b):
            if b[i] != 0xFF:
                i += 1
                continue
            m = b[i + 1]
            if 0xC0 <= m <= 0xCF and m not in (0xC4, 0xC8, 0xCC):
                return int.from_bytes(b[i + 7:i + 9], "big"), int.from_bytes(b[i + 5:i + 7], "big")
            i += 2 if m in (0xFF, 0x01) or 0xD0 <= m <= 0xD8 else 2 + int.from_bytes(b[i + 2:i + 4], "big")
    elif b[:8] == b"\x89PNG\r\n\x1a\n":
        return int.from_bytes(b[16:20], "big"), int.from_bytes(b[20:24], "big")
    elif b[:4] == b"RIFF" and b[8:12] == b"WEBP":
        if b[12:16] == b"VP8 ":
            return int.from_bytes(b[26:28], "little") & 0x3FFF, int.from_bytes(b[28:30], "little") & 0x3FFF
        if b[12:16] == b"VP8L":
            n = int.from_bytes(b[21:25], "little")
            return (n & 0x3FFF) + 1, ((n >> 14) & 0x3FFF) + 1
        if b[12:16] == b"VP8X":
            return int.from_bytes(b[24:27], "little") + 1, int.from_bytes(b[27:30], "little") + 1
    elif b[4:8] == b"ftyp" and b"ispe" in b:   # HEIC / AVIF
        i = b.rfind(b"ispe")
        return int.from_bytes(b[i + 8:i + 12], "big"), int.from_bytes(b[i + 12:i + 16], "big")
    return 0, 0


def medir_fotos(elementos):
    """Completa ancho, alto y peso de las fotos que no lo dicen."""
    def una(e):
        with abrir(e["url"], e.get("cabeceras"), rango=(0, 65535), tiempo=8) as r:
            total = (r.headers.get("Content-Range") or "").rpartition("/")[2]
            ancho, alto = medida_de_foto(r.read(65536))
        if ancho and alto:
            e["ancho"], e["alto"] = ancho, alto
        if total.isdigit():
            e["peso"] = int(total)

    a_la_vez(una, [e for e in elementos if e["tipo"] != "video" and not (e.get("ancho") and e.get("alto"))][:40], 8)


def nombre_seguro(texto, respaldo="descarga"):
    texto = re.sub(r"https?://\S+|#\S+", " ", texto or "")
    texto = re.sub(r"[^\w .,()¡!¿?'-]+", " ", texto)
    texto = re.sub(r"\s+", " ", texto).strip(" .,-")[:70].strip(" .,-")
    return texto or respaldo
