"""Prepara las piezas del creador de personajes (gente.py) a partir de MakeHuman, todo libre (CC0).

Se corre en una computadora, no en el iPhone. Necesita, descomprimidos en una carpeta: el complemento MPFB 2.0.18
(data/), los paquetes «MakeHuman system assets» y «Faceunits 01», y los paquetes CC0 dress01, shirts01, pants01,
skirts01, suits01, shoes01, hair01, bodyparts05, glasses01 y hats01.

Uso: MAKEHUMAN=<carpeta> python preparar_gente.py <salida> && MAKEHUMAN=<carpeta> python preparar_telas.py <salida>
La salida (menos rutas.txt) va en actor/python/zz_actor/gente.
"""
import glob, json, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from PIL import Image, ImageFilter
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree
import mh, formas

SAL = sys.argv[1] if len(sys.argv) > 1 else "sal"
RAIZ = mh.RAIZ
os.makedirs(SAL, exist_ok=True)
D = {}          # lo que va al .npz
INFO = {}       # lo que va al .json
RUTAS = []
b_ = {"asian": 0., "caucasian": 1., "african": 0.}
MU = dict(gender=0., age=.5, muscle=.5, weight=.5, proportions=.6, height=.5, cupsize=.5, firmness=.5, race=b_)
HO = dict(MU, gender=1., muscle=.55)


def buscar(n):
    return next(iter(glob.glob(f"{RAIZ}**/{n}.mhclo", recursive=True)))


# ------------------------------------------------------------------ cuerpo
V, VT, CARAS, UVI, GRUPO = mh.base()
N = len(V)
cuerpo = [i for i, g in enumerate(GRUPO) if g == "body"]
D["base"] = V.astype(np.float32)
D["caras"] = np.array([CARAS[i] for i in cuerpo], np.uint16)
D["caras_uv"] = np.array([UVI[i] for i in cuerpo], np.uint16)
D["uv"] = VT.astype(np.float32)

# ------------------------------------------------------------------ formas grandes (sexo, edad, raza, peso, músculo, estatura)
SEXO, EDAD, MUS, PES = ("female", "male"), ("young", "old"), ("minmuscle", "averagemuscle", "maxmuscle"), ("minweight", "averageweight", "maxweight")


def densa(nombre):
    A = np.zeros((N, 3), np.float32)
    t = formas.target(nombre)
    if t is None:
        print("no está", nombre)
        return A
    A[t[0]] += t[1].astype(np.float32)
    return A


def comprimir(clave, nombres, tol=2.0e-4):
    """Guarda muchas formas parecidas con pocas columnas (el error queda por debajo de «tol» metros)."""
    A = np.stack([densa(n) for n in nombres]).reshape(len(nombres), -1)
    U, S, W = np.linalg.svd(A, full_matrices=False)
    for r in range(1, len(S) + 1):
        E = np.abs(A - (U[:, :r] * S[:r]) @ W[:r])
        if E.max() < tol:
            break
    esc = np.abs(W[:r]).max(1) / 32767
    D[clave + "_w"] = np.round(W[:r] / esc[:, None]).astype(np.int16)
    D[clave + "_c"] = ((U[:, :r] * S[:r]) * esc[None]).astype(np.float32)
    B = D[clave + "_c"].astype(np.float64) @ D[clave + "_w"].astype(np.float64)
    INFO.setdefault("formas", {})[clave] = nombres
    print(clave, len(nombres), "formas ->", r, "columnas; error máx %.3f mm" % (np.abs(B - A).max() * 1000))


comprimir("raza", [f"macrodetails/{r}-{s}-{e}" for r in ("caucasian", "asian", "african") for s in SEXO for e in EDAD])
comprimir("talla", [f"macrodetails/universal-{s}-{e}-{m}-{p}" for s in SEXO for e in EDAD for m in MUS for p in PES])
comprimir("alto", [f"macrodetails/height/{s}-{e}-{m}-{p}-{h}" for s in SEXO for e in EDAD for m in MUS for p in PES for h in ("minheight", "maxheight")], 3e-4)
comprimir("ideal", [f"macrodetails/proportions/{s}-{e}-{m}-{p}-{h}" for s in SEXO for e in EDAD for m in MUS for p in PES for h in ("uncommonproportions", "idealproportions")], 3e-4)
comprimir("busto", [f"breast/female-{e}-{m}-{p}-{c}-{f}" for e in EDAD for m in MUS for p in PES for c in ("mincup", "averagecup", "maxcup")
                    for f in ("minfirmness", "averagefirmness", "maxfirmness") if (c, f) != ("averagecup", "averagefirmness")], 3e-4)

