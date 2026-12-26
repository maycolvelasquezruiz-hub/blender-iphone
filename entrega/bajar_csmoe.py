#!/usr/bin/env python3
"""Baja los datos de CSMoE de la página de sus creadores y los deja listos en la carpeta CSMoE-Full.

Uso en a-Shell mini:   python bajar_csmoe.py

Si se corta (se bloquea el iPhone, se va el Wi-Fi), se vuelve a escribir la misma orden y sigue donde quedó.
"""
import io
import os
import shutil
import struct
import sys
import time
import urllib.request
import zipfile
import zlib

VERSION = '1.1'
URL = 'https://github.com/MoeMod/CSMoE/releases/download/v22-citrus/CSMoE-iOS-3034.ipa'
TAMANO = 2061219015
RAIZ = 'Payload/CSMoE.app/CSMoE-Full/'
CARPETA = 'CSMoE-Full'
# No se bajan: las copias comprimidas de las texturas (la app usa las originales) y un archivo repetido
SOBRAN = ('csmoe/ddc/', 'csmoe/resource/csmoe_schinese - ')


class Corte(Exception):
    pass


def abrir(desde, hasta=None):
    """Pide un pedazo del archivo; reintenta si falla la conexión."""
    for intento in range(8):
        try:
            p = urllib.request.Request(os.environ.get('CSMOE_URL', URL), headers={
                'Range': 'bytes=%d-%s' % (desde, '' if hasta is None else hasta - 1), 'User-Agent': 'bajar_csmoe'})
            r = urllib.request.urlopen(p, timeout=30)
            if r.status != 206:
                raise Corte('la página no deja bajar por partes')
            return r
        except (OSError, Corte) as e:
            fallo = e
            time.sleep(min(2 + intento * 3, 15))
    raise Corte(fallo)


class Remoto(io.RawIOBase):
    """El archivo de internet visto como uno normal, para leer su índice."""

    def __init__(self):
        self.p = 0
        ini = TAMANO - (6 << 20)
        self.cola, self.ini = abrir(ini).read(), ini
        if len(self.cola) != TAMANO - ini:
            raise Corte('se cortó la conexión')

    def seekable(self):
        return True

    def readable(self):
        return True

    def tell(self):
        return self.p

    def seek(self, n, de=0):
        self.p = n if de == 0 else self.p + n if de == 1 else TAMANO + n
        return self.p

    def read(self, n=-1):
        n = TAMANO - self.p if n < 0 else min(n, TAMANO - self.p)
        if self.p >= self.ini:
            d = self.cola[self.p - self.ini:self.p - self.ini + n]
        else:
            d = abrir(self.p, self.p + n).read()
        self.p += len(d)
        return d


class Seguido:
    """Lee el archivo de corrido; si la conexión se cae, sigue desde el mismo punto."""

    def __init__(self):
        self.r, self.p = None, -1

    def leer(self, desde, n):
        if self.r is None or not 0 <= desde - self.p < 1 << 20:
            self.r, self.p = abrir(desde), desde
        partes, falta, saltar = [], n, desde - self.p
        fallos = 0
        while saltar or falta:
            try:
                d = self.r.read(min(1 << 18, saltar or falta))
            except OSError:
                d = b''
            if not d:
                fallos += 1
                if fallos > 8:
                    raise Corte('no hay internet')
                time.sleep(fallos)
                self.r = abrir(self.p)
                continue
            fallos = 0
            self.p += len(d)
            if saltar:
                saltar -= len(d)
            else:
                partes.append(d)
                falta -= len(d)
        return b''.join(partes)


def nombre(i):
    """Los nombres en chino vienen en UTF-8 sin avisar, y Python los lee mal."""
    if i.flag_bits & 0x800:
        return i.filename
    try:
        return i.filename.encode('cp437').decode('utf-8')
    except (UnicodeEncodeError, UnicodeDecodeError):
        return i.filename


def main():
    print('Bajar los datos de CSMoE, versión %s\n' % VERSION)
    aqui = os.getcwd()
    try:
        print('Leyendo la lista de archivos...', flush=True)
        z = zipfile.ZipFile(Remoto())
        # El juego busca todo en minúsculas, y el iPhone distingue mayúsculas de minúsculas
        sitio = {}
        for i in z.infolist():
            n = nombre(i)[len(RAIZ):].lower()
            if i.filename.startswith(RAIZ) and not i.is_dir() and not n.startswith(SOBRAN) and '..' not in n.split('/'):
                sitio[n] = i
        lista = sorted(sitio.items(), key=lambda x: x[1].header_offset)
        total, faltan = sum(i.compress_size for _, i in lista), []
        for n, i in lista:
            s = os.path.join(aqui, CARPETA, *n.split('/'))
            if not (os.path.isfile(s) and os.path.getsize(s) == i.file_size):
                faltan.append((i, s))
        pide, libre = sum(i.file_size for i, _ in faltan), shutil.disk_usage(aqui).free
        if libre < pide + (200 << 20):
            print('Falta espacio: hacen falta %.1f GB libres y quedan %.1f GB.' % (pide / 1e9 + .2, libre / 1e9))
            return 1
        hecho = total - sum(i.compress_size for i, _ in faltan)
        if hecho and faltan:
            print('Sigo donde se quedó.')
        print('Son %d archivos. Deja a-Shell abierto y la pantalla encendida.\n' % len(lista), flush=True)
        f, t0, b0, t = Seguido(), time.time(), hecho, 0
        for i, s in faltan:
            c = f.leer(i.header_offset, 30)
            if c[:4] != b'PK\3\4':
                raise Corte('el archivo de la página cambió')
            n, m = struct.unpack('<HH', c[26:30])
            d = f.leer(i.header_offset + 30 + n + m, i.compress_size)
            if i.compress_type == 8:
                d = zlib.decompress(d, -15)
            if len(d) != i.file_size or zlib.crc32(d) != i.CRC:
                raise Corte('llegó dañado %s' % os.path.basename(s))
            os.makedirs(os.path.dirname(s), exist_ok=True)
            with open(s, 'wb') as o:
                o.write(d)
            hecho += i.compress_size
            if time.time() - t > 1:
                t = time.time()
                v = (hecho - b0) / max(t - t0, 1)
                print('\r  %3d%%   faltan %d min   ' % (hecho * 100 // total, (total - hecho) / max(v, 1) / 60 + 1), end='', flush=True)
    except (Corte, OSError) as e:
        print('\n\nSe cortó (%s).\nEscribe la misma orden otra vez y sigue donde se quedó.' % e)
        return 1
    print('\r  100%                     \n\nListo. Todo quedó en la carpeta CSMoE-Full.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
