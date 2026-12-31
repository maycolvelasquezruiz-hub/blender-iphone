# -*- coding: utf-8 -*-
"""Le pone a una foto JPEG la identidad que el iPhone usa para juntarla con su movimiento (Live Photo).

No toca la imagen: solo agrega una etiqueta al comienzo del archivo.
"""

import struct


def etiquetar(ruta, identidad):
    with open(ruta, "rb") as f:
        b = f.read()
    if b[:2] != b"\xff\xd8":
        raise ValueError("no es JPEG")
    nota = b"Apple iOS\0\0\x01MM" + struct.pack(">HHHIII", 1, 0x0011, 2, 37, 32, 0) + identidad.encode("ascii") + b"\0"
    assert len(nota) == 69
    # TIFF: la marca "Apple", la orientación y, adentro, la nota de Apple con la identidad.
    exif_en = 8 + 2 + 3 * 12 + 4 + 6
    nota_en = exif_en + 2 + 2 * 12 + 4
    tiff = b"MM\0*" + struct.pack(">I", 8)
    tiff += struct.pack(">H", 3)
    tiff += struct.pack(">HHII", 0x010F, 2, 6, 8 + 2 + 3 * 12 + 4)
    tiff += struct.pack(">HHIHH", 0x0112, 3, 1, orientacion(b), 0)
    tiff += struct.pack(">HHII", 0x8769, 4, 1, exif_en)
    tiff += struct.pack(">I", 0) + b"Apple\0"
    tiff += struct.pack(">H", 2) + struct.pack(">HHI", 0x9000, 7, 4) + b"0232"
    tiff += struct.pack(">HHII", 0x927C, 7, 69, nota_en) + struct.pack(">I", 0) + nota
    trozo = b"Exif\0\0" + tiff
    trozo = b"\xff\xe1" + struct.pack(">H", len(trozo) + 2) + trozo
    # Se quita el Exif que hubiera y se pone el nuevo.
    salida, i, puesto = bytearray(b"\xff\xd8"), 2, False
    while i + 4 <= len(b) and b[i] == 0xFF and 0xE0 <= b[i + 1] <= 0xEF:
        largo = struct.unpack(">H", b[i + 2:i + 4])[0] + 2
        pedazo = b[i:i + largo]
        if not puesto and b[i + 1] != 0xE0:
            salida += trozo
            puesto = True
        if not (b[i + 1] == 0xE1 and pedazo[4:10] == b"Exif\0\0"):
            salida += pedazo
        i += largo
    if not puesto:
        salida += trozo
    salida += b[i:]
    with open(ruta, "wb") as f:
        f.write(salida)
    return {}


def orientacion(b):
    i = b.find(b"Exif\0\0", 0, 4096)
    if i < 0:
        return 1
    t = b[i + 6:i + 6 + 65536]
    o = ">" if t[:2] == b"MM" else "<"
    try:
        d = struct.unpack(o + "I", t[4:8])[0]
        for k in range(struct.unpack(o + "H", t[d:d + 2])[0]):
            e = t[d + 2 + k * 12:d + 14 + k * 12]
            if struct.unpack(o + "H", e[:2])[0] == 0x0112:
                v = struct.unpack(o + "H", e[8:10])[0]
                return v if 1 <= v <= 8 else 1
    except struct.error:
        pass
    return 1