# ------------------------------------------------------------------ detalles (nariz, ojos, boca, cintura…) y gestos
FUERA = ("genitals", "pelvis", "asym", "measure")
NO = ("nipple", "breast-point", "navel", "foot-trans", "hand-trans")
cat = json.load(open(mh.MP + "targets/target.json"))
nom, ini, idx, val, esc = [], [0], [], [], []


def dispersa(partes, nombre):
    A = np.zeros((N, 3))
    for p in partes:
        A[p[0]] += p[1]
    k = np.where(np.abs(A).max(1) > 2e-5)[0]
    if not len(k):
        return
    e = np.abs(A[k]).max() / 32767
    nom.append(nombre); idx.append(k.astype(np.uint16)); val.append(np.round(A[k] / e).astype(np.int16)); esc.append(e)
    ini.append(ini[-1] + len(k))


for sec, cont in cat.items():
    if sec in FUERA:
        continue
    for c in cont.get("categories", []):
        if any(c["name"].startswith(x) for x in NO):
            continue
        o = c.get("opposites") or {}
        for signo, pref in (("-", "negative"), ("+", "positive")):
            ts = [o.get(f"{pref}-{l}") for l in ("left", "right", "unsided")]
            ts = [formas.target(f"{sec}/{t}") for t in ts if t]
            if any(t is not None for t in ts):
                dispersa([t for t in ts if t is not None], c["name"] + signo)
        if not any(o.values()):
            t = [formas.target(f"{sec}/{x}") for x in c["targets"]]
            dispersa([x for x in t if x is not None], c["name"] + "+")
D["det_ini"], D["det_i"], D["det_v"], D["det_e"] = np.array(ini, np.int32), np.concatenate(idx), np.concatenate(val), np.array(esc, np.float32)
INFO["detalles"] = nom
print("detalles:", len(nom), "puntos", ini[-1])
nom, ini, idx, val, esc = [], [0], [], [], []
for f in sorted(glob.glob(RAIZ + "fu/targets/faceunits/*.target")):
    dispersa([mh.leer_target(f)], os.path.basename(f)[:-7])
D["ges_ini"], D["ges_i"], D["ges_v"], D["ges_e"] = np.array(ini, np.int32), np.concatenate(idx), np.concatenate(val), np.array(esc, np.float32)
INFO["gestos"] = nom
print("gestos:", len(nom), "puntos", ini[-1])

# ------------------------------------------------------------------ huesos y pesos
rig = json.load(open(mh.MP + "rigs/standard/rig.game_engine.json"))
grupos = json.load(open(mh.MP + "mesh_metadata/basemesh_vertex_groups.json"))
orden, falta = [], list(rig)
while falta:  # primero los padres
    for k in list(falta):
        if not rig[k]["parent"] or rig[k]["parent"] in orden:
            orden.append(k); falta.remove(k)


def punta(e):
    return e["vertex_indices"] if e["strategy"] == "MEAN" else [i for a, b in grupos[e["cube_name"]] for i in range(a, b + 1)]


INFO["huesos"] = [[k, rig[k]["parent"], punta(rig[k]["head"]), punta(rig[k]["tail"]), rig[k]["roll"]] for k in orden]
pesos = json.load(open(mh.MP + "rigs/standard/weights.game_engine.json"))["weights"]
W = np.zeros((N, len(orden)), np.float32)
for j, k in enumerate(orden):
    for i, x in pesos.get(k, []):
        W[i, j] = x
top = np.argsort(-W, 1)[:, :6]
D["peso_h"] = top.astype(np.uint8)
D["peso_v"] = np.take_along_axis(W, top, 1).astype(np.float32)

# ------------------------------------------------------------------ piezas (ojos, ropa, pelo…)
Hh, Hm = formas.cuerpo(HO), formas.cuerpo(MU)
for H in (Hh, Hm):
    H[:, 2] -= H[19150:19158, 2].mean()


def islas(n, caras):
    e = np.array([(c[k], c[(k + 1) % len(c)]) for c in caras for k in range(len(c))])
    return connected_components(coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(n, n)), directed=False)


def normales(P, caras):
    nv = np.zeros_like(P)
    for c in caras:
        q = P[c]
        n = np.cross(q[1] - q[0], q[2] - q[0]) + (np.cross(q[2] - q[0], q[3] - q[0]) if len(c) > 3 else 0)
        nv[c] += n
    return nv / np.maximum(np.linalg.norm(nv, axis=1), 1e-12)[:, None]


