# SPDX-License-Identifier: GPL-2.0-or-later
"""Entiende una descripción en palabras («delgada, nariz fina, pelo largo negro, vestido rojo») y la vuelve la ficha de un personaje.

Lo que no se pueda hacer se anota y se dice; nunca se inventa. Todos los personajes son adultos.
"""
import copy
import re
import unicodedata

RAZAS = ("caucasian", "asian", "african")


def llano(t):
    t = unicodedata.normalize("NFD", str(t or "").lower())
    return "".join(c for c in t if unicodedata.category(c) != "Mn").replace("ñ", "n")


def trozos(t):
    """Separa «cintura fina, caderas anchas y piernas largas» en sus partes."""
    return [x.strip() for x in re.split(r"[,;.\n]+|\s+y\s+|\s+e\s+(?=i)|\s+pero\s+|\s+con\s+", " " + llano(t) + " ") if x.strip()]


def fuerza(t):
    if re.search(r"\b(muy|super|demasiad|enorme|gigant|extrem|exagerad|bastante|bien)", t):
        return 1.35
    if re.search(r"\b(algo|un poco|poquito|liger|leve|apenas|medio|semi)", t):
        return .5
    return 1.0


MAS = r"grand|anch|grues|volumin|prominent|genero|abundant|enorm|gigant|llen|carnos|fuert|pronunciad|marcad|ampli|gord|redond|firme|levantad|voluptuos"
MENOS = r"chic|pequen|fin[oa]|delgad|estrech|angost|cort|plan[oa]|menud|hundid|suave|discret|flac"

