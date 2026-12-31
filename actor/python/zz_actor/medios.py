# SPDX-License-Identifier: GPL-2.0-or-later
"""Las llamadas por internet: Venice (piensa), Nano Banana de Google (fotos) y Kling por fal (videos).

Las direcciones son fijas a propósito: las fotos y los videos salen solo de estos dos servicios, que revisan
lo que se les pide. Las claves vienen del llavero del iPhone y nunca se escriben en un archivo ni en un aviso.
"""
import base64
import json
import os
import ssl
import time
import urllib.error
import urllib.request

VENICE = "https://api.venice.ai/api/v1"
GEMINI = "https://generativelanguage.googleapis.com/v1"
FAL_COLA, FAL_REST = "https://queue.fal.run", "https://rest.fal.ai"
MODELO_FOTO = "gemini-nano-banana-3"
MODELO_FOTO_2 = "gemini-3.1-flash-image"      # si el primero no está disponible para esa cuenta
MODELO_VIDEO = "fal-ai/kling-video/v3/standard/motion-control"

# Precios publicados (diciembre de 2026), en dólares. Son para avisar antes de gastar.
PRECIO_FOTO = {"1K": .034, "2K": .051, "4K": .113}
PRECIO_VIDEO_SEG = .126
DOLAR = 3.5

_ssl = None


class Problema(Exception):
    """Un error que se le puede contar al usuario tal cual."""


class Ocupado(Problema):
    """El modelo no está disponible ahora: se puede probar con otro."""


class SinConexion(Problema):
    """Se cortó internet (o iOS durmió la app): lo pedido puede seguir en marcha allá."""


def _contexto():
    global _ssl
    if _ssl is None:
        try:
            import certifi
            _ssl = ssl.create_default_context(cafile=certifi.where())
        except Exception:
            _ssl = ssl.create_default_context()
    return _ssl


def pedir(metodo, url, cab=None, cuerpo=None, espera=120):
    """Devuelve (código, bytes). cuerpo: dict (se manda como JSON) o bytes."""
    cab = dict(cab or {})
    cab.setdefault("User-Agent", "ModoActor/1.0")
    if isinstance(cuerpo, (dict, list)):
        cuerpo = json.dumps(cuerpo).encode("utf-8")
        cab.setdefault("Content-Type", "application/json")
    r = urllib.request.Request(url, data=cuerpo, method=metodo, headers=cab)
    try:
        with urllib.request.urlopen(r, timeout=espera, context=_contexto() if url.startswith("https") else None) as x:
            return x.status, x.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()
    except (urllib.error.URLError, TimeoutError, ConnectionError, OSError) as e:
        raise SinConexion("No hay conexión con el servicio. Revisa tu internet y prueba otra vez.") from e


def _json(b):
    try:
        return json.loads(b.decode("utf-8"))
    except (ValueError, UnicodeDecodeError):
        return {}


def _detalle(b):
    j = _json(b)
    e = j.get("error", j.get("detail", j.get("message", ""))) if isinstance(j, dict) else ""
    if isinstance(e, dict):
        e = e.get("message") or e.get("msg") or ""
    if isinstance(e, list):
        e = "; ".join(str(x.get("msg", x)) if isinstance(x, dict) else str(x) for x in e)
    return str(e)[:300]


def revisar(quien, st, b):
    if st in (200, 201, 202):
        return
    d = _detalle(b)
    m = d.lower()
    if st == 402 or any(x in m for x in ("insufficient", "balance", "prepayment", "credits are depleted", "billing")):
        raise Problema("Tu cuenta de %s no tiene saldo o le falta activar el pago. Arréglalo en su página.%s" % (quien, " (" + d + ")" if d else ""))
    if st in (401, 403) or "api key not valid" in m:
        raise Problema("La clave de %s no sirve o no tiene permiso. Revísala en Ajustes.%s" % (quien, " (" + d + ")" if d else ""))
    if st == 429:
        raise Problema("%s dice que hay demasiados pedidos o que se acabó la cuota. Espera un minuto; si sigue, revisa tu saldo ahí." % quien)
    if st >= 500:
        raise Problema("%s está fallando en este momento (%d). Prueba en un rato." % (quien, st))
    raise Problema("%s no aceptó el pedido (%d). %s" % (quien, st, d))


def soles(usd):
    return "S/ %.2f" % (usd * DOLAR)


