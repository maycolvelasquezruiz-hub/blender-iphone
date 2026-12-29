"""Hace a los personajes del Modo Actor (Damián y Sondra) y los guarda en personajes.blend.

Se corre en una computadora con Blender 5.3 como módulo (bpy), el complemento MPFB 2.0.18 y sus paquetes
gratis (CC0): «MakeHuman system assets» y «Faceunits 01». No va dentro del iPhone: allá solo va el .blend.

Uso: BLENDER_USER_RESOURCES=<carpeta con MPFB> python hacer_personajes.py <carpeta de datos MPFB> <salida.blend>
"""
import importlib
import math
import os
import sys

import bpy  # primero bpy: bmesh sale de él
import bmesh
import numpy as np

DATOS, SALIDA = sys.argv[-2].rstrip("/") + "/", sys.argv[-1]
bpy.ops.wm.read_userpref()
S = importlib.import_module("bl_ext.user_default.mpfb.services")
H, T, F, O = S.HumanService, S.TargetService, S.FaceService, S.ObjectService
CARA = importlib.import_module("bl_ext.user_default.mpfb.services.faceservice").ARKIT_FACEUNITS
for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)


# ------------------------------------------------------------------ texturas
def pixeles(ruta, lado):
    img = bpy.data.images.load(ruta, check_existing=False)
    if img.size[0] > lado:
        img.scale(lado, lado)
    a = np.empty(lado * lado * 4 if img.size[0] == lado else img.size[0] * img.size[1] * 4, np.float32)
    n = img.size[0]
    img.pixels.foreach_get(a)
    bpy.data.images.remove(img)
    return a.reshape(n, n, 4)  # la fila 0 es la de abajo


def guardar(nombre, a, alfa=False):
    n = a.shape[0]
    img = bpy.data.images.new(nombre, n, n, alpha=alfa)
    img.pixels.foreach_set(a.astype(np.float32).ravel())
    ruta = os.path.join(os.path.dirname(SALIDA), "_tex_" + nombre + (".png" if alfa else ".jpg"))
    img.file_format = "PNG" if alfa else "JPEG"
    img.save(filepath=ruta, quality=90)
    bpy.data.images.remove(img)
    img = bpy.data.images.load(ruta)
    img.name = nombre
    img.pack()
    os.remove(ruta)
    return img


def difuminar(m, r):
    for eje in (0, 1):
        k = np.ones(2 * r + 1) / (2 * r + 1)
        m = np.apply_along_axis(lambda v: np.convolve(v, k, mode="same"), eje, m)
    return m


def tela_damian(ob):
    """Camiseta negra lisa y jean gastado, sin letras ni logos."""
    d = DATOS + "clothes/male_casualsuit06/male_casualsuit06_"
    a, ao = pixeles(d + "diffuse.png", 1024), pixeles(d + "ao.png", 1024)
    fila = np.arange(1024)[:, None]
    jean = ((a[..., 2] - a[..., 0]) > .06) & (fila < 1024 * .60)
    jean = difuminar(jean.astype(np.float32), 2)[..., None]
    sombra = .55 + .45 * ao[..., :1]
    camiseta = np.array([.028, .028, .032])[None, None] * sombra
    a[..., :3] = a[..., :3] * jean * .86 * sombra + camiseta * (1 - jean)
    a[..., 3] = 1
    return guardar("Damian_ropa", a)


