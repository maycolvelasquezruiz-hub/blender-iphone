"""uso: paquete.py <ipa oficial> <carpeta>
Arma los paquetes de datos sin volver a comprimir: copia tal cual cada archivo del IPA oficial, en minúsculas."""
import os, struct, sys, zipfile
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'entrega'))
import bajar_csmoe as m
IPA = sys.argv[1]


def armar(sal, quiere=lambda n: True, raiz='CSMoE-Full/'):
    z = zipfile.ZipFile(IPA); L = {}
    for i in z.infolist():
        n = m.nombre(i)
        if not n.startswith(m.RAIZ) or i.is_dir(): continue
        n = n[len(m.RAIZ):].lower()
        if not n.startswith(m.SOBRAN) and quiere(n): L[n] = i
    e, o, ind = open(IPA, 'rb'), open(sal, 'wb'), []
    for n, i in sorted(L.items(), key=lambda x: x[1].header_offset):
        e.seek(i.header_offset); c = e.read(30); a, b = struct.unpack('<HH', c[26:30]); e.seek(a + b, 1)
        q = (raiz + n).encode(); pos = o.tell(); cab = struct.pack('<HHHHHIIIHH', 20, 0x800, i.compress_type, 0, 0x5A21, i.CRC, i.compress_size, i.file_size, len(q), 0)
        o.write(b'PK\3\4' + cab + q); falta = i.compress_size
        while falta:
            d = e.read(min(1 << 20, falta)); o.write(d); falta -= len(d)
        ind.append(b'PK\1\2' + struct.pack('<H', 0x0314) + cab + struct.pack('<HHHII', 0, 0, 0, 0o100644 << 16, pos) + q)
    pos = o.tell(); t = b''.join(ind); assert len(ind) < 65535 and pos + len(t) < 1 << 32
    o.write(t + b'PK\5\6' + struct.pack('<HHHHIIH', 0, 0, len(ind), len(ind), len(t), pos, 0)); o.close(); return len(ind), os.path.getsize(sal)


def partes(carpeta, tope=380 << 20):
    """Reparte los archivos en zips de menos de 400 MB."""
    z = zipfile.ZipFile(IPA); L = []
    for i in z.infolist():
        n = m.nombre(i)
        if not n.startswith(m.RAIZ) or i.is_dir(): continue
        n = n[len(m.RAIZ):].lower()
        if not n.startswith(m.SOBRAN): L.append((n, i.compress_size + 2 * len(n.encode()) + 100))
    L.sort(); grupos, a, s = [[]], 0, 0
    for n, t in L:
        if s + t > tope: grupos.append([]); s = 0
        grupos[-1].append(n); s += t
    for k, g in enumerate(grupos, 1):
        q = set(g); sal = '%s/CSMoE-parte-%d-de-%d.zip' % (carpeta, k, len(grupos)); print(sal, armar(sal, lambda n: n in q, ''))


if __name__ == '__main__':
    os.makedirs(sys.argv[2], exist_ok=True); partes(sys.argv[2])