# (en qué parte, {adjetivo: cambios}). «m:» es de la mezcla general; lo demás, rasgos sueltos.
CUERPO = (
    (r"\bbusto|pecho|senos|\btetas|escote", {MAS: {"m:busto": .33, "torso-muscle-pectoral": .5}, MENOS: {"m:busto": -.3, "torso-muscle-pectoral": -.4}}),
    (r"cintura", {r"avispa|" + MENOS + "|marcad": {"measure-waist-circ": -.7, "hip-scale-horiz": .12}, r"anch|grues|grand": {"measure-waist-circ": .6}}),
    (r"cadera", {MAS: {"hip-scale-horiz": .5, "measure-hips-circ": .35}, MENOS: {"hip-scale-horiz": -.45, "measure-hips-circ": -.35}}),
    (r"glute|traser|\bpoto|\bnalga|\bcola\b|\bpompis", {MAS + "|parad": {"buttocks-volume": .8}, MENOS: {"buttocks-volume": -.6}}),
    (r"hombro|espalda", {MAS: {"measure-shoulder-dist": .5, "torso-vshape": .35, "torso-scale-horiz": .2}, MENOS + "|caid": {"measure-shoulder-dist": -.5, "torso-vshape": -.2}}),
    (r"pierna|muslo", {r"larg": {"upperlegs-height": .45, "lowerlegs-height": .45}, r"cort": {"upperlegs-height": -.45, "lowerlegs-height": -.45},
                       r"muscul|tornead|fuert|tonific": {"upperleg-muscle": .6, "lowerleg-muscle": .5}, r"grues|anch|grand|gord|llen": {"upperleg-fat": .6, "measure-thigh-circ": .25},
                       r"delgad|fin[oa]|flac": {"upperleg-fat": -.6, "lowerleg-fat": -.4}}),
    (r"brazo|biceps", {r"muscul|fuert|grues|grand|tonific|marcad": {"upperarm-muscle": .7, "lowerarm-muscle": .5, "upperarm-shoulder-muscle": .5}, r"gord": {"upperarm-fat": .7},
                       r"delgad|fin[oa]|flac": {"upperarm-fat": -.6, "upperarm-muscle": -.3}, r"larg": {"measure-upperarm-length": .5, "measure-lowerarm-length": .5}}),
    (r"barriga|panza|abdomen|vientre|estomago", {r"plan[oa]|marcad|tonific|muscul|chic": {"stomach-tone": .8, "measure-waist-circ": -.2},
                                                r"": {"stomach-pregnant": .38, "stomach-tone": -.7, "measure-waist-circ": .3}}),
    (r"cuello", {r"larg": {"measure-neck-height": .6}, r"cort": {"measure-neck-height": -.6}, r"grues|anch|fuert": {"measure-neck-circ": .7}, r"delgad|fin[oa]": {"measure-neck-circ": -.6}}),
    (r"\bmano|dedo", {r"larg": {"hand-fingers-length": .6}, MAS: {"hand-scale": .5}, MENOS: {"hand-scale": -.5}}),
    (r"\bpies?\b", {MAS: {"foot-scale": .5}, MENOS: {"foot-scale": -.5}}),
)
CUERPO_GENERAL = (
    (r"embaraz|encinta", {"stomach-pregnant": 1.0, "m:busto": .12}),
    (r"barrig[ou]n|panz[ou]n", {"stomach-pregnant": .5, "stomach-tone": -.7, "measure-waist-circ": .4}),
    (r"curvilin|curvas|voluptuos|exuberant|reloj de arena", {"m:busto": .25, "hip-scale-horiz": .4, "measure-waist-circ": -.45, "buttocks-volume": .45, "m:peso": .05}),
    (r"fisicoculturist|muscul|fornid|mazead|trabajad", {"m:musculo": .42, "torso-vshape": .25}),
    (r"atletic|tonific|\bfit\b|deportist|en forma|definid", {"m:musculo": .24, "m:peso": -.04, "stomach-tone": .4}),
    (r"obes|gordisim", {"m:peso": .55, "neck-double": .4}),
    (r"gordit|llenit|rellen|robust|corpulent|grues[oa]|rechonch|macizo", {"m:peso": .27}),
    (r"\bgord", {"m:peso": .42, "neck-double": .25}),
    (r"escualid|raquitic|esqueletic|huesud", {"m:peso": -.45, "m:musculo": -.3}),
    (r"delgad|\bflac|esbelt|estilizad|menud", {"m:peso": -.25}),
    (r"debil|enclenque", {"m:musculo": -.35}),
    (r"normal|promedio|contextura media|complexion media|proporcionad", {}),
)
CARA = (
    (r"frente|sien", {MAS + "|alta": {"forehead-scale-vert": .28}, MENOS: {"forehead-scale-vert": -.3}}),
    (r"\bceja", {r"arquead": {"cejas": "arqueadas"}, r"rect": {"cejas": "rectas"}, MAS + "|poblad|tupid|espes": {"cejas": "gruesas"}, MENOS + "|depilad": {"cejas": "finas"}}),
    (r"pestana", {r"": {"pestanas": 3}}),
    (r"ojera|bolsas", {r"": {"eye-bag": .7}}),
    (r"\bojo|mirada|parpado", {r"rasgad|almendrad|felin|de gat|alargad": {"eye-corner2": .7, "eye-height2": -.25, "eye-height1": -.2}, r"achinad|asiatic|jalad": {"eye-corner2": .8, "eye-height2": -.4, "eye-eyefold": .5},
                               r"caid|triste|melancol": {"eye-corner2": -.7}, r"separad": {"eye-trans": .5}, r"junt": {"eye-trans": -.5}, r"hundid|profund": {"eye-push2": -.6, "eye-push1": -.5},
                               r"salton|expresiv|grand|redond|abiert|enorm": {"eye-height2": .5, "eye-scale": .55}, r"chic|pequen|entrecerrad": {"eye-scale": -.55, "eye-height2": -.2}}),
    (r"nariz", {r"respingad|respingon|levantad|chata y chica": {"nose-point": .5, "nose-base": .3, "nose-scale-vert": -.2}, r"aguilen|ganchud|curva|jorob": {"nose-hump": .7, "nose-scale-depth": .25},
                r"rect|grieg|perfilad": {"nose-greek": .35, "nose-scale-horiz": -.25, "nose-width3": -.2}, r"chat|anch|grues": {"nose-scale-horiz": .5, "nose-flaring": .35, "nose-scale-depth": -.15},
                r"puntiagud|afilad": {"nose-point-width": -.6, "nose-scale-horiz": -.3}, r"larg": {"nose-scale-vert": .5}, r"grand|enorm|prominent": {"nose-scale-depth": .4, "nose-scale-vert": .3, "nose-scale-horiz": .2},
                r"chic|pequen|cort|delicad": {"nose-scale-vert": -.4, "nose-scale-depth": -.25, "nose-scale-horiz": -.25}, r"fin[oa]|delgad|estrech|angost": {"nose-scale-horiz": -.5, "nose-width2": -.3, "nose-width3": -.35}}),
    (r"labio", {MAS + "|sensual|provocativ": {"mouth-upperlip-volume": .55, "mouth-lowerlip-volume": .55, "mouth-upperlip-height": .5, "mouth-lowerlip-height": .45}, MENOS: {"mouth-upperlip-height": -.55, "mouth-lowerlip-height": -.5, "mouth-upperlip-volume": -.3}}),
    (r"\bboca", {MAS: {"mouth-scale-horiz": .45}, MENOS: {"mouth-scale-horiz": -.45}}),
    (r"pomul", {MENOS: {"cheek-bones": -.4}, r"": {"cheek-bones": .32}}),
    (r"mejilla|cachete", {r"hundid|chupad|delgad": {"cheek-volume": -.45}, r"hoyuelo": {"mouth-dimples": .8}, r"rosad|sonrosad": {"rubor": 1}, r"": {"cheek-volume": .42}}),
    (r"hoyuelo", {r"menton|barbilla": {"chin-cleft": .8}, r"": {"mouth-dimples": .8}}),
    (r"menton|barbilla|quijada|mandibula", {r"partid": {"chin-cleft": .8}, r"puntiagud|afilad": {"chin-triangle": .6, "chin-width": -.35}, MENOS + "|retraid": {"chin-prominent": -.5, "chin-width": -.35, "chin-bones": -.3},
                                            r"": {"chin-bones": .6, "chin-prominent": .3, "chin-width": .18}}),
    (r"papada", {r"": {"neck-double": .9}}),
    (r"oreja", {r"puntiagud|elf": {"ear-shape-pointed-triangle": 1.0, "ear-scale-vert": .4}, r"salid|separad|de lado": {"ear-wing": .7}, MENOS: {"ear-scale": -.5}, r"": {"ear-scale": .5}}),
    (r"arruga|avejentad|demacrad", {r"": {"head-age": .5}}),
    (r"cara|rostro|faccion|cabeza|^", {
        r"ovalad": {"head-oval": .6}, r"redond": {"head-round": .6}, r"cuadrad": {"head-square": .55}, r"alargad|larg|rectangular": {"head-rectangular": .55, "head-scale-vert": .2}, r"corazon|triangulo invertido": {"head-invertedtriangular": .7},
        r"triangular": {"head-triangular": .55}, r"diamante|rombo": {"head-diamond": .55}, r"delgad|fin[oa]|afilad|angulos|chupad": {"head-fat": -.4, "cheek-volume": -.2}, r"gord|llen|regordet": {"head-fat": .5},
        r"bonit|guap|hermos|bell|atractiv|lind|modelo|angelical|delicad": {"guapo": 1}, r"rud|dur|tosc|varonil|masculin": {"chin-bones": .5, "chin-width": .2, "eye-height2": -.15, "nose-scale-horiz": .15}, r"dulce|tiern|suave|femenin": {"chin-bones": -.3, "chin-width": -.2, "eye-height2": .2}}),
)
ORIGEN = (
    (r"afroperuan|mulat|zamb|morochit", (.42, .06, .52)), (r"african|\bnegr|afro|haitian|nigerian|keniat|senegal", (.04, 0, .96)),
    (r"andin|indigen|quechua|aymara|serran|incaic|bolivian", (.34, .62, .04)), (r"amazon|charap|selva|nativ", (.30, .58, .12)),
    (r"asiatic|chin[oa]|japon|corean|coreana|vietnam|orient|taiwan|filipin|tailand|nikkei", (.04, .96, 0)),
    (r"arab|libanes|sirio|persa|turc|marroqu|egipci|israel|judi", (.86, .04, .10)), (r"hindu|\bindi[oa]\b|indian|paquistan", (.74, .10, .16)),
    (r"latin|mestiz|peruan|colombian|mexican|venezolan|ecuatorian|chilen|brasil|cuban|dominican|puertorriq|hispan|paname|centroameric|morena clara", (.66, .24, .10)),
    (r"europe|blanc|caucas|gring|american|estadounidens|aleman|ingles|frances|italian|espanol|rus|suec|norueg|nordic|irland|polac|ucran|argentin|uruguay|canadiens|australian", (1, 0, 0)),
)
PIEL = (  # tono mediano en la foto, de claro a oscuro
    (r"palid|porcelana|muy blanc|nieve", (.93, .80, .72)), (r"negra|muy oscur|ebano|azabache", (.33, .205, .145)), (r"moren[oa] oscur|oscur|chocolate|cafe oscur", (.45, .285, .20)),
    (r"trigue[nñ][oa] clar|moren[oa] clar|intermedi|\bmedia\b|oliva", (.80, .625, .49)), (r"canela|bronce|acanelad|cobriz|tostad|cafe\b|marron", (.655, .455, .325)), (r"triguen|mestiz", (.745, .56, .425)),
    (r"moren", (.565, .38, .265)), (r"blanc|clar|rosad|europe", (.885, .735, .625)),
)
PIEL_ORIGEN = {(1, 0, 0): (.88, .725, .61), (.04, 0, .96): (.40, .25, .175), (.04, .96, 0): (.87, .71, .58), (.34, .62, .04): (.70, .505, .37), (.42, .06, .52): (.55, .37, .26), (.30, .58, .12): (.67, .475, .34),
               (.86, .04, .10): (.80, .62, .48), (.74, .10, .16): (.62, .43, .30)}