def orillas(P, caras, paso=.008):
    """Puntos a lo largo de las orillas abiertas de la prenda (cuello, puños, basta)."""
    from collections import Counter
    c = Counter(tuple(sorted((f[k], f[(k + 1) % len(f)]))) for f in caras for k in range(len(f)))
    out = []
    for (a, b), n in c.items():
        if n == 1:
            k = max(1, int(np.linalg.norm(P[b] - P[a]) / paso))
            out += [P[a] + (P[b] - P[a]) * j / k for j in range(k + 1)]
    return np.array(out).reshape(-1, 3)


def muestras(P, caras, paso=.012):
    """Puntos repartidos por la tela con su normal (para saber qué piel queda debajo)."""
    pts, nor = [], []
    for c in caras:
        q = P[c]
        n = np.cross(q[1] - q[0], q[2] - q[0]); l = np.linalg.norm(n)
        if l < 1e-12:
            continue
        k = max(1, int(math.ceil(max(np.linalg.norm(q[1] - q[0]), np.linalg.norm(q[-1] - q[0])) / paso)))
        for a in range(k):
            for b in range(k):
                u, v = (a + .5) / k, (b + .5) / k
                if len(c) == 4:
                    p = q[0] * (1 - u) * (1 - v) + q[1] * u * (1 - v) + q[2] * u * v + q[3] * (1 - u) * v
                elif u + v <= 1:
                    p = q[0] * (1 - u - v) + q[1] * u + q[2] * v
                else:
                    continue
                pts.append(p); nor.append(n / l)
    return np.array(pts), np.array(nor)


def tapado(P, caras, H, margen, lejos=.045, autor=None):
    """Puntos del cuerpo que quedan por dentro de la pieza, frente a un pedazo de tela que está a más de «margen» de las orillas."""
    S, n = muestras(P, caras)
    B = orillas(P, caras)
    d, k = cKDTree(S).query(H[:13380], k=6)
    q = ((H[:13380, None] - S[k]) * n[k]).sum(-1)      # negativo = debajo de la tela
    dentro = (d[:, 0] < lejos) & (np.median(q, 1) < .002) & ((d[:, 0] < .006) | (np.abs(q[:, 0]) > .5 * d[:, 0]))
    if autor is not None:
        dentro |= autor & (d[:, 0] < .06)
    if len(B):
        dentro &= (cKDTree(B).query(S[k[:, 0]])[0] > margen) & (cKDTree(B).query(H[:13380])[0] > margen)
    return dentro