# ---------------------------------------------------------------- Venice
def _venice(clave):
    return {"Authorization": "Bearer " + clave}


def venice_saldo(clave):
    """Prueba la clave y dice cuántos dólares de API quedan (None si Venice no lo dice)."""
    st, b = pedir("GET", VENICE + "/api_keys/rate_limits", _venice(clave), espera=30)
    if st == 404:
        return None
    revisar("Venice", st, b)
    s = (_json(b).get("data") or {}).get("balances") or {}
    v = [float(s[k]) for k in ("USD", "DIEM", "BUNDLED_CREDITS") if isinstance(s.get(k), (int, float, str)) and str(s.get(k)).replace(".", "", 1).replace("-", "", 1).isdigit()]
    return sum(v) if v else None


# Los que mejor van para esto (diciembre de 2026), del más indicado al menos. Si alguno ya no está, se busca parecido.
RAPIDOS = ("deepseek-v4-1-flash-1214-unrestricted", "deepseek-v4-1-flash-1017-uncensored", "deepseek-v4-1-flash-uncensored", "glm-5-3-flash-uncensored")
FUERTES = ("obliteratus-kimi-k3-1-pro", "arlen-1", "kimi-k3-1-pro", "grok-4-7")
APODOS = {"deepseek-v4-1-flash-1214-unrestricted": "DeepSeek V4.1 sin censura · rápido y barato", "obliteratus-kimi-k3-1-pro": "Kimi K3.1 Pro sin censura · el más listo"}


def venice_modelos(clave):
    """Los modelos de texto que saben usar herramientas, del más indicado al menos."""
    st, b = pedir("GET", VENICE + "/models?type=text", _venice(clave), espera=30)
    revisar("Venice", st, b)
    out = []
    for m in _json(b).get("data", []):
        e = m.get("model_spec") or {}
        c = e.get("capabilities") or {}
        if not c.get("supportsFunctionCalling") or e.get("offline"):
            continue
        p = e.get("pricing") or {}
        usd = lambda k: float((p.get(k) or {}).get("usd") or 0)
        ent, sal, i = usd("input"), usd("output"), m.get("id", "")
        t = e.get("traits") or []
        nombre = e.get("name") or i
        libre = bool(m.get("uncensored") or e.get("uncensored")) or any(x in (i + nombre).lower() for x in ("uncensored", "unrestricted", "obliterat", "abliterat"))
        ctx = float(m.get("context_length") or e.get("availableContextTokens") or 0)
        n = 3 * ("function_calling_default" in t) + 2 * ("most_intelligent" in t) + 1 * ("default" in t) + 2.5 * bool(c.get("supportsVision"))
        n -= 3 * bool(e.get("beta") or e.get("betaModel")) + 2 * bool(e.get("deprecation")) + max(0.0, sal - 3) * .5
        n += .5 * bool(c.get("supportsReasoning")) + (ctx >= 100000) + 3 * libre
        if i in RAPIDOS:
            n += 100 - 5 * RAPIDOS.index(i)
        elif i in FUERTES:
            n += 60 - 5 * FUERTES.index(i)
        fuerzas = c.get("reasoningEffortOptions") or []
        out.append({"id": i, "nombre": APODOS.get(i) or nombre + (" · sin censura" if libre and "nrestricted" not in nombre and "ncensored" not in nombre else ""), "ve": bool(c.get("supportsVision")),
                    "puntos": n, "entrada": ent, "entrada_guardada": usd("cache_input") or ent * .25, "salida": sal, "fuerte": i in FUERTES, "libre": libre,
                    "piensa": [x for x in fuerzas if isinstance(x, str)] if c.get("supportsReasoningEffort") else [], "tope": int(e.get("maxCompletionTokens") or c.get("maxCompletionTokens") or 0)})
    out.sort(key=lambda m: -m["puntos"])
    return out


