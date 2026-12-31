"""Segunda parte de preparar_gente.py: las imágenes (piel, ojos, pelo, telas), más chicas y listas para pintarlas del color que se pida."""
import glob, json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from PIL import Image, ImageFilter
from scipy.ndimage import gaussian_filter, maximum_filter, uniform_filter
from scipy.spatial import cKDTree
import mh, formas
Image.MAX_IMAGE_PIXELS = None
SAL = sys.argv[1] if len(sys.argv) > 1 else "sal"
RAIZ = mh.RAIZ
INFO = json.load(open(os.path.join(SAL, "gente.json")))
D = np.load(os.path.join(SAL, "gente.npz"))


def ruta(n, que="diffuseTexture"):
    f = glob.glob(f"{RAIZ}**/{n}.mhclo", recursive=True)[0]
    m = mh.mhmat(mh.leer_mhclo(f).get("mat"))
    p = os.path.join(os.path.dirname(f), m.get(que, "nada"))
    return p if os.path.exists(p) else None


def abrir(p, lado, modo="RGB"):
    a = Image.open(p)
    if a.mode == "P" or (modo == "RGBA" and a.mode != "RGBA"):
        a = a.convert("RGBA")
    a = a.convert(modo)
    if modo == "RGBA":  # el color de lo transparente no debe ensuciar los bordes
        x = np.asarray(a, np.float32) / 255
        pre = Image.fromarray(np.round(np.concatenate([x[..., :3] * x[..., 3:], x[..., 3:]], -1) * 255).astype(np.uint8), "RGBA").resize((lado, lado), Image.LANCZOS)
        y = np.asarray(pre, np.float32) / 255
        c = np.where(y[..., 3:] > .02, y[..., :3] / np.maximum(y[..., 3:], .02), 0)
        # rellena lo vacío con el color de al lado
        w = y[..., 3:].copy(); acc = c * w
        for r in (2, 6, 18, 50):
            b = np.stack([uniform_filter(acc[..., k], 2 * r + 1) for k in range(3)], -1)
            bw = uniform_filter(w[..., 0], 2 * r + 1)[..., None]
            f = w < .02
            acc = np.where(f, b, acc); w = np.where(f, bw, w)
        c = np.clip(acc / np.maximum(w, 1e-4), 0, 1)
        return np.concatenate([c, y[..., 3:]], -1)
    return np.asarray(a.resize((lado, lado), Image.LANCZOS), np.float32) / 255


def lum(a):
    return a[..., :3] @ np.array([.3, .59, .11], np.float32)


def guardar(nombre, a, q=84):
    a = np.clip(np.round(a * 255), 0, 255).astype(np.uint8)
    p = os.path.join(SAL, nombre)
    Image.fromarray(a).save(p, quality=q, optimize=True) if nombre.endswith("jpg") else Image.fromarray(a).save(p, optimize=True)
    return os.path.getsize(p)


for f in glob.glob(SAL + "/*.jpg") + glob.glob(SAL + "/*.png"):
    os.remove(f)
total = {}


def anota(clase, n):
    total[clase] = total.get(clase, 0) + n


# ------------------------------------------------------------------ zonas de la cara y la cabeza, pintadas sobre la piel
UV, CU, CF = D["uv"], D["caras_uv"].astype(int), D["caras"].astype(int)


def a_imagen(valor, lado=512, borde=3):
    """Lleva un valor por punto del cuerpo a una imagen con el mapa de la piel."""
    im = np.zeros((lado, lado), np.float32); pes = np.zeros((lado, lado), np.float32)
    k = np.where(valor[CF].max(1) > 0)[0]
    for i in k:
        p = UV[CU[i]] * lado; v = valor[CF[i]]
        n = int(np.ceil(np.ptp(p, 0).max() * 1.6)) + 2
        s, t = np.meshgrid((np.arange(n) + .5) / n, (np.arange(n) + .5) / n)
        w = np.stack([(1 - s) * (1 - t), s * (1 - t), s * t, (1 - s) * t], -1).reshape(-1, 4)
        q = w @ p; x = np.clip(q[:, 0].astype(int), 0, lado - 1); y = np.clip(lado - 1 - q[:, 1].astype(int), 0, lado - 1)
        np.maximum.at(im, (y, x), w @ v)
    for _ in range(borde):  # un borde de más para que no se note la costura
        g = maximum_filter(im, 3)
        im = np.where(im > 0, im, g)
    return gaussian_filter(im, 1.2)