def pieza(ide, ruta, clase, sexo="mh", isla=None, tex=None, margen=.03, tapa=True, autor=True, corta=None, zona=None, **mas):
    r = mh.leer_mhclo(buscar(ruta))
    v, vt, caras, uvs, gr = mh.leer_obj(r["obj"])
    H = Hm if sexo == "m" else Hh
    P = mh.poner(r, H)
    k, l = islas(len(P), caras)
    tam = np.bincount(l)
    est = [(P[l == i, 2].min(), P[l == i, 2].max(), P[l == i, 2].mean(), tam[i], np.ptp(P[l == i, 0])) for i in range(k)]
    abajo = np.array([e[1] < 1.13 and e[2] < 1.04 and (e[3] > 300 or (e[1] < 1.0 and e[0] > .9 and ruta == "female_casualsuit02")) for e in est])
    usa = np.ones(k, bool) if isla is None else abajo if isla == "abajo" else ~abajo
    vz = np.zeros(k, int)
    if zona:
        for i in range(k):
            vz[i] = zona(est[i], P[l == i])
    sel = [j for j, c in enumerate(caras) if usa[l[c[0]]]]
    if corta is not None:                                  # corta la pierna del pantalón en una vuelta completa de la tela
        J = lambda n: H[punta({"strategy": "CUBE", "cube_name": n})].mean(0)
        largo = np.zeros(len(P))
        for lado, sg in (("l", 1), ("r", -1)):
            c_, r_ = J(f"joint-{lado}-upper-leg"), J(f"joint-{lado}-knee")
            e_ = (r_ - c_) / np.linalg.norm(r_ - c_) ** 2
            q_ = P[:, 0] * sg >= 0
            largo[q_] = ((P - c_) @ e_)[q_]
        si, ar = {j for j in sel if largo[caras[j]].max() < corta}, {}
        for j in sel:
            for q_ in range(len(caras[j])):
                ar.setdefault(tuple(sorted((caras[j][q_], caras[j][q_ - 1]))), []).append(j)
        for _ in range(4):                                 # empareja la basta: rellena los huecos de una sola cara
            veces = {}
            for v_ in ar.values():
                if len(v_) == 2 and (v_[0] in si) != (v_[1] in si):
                    f_ = v_[0] if v_[1] in si else v_[1]
                    veces[f_] = veces.get(f_, 0) + 1
            mas_ = {f_ for f_, n_ in veces.items() if n_ >= 2}
            if not mas_:
                break
            si |= mas_
        sel = [j for j in sel if j in si]
    quedan = sorted({i for j in sel for i in caras[j]})
    nuevo = np.full(len(P), -1); nuevo[quedan] = np.arange(len(quedan))
    cs = [[int(nuevo[i]) for i in caras[j]] for j in sel]
    us = [uvs[j] for j in sel]
    Pq = P[quedan]
    t_ = f"p/{ide}/"
    D[t_ + "i"] = r["i"][quedan].astype(np.uint16)
    D[t_ + "w"] = r["w"][quedan].astype(np.float32)
    o = r["off"][quedan]
    D[t_ + "o"] = np.stack([o[:, 0], -o[:, 2], o[:, 1]], 1).astype(np.float32)
    D[t_ + "n"] = np.array([len(c) for c in cs], np.uint8)
    D[t_ + "f"] = np.array([i for c in cs for i in c], np.uint16)
    uv = vt[np.array([max(i, 0) for u in us for i in u])]
    uv = uv - np.floor(uv.mean(0)) if (uv.min() < -.01 or uv.max() > 1.01) and np.ptp(uv, 0).max() <= 1.02 else uv
    D[t_ + "u"] = np.round(np.clip(uv, -1, 2) * 16384 + 16384).astype(np.uint16)
    if zona:
        D[t_ + "z"] = np.array([vz[l[caras[j][0]]] for j in sel], np.uint8)
    e = r["escala"]
    info = dict(clase=clase, sexo=sexo, tex=tex, escala=[list(e[x]) if x in e else None for x in ("x", "y", "z")], **mas)
    if tapa:
        q = np.zeros(13380, bool)
        a = np.zeros(N, bool); a[r["delete"]] = True
        for HH in ((Hh, Hm) if sexo == "mh" else (H,)):
            q |= tapado(mh.poner(r, HH)[quedan], cs, HH, margen, autor=a[:13380] if autor else None)
        D[t_ + "q"] = np.where(q)[0].astype(np.uint16)
    INFO.setdefault("piezas", {})[ide] = info
    RUTAS.append(f"{ide} {ruta}")
    print("%-18s %-34s v%6d c%6d  tapa %5d  z %.2f–%.2f %s" % (ide, ruta, len(quedan), len(cs), len(D.get(t_ + "q", [])), Pq[:, 2].min(), Pq[:, 2].max(),
          "uv %.2f..%.2f" % (uv.min(), uv.max()) if uv.min() < 0 or uv.max() > 1 else ""))
    return Pq, cs, us, vt


# ------------------------------------------------------------------ las piezas de la cara
pieza("ojos", "high-poly", "cara", tapa=False, tex="ojos")
pieza("dientes", "teeth_base", "cara", tapa=False, tex="dientes")
pieza("lengua", "tongue01", "cara", tapa=False, tex="lengua")
for k in range(1, 13):
    pieza(f"cejas{k:02d}", f"eyebrow{k:03d}", "cejas", tapa=False, tex=f"cejas{k:02d}")
for k in (1, 3):
    pieza(f"pestanas{k}", f"eyelashes0{k}", "pestanas", tapa=False, tex=f"pestanas{k}")