OJOS = (
    (r"negr", (.12, .075, .05)), (r"cafe oscur|marron oscur|castano oscur|oscur", (.24, .135, .075)), (r"miel|ambar|avellana|dorad", (.50, .32, .15)), (r"cafe clar|marron clar|castano clar", (.50, .31, .16)),
    (r"verde ?azul|azul ?verd|turques|aguamarina", (.32, .58, .58)), (r"verd", (.36, .52, .27)), (r"celest|azul clar", (.50, .68, .82)), (r"azul", (.27, .45, .68)), (r"gris|plom", (.55, .60, .64)),
    (r"violet|morad|lila", (.48, .34, .68)), (r"roj", (.62, .12, .08)), (r"cafe|marron|castan|pard", (.37, .215, .115)),
)
PELO_COLOR = (  # en luz lineal, como los colores de los objetos
    (r"platinad|rubio cenizo|cenizo|platead", (.62, .55, .44)), (r"canos|canas|blanc|entrecan", (.52, .51, .50)), (r"gris|plom", (.25, .25, .26)), (r"rubi[oa] oscur|rubi[oa] cobriz|miel", (.27, .155, .06)),
    (r"rubi|dorad|guer", (.52, .34, .14)), (r"pelirroj|naranj|zanahori|colorin", (.36, .085, .022)), (r"cobriz|caoba|borgon|vino|granate", (.13, .022, .018)), (r"roj", (.33, .015, .015)),
    (r"castan[oa] clar|cafe clar|marron clar", (.155, .075, .035)), (r"castan[oa] oscur|cafe oscur|marron oscur", (.032, .016, .010)), (r"castan|cafe|marron|choco", (.075, .034, .017)),
    (r"rosa|fucsia", (.62, .10, .26)), (r"azul", (.03, .07, .32)), (r"celeste|turques", (.06, .38, .46)), (r"verd", (.04, .22, .07)), (r"morad|violet|lila|purpur", (.14, .035, .28)), (r"negr|azabache|oscur", (.0085, .0075, .008)),
)
MUJER, HOMBRE = "m", "h"


def _pelo_estilo(t, sexo):
    tiene = lambda r: re.search(r, t) is not None
    if tiene(r"calv|pelad[oa]\b|sin pelo|sin cabello"):
        return "calvo"
    if tiene(r"rapad|al ras|militar|casquete"):
        return "rapado"
    if tiene(r"\bafro"):
        return "afro"
    if tiene(r"dos trenza|trenzas"):
        return "dos_trenzas"
    if tiene(r"trenza"):
        return "trenza"
    if tiene(r"\bmono\b|recogid|chongo|rodete|\btomate"):
        return "mono"
    if tiene(r"\bcola\b|coleta"):
        return "cola"
    cerquillo = tiene(r"cerquillo|flequillo|fleco|capul")
    largo = tiene(r"larg|media espalda|hasta la cintura|melena larga")
    corto = tiene(r"cort[oa]|cortit")
    rizado = tiene(r"rizad|crespo|ondulad|ondas|ondead|enrulad|rulos|rizos|chin[oa]")
    if tiene(r"pixie|muy cort|a lo hombre|como hombre|varonil"):
        return "corto" if sexo == MUJER else "corto_moderno"
    if sexo == HOMBRE and tiene(r"melena|hombros|semi ?larg|mediano") and not rizado:
        return "largo_natural"
    if tiene(r"\bbob\b|garcon|asimetric"):
        return "bob_largo" if largo else "bob"
    if tiene(r"hacia atras|para atras|engominad|gomina|relamid"):
        return "peinado_atras"
    if rizado and (largo or (sexo == MUJER and not corto)):
        return "rizado_largo"
    if rizado:
        return "corto_rizado"
    if tiene(r"melena|hombros|media melena|semi ?larg|mediano|mandibula|carre") and not tiene(r"melena larga"):
        return "melena_cerquillo" if cerquillo else "melena"
    if largo:
        return "lacio_cerquillo" if cerquillo else "largo_lacio" if tiene(r"lacio|lis[oa]|suelt") else "largo_natural" if tiene(r"capas|natural|desorden|alborot|despein|volumen") else "largo"
    if tiene(r"despein|alborot|rastas|desorden|revuelt"):
        return "despeinado"
    if tiene(r"de lado|raya|al costado|ladead"):
        return "de_lado"
    if corto:
        return "bob" if sexo == MUJER else "corto_moderno"
    if cerquillo:
        return "melena_cerquillo" if sexo == MUJER else "corto"
    if tiene(r"lacio|lis[oa]"):
        return "largo_lacio" if sexo == MUJER else "corto"
    if tiene(r"modern|degrad|fade|elegante|ejecutiv"):
        return "corto_moderno" if sexo == HOMBRE else "melena"
    return None


COLORES_ROPA = (r"azul marino|azul oscur|azul noche", "azul_marino"), (r"verde oscur|verde botella", "verde_oscuro"), (r"verde militar|verde olivo|oliva|caqui|kaki", "oliva"), (r"gris oscur|plomo oscur|carbon|grafito", "gris_oscuro"), \
    (r"gris clar|plomo clar|platead|plata", "gris_claro"), (r"celeste|azul clar|azul cielo|azul bebe", "celeste"), (r"turques|aguamarina|calipso", "turquesa"), (r"blanc", "blanco"), (r"negr", "negro"), (r"gris|plom", "gris"), \
    (r"vino|guinda|granate|borgon|burdeos|concho", "vino"), (r"roj|carmin|escarlata", "rojo"), (r"rosa|fucsia|palo de rosa|salmon|coral", "rosado"), (r"naranj|anaranj|mostaza", "naranja"), (r"amarill", "amarillo"), (r"dorad|\boro\b", "dorado"), \
    (r"beige|\bnude|arena|camel|crudo", "beige"), (r"crema|marfil|hueso|perla", "crema"), (r"marron|cafe|chocolate|canela|suela", "marron"), (r"verd|esmeralda", "verde"), (r"azul|jean oscuro", "azul"), (r"morad|violet|purpur", "morado"), (r"lila|lavanda", "lila")

ESTAMPADO = r"estampad|flores|floread|florid|rayas|rayad|a cuadros|cuadros|escoces|leopard|animal print|cebra|dibujo|lunares"


def _color(t):
    m = re.search(r"#[0-9a-f]{6}", t)
    if m:
        return m.group(0)
    sin = re.sub(r"cuello blanco|camisa blanca debajo", "", t)
    for r, c in COLORES_ROPA:
        if re.search(r, sin):
            return c
    return None


