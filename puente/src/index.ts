// PUENTE CLAUDE <-> BLENDER de Jairo (iPhone y Android), en Cloudflare Workers.
// Version 2.0. Hecho por Claude para Jairo.
//
// Todo pasa por un solo "buzon" (un Durable Object con su base SQLite):
//   - Claude deja ordenes por /mcp/<clave> (conector MCP de Claude).
//   - Blender pregunta por ordenes en /b/<clave>/cola y entrega el resultado en /b/<clave>/resultado.
//   - La clave se crea sola la primera vez en la pagina principal: nunca va en el codigo.
// Es compatible con el puente anterior de Val Town (mismas rutas y herramientas).

import { DurableObject } from "cloudflare:workers";

const VERSION = "2.0.0";
const ESPERA_RESPUESTA_MS = 40_000; // cuanto espera Claude a que Blender responda
const ESPERA_ORDEN_MAX_S = 20; // lo mas que espera Blender por una orden nueva en una pregunta
const CADUCA_ORDEN_MS = 120_000; // una orden no recogida en 2 minutos ya no se ejecuta
const BLENDER_VIVO_MS = 75_000; // si Blender no pregunto en este tiempo, esta desconectado
const ESQUEMA_IPHONE = "blenderjairo"; // la app del iPhone se abre con blenderjairo://puente?...

export interface Env {
  BUZON: DurableObjectNamespace<Buzon>;
}

export default {
  async fetch(req: Request, env: Env): Promise<Response> {
    const id = env.BUZON.idFromName("buzon");
    return env.BUZON.get(id).fetch(req);
  },
} satisfies ExportedHandler<Env>;

type Dispositivo = "iphone" | "android";
type Orden = { id: string; tipo: string; codigo: string; dispositivo: Dispositivo | null };
type Visto = { t: number; info: string; estado: string };