# ------------------------------------------------------------------ la ropa
traje = lambda e, P: 1 if e[3] in (766, 96) else 2 if e[3] == 675 else 0
esmo = lambda e, P: 3 if e[3] == 1021 else 1 if e[3] == 535 else 2 if e[3] in (222, 625, 349) else 0
medias = lambda e, P: 1 if e[1] > .2 and e[3] < 400 else 0
R = {
    # arriba
    "camiseta_h": ("male_casualsuit04", "arriba", dict(sexo="h", isla="arriba")),
    "camiseta_m": ("female_casualsuit02", "arriba", dict(sexo="m", isla="arriba")),
    "camiseta_ancha": ("male_casualsuit06", "arriba", dict(sexo="h", isla="arriba")),
    "manga_larga": ("male_casualsuit02", "arriba", dict(isla="arriba")),
    "camisa_h": ("male_casualsuit03", "arriba", dict(sexo="h", isla="arriba")),
    "camisa_m": ("female_elegantsuit01", "arriba", dict(sexo="m", isla="arriba")),
    "polo": ("namuhekam_male_polo_shirt", "arriba", {}),
    "chompa": ("toigo_fisherman_sweater", "arriba", {}),
    "casaca": ("male_casualsuit05", "arriba", dict(isla="arriba", zona=lambda e, P: 0 if e[3] > 1000 else 1)),
    "saco_h": ("toigo_male_suit_3", "arriba", dict(sexo="h", isla="arriba", zona=traje)),
    "saco_m": ("toigo_female_suit_2", "arriba", dict(sexo="m", isla="arriba", zona=traje)),
    "top": ("female_sportsuit01", "arriba", dict(sexo="m", isla="arriba")),
    "tirantes": ("toigo_camisole_top", "arriba", {}),
    "corse": ("toigo_bodice-style_top", "arriba", dict(sexo="m")),
    "halter": ("toigo_turtleneck_halter_top", "arriba", dict(sexo="m")),
    # abajo
    "jean_h": ("male_casualsuit04", "abajo", dict(sexo="h", isla="abajo")),
    "jean_m": ("female_casualsuit01", "abajo", dict(sexo="m", isla="abajo")),
    "bermuda": ("male_casualsuit04", "abajo", dict(sexo="h", isla="abajo", corta=.93)),
    "pantalon_h": ("toigo_male_suit_3", "abajo", dict(sexo="h", isla="abajo")),
    "pantalon_m": ("toigo_female_suit_2", "abajo", dict(sexo="m", isla="abajo")),
    "cargo": ("cortu_cargo_pants", "abajo", {}),
    "buzo": ("toigo_wool_pants", "abajo", {}),
    "leggings": ("female_sportsuit01", "abajo", dict(sexo="m", isla="abajo")),
    "short": ("female_casualsuit02", "abajo", dict(sexo="m", isla="abajo")),
    "falda": ("female_elegantsuit01", "abajo", dict(sexo="m", isla="abajo", falda=True)),
    "falda_vuelo": ("toigo_skirt_with_lace_ruffle", "abajo", dict(sexo="m", falda=True)),
    "falda_larga": ("toigo_long_full_skirt", "abajo", dict(sexo="m", falda=True)),
    "minifalda": ("toigo_tiered_mini_skirt", "abajo", dict(sexo="m", falda=True)),
    # de cuerpo entero
    "vestido": ("toigo_shift_dress", "entero", dict(sexo="m", falda=True)),
    "vestido_manga": ("wdg_mycenaean_tunic", "entero", dict(sexo="m", falda=True)),
    "vestido_vuelo": ("toigo_camisole_dress_with_full_skirt", "entero", dict(sexo="m", falda=True)),
    "vestido_corto": ("toigo_bodice_dress_with_lace_ruffle_skirt", "entero", dict(sexo="m", falda=True)),
    "vestido_ajustado": ("toigo_cut_out_dress", "entero", dict(sexo="m", falda=True)),
    "vestido_largo": ("toigo_halter_dress_midi", "entero", dict(sexo="m", falda=True)),
    "vestido_gala": ("toigo_halter_dress_with_fluted_skirt", "entero", dict(sexo="m", falda=True)),
    "bata": ("mindfront_kimono", "entero", dict(falda=True)),
    "overol": ("male_worksuit01", "entero", dict(zona=lambda e, P: 0 if e[3] > 2000 else 1 if e[3] > 500 else 2)),
    "esmoquin": ("toigo_suit_with_dinner_jacket", "entero", dict(sexo="h", zona=esmo)),
    # calzado
    "zapatos": ("shoes01", "calzado", dict(margen=.012, zona=medias)),
    "zapatos_finos": ("shoes03", "calzado", dict(margen=.012, zona=medias)),
    "zapatillas": ("shoes05", "calzado", dict(margen=.012, zona=medias)),
    "botines_m": ("toigo_ankle_boots_female", "calzado", dict(sexo="m", margen=.012)),
    "botines_h": ("toigo_ankle_boots_male", "calzado", dict(sexo="h", margen=.012)),
    "balerinas": ("toigo_ballet_flats", "calzado", dict(sexo="m", margen=.004)),
    "botas": ("culturalibre_hero_boots_2", "calzado", dict(margen=.012)),
    "sandalias": ("cortu_t-bar", "calzado", dict(sexo="m", margen=.004)),
    # cabeza
    "lentes": ("spamrakuen_tbm_glasses_frames_01", "lentes", dict(tapa=False)),
    "lentes_finos": ("kwnet_at_optical_glasses", "lentes", dict(tapa=False)),
    "lentes_sol": ("frankyaye_glasses_library_male", "lentes", dict(tapa=False)),
    "sombrero": ("fedora01", "gorro", dict(tapa=False)),
    "boina": ("jujube_newsboy_cap", "gorro", dict(tapa=False)),
    "gorra": ("toigo_maga_hat", "gorro", dict(tapa=False)),
}