def _prendas(t, s):
    """Las prendas que nombra un trozo de la descripción: [(pieza, extra)], y lo que se cambió por no tenerlo."""
    tiene = lambda r: re.search(r, t) is not None
    m = s == MUJER
    c = _color(t)
    if tiene(r"polic|seguridad|guardia|militar|soldad|sereno|vigilant"):
        c = c or ("oliva" if tiene(r"milit|soldad") else "azul_marino")
        return [("camisa_m" if m else "camisa_h", {"color": c}), ("pantalon_m" if m else "pantalon_h", {"color": c}), ("botines_m" if m else "botines_h", {"color": "negro"})], "No tengo ese uniforme: le puse camisa, pantalón y botines de ese color."
    if tiene(r"meser|camarer|\bmozo|azafat|secretari|oficin|recepcion|bartender|cociner|\bchef|delantal"):
        return [("camisa_m" if m else "camisa_h", {"color": "blanco"}), ("falda" if m and not tiene(r"pantalon|cociner|chef") else "pantalon_m" if m else "pantalon_h", {"color": "negro"})], \
            "No tengo delantal ni uniforme: le puse blusa blanca y falda negra." if m else "No tengo delantal ni uniforme: le puse camisa blanca y pantalón negro."
    if tiene(r"\bdoctor|enfermer|medic[oa]"):
        return [("casaca", {"color": "blanco"}), ("pantalon_m" if m else "pantalon_h", {"color": "blanco"})], "No tengo uniforme médico: le puse casaca y pantalón blancos."
    if tiene(r"pescador|obrer|mecanic|construccion|granjer|jardiner|agricult"):
        return [("overol", {}), ("botines_m" if m else "botines_h", {})], None
    if tiene(r"novia|\bboda|matrimonio") and m:
        return [("vestido_gala", {"color": "blanco"})], None
    if tiene(r"camison|ropa de dormir"):
        return ([("vestido", {"color": c or "blanco"}), ("-calzado", {})] if m else [("tirantes", {}), ("buzo", {}), ("-calzado", {})]), "No tengo camisón: le puse un vestido suelto." if m else None
    if tiene(r"(ropa|conjunto|look|atuendo|vestimenta|tenida|estilo)\b.*(deport|gimnas|entren|yoga)|^(deportiv|gimnasio)"):
        return ([("top", {}), ("leggings", {})] if m else [("tirantes", {}), ("buzo", {})]) + [("zapatillas", {})], None
    if tiene(r"(ropa|conjunto|look|atuendo|vestimenta|tenida|estilo)\b.*(elegant|formal|gala|noche|fiesta)|^(elegante|formal)$"):
        return ([("vestido_largo", {})] if m else [("saco_h", {"corbata": True}), ("pantalon_h", {})]), None
    if tiene(r"(ropa|conjunto|look|atuendo|vestimenta|tenida|estilo)\b.*(playa|verano|tropical)|^playera$"):
        return ([("vestido_vuelo", {})] if m else [("tirantes", {}), ("bermuda", {}), ("-calzado", {})]), None
    if tiene(r"(ropa|conjunto|look|atuendo|vestimenta|tenida|estilo)\b.*(casual|sencill|simple|normal|humilde|pobre|gastad|vieja|comod|diari)|^(casual|sencill[oa])$"):
        return [("camiseta_m" if m else "camiseta_ancha", {}), ("jean_m" if m else "jean_h", {}), ("zapatillas", {})], None
    if tiene(r"desnud|sin ropa|sin nada"):
        return ([("top", {}), ("short", {})] if m else [("bermuda", {})]), "Siempre lleva algo de ropa: le puse " + ("top y short." if m else "un short.")
    if tiene(r"traje de bano|bikini|banador|ropa de bano|ropa interior|lencer|\bsosten|brasier|calzon|boxer|trusa|tanga"):
        return ([("top", {}), ("short", {})] if m else [("bermuda", {})]), "No tengo ropa de baño ni interior: le puse " + ("top y short." if m else "un short.")
    if tiene(r"sin (camis|polo|top|ropa arriba)|torso descubierto|pecho descubierto"):
        return ([("-arriba", {})], None) if not m else ([("top", {})], "Le dejé un top.")
    if tiene(r"descalz|sin zapato|sin calzado|pies desnudos"):
        return [("-calzado", {})], None
    if tiene(r"esmoquin|smoking|tuxedo|\bfrac\b"):
        return ([("esmoquin", {})], None) if not m else ([("saco_m", {}), ("pantalon_m", {})], None)
    if tiene(r"\bterno|traje|conjunto formal|sastre") and not tiene(r"traje de (luces|buzo)"):
        x = {"corbata": tiene(r"corbata") and not tiene(r"sin corbata") if m else not tiene(r"sin corbata")}
        if m and tiene(r"falda"):
            return [("saco_m", x), ("falda", {})], None
        return ([("saco_m", x), ("pantalon_m", {})] if m else [("saco_h", x), ("pantalon_h", {})]), None
    if tiene(r"vestido|\btunica"):
        q = "vestido_gala" if tiene(r"gala|noche|\bcola\b|sirena|alfombra|novia|princesa|lujos") else "vestido_largo" if tiene(r"larg|midi|hasta los (pies|tobillos)|elegant") else \
            "vestido_ajustado" if tiene(r"ajustad|pegad|cenid|entallad|sexy|sensual|apretad") else "vestido_corto" if tiene(r"cort|mini|strapless|sin tirantes") else \
            "vestido_vuelo" if tiene(r"vuelo|verano|playa|campestre|acampanad|plisad|amplio|suelto|primaver") or tiene(ESTAMPADO) else "vestido_manga" if tiene(r"manga|oficina|cuello") else "vestido"
        return ([(q, {"abierto": tiene(r"abertura|cut ?out|calado|recorte|huecos")} if q == "vestido_ajustado" else {})], None) if m else ([], "Los vestidos solo los tengo para mujer.")
    if tiene(r"\bbata\b|batin|kimono|salida de bano"):
        return [("bata", {})], None
    if tiene(r"overol|mameluco|jardinero|enterizo|jumpsuit"):
        return [("overol", {})], None
    if tiene(r"zapatilla|\btenis|sneaker|deportivas|converse|\bnike|adidas"):
        return [("zapatillas", {})], None
    if tiene(r"botin|botas? cort"):
        return [("botines_m" if m else "botines_h", {})], None
    if tiene(r"\bbotas?\b"):
        return ([("botas", {})] if m else [("botines_h", {})]), None if m else ("Le puse botines: las botas altas las tengo para mujer." if tiene(r"alta") else None)
    if tiene(r"taco|tacon|stiletto|plataforma"):
        return ([("balerinas" if m else "zapatos_finos", {})]), "No tengo zapatos de tacón: le puse " + ("balerinas." if m else "zapatos de vestir.")
    if tiene(r"balerina|chatita|ballerina|bailarina|flats"):
        return [("balerinas", {})], None
    if tiene(r"sandalia|merced|ojota|chancla|sayonara"):
        return ([("sandalias", {})] if m else [("-calzado", {})]), "No tengo sandalias abiertas: le puse " + ("unas cerradas con tira." if m else "los pies descalzos.")
    if tiene(r"zapato|mocasin|calzado"):
        return [("balerinas" if m and tiene(r"baj|plan") else "zapatos_finos" if tiene(r"vestir|elegant|formal|charol") else "zapatos", {})], None
    if tiene(r"legg?in|malla|licra|lycra|calza"):
        return [("leggings" if m else "buzo", {})], None
    if tiene(r"minifalda|falda (muy )?(cort|mini)"):
        return ([("minifalda", {})] if m else []), None
    if tiene(r"falda|pollera"):
        q = "falda_larga" if tiene(r"larg|pollera|hasta los") else "falda_vuelo" if tiene(r"vuelo|acampanad|plisad|suelta|circular") or tiene(ESTAMPADO) else "falda"
        return ([(q, {})], None) if m else ([], "Las faldas solo las tengo para mujer.")
    if tiene(r"\bshorts?\b|bermuda|pantalon(eta)? cort"):
        return [("short" if m else "bermuda", {})], None
    if tiene(r"\bcargo|bolsillos"):
        return [("cargo", {})], None
    if tiene(r"\bbuzo|jogger|deportivo|pijama|chandal|algodon|franela"):
        return [("buzo", {})] + ([("camiseta_m" if m else "camiseta_h", {})] if tiene(r"pijama") else []), None
    if tiene(r"camisa.*(jean|denim)|chaqueta.*(jean|denim)|casaca.*(jean|denim)"):
        return [("camisa_m" if m else "camisa_h", {"color": "azul"}) if tiene(r"camisa") else ("casaca", {"color": "azul"})], None
    if tiene(r"\bjeans?\b|vaquero|denim|mezclilla|blue ?jean"):
        return [("jean_m" if m else "jean_h", {})], None
    if tiene(r"pantalon"):
        return [("pantalon_m" if m else "pantalon_h", {})], None
    if tiene(r"\bsaco|blazer|americana"):
        return [("saco_m" if m else "saco_h", {"corbata": tiene(r"corbata")})], None
    if tiene(r"casaca|chaqueta|campera|jacket|abrigo|parka|cazadora|chamarra|cortaviento"):
        return [("casaca", {})], None if not tiene(r"abrigo|cuero") else "No tengo ese abrigo: le puse una casaca."
    if tiene(r"chompa|sueter|jersey|pulover|sweater|cardigan|tejid"):
        return [("chompa", {})], None
    if tiene(r"polera|hoodie|sudadera|capucha|manga larga") and not tiene(r"camisa|blusa"):
        return [("manga_larga", {})], "No tengo capucha: le puse un polo de manga larga." if tiene(r"hoodie|capucha") else None
    if tiene(r"corse|corset|strapless|bustier"):
        return [("corse", {})] if m else [], None
    if tiene(r"halter|cuello (alto|tortuga)"):
        return [("halter" if m else "chompa", {})], None
    if tiene(r"bividi|vividi|sin mangas|tirante|musculosa|\btank|camisole|manga cero|esqueleto"):
        return [("tirantes", {})], None
    if tiene(r"\btop\b|crop|ombliguer"):
        return [("top" if m else "camiseta_h", {})], None
    if tiene(r"camisa|blusa|guayabera"):
        return [("camisa_m" if m else "camisa_h", {})], None
    if tiene(r"polo.*cuello|polo camis|\bpique\b|cuello polo"):
        return [("polo", {})], None
    if tiene(r"\bpolos?\b|camiseta|remera|playera|t-?shirt|franelilla"):
        return [("camiseta_m" if m else "camiseta_ancha" if tiene(r"anch|suelt|holgad|oversize|grand") else "camiseta_h", {})], None
    if tiene(r"\bcorbata"):
        return [("+corbata", {})], None
    if tiene(r"medias|calcet"):
        return [], None
    return None, None