function json(datos: unknown, status = 200): Response {
  return new Response(JSON.stringify(datos), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}
function texto(t: string, status = 200): Response {
  return new Response(t, { status, headers: { "content-type": "text/plain; charset=utf-8" } });
}
function html(cuerpo: string): Response {
  return new Response(cuerpo, { headers: { "content-type": "text/html; charset=utf-8", "cache-control": "no-store" } });
}
function claveNueva(): string {
  const letras = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789";
  const b = new Uint8Array(32);
  crypto.getRandomValues(b);
  let s = "";
  for (const x of b) s += letras[x % letras.length];
  return s;
}
function iguales(a: string, b: string): boolean {
  if (!a || !b || a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}
function dispositivoDe(v: string | null): Dispositivo | null {
  const s = (v || "").toLowerCase();
  if (s.startsWith("iphone") || s === "ios") return "iphone";
  if (s.startsWith("android") || s.startsWith("samsung")) return "android";
  return null;
}
const NOMBRE: Record<Dispositivo, string> = { iphone: "iPhone", android: "Samsung (Android)" };

export class Buzon extends DurableObject<Env> {
  private sql: SqlStorage;
  private vistos = new Map<Dispositivo, Visto>();
  private esperandoOrden: { d: Dispositivo; avisar: () => void }[] = [];
  private esperandoResultado = new Map<string, (() => void)[]>();

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(`CREATE TABLE IF NOT EXISTS config (k TEXT PRIMARY KEY, v TEXT)`);
    this.sql.exec(
      `CREATE TABLE IF NOT EXISTS ordenes (id TEXT PRIMARY KEY, creado INTEGER, tipo TEXT, codigo TEXT,
       estado TEXT, resultado TEXT, dispositivo TEXT)`,
    );
    this.sql.exec(`CREATE TABLE IF NOT EXISTS imagenes (id TEXT PRIMARY KEY, creado INTEGER, mime TEXT, datos TEXT)`);
    this.sql.exec(`CREATE TABLE IF NOT EXISTS vistos (d TEXT PRIMARY KEY, t INTEGER, info TEXT, estado TEXT)`);
    for (const f of this.sql.exec(`SELECT d, t, info, estado FROM vistos`).toArray()) {
      this.vistos.set(f.d as Dispositivo, { t: Number(f.t), info: String(f.info), estado: String(f.estado) });
    }
  }

  // ---------- clave ----------
  private clave(): string {
    const f = this.sql.exec(`SELECT v FROM config WHERE k = 'clave'`).toArray()[0];
    return f ? String(f.v) : "";
  }
  private claveCorrecta(k: string | undefined): boolean {
    const c = this.clave();
    return c.length >= 16 && !!k && iguales(c, k);
  }

  // ---------- quien esta conectado ----------
  private marcarVisto(d: Dispositivo, info: string, estado: string) {
    const ahora = Date.now();
    const antes = this.vistos.get(d);
    this.vistos.set(d, { t: ahora, info, estado });
    // a la base solo de vez en cuando (para no escribir en cada pregunta)
    if (!antes || ahora - antes.t > 30_000 || antes.estado !== estado) {
      this.sql.exec(
        `INSERT INTO vistos (d, t, info, estado) VALUES (?, ?, ?, ?)
         ON CONFLICT(d) DO UPDATE SET t = excluded.t, info = excluded.info, estado = excluded.estado`,
        d, ahora, info, estado,
      );
    }
  }
  private conectados(): Dispositivo[] {
    const ahora = Date.now();
    return (["iphone", "android"] as Dispositivo[]).filter((d) => {
      const v = this.vistos.get(d);
      return v && ahora - v.t < BLENDER_VIVO_MS;
    });
  }
  private resumenConexion(): string {
    const ahora = Date.now();
    const partes: string[] = [];
    for (const d of ["iphone", "android"] as Dispositivo[]) {
      const v = this.vistos.get(d);
      if (!v) continue;
      const hace = Math.round((ahora - v.t) / 1000);
      const vivo = ahora - v.t < BLENDER_VIVO_MS;
      partes.push(
        `${NOMBRE[d]}: ${vivo ? "conectado" : "desconectado"} (ultima senal hace ${hace} s` +
          (v.estado ? `, ${v.estado}` : "") + (v.info ? `, ${v.info}` : "") + ")",
      );
    }
    return partes.length ? partes.join("\n") : "Ningun Blender se ha conectado todavia.";
  }

  // ---------- ordenes ----------
  private crearOrden(tipo: string, codigo: string, dispositivo: Dispositivo | null): string {
    const id = crypto.randomUUID();
    this.sql.exec(
      `INSERT INTO ordenes (id, creado, tipo, codigo, estado, resultado, dispositivo) VALUES (?, ?, ?, ?, 'pendiente', NULL, ?)`,
      id, Date.now(), tipo, codigo, dispositivo,
    );
    // despierta a los Blender que estan esperando
    const quedan: typeof this.esperandoOrden = [];
    for (const w of this.esperandoOrden) {
      if (!dispositivo || w.d === dispositivo) w.avisar();
      else quedan.push(w);
    }
    this.esperandoOrden = quedan;
    return id;
  }
  private tomarOrden(d: Dispositivo): Orden | null {
    this.sql.exec(
      `UPDATE ordenes SET estado = 'caducada' WHERE estado = 'pendiente' AND creado < ?`,
      Date.now() - CADUCA_ORDEN_MS,
    );
    const f = this.sql
      .exec(
        `SELECT id, tipo, codigo, dispositivo FROM ordenes WHERE estado = 'pendiente'
         AND (dispositivo IS NULL OR dispositivo = ?) ORDER BY creado ASC LIMIT 1`,
        d,
      )
      .toArray()[0];
    if (!f) return null;
    this.sql.exec(`UPDATE ordenes SET estado = 'enviada' WHERE id = ?`, f.id);
    return { id: String(f.id), tipo: String(f.tipo), codigo: String(f.codigo ?? ""), dispositivo: (f.dispositivo as Dispositivo) ?? null };
  }

  private async cola(url: URL): Promise<Response> {
    const info = (url.searchParams.get("v") || "").slice(0, 60);
    const estado = (url.searchParams.get("e") || "").slice(0, 40);
    // El Blender del Samsung (version anterior) no dice que es: es el de Android.
    const d = dispositivoDe(url.searchParams.get("d")) ?? "android";
    const esperaParam = url.searchParams.get("espera");
    const espera = Math.min(ESPERA_ORDEN_MAX_S, Math.max(0, esperaParam === null ? ESPERA_ORDEN_MAX_S : Number(esperaParam) || 0));
    this.marcarVisto(d, info, estado);
    let orden = this.tomarOrden(d);
    if (!orden && espera > 0) {
      await new Promise<void>((resolver) => {
        const w = { d, avisar: () => { clearTimeout(t); resolver(); } };
        const t = setTimeout(() => {
          this.esperandoOrden = this.esperandoOrden.filter((x) => x !== w);
          resolver();
        }, espera * 1000);
        this.esperandoOrden.push(w);
      });
      orden = this.tomarOrden(d);
      this.marcarVisto(d, info, estado);
    }
    if (!orden) return new Response(null, { status: 204 });
    return json({ id: orden.id, tipo: orden.tipo, codigo: orden.codigo });
  }

  private async guardarResultado(req: Request): Promise<Response> {
    let d: any;
    try {
      d = await req.json();
    } catch {
      return json({ ok: false, error: "JSON invalido" }, 400);
    }
    if (!d || typeof d.id !== "string") return json({ ok: false, error: "falta id" }, 400);
    if (typeof d.imagen === "string" && d.imagen.length > 0) {
      if (d.imagen.length > 1_900_000) {
        d.error = (d.error ? d.error + "\n" : "") + "La imagen era demasiado grande y no se guardo.";
      } else {
        const imgId = crypto.randomUUID();
        this.sql.exec(`INSERT INTO imagenes (id, creado, mime, datos) VALUES (?, ?, ?, ?)`, imgId, Date.now(), d.mime || "image/jpeg", d.imagen);
        d.imagen_id = imgId;
      }
      delete d.imagen;
    }
    this.sql.exec(`UPDATE ordenes SET estado = 'lista', resultado = ? WHERE id = ?`, JSON.stringify(d), d.id);
    // limpieza para no llenar la base
    this.sql.exec(`DELETE FROM imagenes WHERE id NOT IN (SELECT id FROM imagenes ORDER BY creado DESC LIMIT 8)`);
    this.sql.exec(`DELETE FROM ordenes WHERE creado < ?`, Date.now() - 86_400_000);
    for (const avisar of this.esperandoResultado.get(d.id) || []) avisar();
    this.esperandoResultado.delete(d.id);
    return json({ ok: true });
  }

  private async esperarResultado(id: string, ms: number): Promise<any | null> {
    const leer = () => this.sql.exec(`SELECT estado, resultado FROM ordenes WHERE id = ?`, id).toArray()[0];
    const fin = Date.now() + ms;
    while (Date.now() < fin) {
      const f = leer();
      if (f && f.estado === "lista") return JSON.parse(String(f.resultado));
      if (f && f.estado === "caducada") return { ok: false, error: "La orden caduco: Blender no la recogio." };
      await new Promise<void>((resolver) => {
        const t = setTimeout(resolver, Math.min(5000, Math.max(50, fin - Date.now())));
        const lista = this.esperandoResultado.get(id) || [];
        lista.push(() => { clearTimeout(t); resolver(); });
        this.esperandoResultado.set(id, lista);
      });
    }
    return null;
  }

  private imagen(id: string): Response {
    const f = this.sql.exec(`SELECT mime, datos FROM imagenes WHERE id = ?`, id).toArray()[0];
    if (!f) return new Response("No existe", { status: 404 });
    const bin = Uint8Array.from(atob(String(f.datos)), (c) => c.charCodeAt(0));
    return new Response(bin, { headers: { "content-type": String(f.mime || "image/jpeg"), "cache-control": "no-store" } });
  }

  // ---------- lado de Claude (MCP) ----------
  private herramientas() {
    const disp = {
      type: "string",
      enum: ["iphone", "android"],
      description: "A que Blender va: iphone o android (Samsung). Si no se dice, va al que este conectado (si estan los dos, al iPhone).",
    };
    return [
      {
        name: "blender_estado",
        description:
          "Dice que Blender de Jairo esta conectado (iPhone o Samsung) y resume la escena abierta (objetos, camaras). Usalo primero.",
        inputSchema: { type: "object", properties: { dispositivo: disp }, additionalProperties: false },
      },
      {
        name: "blender_ejecutar",
        description:
          "Ejecuta codigo Python (bpy) dentro del Blender 5.3 de Jairo y devuelve lo que imprime o el error. " +
          "Prefiere la API de datos de bpy. Para operadores que necesitan una vista 3D usa: " +
          "with bpy.context.temp_override(**contexto_3d()): ...  Usa print() para devolver informacion. " +
          "En el iPhone en segundo plano no hay tarjeta grafica: evita operadores que dibujen.",
        inputSchema: {
          type: "object",
          properties: { codigo: { type: "string", description: "Codigo Python a ejecutar en Blender" }, dispositivo: disp },
          required: ["codigo"],
          additionalProperties: false,
        },
      },
      {
        name: "blender_captura",
        description:
          "Toma una captura de la vista 3D del Blender de Jairo y la devuelve como imagen, mas un enlace temporal. " +
          "Si el iPhone esta en segundo plano, la imagen la hace el procesador (Cycles, pequena).",
        inputSchema: { type: "object", properties: { dispositivo: disp }, additionalProperties: false },
      },
      {
        name: "blender_render",
        description: "Renderiza la escena desde una camara y devuelve la imagen (mas un enlace temporal). Puede tardar en el celular.",
        inputSchema: {
          type: "object",
          properties: {
            camara: { type: "string", description: "Nombre de la camara (vacio = camara activa)" },
            ancho: { type: "integer", description: "Ancho en pixeles (por defecto 1280)" },
            alto: { type: "integer", description: "Alto en pixeles (por defecto 720)" },
            motor: { type: "string", description: "BLENDER_EEVEE, BLENDER_WORKBENCH o CYCLES (por defecto BLENDER_EEVEE)" },
            dispositivo: disp,
          },
          additionalProperties: false,
        },
      },
      {
        name: "blender_resultado",
        description: "Recupera el resultado de una orden que tardo demasiado, usando su id.",
        inputSchema: { type: "object", properties: { id: { type: "string" } }, required: ["id"], additionalProperties: false },
      },
    ];
  }

  private formatear(res: any, host: string) {
    const contenido: any[] = [];
    let t = res.ok ? "OK" : "ERROR";
    if (res.dispositivo) t += ` (${res.dispositivo})`;
    if (res.salida) t += "\n--- salida ---\n" + res.salida;
    if (res.error) t += "\n--- error ---\n" + res.error;
    if (res.imagen_id) {
      const f = this.sql.exec(`SELECT mime, datos FROM imagenes WHERE id = ?`, res.imagen_id).toArray()[0];
      if (f) {
        contenido.push({ type: "image", data: String(f.datos), mimeType: String(f.mime) });
        t += `\nEnlace temporal de la imagen: https://${host}/img/${res.imagen_id}`;
      }
    }
    contenido.unshift({ type: "text", text: t });
    return { content: contenido, isError: !res.ok };
  }

  private async llamarHerramienta(nombre: string, args: any, host: string) {
    const msg = (t: string, error = false) => ({ content: [{ type: "text", text: t }], isError: error });
    if (nombre === "blender_resultado") {
      const f = this.sql.exec(`SELECT estado, resultado FROM ordenes WHERE id = ?`, String(args?.id || "")).toArray()[0];
      if (!f) return msg("No existe una orden con ese id.", true);
      if (f.estado !== "lista") return msg(`La orden sigue en estado: ${f.estado}. Intenta de nuevo en unos segundos.`);
      return this.formatear(JSON.parse(String(f.resultado)), host);
    }
    const pedido = dispositivoDe(args?.dispositivo ?? null);
    const vivos = this.conectados();
    let destino: Dispositivo | null = pedido;
    if (!destino) destino = vivos.includes("iphone") ? "iphone" : vivos[0] ?? null;
    if (!destino || !vivos.includes(destino)) {
      const quien = pedido ? NOMBRE[pedido] : "Ningun Blender";
      return msg(
        `${quien} NO esta conectado.\n${this.resumenConexion()}\n` +
          `Pidele a Jairo que abra Blender (en el iPhone: que el boton de Claude este en verde).`,
        nombre !== "blender_estado",
      );
    }
    let tipo = "", codigo = "";
    if (nombre === "blender_estado") tipo = "estado";
    else if (nombre === "blender_ejecutar") {
      tipo = "codigo";
      codigo = String(args?.codigo || "");
      if (!codigo.trim()) return msg("Falta el codigo.", true);
    } else if (nombre === "blender_captura") tipo = "captura";
    else if (nombre === "blender_render") {
      tipo = "render";
      const { dispositivo: _d, ...resto } = args || {};
      codigo = JSON.stringify(resto);
    } else return msg(`Herramienta desconocida: ${nombre}`, true);
    const id = this.crearOrden(tipo, codigo, destino);
    const res = await this.esperarResultado(id, ESPERA_RESPUESTA_MS);
    if (!res) return msg(`Blender (${NOMBRE[destino]}) sigue trabajando. Pide el resultado con blender_resultado usando id=${id}`);
    res.dispositivo = NOMBRE[destino];
    const salida = this.formatear(res, host);
    if (nombre === "blender_estado") salida.content[0].text = this.resumenConexion() + "\n" + salida.content[0].text;
    return salida;
  }

  private async manejarMensaje(m: any, host: string) {
    if (!m || typeof m !== "object") return { jsonrpc: "2.0", id: null, error: { code: -32600, message: "Solicitud invalida" } };
    if (m.id === undefined || m.id === null) return null; // notificacion
    const ok = (result: unknown) => ({ jsonrpc: "2.0", id: m.id, result });
    switch (m.method) {
      case "initialize":
        return ok({
          protocolVersion: typeof m.params?.protocolVersion === "string" ? m.params.protocolVersion : "2025-06-18",
          capabilities: { tools: { listChanged: false } },
          serverInfo: { name: "puente-blender-jairo", version: VERSION },
          instructions:
            "Puente al Blender 5.3 de Jairo (iPhone y Samsung/Android). Llama primero a blender_estado. " +
            "Construye con blender_ejecutar y revisa tu trabajo con blender_captura.",
        });
      case "ping":
        return ok({});
      case "tools/list":
        return ok({ tools: this.herramientas() });
      case "tools/call":
        return ok(await this.llamarHerramienta(String(m.params?.name || ""), m.params?.arguments || {}, host));
      case "resources/list":
        return ok({ resources: [] });
      case "prompts/list":
        return ok({ prompts: [] });
      default:
        return { jsonrpc: "2.0", id: m.id, error: { code: -32601, message: `Metodo no soportado: ${m.method}` } };
    }
  }

  private async mcp(req: Request, host: string): Promise<Response> {
    let cuerpo: any;
    try {
      cuerpo = await req.json();
    } catch {
      return json({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "Error de lectura" } }, 400);
    }
    if (Array.isArray(cuerpo)) {
      const salida = [];
      for (const m of cuerpo) {
        const r = await this.manejarMensaje(m, host);
        if (r) salida.push(r);
      }
      return salida.length ? json(salida) : new Response(null, { status: 202 });
    }
    const r = await this.manejarMensaje(cuerpo, host);
    return r ? json(r) : new Response(null, { status: 202 });
  }

  // ---------- consola (pegar codigo de cualquier IA) ----------
  private async ordenConsola(req: Request): Promise<Response> {
    let d: any;
    try {
      d = await req.json();
    } catch {
      return json({ ok: false, error: "JSON invalido" }, 400);
    }
    const tipo = ["codigo", "captura", "estado", "render"].includes(d?.tipo) ? d.tipo : "";
    let codigo = tipo === "codigo" || tipo === "render" ? String(d?.codigo || "") : "";
    if (tipo === "render" && !codigo) codigo = "{}";
    if (!tipo || (tipo === "codigo" && !codigo.trim())) return json({ ok: false, error: "Falta el codigo" }, 400);
    const vivos = this.conectados();
    const destino = dispositivoDe(d?.dispositivo ?? null) ?? (vivos.includes("iphone") ? "iphone" : vivos[0] ?? null);
    return json({ ok: true, id: this.crearOrden(tipo, codigo, destino) });
  }

  private resultadoConsola(id: string): Response {
    const f = this.sql.exec(`SELECT estado, resultado, creado FROM ordenes WHERE id = ?`, id).toArray()[0];
    if (!f) return json({ listo: true, ok: false, error: "No existe esa orden." });
    const estado = String(f.estado);
    if (estado === "lista") return json({ listo: true, ...JSON.parse(String(f.resultado)) });
    const vieja = Date.now() - Number(f.creado) > CADUCA_ORDEN_MS;
    if (estado === "caducada" || (estado === "pendiente" && vieja)) {
      return json({ listo: true, ok: false, error: "Blender no recogio la orden a tiempo. Abrelo y vuelve a ejecutar." });
    }
    return json({ listo: false, estado });
  }

  private async proxyGemini(req: Request): Promise<Response> {
    const r = await fetch("https://generativelanguage.googleapis.com/v1beta/interactions", {
      method: "POST",
      headers: { "content-type": "application/json", "x-goog-api-key": req.headers.get("x-goog-api-key") || "" },
      body: await req.text(),
    });
    return new Response(await r.text(), { status: r.status, headers: { "content-type": "application/json; charset=utf-8" } });
  }

  // ---------- entrada ----------
  async fetch(req: Request): Promise<Response> {
    const url = new URL(req.url);
    const host = url.host;
    const p = url.pathname.split("/").filter(Boolean);
    try {
      if (p.length === 0 && req.method === "GET") return html(paginaPrincipal(!!this.clave()));
      if (p[0] === "crear" && p.length === 1 && req.method === "POST") {
        if (this.clave()) return json({ ok: false, error: "Ya hay una clave. Pega la tuya para ver tus enlaces." }, 409);
        const nueva = claveNueva();
        this.sql.exec(`INSERT INTO config (k, v) VALUES ('clave', ?)`, nueva);
        return json({ ok: true, clave: nueva });
      }
      if (p[0] === "cambiar-clave" && p.length === 2 && req.method === "POST") {
        if (!this.claveCorrecta(p[1])) return texto("Clave incorrecta", 403);
        const nueva = claveNueva();
        this.sql.exec(`UPDATE config SET v = ? WHERE k = 'clave'`, nueva);
        return json({ ok: true, clave: nueva });
      }
      if (p[0] === ".well-known") return new Response("No", { status: 404 });
      if (p[0] === "img" && p.length === 2 && req.method === "GET") return this.imagen(p[1]);
      if (!this.clave()) return texto("El puente todavia no tiene clave: abre la pagina principal y toca «Crear mi clave».", 503);
      if (p[0] === "mcp" && p.length === 2) {
        if (!this.claveCorrecta(p[1])) return texto("Clave incorrecta", 403);
        if (req.method === "POST") return await this.mcp(req, host);
        if (req.method === "DELETE") return new Response(null, { status: 200 });
        return new Response("Metodo no permitido", { status: 405, headers: { allow: "POST" } });
      }
      if (p[0] === "a" && p.length === 2 && req.method === "GET") {
        if (!this.claveCorrecta(p[1])) return texto("Clave incorrecta", 403);
        return html(PAGINA_GEMINI);
      }
      if (p[0] === "g" && p.length >= 2) {
        if (!this.claveCorrecta(p[1])) return texto("Clave incorrecta", 403);
        if (p.length === 2 && req.method === "GET") return html(PAGINA_CONSOLA);
        if (p.length === 3 && p[2] === "orden" && req.method === "POST") return await this.ordenConsola(req);
        if (p.length === 3 && p[2] === "gemini" && req.method === "POST") return await this.proxyGemini(req);
        if (p.length === 4 && p[2] === "res" && req.method === "GET") return this.resultadoConsola(p[3]);
      }
      if (p[0] === "b" && p.length === 3) {
        if (!this.claveCorrecta(p[1])) return texto("Clave incorrecta", 403);
        if (p[2] === "cola" && req.method === "GET") return await this.cola(url);
        if (p[2] === "resultado" && req.method === "POST") return await this.guardarResultado(req);
        if (p[2] === "ping") {
          const vivos = this.conectados();
          return json({
            ok: true,
            version: VERSION,
            blender_conectado: vivos.length > 0,
            iphone: vivos.includes("iphone"),
            android: vivos.includes("android"),
            resumen: this.resumenConexion(),
          });
        }
        if (p[2] === "configuracion") {
          return new Response(`URL=https://${host}\nCLAVE=${p[1]}\n`, {
            headers: { "content-type": "text/plain; charset=utf-8", "content-disposition": 'attachment; filename="puente_claude.txt"' },
          });
        }
      }
      return texto("No encontrado", 404);
    } catch (e) {
      return texto("Error interno del puente: " + (e instanceof Error ? e.message : String(e)), 500);
    }
  }
}