def venice_pensar(clave, modelo, mensajes, herramientas, parar=lambda: False):
    """Una vuelta de conversación. modelo: uno de los de venice_modelos. Devuelve (mensaje, consumo)."""
    cuerpo = {"model": modelo["id"], "messages": mensajes, "tools": herramientas, "tool_choice": "auto", "max_completion_tokens": min(16000, modelo["tope"] or 16000),
              "temperature": .7, "prompt_cache_key": "modo-actor", "venice_parameters": {"include_venice_system_prompt": False}}
    fuerza = next((x for x in (("medium", "low", "high") if modelo["fuerte"] else ("low", "medium", "high")) if x in modelo["piensa"]), None)
    if fuerza:
        cuerpo["reasoning_effort"] = fuerza
    intento = quitados = 0
    while True:
        try:
            st, b = pedir("POST", VENICE + "/chat/completions", _venice(clave), cuerpo, espera=300)
        except SinConexion:  # al volver de otra app la conexión vieja está cortada: se pide de nuevo
            intento += 1
            if intento > 2 or parar():
                raise
            time.sleep(1.5)
            continue
        if parar():
            return {}, {}
        d = _detalle(b).lower() if st == 400 else ""
        if d and quitados < 5:  # algún modelo no acepta algún dato de más: se le quita y se pide de nuevo
            sobra = next((k for k in ("reasoning_effort", "prompt_cache_key", "temperature") if k in cuerpo and k.split("_")[0] in d), None)
            quitados += 1
            if sobra:
                cuerpo.pop(sobra)
                continue
            if any("reasoning_content" in m for m in cuerpo["messages"]):
                cuerpo["messages"] = [{k: v for k, v in m.items() if k != "reasoning_content"} for m in cuerpo["messages"]]
                continue
            if "max" in d and "token" in d and cuerpo["max_completion_tokens"] > 4096:
                cuerpo["max_completion_tokens"] = 4096
                continue
        if st in (429, 500, 502, 503, 504, 529) and intento < 3:
            intento += 1
            time.sleep(2.5 * intento)
            continue
        break
    if st == 404 or st in (429, 500, 502, 503, 504, 529):
        raise Ocupado("Venice no puede usar ese modelo en este momento (%d). Prueba en un rato o elige otro en Ajustes." % st)
    revisar("Venice", st, b)
    j = _json(b)
    try:
        return j["choices"][0]["message"], j.get("usage") or {}
    except (KeyError, IndexError, TypeError):
        raise Problema("Venice respondió algo que no entendí. Prueba con otro modelo en Ajustes.")


# ---------------------------------------------------------------- fotos: Nano Banana
def foto_realista(clave, imagenes, texto, tamano="2K", formato="16:9"):
    """imagenes: lista de bytes JPEG. Devuelve (bytes, extensión)."""
    partes = [{"text": texto}] + [{"inlineData": {"mimeType": "image/jpeg", "data": base64.b64encode(i).decode()}} for i in imagenes]
    cuerpo = {"contents": [{"role": "user", "parts": partes}],
              "generationConfig": {"responseModalities": ["TEXT", "IMAGE"], "imageConfig": {"aspectRatio": formato, "imageSize": tamano}}}
    cab = {"x-goog-api-key": clave}
    for modelo in (MODELO_FOTO, MODELO_FOTO_2):
        st, b = pedir("POST", "%s/models/%s:generateContent" % (GEMINI, modelo), cab, cuerpo, espera=240)
        if st != 404:
            break
    revisar("Google", st, b)
    j = _json(b)
    dicho = []
    for c in j.get("candidates") or []:
        for p in ((c.get("content") or {}).get("parts") or []):
            d = p.get("inlineData") or p.get("inline_data")
            if d and not p.get("thought"):
                mime = d.get("mimeType") or d.get("mime_type") or "image/png"
                return base64.b64decode(d["data"]), ".jpg" if "jpeg" in mime else ".png"
            if p.get("text") and not p.get("thought"):
                dicho.append(p["text"])
    motivo = (j.get("promptFeedback") or {}).get("blockReason") or next((c.get("finishReason") for c in j.get("candidates") or [] if c.get("finishReason") not in (None, "STOP")), "")
    raise Problema("Google no quiso hacer esa foto%s. Cambia el pedido y prueba otra vez.%s" % (
        " (la frenó su filtro)" if motivo else "", " Dijo: " + " ".join(dicho)[:200] if dicho else ""))


def gemini_probar(clave):
    st, b = pedir("GET", "%s/models/%s" % (GEMINI, MODELO_FOTO), {"x-goog-api-key": clave}, espera=30)
    if st == 404:
        st, b = pedir("GET", "%s/models/%s" % (GEMINI, MODELO_FOTO_2), {"x-goog-api-key": clave}, espera=30)
    revisar("Google", st, b)