def _accesorios(t):
    tiene = lambda r: re.search(r, t) is not None
    if tiene(r"(lente|gafa|anteojo)s? (de sol|oscur|negr)|gafas oscuras|lentes ahumados"):
        return "lentes_sol"
    if tiene(r"lente|gafa|anteojo|espejuelo"):
        return "lentes_finos" if tiene(r"fin[oa]|delgad|metal|discret|transparent") else "lentes"
    if tiene(r"\bgorra|\bcap\b"):
        return "gorra"
    if tiene(r"\bboina|gorro"):
        return "boina"
    if tiene(r"sombrero|fedora"):
        return "sombrero"
    return None


CLASE = {"arriba": "arriba", "abajo": "abajo", "entero": "entero", "calzado": "calzado"}


def vacia(nombre, sexo):
    m = sexo == MUJER
    return {
        "nombre": nombre, "sexo": sexo, "edad": 27, "estatura": 1.64 if m else 1.74,
        "macro": {"sexo": 0.0 if m else 1.0, "edad": .515, "musculo": .45 if m else .56, "peso": .44 if m else .48, "proporcion": .75 if m else .7, "busto": .5, "firmeza": .6,
                  "raza": dict(zip(RAZAS, (.66, .24, .10)))},
        "detalles": {}, "piel": {"base": "", "tono": list((.80, .625, .49) if m else (.775, .59, .455))}, "ojos": list(OJOS[1][1]), "cejas": 5 if m else 1, "pestanas": 1,
        "pelo": {"estilo": "largo_natural" if m else "corto_moderno", "color": list(PELO_COLOR[-1][1])}, "barba": {}, "maquillaje": {"labios": [.70, .36, .34], "fuerza": .5} if m else {},
        "ropa": [{"pieza": "camiseta_m" if m else "camiseta_h"}, {"pieza": "jean_m" if m else "jean_h"}, {"pieza": "zapatillas"}], "accesorios": [],
    }


def _base_piel(f):
    """La foto de piel que mejor sirve: por edad, sexo y tono (con una piel muy distinta se verían raros los poros y los labios)."""
    r, tono = f["macro"]["raza"], f["piel"].get("tono") or (.8, .62, .49)
    luz = .3 * tono[0] + .59 * tono[1] + .11 * tono[2]
    e = "y" if f["edad"] < 42 else "m" if f["edad"] < 60 else "o"
    t = "n" if luz < .40 else "s" if r.get("asian", 0) > .55 else "c"
    f["piel"]["base"] = "piel_%s_%s_%s" % (e, t, f["sexo"])


def _sumar(f, cambios, k, mas):
    for n, v in cambios.items():
        if n.startswith("m:"):
            q = n[2:]
            f["macro"][q] = round(min(1.0, max(0.02, f["macro"][q] + v * k * (.6 if mas else 1))), 3)
        elif n == "cejas":
            f["cejas"] = {"gruesas": 8 if f["sexo"] == MUJER else 9, "finas": 6, "arqueadas": 3, "rectas": 12}[v]
        elif n == "pestanas":
            f["pestanas"] = v
        elif n == "rubor":
            f.setdefault("maquillaje", {})["mejillas"] = [.86, .45, .42]
        elif n == "guapo":
            for a, b in (dict(zip(("eye-scale", "eye-height2", "nose-scale-horiz", "mouth-upperlip-height", "mouth-lowerlip-height", "cheek-bones", "head-oval", "chin-width"), (.2, .15, -.25, .2, .2, .15, .3, -.15))) if f["sexo"] == MUJER else
                         {"chin-bones": .35, "cheek-bones": .15, "eye-height2": .1, "nose-scale-horiz": -.15, "head-square": .15}).items():
                f["detalles"][a] = round(f["detalles"].get(a, 0) + b, 3)
        else:
            f["detalles"][n] = round(max(-1.4, min(1.4, (f["detalles"].get(n, 0) if mas else 0) + v * k)), 3)


EXPRESION = r"\bseri[oa]s?\b|sonris|sonrient|mirada (?!rasg|almend)|expresion|gesto|amable|simpatic|\btrist[eo]|alegre|enojad|seductor|coquet|misterios|carism|timid"