def pieza_baja(ob, lado):
    """Máscara (en la textura) de la pieza de tela que queda más abajo: en el traje de Sondra, la falda."""
    m = ob.data
    padre = list(range(len(m.vertices)))

    def raiz(i):
        while padre[i] != i:
            padre[i] = padre[padre[i]]
            i = padre[i]
        return i
    for e in m.edges:
        padre[raiz(e.vertices[0])] = raiz(e.vertices[1])
    uv = np.empty(len(m.loops) * 2, np.float32)
    m.uv_layers.active.data.foreach_get("uv", uv)
    uv = uv.reshape(-1, 2) * lado
    m.calc_loop_triangles()
    tri, z = {}, {}
    for t in m.loop_triangles:
        r = raiz(t.vertices[0])
        tri.setdefault(r, []).append(uv[list(t.loops)])
        z.setdefault(r, []).append(m.vertices[t.vertices[0]].co.z)
    out = np.zeros((lado, lado), np.float32)
    grandes = [r for r in tri if len(tri[r]) > 60]
    for a, b, c in tri[min(grandes, key=lambda r: np.mean(z[r]))]:
        x0, y0 = np.maximum(np.floor(np.minimum(np.minimum(a, b), c)).astype(int) - 1, 0)
        x1, y1 = np.minimum(np.ceil(np.maximum(np.maximum(a, b), c)).astype(int) + 2, lado)
        gx, gy = np.meshgrid(np.arange(x0, x1) + .5, np.arange(y0, y1) + .5)
        d = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
        if abs(d) < 1e-6:
            continue
        u = ((gx - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (gy - a[1])) / d
        v = ((b[0] - a[0]) * (gy - a[1]) - (gx - a[0]) * (b[1] - a[1])) / d
        out[y0:y1, x0:x1] = np.maximum(out[y0:y1, x0:x1], (u >= -.08) & (v >= -.08) & (u + v <= 1.08))
    return (difuminar(out, 3) > .02).astype(np.float32)  # un borde de más, para que no asome otro color


def tela_sondra(ob):
    """Blusa crema lisa y falda negra, sin rayas ni logos."""
    ao = pixeles(DATOS + "clothes/female_elegantsuit01/female_elegantsuit01_ao.png", 1024)
    falda = pieza_baja(ob, 1024)[..., None]
    sombra = .60 + .40 * ao[..., :1]
    a = np.ones((1024, 1024, 4), np.float32)
    a[..., :3] = (np.array([.035, .035, .042]) * falda + np.array([.80, .74, .65]) * (1 - falda)) * sombra
    return guardar("Sondra_ropa", a)


def material(nombre, img=None, color=(.8, .8, .8, 1), rugo=.6, alfa=False, normal=None):
    m = bpy.data.materials.new(nombre)
    m.use_nodes = True
    t = m.node_tree
    p = t.nodes["Principled BSDF"]
    p.inputs["Roughness"].default_value = rugo
    p.inputs["Specular IOR Level"].default_value = .35
    p.inputs["Base Color"].default_value = color
    m.diffuse_color = color
    if img:
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = img
        t.links.new(n.outputs["Color"], p.inputs["Base Color"])
        if alfa:
            t.links.new(n.outputs["Alpha"], p.inputs["Alpha"])
            m.surface_render_method = "DITHERED"
        t.nodes.active = n
    return m


# ------------------------------------------------------------------ personaje
def borrar_vertices(ob, quitar):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.verts.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if quitar[v.index]], context="VERTS")
    bm.to_mesh(ob.data)
    bm.free()


def bajo_la_tela(b, tela, margen=.035):
    """Piel que queda por dentro de la ropa y lejos de sus bordes: nunca se ve, y al moverse podría asomarse."""
    from mathutils import kdtree
    from mathutils.bvhtree import BVHTree
    bm = bmesh.new()
    bm.from_mesh(tela.data)
    bm.transform(b.matrix_world.inverted() @ tela.matrix_world)
    bm.normal_update()
    arbol = BVHTree.FromBMesh(bm)
    bordes = [(e.verts[0].co + e.verts[1].co) / 2 for e in bm.edges if len(e.link_faces) == 1] + [v.co for v in bm.verts if v.is_boundary]
    kd = kdtree.KDTree(max(1, len(bordes)))
    for i, c in enumerate(bordes):
        kd.insert(c, i)
    kd.balance()
    out = np.zeros(len(b.data.vertices), bool)
    for v in b.data.vertices:
        lug, nor, _, d = arbol.find_nearest(v.co)
        if lug is not None and d < .035 and (v.co - lug).dot(nor) < .003 and (not bordes or kd.find(v.co)[2] > margen):
            out[v.index] = True
    bm.free()
    return out


def en_grupos(ob, nombres):
    idx = {ob.vertex_groups[n].index for n in nombres if n in ob.vertex_groups}
    out = np.zeros(len(ob.data.vertices), bool)
    for v in ob.data.vertices:
        out[v.index] = any(g.group in idx and g.weight > .5 for g in v.groups)
    return out


