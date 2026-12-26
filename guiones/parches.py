"""Cambios pequeños en el programa de CSMoE. Cada uno comprueba antes lo que hay."""
NADA = bytes.fromhex('1f2003d5'); LLAMAR = bytes.fromhex('00013fd6')
CAMBIOS = [
    (0x1960290, b'\x01', b'\x00', 'no abrir el aviso en chino al iniciar'),
    (0x871004, LLAMAR, NADA, 'quitar del menú los avisos que solo llegan en chino'),
    (0x871030, LLAMAR, NADA, 'quitar del menú el inicio de sesión que pide una cuenta'),
    (0xfdeaf0, bytes.fromhex('39310094'), NADA, 'no buscar actualizaciones: su servidor corta la conexión y salía un aviso de error'),
]


def poner(d):
    for o, antes, despues, que in CAMBIOS:
        assert d[o:o + len(antes)] == antes, (hex(o), que)
        d[o:o + len(antes)] = despues; print('cambio:', que)
    # Usar las texturas originales de modelos, efectos y menús: las de la carpeta «ddc» son copias muy comprimidas
    a, n = 0x11bc108, 0
    for s in (b'ddc/%s.mdl/%s.astc', b'ddc/%s/%s_%i%i.astc', b'ddc/models/texture/%s.astc', b'ddc/%s', b'ddc/gfx/env/%s'):
        o = d.find(b'\0' + s + b'\0', a); assert o > 0, s
        d[o + 1:o + 4] = b'nop'; n += 1
    print('cambio: texturas originales en', n, 'sitios')