b_ = {"asian": 0., "caucasian": 1., "african": 0.}
HO = dict(gender=1., age=.5, muscle=.55, weight=.5, proportions=.6, height=.5, cupsize=.5, firmness=.5, race=b_)
H = formas.cuerpo(HO); H[:, 2] -= H[19150:19158, 2].mean(); B = H[:13380]


def pos(ide):
    r = {"i": D[f"p/{ide}/i"].astype(int), "w": D[f"p/{ide}/w"], "o": D[f"p/{ide}/o"]}
    e = INFO["piezas"][ide]["escala"]
    s = [abs(H[x[0], c] - H[x[1], c]) / x[2] if x else .1 for x, c in zip(e, (0, 2, 1))]
    return (H[r["i"]] * r["w"][..., None]).sum(1) + r["o"] * np.array([s[0], s[2], s[1]])


cab = B[:, 2] > 1.48
suave = lambda x, a, b: np.clip((x - a) / (b - a), 0, 1) ** 2 * (3 - 2 * np.clip((x - a) / (b - a), 0, 1))
# cuero cabelludo: la piel que queda bajo un pelo corto
P = pos("pelo_corto_moderno")
d = cKDTree(P).query(B)[0]
ojo = H[14598:14742].mean(0)                                             # entre los dos ojos
cuero = np.where(cab, 1 - suave(d, .009, .02), 0)
cuero *= suave(B[:, 2], ojo[2] - .055, ojo[2] - .02) * np.where((B[:, 1] < -.055) & (B[:, 2] < ojo[2] + .045), 0, 1)
P = pos("barba"); d = cKDTree(P).query(B)[0]
barba = np.where(cab, 1 - suave(d, .006, .014), 0)
A = lambda n: np.asarray(Image.open(mh.MP + f"textures/mpfb_{n}.jpg").convert("L").resize((512, 512), Image.LANCZOS), np.float32) / 255
labios, parp = A("lips"), A("eyelids")
b_im = a_imagen(barba); lab_g = gaussian_filter(labios, 1.5)
b_im = b_im * (1 - np.clip(lab_g * 1.6, 0, 1))
# bigote y mentón (candado): lo cercano a la boca
boca = np.array([0, B[cab][:, 1].min() + .02, 0]); lz = B[cab & (np.abs(B[:, 0]) < .004) & (B[:, 1] < -.1)]
uvl = np.argwhere(labios > .5).mean(0) / 512
cu = UV[CU]; cen = cu.mean(1); cl = np.argsort(np.linalg.norm(cen - np.array([uvl[1], 1 - uvl[0]]), axis=1))[:60]
LAB = B[CF[cl].ravel()].mean(0)
print("boca en", LAB.round(3), "ojos en", ojo.round(3))
dx, dz = np.abs(B[:, 0]), B[:, 2] - LAB[2]
bigote = np.where(cab & (B[:, 1] < LAB[1] + .03), (1 - suave(dx, .024, .036)) * suave(dz, .004, .009) * (1 - suave(dz, .014, .021)), 0)
candado = np.where(cab & (B[:, 1] < LAB[1] + .045), (1 - suave(dx, .026, .038)) * (1 - suave(dz, .014, .021)) * suave(dz, -.075, -.055), 0)
big_im, can_im = a_imagen(bigote) * (1 - np.clip(lab_g * 1.6, 0, 1)), a_imagen(candado) * (1 - np.clip(lab_g * 1.6, 0, 1))
mej = np.where(cab & (B[:, 1] < -.05), np.exp(-(((dx - .043) / .017) ** 2 + ((B[:, 2] - (ojo[2] * .5 + LAB[2] * .5)) / .016) ** 2)), 0)
sombra = np.where(cab & (B[:, 1] < -.06), np.exp(-(((dx - .034) / .02) ** 2 + ((B[:, 2] - ojo[2] - .008) / .009) ** 2)), 0)
anota("máscaras", guardar("cara_a.png", np.stack([np.clip(labios, 0, 1), np.clip(np.maximum(parp, a_imagen(sombra)), 0, 1), a_imagen(mej)], -1)))
anota("máscaras", guardar("cara_b.png", np.stack([a_imagen(cuero), b_im, np.maximum(big_im, 0)], -1)))
# ropa interior pintada: que nadie quede desnudo si se le mueve o se le quita la ropa
HM = formas.cuerpo(dict(HO, gender=0.)); HM[:, 2] -= HM[19150:19158, 2].mean(); BM = HM[:13380]
cad = H[13846:13854].mean(0)                               # la articulación de la cadera
interior = np.where((np.abs(B[:, 0]) < .27) & (B[:, 2] > cad[2] - .125 + np.maximum(0, np.abs(B[:, 0]) - .03) * .75) & (B[:, 2] < cad[2] + .02), 1.0, 0)
au = np.argwhere(A("aureolae") > .5); med = cu.mean(1)
pz = BM[CF[[int(np.argmin(np.linalg.norm(med - np.array([x / 512, 1 - y / 512]), axis=1))) for y, x in au[::7]]].ravel()]
pz = pz[pz[:, 0] > 0].mean(0); print("busto en", pz.round(3))
sosten = np.where((BM[:, 1] < pz[1] + .045) & (np.hypot(np.abs(BM[:, 0]) - pz[0], BM[:, 2] - pz[2] + .008) < .037), 1.0, 0)
anota("máscaras", guardar("cara_c.png", np.stack([can_im, a_imagen(interior), a_imagen(sosten)], -1)))