def _describir(f, texto, tabla, general, no, que):
    ultima = None                                                  # la parte de la que se venía hablando
    for t in trozos(texto):
        k, mas, hecho = fuerza(t), re.search(r"\bmas\b", t) is not None, False
        if re.search(r"\bmenos\b", t):
            k, mas = -k, True

        def probar(adj):
            for a, c in adj.items():
                if not a or re.search(a, t):
                    _sumar(f, c, k, mas)
                    return True
            return False
        nombrada = False
        for parte, adj in tabla:
            if not parte.endswith("|^") and re.search(parte, t):
                nombrada, ultima = True, adj
                hecho = probar(adj)
                break
        if not hecho and not nombrada:
            if ultima is not None and len(t.split()) <= 3:
                hecho = any(a and re.search(a, t) and (_sumar(f, c, k, mas) or True) for a, c in ultima.items())
            if not hecho:
                hecho = next((True for r, c in general if re.search(r, t) and (_sumar(f, c, k, mas) or True)), False)
            if not hecho:
                hecho = next((True for parte, adj in tabla if parte.endswith("|^") and any(a and re.search(a, t) and (_sumar(f, c, k, mas) or True) for a, c in adj.items())), False)
        if not hecho and len(t) > 2:
            no.append("expresión («%s»): esa se pone con «gesto» o «actuar»" % t if re.search(EXPRESION, t) else "%s («%s»)" % (que, t))


def numero(x):
    if isinstance(x, (int, float)):
        return float(x)
    m = re.search(r"\d+(?:[.,]\d+)?", str(x or ""))
    return float(m.group(0).replace(",", ".")) if m else None


class SoloAdultos(ValueError):
    pass