def aberturas(ide):
    """Las caras del cuerpo que se ven por los huecos de los costados de un vestido, para poder cerrarlos con tela."""
    Pq, cs, us, vt = FORMA[ide]
    from collections import Counter
    e = [x for x, n in Counter(tuple(sorted((c[k], c[(k + 1) % len(c)]))) for c in cs for k in range(len(c))).items() if n == 1]
    k, l = connected_components(coo_matrix((np.ones(len(e)), np.array(e).T), shape=(len(Pq), len(Pq))), directed=False)
    fuera, donde = [], 0
    cuerpo_ = D["caras"].astype(int)
    c = Hm[cuerpo_].mean(1)
    for i in range(k):
        q = Pq[l == i]
        if len(q) < 6 or np.abs(q[:, 0]).min() < .03 or np.ptp(q[:, 2]) > .35 or not .95 < q[:, 2].mean() < 1.25 or np.abs(q[:, 0]).max() > .24:
            continue
        lo, hi = q.min(0) - .02, q.max(0) + .02
        print("   abertura", ide, "en", q.mean(0).round(2), "puntos", len(q))
        fuera += list(np.where(((c > lo) & (c < hi)).all(1))[0])
        v = int(np.where(l == i)[0][0])
        donde = next(j for j, x in enumerate(D[f"p/{ide}/f"]) if x == v)
    D[f"p/{ide}/r"] = np.array(sorted(set(fuera)), np.uint16)
    INFO["piezas"][ide]["donde"] = donde


FORMA = {}
for ide, (ruta, clase, mas) in R.items():
    mas = dict(mas)
    if mas.get("falda"):
        mas["autor"] = True
    FORMA[ide] = pieza(ide, ruta, clase, tex=mas.pop("tex", ruta), **mas)

aberturas("vestido_ajustado")

PELO = {
    # clave: (archivo, de quién suele ser)
    "corto": "short02", "corto_moderno": "culturalibre_hair_02", "corto_rizado": "short01", "peinado_atras": "short04", "de_lado": "short03",
    "afro": "afro01", "despeinado": "cortu_short_messy_hair", "largo": "long01", "largo_lacio": "culturalibre_hair_01", "largo_natural": "sonntag78_junglebook_hair",
    "rizado_largo": "cortu_strawberry_cloud_hair", "cola": "ponytail01", "trenza": "braid01", "dos_trenzas": "elvs_double_mh_braid", "mono": "rehmanpolanski_hair_bun_brown",
    "melena": "toigo_curled_under_bob", "melena_cerquillo": "toigo_blunt_bob_with_bangs", "bob": "bob01", "bob_largo": "toigo_inverted_bob",
    "lacio_cerquillo": "cortu_straight_bangs",
}
for ide, ruta in PELO.items():
    pieza("pelo_" + ide, ruta, "pelo", tapa=False, tex="pelo_" + ide)
for ide, ruta in (("barba", "grinsegold_beard_sigmund_wip"), ("barba_larga", "rehmanpolanski_beard_viking"), ("bigote", "rehmanpolanski_moustache_viking")):
    pieza(ide, ruta, "barba", tapa=False, tex=ide)

open(os.path.join(SAL, "rutas.txt"), "w").write("\n".join(RUTAS))
np.savez_compressed(os.path.join(SAL, "gente.npz"), **D)
json.dump(INFO, open(os.path.join(SAL, "gente.json"), "w"), ensure_ascii=False, separators=(",", ":"))
print("gente.npz", os.path.getsize(os.path.join(SAL, "gente.npz")) // 1024, "KB; gente.json", os.path.getsize(os.path.join(SAL, "gente.json")) // 1024, "KB")