# ------------------------------------------------------------------ pieles
torso = np.zeros((512, 512), bool); torso[60:250, 130:260] = True      # pecho y barriga, para medir el tono
PIEL = {}
for f in sorted(glob.glob(RAIZ + "sys/skins/*/*.png")):
    n = os.path.basename(os.path.dirname(f))
    if "special" in n or "toon" in n:
        continue
    e, r, s = n.split("_")
    k = "piel_" + e[0] + "_" + {"caucasian": "c", "asian": "s", "african": "n"}[r] + "_" + ("m" if s.startswith("female") else "h") + ("2" if s.endswith("2") else "")
    a = abrir(f, 2048)
    anota("piel", guardar(k + ".jpg", a, 86))
    m = a[::4, ::4][torso]
    PIEL[k] = [round(float(x), 4) for x in np.median(m, 0)]
INFO["pieles"] = PIEL
print(PIEL)

# ------------------------------------------------------------------ ojos, dientes, lengua, cejas, pestañas
E = RAIZ + "sys/eyes/materials/"
az, ma, gr = (abrir(E + x, 512, "RGBA") for x in ("blue_eye.png", "brown_eye.png", "grey_eye.png"))
iris = np.abs(az[..., :3] - ma[..., :3]).max(-1)
iris = np.clip(gaussian_filter(np.clip(iris * 6 - .25, 0, 1), 1.0), 0, 1)
anota("ojos", guardar("ojos.png", gr)); anota("ojos", guardar("ojos_iris.png", iris))
INFO["iris"] = round(float((lum(gr) * iris).sum() / iris.sum()), 4)
for k, r_ in (("dientes", "teeth_base"), ("lengua", "tongue01")):
    anota("ojos", guardar(k + ".jpg", abrir(ruta(r_), 512 if k == "dientes" else 256)))


