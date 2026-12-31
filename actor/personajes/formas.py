"""Mezcla las formas de MakeHuman igual que MPFB (solo adultos) para probar aquí."""
import json, os
import numpy as np
import mh
M = json.load(open(mh.MP + "targets/macrodetails/macro.json"))["macrotargets"]
T = mh.MP + "targets/"
_c = {}


def target(n):
    if n not in _c:
        p = T + n + ".target.gz"
        _c[n] = mh.leer_target(p) if os.path.exists(p) else None
    return _c[n]


def partes(nombre, v):
    out = []
    for p in M[nombre]["parts"]:
        if p["lowest"] < v < p["highest"]:
            a = round((v - p["lowest"]) / (p["highest"] - p["lowest"]), 4)
            out += [(p["low"], round(1 - a, 4))] if p["low"] else []
            out += [(p["high"], a)] if p["high"] else []
    return out


def lista(m, corte=.01):
    c = {k: partes(k, m[k]) for k in ("gender", "age", "muscle", "weight", "proportions", "height", "cupsize", "firmness")}
    out = []
    for r, x in m["race"].items():
        if x > 1e-4:
            out += [(f"macrodetails/{r}-{g}-{a}", x * gw * aw) for a, aw in c["age"] for g, gw in c["gender"]]
    for g, gw in c["gender"]:
        for a, aw in c["age"]:
            for mu, mw in c["muscle"]:
                for w, ww in c["weight"]:
                    b = gw * aw * mw * ww
                    out.append((f"macrodetails/universal-{g}-{a}-{mu}-{w}", b))
                    out += [(f"macrodetails/height/{g}-{a}-{mu}-{w}-{h}", b * hw) for h, hw in c["height"]]
                    out += [(f"macrodetails/proportions/{g}-{a}-{mu}-{w}-{p}", b * pw) for p, pw in c["proportions"]]
                    if g == "female":
                        out += [(f"breast/{g}-{a}-{mu}-{w}-{cu}-{f}", aw * mw * ww * cw * fw) for cu, cw in c["cupsize"] for f, fw in c["firmness"]
                                if (cu, f) != ("averagecup", "averagefirmness")]
    return [(n, w) for n, w in out if w > corte]


def cuerpo(m, detalles=()):
    H = BASE.copy()
    for n, w in list(lista(m)) + list(detalles):
        t = target(n)
        if t is None:
            print("  falta", n); continue
        H[t[0]] += t[1] * w
    return H


BASE = mh.base()[0]