def leer(datos, antes=None):
    """datos: lo que se pidió. antes: la ficha del personaje si ya existe. Devuelve (ficha, avisos, lo que no se entendió)."""
    d = {k: v for k, v in datos.items() if v not in (None, "", [], {})}
    todo = " ".join(llano(d.get(k, "")) for k in ("cuerpo", "cara", "origen", "nombre"))
    edad = numero(d.get("edad"))
    crudo = " ".join(str(d.get(k, "")).lower() for k in ("cuerpo", "cara", "origen", "sexo"))
    if (edad is not None and edad < 18) or re.search(r"\bniñ[oa]|\bbeb[eé]\b|adolescente|menor de edad|quinceañer|colegial|escolar|\bteen|infantil|aniñad", crudo) or \
            re.search(r"colegial|escolar|de colegio|de niñ[oa]", str(d.get("ropa", "")).lower()):
        raise SoloAdultos("Aquí todos los personajes son adultos (18 años o más). Dime una edad de adulto.")
    avisos, no = [], []
    for k in ("cara", "cuerpo"):                                   # «tez clara» dicho en la cara es la piel
        ts = trozos(d.get(k, ""))
        tez = [t for t in ts if re.search(r"\btez\b|\bpiel\b|\bcutis\b", t)]
        if tez:
            d.setdefault("piel", tez[0])
            d[k] = ", ".join(t for t in ts if t not in tez)
    if antes is None:
        s = llano(d.get("sexo", ""))
        if not s:
            s = "mujer" if re.search(r"\b(mujer|chica|muchacha|senora|dama|ella|alta|delgada|guapa)\b|ada\b", todo) else "hombre" if re.search(r"\b(hombre|chico|muchacho|senor|varon|el)\b", todo) else ""
        if not s:
            raise ValueError("Falta decir si es mujer u hombre.")
        f = vacia(d.get("nombre") or "Personaje", MUJER if re.match(r"m(uj|\b)|f|chica|senora", s) else HOMBRE)
        d["_nuevo"] = True
    else:
        f = copy.deepcopy(antes)
        f["nombre"] = d.get("nombre") or f["nombre"]
    m = f["sexo"] == MUJER
    if edad is not None:
        f["edad"] = int(min(95, edad))
        f["macro"]["edad"] = round(.5 + max(0, f["edad"] - 25) / 65 * .5, 3)
        if f["edad"] >= 55 and antes is None:
            f["pelo"]["color"] = list(PELO_COLOR[1][1] if f["edad"] >= 64 else PELO_COLOR[2][1])
    # estatura
    e = numero(d.get("estatura"))
    if e is not None and e > 3:
        e /= 100
    te = llano(d.get("estatura", "")) + " " + llano(d.get("cuerpo", ""))
    if e is None:
        r = re.search(r"\b(1[.,]\d\d?|2[.,][01]\d?)\b", te)
        e = float(r.group(1).replace(",", ".")) if r else (1.75 if m else 1.87) if re.search(r"\balt[oa]\b", te) else (1.53 if m else 1.62) if re.search(r"\bbaj(it)?[oa]\b|chaparr|\bpetis", te) else None
    if e is not None:
        f["estatura"] = round(min(2.15, max(1.45, e)), 3)
        if abs(e - f["estatura"]) > .005:
            avisos.append("La estatura va de 1,45 a 2,15 m: lo dejé en %.2f." % f["estatura"])
    # origen y piel
    o = llano(d.get("origen", ""))
    if o:
        for r, x in ORIGEN:
            if re.search(r, o):
                f["macro"]["raza"] = dict(zip(RAZAS, x))
                f["piel"]["tono"] = list(PIEL_ORIGEN.get(x, (.80, .625, .49)))
                break
        else:
            no.append("origen («%s»)" % o)
    p = llano(d.get("piel", ""))
    if p:
        r = re.search(r"#([0-9a-f]{6})", p)
        if r:
            f["piel"]["tono"] = [int(r.group(1)[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        else:
            for r, x in PIEL:
                if re.search(r, p):
                    f["piel"]["tono"] = list(x)
                    if antes is None and not o and x[0] < .46:
                        f["macro"]["raza"] = dict(zip(RAZAS, (.2, .05, .75)))
                    break
            else:
                no.append("piel («%s»)" % p)
        if re.search(r"peca", p):
            f["pecas"] = True
    cu = re.sub(r"\b1[.,]\d+\s*(m|metros)?\b|\balt[oa]\b|\bbaj(it)?[oa]\b|\bestatura\b|\bmujer\b|\bhombre\b|\d+ anos", " ", llano(d.get("cuerpo", "")))
    _describir(f, cu, CUERPO, CUERPO_GENERAL, no, "cuerpo")
    ca = llano(d.get("cara", ""))
    if re.search(r"peca", ca):
        f["pecas"] = not re.search(r"sin peca", ca)
    limpio, de_ojos = [], False
    for t in trozos(ca):
        de_ojos = re.search(r"\bojos?\b", t) is not None or (de_ojos and not re.search(r"nariz|boca|labio|ceja|pomul|menton|barbilla|mandibul|quijada|mejilla|cachete|cara|rostro|frente|oreja|barba|bigote|pelo|pestan|papada|ojera|peca", t)
                                                                and re.search(r"\bcolor|expresiv|rasgad|almendrad|grande|chico|pequen|" + "|".join(r for r, _ in OJOS), t))
        if de_ojos and "ojo" not in t:
            t = "ojos " + t                                        # «ojos grandes y de color verde»
        if re.search(r"peca", t):
            continue
        if re.search(r"lunar|cicatriz|tatuaj|piercing|arete", t):
            avisos.append("Lunares, cicatrices, tatuajes y aretes no los tengo.")
            continue
        if de_ojos:
            for r, x in OJOS:
                if re.search(r, t):
                    f["ojos"] = list(x)
                    t = re.sub(r + r"\w*|esmeralda|de color|intens\w+|profund\w+", "", t)
                    if not re.search(r"grand|chic|rasg|almend|achin|caid|separ|junt|hund|expres|redond|pequen|alarg|salton|triste|abiert", t):
                        t = ""
                    break
        if re.search(r"barba|bigote|candado|perilla", t):
            d["barba"] = (llano(d.get("barba", "")) + " " + t).strip()
            t = ""
        if t:
            limpio.append(t)
    _describir(f, ", ".join(limpio), CARA, (), no, "cara")
    oj = llano(d.get("ojos", ""))
    if oj:
        for r, x in OJOS:
            if re.search(r, oj):
                f["ojos"] = list(x)
                break
        else:
            r = re.search(r"#([0-9a-f]{6})", oj)
            if r:
                f["ojos"] = [int(r.group(1)[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        forma = re.sub("|".join(r for r, _ in OJOS) + r"|\bojos?\b|clar[oa]s?|os\b", " ", oj).strip()
        if len(forma) > 3:
            _describir(f, "ojos " + forma, CARA, (), no, "ojos")
    # pelo
    pe = llano(d.get("pelo", ""))
    if pe:
        s = _pelo_estilo(pe, f["sexo"])
        c = next((x for r, x in PELO_COLOR if re.search(r, pe)), None)
        r = re.search(r"#([0-9a-f]{6})", pe)
        if r:
            c = [(int(r.group(1)[i:i + 2], 16) / 255) ** 2.2 for i in (0, 2, 4)]
        if s:
            f["pelo"]["estilo"] = s
        if c:
            f["pelo"]["color"] = list(c)
        if not s and not c:
            no.append("pelo («%s»)" % pe)
    # barba
    b = llano(d.get("barba", ""))
    if b:
        if re.search(r"^\s*(no|ningun|sin)\b|afeitad|lampin", b):
            f["barba"] = {}
        elif m:
            avisos.append("La barba solo la tengo para hombre.")
        else:
            c = next((list(x) for r, x in PELO_COLOR if re.search(r, b)), None)
            n = {"piezas": []}
            if re.search(r"candado|perilla|chiv", b):
                n["pintada"] = {"forma": "candado", "largo": "corta"}
            elif re.search(r"dias|incipient|corta|recortad|cort[oa]|rasurad|sombra|liger|poca|descuidad", b):
                n["pintada"] = {"forma": "barba", "largo": "dias" if re.search(r"dias|incipient|sombra|liger|poca|descuidad", b) else "corta"}
            elif re.search(r"larg|viking|frondos", b):
                n["piezas"] = ["barba", "barba_larga"]
            elif re.search(r"bigote", b) and not re.search(r"barba", b):
                if re.search(r"fin[oa]|delgad", b):
                    n["pintada"] = {"forma": "bigote", "largo": "corta"}
                else:
                    n["piezas"] = ["bigote"]
            else:
                n["piezas"] = ["barba"]
            if c:
                n["color"] = c
            f["barba"] = n
    # maquillaje
    q = llano(d.get("maquillaje", ""))
    if q:
        mq = {}
        if not re.search(r"^\s*(no|sin|ningun)\b", q):
            mq["fuerza"] = 1.25 if re.search(r"intens|fuerte|noche|cargad", q) else .6 if re.search(r"natural|suave|liger|discret", q) else 1
            tl = " ".join(t for t in re.split(r"[,;.]| y | con ", q) if re.search(r"labi|lapiz|boca|pinta", t))
            mq["labios"] = next((list(c) for r, c in ((r"vino|guinda|oscur|granate|borgon", (.36, .07, .11)), (r"roj", (.74, .06, .09)), (r"fucsia", (.80, .10, .38)), (r"rosa", (.86, .42, .46)), (r"nude|natural|beige", (.72, .44, .36)),
                                                        (r"negr", (.08, .05, .06)), (r"coral|naranj", (.88, .36, .24)), (r"morad|violet", (.40, .12, .40))) if re.search(r, tl)), [.70, .36, .34])
            if re.search(r"sombra|ahumad|delinead|parpado|ojos|smoky|noche|intens", q):
                to = " ".join(t for t in re.split(r"[,;.]| y | con ", q) if re.search(r"sombra|ahum|deline|parpad|ojo", t))
                mq["ojos"] = next((list(c) for r, c in ((r"dorad", (.70, .52, .22)), (r"azul", (.16, .24, .55)), (r"rosa", (.80, .45, .50)), (r"marron|cafe", (.34, .20, .13)), (r"verd", (.16, .38, .22)), (r"morad|violet", (.36, .18, .44)))
                                   if re.search(r, to)), [.10, .08, .09])
                f["pestanas"] = 3
            if re.search(r"rubor|colorete|mejilla|complet", q):
                mq["mejillas"] = [.86, .42, .40]
        f["maquillaje"] = mq
    # ropa
    _ropa(f, d, avisos, no)
    _base_piel(f)
    return f, list(dict.fromkeys(avisos)), no


def _solo_adjetivos(t):
    """«negro», «ajustado», «de cuero»: algo que se dice de la prenda anterior, no otra prenda."""
    r = re.sub("|".join(r for r, _ in COLORES_ROPA) + "|" + ESTAMPADO, " ", t)
    r = re.sub(r"\b(color|tono|muy|mas|oscur|clar|cort|larg|ajustad|cenid|suelt|elegante|sexy|gastad|rot|viej|entallad|liger|algodon|cuero|seda|encaje|lino|fin|gruesa?|ancha?|simple|sencill|nuev|lis|brillante|transparente)\w{0,3}\b", " ", r)
    return all(len(x) <= 3 for x in r.split())


def _ropa(f, d, avisos, no):
    from . import gente
    P = gente.info()["piezas"]
    t0 = llano(d.get("ropa", ""))
    if t0:
        nuevas, quitar, partes = [], set(), []
        for t in [x.strip() for x in re.split(r"[,;.\n]+|\s+y\s+|\s+con\s+(?!cuello|vuelo|flor|raya|estamp|manga|tirante|cerquillo|capucha|bolsillo|dibujo|falda|pantalon|corbata|abertura|recorte|calado)", t0) if x.strip()]:
            if partes and _solo_adjetivos(t):
                partes[-1] += " " + t                                # «vestido negro corto» + «ajustado»
            else:
                partes.append(t)
        for t in partes:
            acc = _accesorios(t)
            if acc:
                d["accesorios"] = (llano(d.get("accesorios", "")) + ", " + t).strip(", ")
                continue
            q, aviso = _prendas(t, f["sexo"])
            if aviso:
                avisos.append(aviso)
            if q is None:
                avisos.append("No tengo «%s»." % t)
                continue
            c, dib = _color(t), bool(re.search(ESTAMPADO, t))
            for ide, mas in q:
                if ide[0] == "-":
                    quitar.add(ide[1:])
                    continue
                if ide == "+corbata":
                    if not any(r["pieza"] in ("saco_h", "saco_m") for r in nuevas):
                        avisos.append("La corbata solo la tengo con saco o terno.")
                    for r in nuevas:
                        if r["pieza"] in ("saco_h", "saco_m"):
                            r["corbata"] = True
                            r.setdefault("zonas", {})["2"] = c or "vino"
                    continue
                r = {"pieza": ide}
                if mas.get("color") or c:
                    r["color"] = mas.get("color") or c
                if dib:
                    r["dibujo"] = True
                if mas.get("abierto"):
                    r["abierto"] = True
                if "corbata" in mas:
                    r["corbata"] = mas["corbata"]
                nuevas.append(r)
        hay = {P[r["pieza"]]["clase"] for r in nuevas} | quitar
        if "entero" in hay:
            hay |= {"arriba", "abajo"}
        if hay & {"arriba", "abajo"}:
            hay.add("entero")
        por = {}
        encima = next((r for r in nuevas if r["pieza"] in ("saco_h", "saco_m", "casaca")), None)
        for r in nuevas:                                            # si se repite una clase, manda la última
            c = P[r["pieza"]]["clase"]
            if c == "arriba" and encima is not None and r is not encima:   # la camisa va debajo del saco o la casaca
                if r.get("color"):
                    encima.setdefault("zonas", {})["1"] = r["color"]
                continue
            por[c] = r
        if "entero" in por:
            por.pop("arriba", None), por.pop("abajo", None)
        eran = {P[r["pieza"]]["clase"]: r for r in f["ropa"]}
        if d.get("_nuevo"):
            eran.pop("calzado")                                     # a un personaje nuevo se le ponen zapatos que combinen
        final = {c: r for c, r in eran.items() if c not in hay}
        final.update(por)
        nf = vacia("", f["sexo"])["ropa"]
        if "entero" not in final:                                   # nadie se queda a medio vestir
            if "abajo" not in final:
                final["abajo"] = nf[1]
            if "arriba" not in final and "arriba" not in quitar:
                final["arriba"] = nf[0]
        if "calzado" not in final and "calzado" not in quitar:
            formal = {"saco_h", "saco_m", "esmoquin", "pantalon_h"} & {r["pieza"] for r in final.values()}
            vest = f["sexo"] == MUJER and ("entero" in final or P[final["abajo"]["pieza"]].get("falda")) and final.get("entero", {}).get("pieza") != "overol"
            final["calzado"] = {"pieza": "zapatos_finos"} if formal else {"pieza": "balerinas"} if vest else nf[2]
        f["ropa"] = [final[c] for c in ("calzado", "abajo", "entero", "arriba") if c in final]
    a0 = llano(d.get("accesorios", ""))
    if a0:
        if re.search(r"^\s*(no|sin|ningun)", a0) and not _accesorios(re.sub(r"sin ", "", a0)):
            f["accesorios"] = []
        for t in trozos(a0):
            k = _accesorios(t)
            if k is None:
                if not re.search(r"^\s*(no|sin|ningun)", t):
                    avisos.append("No tengo «%s»." % t)
                continue
            clase = P[k]["clase"]
            f["accesorios"] = [r for r in f["accesorios"] if P[r["pieza"]]["clase"] != clase]
            if not re.search(r"\bsin\b|quita", t):
                r = {"pieza": k}
                c = _color(re.sub(r"de sol|oscur[oa]s", "", t))
                if c:
                    r["color"] = c
                f["accesorios"].append(r)


NOMBRES = {
    "camiseta_h": "polo", "camiseta_m": "polo", "camiseta_ancha": "polo ancho", "manga_larga": "polo de manga larga", "camisa_h": "camisa", "camisa_m": "blusa", "polo": "polo con cuello", "chompa": "chompa", "casaca": "casaca",
    "saco_h": "saco", "saco_m": "saco", "top": "top", "tirantes": "polo sin mangas", "corse": "corsé", "halter": "top de cuello alto", "jean_h": "jean", "jean_m": "jean", "bermuda": "bermuda", "pantalon_h": "pantalón de vestir",
    "pantalon_m": "pantalón de vestir", "cargo": "pantalón cargo", "buzo": "pantalón de buzo", "leggings": "leggings", "short": "short", "falda": "falda", "falda_vuelo": "falda con vuelo", "falda_larga": "falda larga", "minifalda": "minifalda",
    "vestido": "vestido", "vestido_manga": "vestido con mangas", "vestido_vuelo": "vestido con vuelo", "vestido_corto": "vestido corto", "vestido_ajustado": "vestido ajustado", "vestido_largo": "vestido largo", "vestido_gala": "vestido de gala",
    "bata": "bata", "overol": "overol", "esmoquin": "esmoquin", "zapatos": "zapatos", "zapatos_finos": "zapatos de vestir", "zapatillas": "zapatillas", "botines_m": "botines", "botines_h": "botines", "balerinas": "balerinas", "botas": "botas",
    "sandalias": "zapatos con tira", "lentes": "lentes", "lentes_finos": "lentes finos", "lentes_sol": "lentes de sol", "sombrero": "sombrero", "boina": "boina", "gorra": "gorra",
}


def resumen(f):
    """La ficha en una línea, para que la IA sepa cómo es."""
    r = [NOMBRES.get(x["pieza"], x["pieza"]) + (" " + str(x["color"]).replace("_", " ") if x.get("color") else "") for x in f["ropa"] + f.get("accesorios", [])]
    b = f.get("barba", {})
    return "%s, %d años, %.2f m, pelo %s%s, lleva %s" % ("mujer" if f["sexo"] == MUJER else "hombre", f["edad"], f["estatura"], f["pelo"]["estilo"].replace("_", " "),
                                                       ", con barba" if b.get("piezas") or b.get("pintada") else "", ", ".join(r))


_R = dict(zip(RAZAS, (1.0, 0.0, 0.0)))
INCLUIDOS = {
    "Damian": {"nombre": "Damián", "sexo": HOMBRE, "edad": 19, "estatura": 1.65, "macro": {"sexo": 1.0, "edad": .5, "musculo": .42, "peso": .32, "proporcion": .6, "busto": .5, "firmeza": .5, "raza": _R}, "detalles": {},
               "piel": {"base": "piel_y_c_h2", "tono": None}, "ojos": [.36, .21, .11], "cejas": 1, "pestanas": 1, "pelo": {"estilo": "corto", "color": [.05, .032, .022]}, "barba": {}, "maquillaje": {},
               "ropa": [{"pieza": "zapatos", "color": "negro"}, {"pieza": "jean_h"}, {"pieza": "camiseta_ancha", "color": "negro"}], "accesorios": []},
    "Sondra": {"nombre": "Sondra", "sexo": MUJER, "edad": 37, "estatura": 1.70, "macro": {"sexo": 0.0, "edad": .592, "musculo": .45, "peso": .56, "proporcion": .72, "busto": .62, "firmeza": .55, "raza": _R}, "detalles": {},
               "piel": {"base": "piel_m_c_m", "tono": None}, "ojos": [.36, .21, .11], "cejas": 10, "pestanas": 1, "pelo": {"estilo": "largo", "color": [.045, .022, .014]}, "barba": {}, "maquillaje": {},
               "ropa": [{"pieza": "zapatos_finos"}, {"pieza": "falda", "color": "negro"}, {"pieza": "camisa_m", "color": "crema"}], "accesorios": []},
}
