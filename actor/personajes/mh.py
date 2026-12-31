"""Lee los archivos de MakeHuman (CC0): malla base, formas, ropa y huesos. Todo queda en metros y con Z hacia arriba."""
import glob, gzip, json, os, re
import numpy as np

# Carpeta donde se descomprimió todo: mp/ (el complemento MPFB), sys/ (MakeHuman system assets), fu/ (Faceunits 01) y x_<paquete>/.
RAIZ = os.environ.get("MAKEHUMAN", os.path.expanduser("~/mh")).rstrip("/") + "/"
MP = RAIZ + "mp/data/"


def ejes(v):  # MakeHuman (x, y arriba, z al frente, decímetros) -> Blender (x, -z, y, metros)
    v = np.asarray(v, np.float64)
    return np.stack([v[..., 0], -v[..., 2], v[..., 1]], -1) * .1


def leer_obj(ruta):
    v, vt, caras, uvs, grupo, g = [], [], [], [], [], ""
    for l in open(ruta, encoding="utf8", errors="replace"):
        w = l.split()
        if not w:
            continue
        if w[0] == "v":
            v.append([float(x) for x in w[1:4]])
        elif w[0] == "vt":
            vt.append([float(x) for x in w[1:3]])
        elif w[0] == "g":
            g = w[1] if len(w) > 1 else ""
        elif w[0] == "f":
            a = [x.split("/") for x in w[1:]]
            caras.append([int(x[0]) - 1 for x in a])
            uvs.append([int(x[1]) - 1 if len(x) > 1 and x[1] else -1 for x in a])
            grupo.append(g)
    return np.array(v), np.array(vt) if vt else np.zeros((1, 2)), caras, uvs, grupo


def leer_target(ruta):
    f = gzip.open(ruta, "rt", encoding="utf8", errors="replace") if ruta.endswith(".gz") else open(ruta, encoding="utf8", errors="replace")
    i, d = [], []
    for l in f:
        if l[:1] in "#\n\"" or not l.strip():
            continue
        w = l.split()
        if not w[0].isdigit():
            continue
        i.append(int(w[0])); d.append([float(x) for x in w[1:4]])
    f.close()
    return np.array(i, np.int64), ejes(np.array(d).reshape(-1, 3))


def leer_mhclo(ruta):
    r = {"verts": [], "delete": [], "escala": {}, "tags": []}
    est = ""
    for l in open(ruta, encoding="utf8", errors="surrogateescape"):
        w = l.split()
        if not w:
            est = "" if est == "v" and r["verts"] else est
            continue
        if w[0][0] == "#":
            continue
        if est == "v" and re.fullmatch(r"-?\d+", w[0]):
            if len(w) == 1:
                r["verts"].append((int(w[0]),) * 3 + (1., 0., 0., 0., 0., 0.))
            else:
                r["verts"].append(tuple(int(x) for x in w[:3]) + tuple(float(x) for x in w[3:9]))
            continue
        if est == "d" and (w[0].isdigit()):
            sec, v0 = False, 0
            for x in w:
                if x == "-":
                    sec = True
                else:
                    n = int(x)
                    r["delete"] += list(range(v0, n + 1)) if sec else [n]
                    sec, v0 = False, n
            continue
        est = "" if w[0] not in ("material", "vertexboneweights_file") else est
        if w[0] == "verts":
            est = "v" if len(w) > 1 else ""
        elif w[0] == "delete_verts":
            est = "d"
        elif w[0] in ("x_scale", "y_scale", "z_scale"):
            r["escala"][w[0][0]] = (int(w[1]), int(w[2]), float(w[3]))
        elif w[0] == "obj_file":
            r["obj"] = os.path.join(os.path.dirname(ruta), w[1])
        elif w[0] == "material":
            r["mat"] = os.path.join(os.path.dirname(ruta), w[1])
        elif w[0] == "z_depth":
            r["z"] = int(w[1])
        elif w[0] == "tag":
            r["tags"].append(w[1].lower())
    a = np.array(r["verts"])
    r["i"], r["w"], r["off"] = a[:, :3].astype(np.int64), a[:, 3:6], a[:, 6:9]  # off en ejes de MakeHuman
    return r


def escala_ropa(r, H):
    """Tamaño de la ropa según el cuerpo H (en metros): sx, sy, sz en ejes de MakeHuman."""
    s = []
    for eje, col in (("x", 0), ("y", 2), ("z", 1)):
        e = r["escala"].get(eje)
        s.append(abs(H[e[0], col] - H[e[1], col]) / e[2] if e else .1)
    return s  # x, y (arriba), z (frente)


def poner(r, H):
    sx, sy, sz = escala_ropa(r, H)
    o = r["off"]
    d = np.stack([o[:, 0] * sx, -o[:, 2] * sz, o[:, 1] * sy], -1)
    return (H[r["i"]] * r["w"][..., None]).sum(1) + d


def base():
    v, vt, caras, uvs, grupo = leer_obj(MP + "3dobjs/base.obj")
    return ejes(v), vt, caras, uvs, grupo


def mhmat(ruta):
    d = {}
    if ruta and os.path.exists(ruta):
        for l in open(ruta, encoding="utf8", errors="replace"):
            w = l.split()
            if len(w) > 1 and w[0][0] not in "#/":
                d[w[0]] = " ".join(w[1:])
    return d