// ---------- paginas (para el celular) ----------
const ESTILO = `body{font-family:system-ui,sans-serif;margin:0;padding:18px;background:#f3f1ec;color:#1d232a;max-width:560px}
h1{font-size:1.35rem;margin:0 0 6px}p{line-height:1.45}
input{width:100%;box-sizing:border-box;font-size:1rem;padding:12px;border:1px solid #9aa4ad;border-radius:10px}
button,a.boton{display:block;width:100%;box-sizing:border-box;margin:10px 0;padding:14px;font-size:1.05rem;font-weight:600;
border:0;border-radius:10px;background:#c2410c;color:#fff;text-align:center;text-decoration:none}
button.g,a.g{background:#5b6670}
.caja{background:#fff;border:1px solid #d5d0c6;border-radius:12px;padding:14px;margin:14px 0}
code{word-break:break-all;font-size:.9rem}.oculto{display:none}.bien{color:#11772e;font-weight:600}.mal{color:#b3261e;font-weight:600}`;

function paginaPrincipal(hayClave: boolean): string {
  return `<!doctype html><html lang="es"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>Puente Claude y Blender</title>
<style>${ESTILO}</style></head><body>
<h1>Puente Claude y Blender</h1>
<div id="crear" class="${hayClave ? "oculto" : ""}">
 <p>El puente está funcionando. Toca el botón para crear tu clave secreta. Solo se puede hacer una vez.</p>
 <button id="btnCrear">Crear mi clave</button>
</div>
<div id="pegar" class="${hayClave ? "" : "oculto"}">
 <p>Pega tu clave para ver tus enlaces:</p>
 <input id="clave" autocomplete="off" placeholder="Clave secreta">
 <button id="comprobar">Comprobar clave</button>
</div>
<p id="msg"></p>
<div id="listo" class="oculto">
 <div class="caja"><b>Tu clave</b> (guárdala, es como la llave de tu Blender):<p><code id="verClave"></code></p>
  <button class="g" id="copiarClave">Copiar clave</button></div>
 <div class="caja"><b>1. Blender del iPhone</b>
  <a id="abrirIphone" class="boton">Conectar mi Blender del iPhone</a>
  Abre Blender y se configura solo.</div>
 <div class="caja"><b>2. Conector para Claude</b><p><code id="link"></code></p>
  <button id="copiar">Copiar link del conector</button></div>
 <div class="caja"><b>3. Blender del Samsung</b>
  <a id="descarga" class="boton g" download="puente_claude.txt">Descargar archivo para el Samsung</a></div>
 <div class="caja"><b>Estado:</b> <span id="estado">revisando...</span></div>
</div>
<script>
const $=id=>document.getElementById(id);let clave="";
async function revisar(){try{const r=await fetch("/b/"+encodeURIComponent(clave)+"/ping");
 if(r.status!==200){$("estado").textContent="clave incorrecta";return false}const d=await r.json();
 const p=[];p.push(d.iphone?'<span class="bien">iPhone conectado</span>':'<span class="mal">iPhone no conectado</span>');
 p.push(d.android?'<span class="bien">Samsung conectado</span>':'<span class="mal">Samsung no conectado</span>');
 $("estado").innerHTML=p.join(" · ");return true}
 catch(e){$("estado").textContent="sin respuesta";return false}}
function mostrar(){$("listo").classList.remove("oculto");$("verClave").textContent=clave;
 $("abrirIphone").href="${ESQUEMA_IPHONE}://puente?url="+encodeURIComponent(location.origin)+"&clave="+encodeURIComponent(clave);
 $("descarga").href="/b/"+encodeURIComponent(clave)+"/configuracion";$("link").textContent=location.origin+"/mcp/"+clave;
 try{localStorage.setItem("clave_puente",clave)}catch(e){}
 revisar();setInterval(revisar,5000)}
async function copiar(t,btn,ok){try{await navigator.clipboard.writeText(t);btn.textContent=ok}catch(e){btn.textContent="Mantén presionado el texto y cópialo"}}
$("btnCrear").onclick=async()=>{$("btnCrear").disabled=true;try{const d=await(await fetch("/crear",{method:"POST"})).json();
 if(!d.ok)throw new Error(d.error||"no se pudo");clave=d.clave;$("crear").classList.add("oculto");
 $("msg").innerHTML='<span class="bien">Clave creada.</span>';mostrar()}catch(e){$("msg").innerHTML='<span class="mal">'+e.message+'</span>';$("btnCrear").disabled=false}};
$("comprobar").onclick=async()=>{clave=$("clave").value.trim();if(!clave){$("msg").textContent="Pega la clave primero.";return}
 const ok=await revisar();if(!ok){$("msg").innerHTML='<span class="mal">La clave no coincide.</span>';return}
 $("msg").innerHTML='<span class="bien">Clave correcta.</span>';mostrar()};
$("copiar").onclick=()=>copiar($("link").textContent,$("copiar"),"Copiado");
$("copiarClave").onclick=()=>copiar(clave,$("copiarClave"),"Clave copiada");
try{const g=localStorage.getItem("clave_puente");if(g&&${hayClave ? "true" : "false"}){$("clave").value=g}}catch(e){}
</script></body></html>`;
}