# ---------------------------------------------------------------- videos: Kling por fal
def _fal(clave):
    return {"Authorization": "Key " + clave, "Accept": "application/json"}


def fal_subir(clave, datos, tipo, nombre):
    """Sube un archivo para que Kling lo lea. fal lo borra solo a las 24 horas."""
    vida = json.dumps({"expiration_duration_seconds": 86400})
    cab = dict(_fal(clave), **{"X-Fal-Object-Lifecycle": vida, "X-Fal-Object-Lifecycle-Preference": vida})
    st, b = pedir("POST", FAL_REST + "/storage/upload/initiate?storage_type=gcs", cab, {"file_name": nombre, "content_type": tipo}, espera=60)
    revisar("fal", st, b)
    j = _json(b)
    st, b = pedir("PUT", j["upload_url"], {"Content-Type": tipo}, datos, espera=300)
    revisar("fal", st, b)
    return j["file_url"]


def video_realista(clave, foto, tipo_foto, mp4, texto, avisar=lambda t: None, parar=lambda: False, pedido=lambda j: None):
    """La foto manda cómo se ve; el video de Blender, cómo se mueve. Devuelve los bytes del MP4.
    pedido(j): se llama apenas fal lo acepta (ahí ya cuesta), para poder recuperarlo si la app se cierra."""
    avisar("Subiendo tu toma…")
    u_foto = fal_subir(clave, foto, tipo_foto, "personaje" + (".jpg" if "jpeg" in tipo_foto else ".png"))
    u_video = fal_subir(clave, mp4, "video/mp4", "toma.mp4")
    st, b = pedir("POST", "%s/%s" % (FAL_COLA, MODELO_VIDEO), _fal(clave), {
        "image_url": u_foto, "video_url": u_video, "character_orientation": "video", "prompt": texto, "keep_original_sound": False}, espera=120)
    revisar("fal", st, b)
    j = {k: str(v) for k, v in _json(b).items() if k in ("status_url", "response_url", "cancel_url")}
    pedido(j)
    return esperar_video(clave, j, avisar, parar)


def esperar_video(clave, j, avisar=lambda t: None, parar=lambda: False):
    """Espera un video ya pedido a fal y lo baja. None si se canceló."""
    if len(j) < 3 or not all(u.startswith(FAL_COLA + "/") for u in j.values()):  # la clave solo viaja a fal
        raise Problema("fal respondió algo que no entendí. Mira el video en tu cuenta de fal, en el historial.")
    t0 = time.time()
    fallas = 0
    while True:
        if parar():
            pedir("PUT", j["cancel_url"], _fal(clave), {}, espera=30)
            return None
        time.sleep(4)
        try:
            st, b = pedir("GET", j["status_url"], _fal(clave), espera=60)
        except SinConexion:
            fallas += 1
            if fallas > 12:
                raise
            continue
        fallas = 0
        e = _json(b).get("status")
        m = int(time.time() - t0)
        avisar("Haciendo el video… %d:%02d (suele tardar varios minutos)" % (m // 60, m % 60) if e != "IN_QUEUE" else "En la fila de Kling… %d:%02d" % (m // 60, m % 60))
        if e == "COMPLETED":
            break
        if st >= 400 and st != 429 and st < 500:
            revisar("fal", st, b)
        if time.time() - t0 > 3000:
            raise SinConexion("El video está tardando demasiado. Lo busco otra vez cuando vuelvas a abrir Blender.")
    st, b = pedir("GET", j["response_url"], _fal(clave), espera=120)
    if st == 422:
        raise Problema("Kling no aceptó esa foto o ese movimiento (%s). Prueba con el cuerpo entero bien visible." % (_detalle(b) or "sin detalle"))
    revisar("fal", st, b)
    v = (_json(b).get("video") or {}).get("url")
    if not v:
        raise Problema("Kling terminó, pero no mandó el video.")
    for i in range(3):
        try:
            st, b = pedir("GET", v, espera=300)
            break
        except SinConexion:
            if i == 2:
                raise
            time.sleep(3)
    revisar("fal", st, b)
    return b


def fal_probar(clave):
    """Prueba la clave sin gastar: pregunta por un pedido que no existe."""
    st, b = pedir("POST", FAL_REST + "/storage/auth/token?storage_type=fal-cdn-v3", _fal(clave), {}, espera=30)
    revisar("fal", st, b)