def crear(nombre, macros, alto, piel, ropa, tela, zapatos, pelo, cejas, ojos="brown"):
    m = T.get_default_macro_info_dict()
    m.update({k: v for k, v in macros.items() if k != "race"})
    m["race"] = macros["race"]
    lo, hi = 0.0, 1.0
    for vuelta in range(12):  # busca la estatura exacta
        m["height"] = (lo + hi) / 2
        b = H.create_human(macro_detail_dict=m)
        bpy.context.view_layer.update()
        medida = b.dimensions.z
        if abs(medida - alto) < .002 or vuelta == 11:
            break
        lo, hi = (m["height"], hi) if medida < alto else (lo, m["height"])
        bpy.data.objects.remove(b, do_unlink=True)
    print(nombre, "mide", round(medida, 3), "altura", round(m["height"], 3))
    rig = H.add_builtin_rig(b, "game_engine")
    partes = {}
    for clave, ruta, tipo in (("ojos", "eyes/high-poly/high-poly", "Eyes"), ("dientes", "teeth/teeth_base/teeth_base", "Teeth"),
                              ("lengua", "tongue/tongue01/tongue01", "Tongue"), ("cejas", f"eyebrows/{cejas}/{cejas}", "Eyebrows"),
                              ("pestanas", "eyelashes/eyelashes01/eyelashes01", "Eyelashes"), ("pelo", f"hair/{pelo}/{pelo}", "Hair"),
                              ("ropa", f"clothes/{ropa}/{ropa}", "Clothes"), ("zapatos", f"clothes/{zapatos}/{zapatos}", "Clothes")):
        partes[clave] = H.add_mhclo_asset(DATOS + ruta + ".mhclo", b, asset_type=tipo, subdiv_levels=0)
    T.bake_targets(b)
    F.load_targets(b, load_microsoft_visemes=False, load_meta_visemes=False, load_arkit_faceunits=True)
    F.interpolate_targets(b)

    # Lo que tapa la ropa se quita del cuerpo (así nunca se asoma la piel).
    tapado = [md.vertex_group for md in b.modifiers if md.type == "MASK" and md.invert_vertex_group]
    print("  tapado por la ropa:", tapado)
    quitar = ~en_grupos(b, ["body"]) | en_grupos(b, tapado)
    for o in [b] + list(partes.values()):
        for md in list(o.modifiers):
            if md.type != "ARMATURE":
                o.modifiers.remove(md)
    dentro = bajo_la_tela(b, partes["ropa"])
    print("  piel escondida:", int((dentro & ~quitar).sum()), "puntos más")
    borrar_vertices(b, quitar | dentro)

    # Materiales sencillos y livianos.
    t = lambda r, l=1024: pixeles(DATOS + r, l)
    busca = lambda c, r: next(c + "/" + f for f in sorted(os.listdir(DATOS + c)) if r in f and f.endswith(".png"))
    piel_png = busca(f"skins/{piel}", "diffuse") if any("diffuse" in f for f in os.listdir(DATOS + f"skins/{piel}")) else busca(f"skins/{piel}", "")
    a = pixeles(DATOS + piel_png, 2048)
    a[..., 3] = 1
    mats = {b: material(nombre + "_piel", guardar(nombre + "_piel", a), rugo=.52)}
    for clave, carpeta, lado, alfa, rugo in (("ojos", "eyes/materials", 512, True, .08), ("dientes", "teeth/teeth_base", 512, False, .25),
                                             ("lengua", "tongue/tongue01", 256, False, .4), ("cejas", f"eyebrows/{cejas}", 512, True, .8),
                                             ("pestanas", "eyelashes/eyelashes01", 512, True, .8), ("pelo", f"hair/{pelo}", 1024, True, .55),
                                             ("zapatos", f"clothes/{zapatos}", 512, False, .6)):
        r = busca(carpeta, ojos) if clave == "ojos" else busca(carpeta, "diffuse") if any("diffuse" in f and f.endswith(".png") for f in os.listdir(DATOS + carpeta)) else busca(carpeta, "")
        a = t(r, lado)
        if clave == "dientes":
            a[..., :3] *= .9
        if clave == "ojos":  # el café de fábrica tira a rojo: se lleva a un café natural
            luz = a[..., :3] @ np.array([.35, .5, .15], np.float32)
            iris = np.clip((a[..., :3].max(-1) - a[..., :3].min(-1)) * 6 - .35, 0, 1)[..., None]
            a[..., :3] = a[..., :3] * (1 - iris) + (luz[..., None] * np.array([1.38, .92, .56], np.float32)) * iris
        if not alfa:
            a[..., 3] = 1
        mats[partes[clave]] = material(f"{nombre}_{clave}", guardar(f"{nombre}_{clave}", a, alfa), rugo=rugo, alfa=alfa)
    mats[partes["ropa"]] = material(nombre + "_ropa", tela(partes["ropa"]), rugo=.85)
    for o, mt in mats.items():
        o.data.materials.clear()
        o.data.materials.append(mt)

    # Une las piezas: una malla con los gestos y otra con la ropa.
    def unir(base, otros, nom):
        for x in bpy.context.selected_objects:
            x.select_set(False)
        for x in otros + [base]:
            x.select_set(True)
        bpy.context.view_layer.objects.active = base
        bpy.ops.object.join()
        base.name = base.data.name = nom
        return base

    cuerpo = unir(b, [partes[k] for k in ("ojos", "dientes", "lengua", "cejas", "pestanas")], nombre + "_cuerpo")
    ropa_ob = unir(partes["ropa"], [partes["zapatos"]], nombre + "_ropa")
    pelo_ob = partes["pelo"]
    pelo_ob.name = pelo_ob.data.name = nombre + "_pelo"
    for o in (cuerpo, ropa_ob, pelo_ob):
        kb = o.data.shape_keys.key_blocks if o.data.shape_keys else []
        for k in list(kb):
            k.name = k.name.replace("!ex-", "")
        if o is ropa_ob and o.data.shape_keys:
            o.shape_key_clear()
        if o is pelo_ob and o.data.shape_keys:
            for k in [k for k in o.data.shape_keys.key_blocks[1:] if not k.name.startswith("brow")]:
                o.shape_key_remove(k)
        for k in list(o.keys()):
            del o[k]
        for g in [g for g in o.vertex_groups if g.name not in rig.data.bones]:
            o.vertex_groups.remove(g)
        o.data.polygons.foreach_set("use_smooth", np.ones(len(o.data.polygons), bool))
        o.data.update()
        print("  ", o.name, len(o.data.vertices), "vértices,", len(o.data.shape_keys.key_blocks) - 1 if o.data.shape_keys else 0, "gestos")
    faltan = [c for c in CARA if c not in cuerpo.data.shape_keys.key_blocks]
    print("  gestos que faltan:", faltan)
    rig.name = rig.data.name = nombre
    for k in list(rig.keys()):
        del rig[k]
    rig["modo_actor"] = nombre
    rig["alto"] = alto
    rig.show_in_front = False
    rig.data.display_type = "STICK"
    rig.hide_viewport = False
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
    col = bpy.data.collections.new(nombre)
    for o in (rig, cuerpo, ropa_ob, pelo_ob):
        for c in list(o.users_collection):
            c.objects.unlink(o)
        col.objects.link(o)
    bpy.context.scene.collection.children.link(col)
    return col


blanco = {"asian": 0.0, "caucasian": 1.0, "african": 0.0}
crear("Damian", dict(gender=1.0, age=.5, muscle=.42, weight=.32, proportions=.6, height=.36, race=blanco), 1.65,
      "young_caucasian_male2", "male_casualsuit06", tela_damian, "shoes04", "short02", "eyebrow001")
crear("Sondra", dict(gender=0.0, age=.592, muscle=.45, weight=.56, proportions=.72, height=.55, cupsize=.62, firmness=.55, race=blanco), 1.70,
      "middleage_caucasian_female", "female_elegantsuit01", tela_sondra, "shoes03", "long01", "eyebrow005")
for bl in (bpy.data.meshes, bpy.data.materials, bpy.data.images, bpy.data.texts, bpy.data.node_groups):
    for x in [x for x in bl if x.users == 0]:
        bl.remove(x)
bpy.ops.wm.save_as_mainfile(filepath=SALIDA, compress=True)
print("LISTO", os.path.getsize(SALIDA) // 1024, "KB")