const PAGINA_CONSOLA = `<!doctype html><html lang="es"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>Ejecutar en Blender</title>
<style>
body{font-family:system-ui,sans-serif;margin:0;padding:14px;background:#f3f1ec;color:#1d232a;max-width:600px}
h1{font-size:1.2rem;margin:0 0 6px}
textarea{width:100%;box-sizing:border-box;height:110px;font:13px monospace;padding:10px;border:1px solid #9aa4ad;border-radius:10px}
button{display:block;width:100%;box-sizing:border-box;margin:7px 0;padding:14px;font-size:1.02rem;font-weight:600;border:0;border-radius:10px;background:#c2410c;color:#fff}
button.g{background:#5b6670}select{font-size:1rem;padding:8px;border-radius:8px}
pre{white-space:pre-wrap;word-break:break-word;background:#fff;border:1px solid #d5d0c6;border-radius:10px;padding:10px;font-size:.85rem;min-height:44px}
img{display:none;max-width:100%;border-radius:10px;margin:6px 0}
.bien{color:#11772e;font-weight:600}.mal{color:#b3261e;font-weight:600}
</style></head><body>
<h1>Ejecutar en Blender</h1>
<div>Blender: <span id="est">revisando...</span></div>
<div style="margin:6px 0">Enviar a: <select id="disp"><option value="">el que esté conectado</option><option value="iphone">iPhone</option><option value="android">Samsung</option></select></div>
<button id="pegar">📋 Pegar y ejecutar lo copiado</button>
<textarea id="cod" placeholder="O pega aquí el código y toca Ejecutar"></textarea>
<button id="run">▶ Ejecutar</button>
<button class="g" id="cap">📸 Captura de la vista 3D</button>
<pre id="out">Aquí aparece el resultado.</pre>
<img id="img" alt="">
<button class="g" id="cp">Copiar resultado (para pegárselo a Gemini)</button>
<button class="g" id="ins">📝 Copiar instrucciones para Gemini</button>
<script>
const $=id=>document.getElementById(id),NL=String.fromCharCode(10);
const K=location.pathname.split("/")[2],B="/g/"+K;let ocupado=false;
async function estado(){try{const d=await(await fetch("/b/"+K+"/ping")).json();
const p=[];if(d.iphone)p.push("iPhone");if(d.android)p.push("Samsung");
$("est").innerHTML=p.length?'<span class="bien">conectado: '+p.join(" y ")+'</span>':'<span class="mal">desconectado (abre Blender)</span>'}
catch(e){$("est").textContent="sin respuesta"}}
estado();setInterval(estado,4000);
function mostrar(x){let t=x.ok?"✅ OK":"❌ ERROR";if(x.salida)t+=NL+"--- salida ---"+NL+x.salida;
if(x.error)t+=NL+"--- error ---"+NL+x.error;$("out").textContent=t;
if(x.imagen_id){$("img").src="/img/"+x.imagen_id;$("img").style.display="block"}}
async function enviar(tipo,codigo){
if(ocupado)return;ocupado=true;$("img").style.display="none";$("out").textContent="Enviando...";
try{const o=await(await fetch(B+"/orden",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({tipo:tipo,codigo:codigo,dispositivo:$("disp").value||null})})).json();
if(!o.ok)throw new Error(o.error||"error");const t0=Date.now();
while(Date.now()-t0<150000){
$("out").textContent="Esperando a Blender... "+Math.round((Date.now()-t0)/1000)+" s";
const x=await(await fetch(B+"/res/"+o.id)).json();
if(x.listo){mostrar(x);ocupado=false;return}
await new Promise(s=>setTimeout(s,1500))}
$("out").textContent="Blender no respondió. Ábrelo y vuelve a intentar."}
catch(e){$("out").textContent="Error: "+e.message}
ocupado=false}
$("run").onclick=()=>{const c=$("cod").value;if(!c.trim()){$("out").textContent="Pega el código primero.";return}enviar("codigo",c)};
$("pegar").onclick=async()=>{try{const t=await navigator.clipboard.readText();
if(!t.trim()){$("out").textContent="No hay nada copiado.";return}$("cod").value=t;enviar("codigo",t)}
catch(e){$("out").textContent="No pude leer lo copiado. Pega el código en la caja y toca Ejecutar."}};
$("cap").onclick=()=>enviar("captura","");
async function copiar(texto,btn,ok){try{await navigator.clipboard.writeText(texto);btn.textContent=ok}catch(e){btn.textContent="No se pudo copiar"}}
$("cp").onclick=()=>copiar($("out").textContent,$("cp"),"Copiado");
const INS="Eres mi asistente de Blender 5.3 (iPhone o Android). Responde SIEMPRE con un solo bloque de código Python (bpy) listo para ejecutar, sin explicaciones largas. Usa la API de datos de bpy; evita bpy.ops (si es imprescindible: with bpy.context.temp_override(**contexto_3d()): ...). Termina con print() de lo que hiciste. Si te pego un error, corrígelo.";
$("ins").onclick=()=>copiar(INS,$("ins"),"Copiado: pégalo en Gemini");
</script></body></html>`;