def gris_alfa(nombre, origen, lado, q=82):
    """Pelo, cejas y pestañas: a la izquierda el brillo de cada mechón y a la derecha la transparencia."""
    a = abrir(origen, lado, "RGBA")
    l = lum(a); w = a[..., 3]
    m = float((l * w).sum() / max(w.sum(), 1e-6))
    x = l / max(m, .02) * .36
    x = np.where(x > .65, .65 + .35 * np.tanh((x - .65) / .35), x)
    return guardar(nombre + ".jpg", np.concatenate([x, w], 1), q)


for k, p in INFO["piezas"].items():
    if p["clase"] in ("cejas", "pestanas", "pelo", "barba"):
        r_ = {"cejas": "eyebrow%03d" % int(k[5:] or 0) if k.startswith("cejas") else "", "pestanas": "eyelashes0" + k[-1]}.get(p["clase"]) or None
        if r_ is None:
            r_ = [x for x in (l.split() for l in open(os.path.join(SAL, "rutas.txt"))) if x[0] == k][0][1]
        anota(p["clase"], gris_alfa(k, ruta(r_), 512 if p["clase"] in ("cejas", "pestanas") else 1024))
# ------------------------------------------------------------------ telas
#   t: la tela como viene · s: solo sus sombras y arrugas (para pintarla de cualquier color) · m: qué parte se puede pintar
#   a: transparencia (encaje, lunas de lentes) · z: zonas (saco, camisa, corbata…)
TELAS = {
    "male_casualsuit04": "t sn", "female_casualsuit02": "t sn", "male_casualsuit06": "sn", "male_casualsuit02": "sn", "male_casualsuit03": "t sn",
    "female_elegantsuit01": "t sn", "male_casualsuit05": "t sn z", "female_casualsuit01": "t", "female_sportsuit01": "sn",
    "namuhekam_male_polo_shirt": "sl", "toigo_fisherman_sweater": "sl", "toigo_camisole_top": "t", "toigo_bodice-style_top": "sn",
    "toigo_male_suit_3": "sn z", "toigo_female_suit_2": "sn z", "toigo_suit_with_dinner_jacket": "sn z", "cortu_cargo_pants": "sl", "toigo_wool_pants": "sl",
    "toigo_skirt_with_lace_ruffle": "t", "toigo_long_full_skirt": "t", "toigo_shift_dress": "sl", "toigo_camisole_dress_with_full_skirt": "t",
    "toigo_bodice_dress_with_lace_ruffle_skirt": "t a", "toigo_cut_out_dress": "t", "toigo_halter_dress_midi": "sl", "toigo_halter_dress_with_fluted_skirt": "t",
    "wdg_mycenaean_tunic": "sl", "mindfront_kimono": "sn", "male_worksuit01": "t sn z", "shoes01": "t sl z", "shoes03": "t", "shoes05": "t sl z",
    "toigo_ankle_boots_female": "t sl m", "toigo_ankle_boots_male": "t sl m", "toigo_ballet_flats": "t sl m", "cortu_t-bar": "sl",
    "kwnet_at_optical_glasses": "t a", "frankyaye_glasses_library_male": "t a", "fedora01": "t sl",
}
CORTO = {}


def sombra_normal(n, lado=1024):
    """Arrugas y costuras, sacadas del relieve de la tela y de sus sombras de rincón."""
    s_ = np.ones((lado, lado), np.float32)
    if ruta(n, "aomapTexture"):
        s_ *= np.clip(abrir(ruta(n, "aomapTexture"), lado, "L"), .05, 1) ** .75
    if ruta(n, "normalmapTexture"):
        x = abrir(ruta(n, "normalmapTexture"), lado) * 2 - 1
        x /= np.maximum(np.linalg.norm(x, axis=-1), .2)[..., None]
        l = x @ np.array([.22, .55, .8], np.float32)
        s_ *= np.clip(1 + 1.1 * (l - .8), .35, 1.5)
    return s_


def usada(n, lado=1024):
    """Qué parte de la imagen usa la prenda, y a qué zona pertenece cada pedazo."""
    z = np.full((lado, lado), 255, np.uint8)
    for k, p in INFO["piezas"].items():
        if p["tex"] != n:
            continue
        c, f, u = D[f"p/{k}/n"].astype(int), D[f"p/{k}/f"], (D[f"p/{k}/u"].astype(np.float32) - 16384) / 16384
        zo = D[f"p/{k}/z"] if f"p/{k}/z" in D else np.zeros(len(c), int)
        fin = np.cumsum(c)
        for e, g, zz in zip(fin - c, c, zo):
            q = (u[e:e + g] % 1.0001) * lado
            if np.ptp(q, 0).max() > lado * .6:
                continue
            m = int(np.ceil(np.ptp(q, 0).max() * 1.5)) + 2
            a, b = np.meshgrid((np.arange(m) + .5) / m, (np.arange(m) + .5) / m)
            if g == 4:
                w = np.stack([(1 - a) * (1 - b), a * (1 - b), a * b, (1 - a) * b], -1).reshape(-1, 4)
            else:
                k3 = a + b <= 1
                w = np.stack([1 - a - b, a, b], -1)[k3]; q = q[:3]
            t = w @ q
            z[np.clip(lado - 1 - t[:, 1].astype(int), 0, lado - 1), np.clip(t[:, 0].astype(int), 0, lado - 1)] = zz
    return z


def engordar(z, n=6):
    for _ in range(n):
        g = np.where(z == 255, 0, z + 1)
        z = np.where(z == 255, np.where(maximum_filter(g, 3) > 0, maximum_filter(g, 3) - 1, 255), z).astype(np.uint8)
    return z


for n, que in TELAS.items():
    c = n.replace("toigo_", "").replace("casualsuit", "c").replace("elegantsuit", "e")[:22]
    CORTO[n] = {"n": c}
    q = que.split()
    z = usada(n); us = z != 255
    d = abrir(ruta(n), 1024, "RGBA")
    CORTO[n]["l"] = round(float(np.median(lum(d)[us])) if us.any() else .5, 3)
    if "t" in q:
        t = d[..., :3].copy()
        if ruta(n, "aomapTexture"):
            t *= (np.clip(abrir(ruta(n, "aomapTexture"), 1024, "L"), .05, 1) ** .6)[..., None]
        anota("telas", guardar(c + "_t.jpg", t, 84)); CORTO[n]["t"] = 1
    if "sn" in q or "sl" in q:
        if "sn" in q:
            s_ = sombra_normal(n)
        else:
            l = lum(d); ref = float(np.median(l[us])) if us.any() else .5
            s_ = np.clip(l / max(ref, .03), 0, 2.2) if ref > .12 else np.clip(1 + (l - ref) / max(ref, .05) * .5, .3, 2)
        med = float(np.median(s_[us])) if us.any() else 1
        anota("telas", guardar(c + "_s.jpg", np.clip(s_ / med * .5, 0, 1), 82)); CORTO[n]["s"] = 1
    if "a" in q:
        anota("telas", guardar(c + "_a.jpg", d[..., 3], 85)); CORTO[n]["a"] = 1
    if "m" in q:
        rgb = d[..., :3]; med = np.median(rgb[us], 0)
        m = 1 - np.clip((np.abs(rgb - med).max(-1) - .10) / .08, 0, 1)
        anota("telas", guardar(c + "_m.png", m)); CORTO[n]["m"] = 1
    if "z" in q:
        p = os.path.join(SAL, c + "_z.png"); Image.fromarray(engordar(z)).save(p, optimize=True); anota("telas", os.path.getsize(p)); CORTO[n]["z"] = 1
INFO["telas"] = CORTO
json.dump(INFO, open(os.path.join(SAL, "gente.json"), "w"), ensure_ascii=False, separators=(",", ":"))
print({k: str(v // 1024) + " KB" for k, v in total.items()})