const PAGINA_GEMINI = `<!doctype html><html lang="es"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>Gemini y Blender</title>
<style>
body{font-family:system-ui,sans-serif;margin:0;padding:12px;background:#f3f1ec;color:#1d232a;max-width:640px}
h1{font-size:1.15rem;margin:0 0 4px}
input,textarea{width:100%;box-sizing:border-box;font-size:1rem;padding:10px;border:1px solid #9aa4ad;border-radius:10px;margin:4px 0}
button{display:block;width:100%;box-sizing:border-box;margin:6px 0;padding:13px;font-size:1.02rem;font-weight:600;border:0;border-radius:10px;background:#c2410c;color:#fff}
button.g{background:#5b6670}button:disabled{opacity:.5}
details{background:#fff;border:1px solid #d5d0c6;border-radius:10px;padding:8px 10px;margin:8px 0}
#log div{margin:8px 0;padding:9px 11px;border-radius:10px;white-space:pre-wrap;word-break:break-word;font-size:.93rem}
.u{background:#fde3cc}.m{background:#fff;border:1px solid #d5d0c6}.t{background:#e9e6df;font:12px monospace}.e{background:#fbe3e0;color:#8a1c14}
#log img{max-width:100%;border-radius:8px;display:block;margin-top:6px}
.bien{color:#11772e;font-weight:600}.mal{color:#b3261e;font-weight:600}
</style></head><body>
<h1>Gemini controla tu Blender</h1>
<div>Blender: <span id="est">revisando...</span></div>
<details id="cfg"><summary>Ajustes: clave de Gemini y modelo</summary>
<input id="key" type="password" placeholder="Clave API de Google AI Studio" autocomplete="off">
<input id="mod" list="mods" placeholder="Modelo">
<datalist id="mods"><option value="gemini-3.8-flash"><option value="gemini-3.6-flash"><option value="gemini-2.5-pro"><option value="gemini-4-argon"></datalist>
</details>
<div id="log"></div>
<textarea id="txt" rows="3" placeholder="Dile a Gemini qué construir en Blender..."></textarea>
<button id="env">Enviar</button>
<button class="g" id="nue">Nueva conversación</button>
<script>
const $=id=>document.getElementById(id),NL=String.fromCharCode(10);
const K=location.pathname.split("/")[2],B="/g/"+K;
const API="https://generativelanguage.googleapis.com/v1beta/interactions";
const SYS="Eres el director técnico de Jairo para su Blender 5.3 (iPhone o Android) y lo controlas con herramientas. Empieza con blender_estado. Construye con blender_ejecutar (Python bpy): usa la API de datos de bpy, evita bpy.ops (si es imprescindible: with bpy.context.temp_override(**contexto_3d()): ...) y termina el código con print() de lo que hiciste. Luego verifica con blender_captura y corrige si hace falta. Haz todo tú, sin pedirle a Jairo que copie código. Responde en español y breve.";
const TOOLS=[
{type:"function",name:"blender_estado",description:"Dice si Blender esta conectado y resume la escena (objetos, camaras). Usalo primero.",parameters:{type:"object"}},
{type:"function",name:"blender_ejecutar",description:"Ejecuta codigo Python (bpy) en el Blender 5.3 de Jairo y devuelve lo que imprime o el error.",parameters:{type:"object",properties:{codigo:{type:"string",description:"Codigo Python a ejecutar"}},required:["codigo"]}},
{type:"function",name:"blender_captura",description:"Captura la vista 3D de Blender y devuelve la imagen.",parameters:{type:"object"}},
{type:"function",name:"blender_render",description:"Renderiza la escena y devuelve la imagen. Puede tardar.",parameters:{type:"object",properties:{camara:{type:"string"},ancho:{type:"integer"},alto:{type:"integer"},motor:{type:"string",description:"BLENDER_EEVEE o BLENDER_WORKBENCH"}}}}
];
let prev=null,ocupado=false;
const pausa=ms=>new Promise(r=>setTimeout(r,ms));
function log(cls,txt,img){const d=document.createElement("div");d.className=cls;d.textContent=txt;
if(img){const i=document.createElement("img");i.src=img;d.appendChild(i)}
$("log").appendChild(d);d.scrollIntoView({block:"end"});return d}
async function estado(){try{const d=await(await fetch("/b/"+K+"/ping")).json();
$("est").innerHTML=d.blender_conectado?'<span class="bien">conectado</span>':'<span class="mal">desconectado (abre Blender)</span>'}
catch(e){$("est").textContent="sin respuesta"}}
estado();setInterval(estado,4000);
async function pedir(url,k,cuerpo){return await fetch(url,{method:"POST",headers:{"content-type":"application/json","x-goog-api-key":k},body:JSON.stringify(cuerpo)})}
async function gemini(cuerpo){
const k=$("key").value.trim();if(!k)throw new Error("Falta la clave de Gemini: abre Ajustes y pégala.");
for(let n=0;n<4;n++){
let r;try{r=await pedir(API,k,cuerpo)}catch(e){r=await pedir(B+"/gemini",k,cuerpo)}
const t=await r.text();let d=null;try{d=JSON.parse(t)}catch(e){}
if(r.ok&&d)return d;
if((r.status===429||r.status===503)&&n<3){log("t","Gemini ocupado ("+r.status+"). Reintento en "+(8*(n+1))+" s...");await pausa(8000*(n+1));continue}
throw new Error("Gemini "+r.status+": "+(d&&d.error&&d.error.message?d.error.message:t.slice(0,300)))}}
async function blender(nombre,args){
const m={blender_estado:["estado",""],blender_ejecutar:["codigo",String(args&&args.codigo||"")],blender_captura:["captura",""],blender_render:["render",JSON.stringify(args||{})]}[nombre];
if(!m)return{texto:"ERROR: herramienta desconocida "+nombre};
const o=await(await fetch(B+"/orden",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({tipo:m[0],codigo:m[1]})})).json();
if(!o.ok)return{texto:"ERROR: "+(o.error||"no se pudo enviar la orden")};
const t0=Date.now();
while(Date.now()-t0<170000){
const x=await(await fetch(B+"/res/"+o.id)).json();
if(x.listo){let t=x.ok?"OK":"ERROR";if(x.salida)t+=NL+"--- salida ---"+NL+x.salida;if(x.error)t+=NL+"--- error ---"+NL+x.error;return{texto:t,img:x.imagen_id}}
await pausa(1500)}
return{texto:"ERROR: Blender no respondió a tiempo. ¿Está abierto?"}}
async function aB64(id){const b=await(await fetch("/img/"+id)).blob();
return await new Promise(r=>{const f=new FileReader();f.onload=()=>r({mime:b.type||"image/jpeg",data:String(f.result).split(",")[1]});f.readAsDataURL(b)})}
function textoDe(d){let t="";for(const s of d.steps||[]){if(s.type==="model_output"){const c=s.content;
if(typeof c==="string")t+=c;else for(const p of c||[])if(p&&p.text)t+=p.text}}
return t||d.output_text||""}
async function enviar(){
const txt=$("txt").value.trim();if(ocupado||!txt)return;
ocupado=true;$("env").disabled=true;$("txt").value="";log("u",txt);
const modelo=$("mod").value.trim()||"gemini-3.8-flash",vision=/gemini-[34]/.test(modelo);
let fin=false;
try{
let entrada=txt;
for(let paso=0;paso<40;paso++){
const cuerpo={model:modelo,input:entrada,tools:TOOLS,system_instruction:SYS};
if(prev)cuerpo.previous_interaction_id=prev;
const d=await gemini(cuerpo);prev=d.id;
const t=textoDe(d);if(t)log("m",t);
const llamadas=(d.steps||[]).filter(s=>s.type==="function_call");
if(!llamadas.length){fin=true;break}
const res=[];
for(const c of llamadas){
log("t","🔧 "+c.name);
const r=await blender(c.name,c.arguments||{});
const cont=[{type:"text",text:r.texto}];
if(r.img&&vision){try{const im=await aB64(r.img);cont.push({type:"image",mime_type:im.mime,data:im.data})}catch(e){}}
log("t",r.texto.slice(0,300),r.img?"/img/"+r.img:null);
res.push({type:"function_result",name:c.name,call_id:c.id,result:cont})}
entrada=res}
if(!fin){prev=null;log("t","Llegué al límite de pasos y reinicié la conversación. Dime qué sigue.")}
}catch(e){prev=null;log("e",e.message+" (conversación reiniciada)")}
ocupado=false;$("env").disabled=false}
$("env").onclick=enviar;
$("nue").onclick=()=>{prev=null;$("log").textContent=""};
$("key").oninput=()=>{try{localStorage.setItem("gk",$("key").value.trim())}catch(e){}};
$("mod").oninput=()=>{try{localStorage.setItem("gm",$("mod").value.trim())}catch(e){}};
try{$("key").value=localStorage.getItem("gk")||"";$("mod").value=localStorage.getItem("gm")||""}catch(e){}
if(!$("mod").value)$("mod").value="gemini-3.8-flash";
if(!$("key").value)$("cfg").open=true;
</script></body></html>`;
