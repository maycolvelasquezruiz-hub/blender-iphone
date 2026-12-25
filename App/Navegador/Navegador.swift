import Observation
import SwiftUI
import WebKit

/// El navegador de la app: se entra a las páginas, se inicia sesión y se baja lo que se está viendo.
@MainActor @Observable
final class Navegador: NSObject {
    static let uno = Navegador()
    nonisolated static let comoSafari = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0 Mobile/15E148 Safari/604.1"

    private(set) var web: WKWebView?
    private(set) var direccion: URL?
    private(set) var titulo = ""
    private(set) var avance = 0.0
    private(set) var cargando = false
    private(set) var puedeAtras = false
    private(set) var puedeAdelante = false
    private(set) var error: String?
    private var vigias: [NSKeyValueObservation] = []
    private var mirando = false

    func preparar() -> WKWebView {
        if let web { return web }
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true
        c.allowsPictureInPictureMediaPlayback = false
        c.websiteDataStore = .default()
        c.websiteDataStore.httpCookieStore.add(self)
        c.dataDetectorTypes = []
        let w = WKWebView(frame: .zero, configuration: c)
        w.customUserAgent = Self.comoSafari   // sin esto, Google no deja iniciar sesión
        w.allowsBackForwardNavigationGestures = true
        w.navigationDelegate = self
        w.uiDelegate = self
        w.scrollView.contentInsetAdjustmentBehavior = .always
        w.isOpaque = false
        w.backgroundColor = .systemBackground
        let r = UIRefreshControl(frame: .zero, primaryAction: UIAction { [weak w] a in
            w?.reload()
            (a.sender as? UIRefreshControl)?.endRefreshing()
        })
        w.scrollView.refreshControl = r
        web = w
        vigias = [
            w.observe(\.url) { [weak self] w, _ in MainActor.assumeIsolated { self?.direccion = w.url; self?.mirarSesion() } },
            w.observe(\.title) { [weak self] w, _ in MainActor.assumeIsolated { self?.titulo = w.title ?? "" } },
            w.observe(\.estimatedProgress) { [weak self] w, _ in MainActor.assumeIsolated { self?.avance = w.estimatedProgress } },
            w.observe(\.isLoading) { [weak self] w, _ in MainActor.assumeIsolated { self?.cargando = w.isLoading } },
            w.observe(\.canGoBack) { [weak self] w, _ in MainActor.assumeIsolated { self?.puedeAtras = w.canGoBack } },
            w.observe(\.canGoForward) { [weak self] w, _ in MainActor.assumeIsolated { self?.puedeAdelante = w.canGoForward } },
        ]
        return w
    }

    func ir(_ u: URL) {
        error = nil
        preparar().load(URLRequest(url: u))
        direccion = u
    }

    func ir(texto: String) {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        if let e = Central.enlace(en: t), let u = URL(string: e) { ir(u) }
        else if !t.contains(" "), t.contains("."), let u = URL(string: "https://" + t) { ir(u) }
        else {
            var c = URLComponents(string: "https://www.google.com/search")!
            c.queryItems = [URLQueryItem(name: "q", value: t)]
            ir(c.url!)
        }
    }

    /// Lo que se está viendo ahora mismo: en un muro, la publicación que está al centro de la pantalla.
    /// Nada, si es la portada de una página conocida: ahí todavía no hay qué bajar.
    func enlaceDeAhora() async -> String? {
        guard let web, let u = web.url else { return nil }
        let s = u.absoluteString
        if s.range(of: #"/(video|photo|reel|reels|p|status|watch|shorts|pin|post|videos)/[^/?]{4,}|[?&]v=|story_fbid|/share/"#, options: .regularExpression) != nil { return s }
        let r = try? await web.callAsyncJavaScript(Self.buscarPublicacion, contentWorld: .page)
        if let r = r as? String, r.hasPrefix("http") { return r }
        return Central.conocida(s) ? nil : s
    }

    private static let buscarPublicacion = """
    const es = /\\/(video|photo|reel|reels|p|status|shorts|pin|post|videos)\\/[^\\/?#]{4,}|watch\\/?\\?v=|story_fbid=/;
    const medio = innerHeight / 2;
    let mejor = null, lejos = 1e9;
    for (const a of document.querySelectorAll('a[href]')) {
      if (!es.test(a.href)) continue;
      let c = a.closest('article,[role=article],[data-pagelet],[data-e2e=recommend-list-item-container],shreddit-post,ytm-rich-item-renderer') || a;
      const r = c.getBoundingClientRect();
      if (!r.height || r.bottom < 0 || r.top > innerHeight) continue;
      const d = r.top <= medio && r.bottom >= medio ? 0 : Math.min(Math.abs(r.top - medio), Math.abs(r.bottom - medio));
      if (d < lejos) { lejos = d; mejor = a.href; }
    }
    return mejor;
    """

    /// Guarda las sesiones nuevas. Si estabas entrando a una cuenta para bajar algo, al entrar se vuelve a abrir solo.
    fileprivate func mirarSesion() {
        guard !mirando else { return }   // las páginas cambian sus cookies a cada rato: con una mirada por segundo alcanza
        mirando = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            mirando = false
            await Sesiones.actualizar()
            guard let p = Central.uno.pendiente, Sesiones.hay(p.dominio) else { return }
            Central.uno.pendiente = nil
            Central.uno.ver(p.enlace)
        }
    }
}

extension Navegador: WKHTTPCookieStoreObserver {
    func cookiesDidChange(in cookieStore: WKHTTPCookieStore) { mirarSesion() }
}

extension Navegador: WKNavigationDelegate, WKUIDelegate {
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let u = a.request.url, let e = u.scheme?.lowercased() else { return .cancel }
        // Las páginas intentan sacarte a su app: aquí te quedas.
        return ["http", "https", "about", "blob", "data"].contains(e) ? .allow : .cancel
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { error = nil; mirarSesion() }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        let c = (e as NSError).code
        if c != NSURLErrorCancelled && c != 102 { error = e.localizedDescription }
    }
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
        if a.targetFrame == nil { w.load(a.request) }   // lo que abriría otra pestaña, se abre aquí
        return nil
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { w.reload() }
}

private struct HojaWeb: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { Navegador.uno.preparar() }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

struct PantallaNavegador: View {
    @Environment(Central.self) private var central
    @Environment(Navegador.self) private var nav
    @State private var texto = ""
    @State private var buscando = false
    @State private var consejo = false
    @FocusState private var escribiendo: Bool

    var body: some View {
        ZStack {
            FondoSuave()
            if nav.direccion == nil { portada } else {
                HojaWeb().ignoresSafeArea(edges: [.top, .bottom])
                VStack(spacing: 0) {   // muchas páginas son blancas: así las letras de las barras se leen
                    Spacer()
                    LinearGradient(colors: [.fondo.opacity(0), .fondo.opacity(0.72), .fondo.opacity(0.92)], startPoint: .top, endPoint: .bottom).frame(height: 230)
                }
                .ignoresSafeArea().allowsHitTesting(false)
                if let e = nav.error {
                    Vacio(icono: "wifi.exclamationmark", titulo: "No pude abrir la página", texto: e).background { FondoSuave() }
                }
            }
        }
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: 10) {
                if consejo {
                    Text("Abre la foto o el video que quieres y toca otra vez la flecha").font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
                        .padding(.horizontal, 20).padding(.vertical, 12).glassEffect(.regular, in: .capsule)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                barra
            }
            .padding(.horizontal, 14)
        }
        .overlay(alignment: .top) {
            if nav.cargando, nav.avance < 1 {
                GeometryReader { g in Capsule().fill(Color.acento).frame(width: g.size.width * nav.avance, height: 3) }.frame(height: 3)
            }
        }
        .onChange(of: central.irA, initial: true) { _, u in
            guard let u else { return }
            nav.ir(u)
            central.irA = nil
        }
    }

    private var portada: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Navegador").font(.largeTitle.bold()).padding(.top, 12)
                Text("Entra a una página, mira lo que quieras y toca la flecha para bajarlo. Si inicias sesión, también puedes bajar lo que pide cuenta.")
                    .font(.subheadline).foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 18) {
                    ForEach(Sitio.todos) { s in
                        Button { if let u = URL(string: s.portada) { nav.ir(u) } } label: {
                            VStack(spacing: 8) {
                                IconoSitio(nombre: s.nombre, lado: 58)
                                Text(s.nombre).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 20).padding(.horizontal, 8)
                .tarjeta(28)
            }
            .padding(.horizontal, 20)
        }
    }

    private var barra: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                if !escribiendo, nav.direccion != nil {
                    HStack(spacing: 0) {
                        Button("Atrás", systemImage: "chevron.left") { nav.web?.goBack() }.disabled(!nav.puedeAtras).frame(width: 42, height: 48)
                        if nav.puedeAdelante { Button("Adelante", systemImage: "chevron.right") { nav.web?.goForward() }.frame(width: 38, height: 48) }
                    }
                    .labelStyle(.iconOnly).font(.body.weight(.semibold)).buttonStyle(.plain)
                    .padding(.horizontal, 4)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                HStack(spacing: 8) {
                    TextField("Buscar o escribir una dirección", text: $texto)
                        .focused($escribiendo).keyboardType(.webSearch).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go)
                        .opacity(vacia ? 1 : 0.02)   // sigue ahí para tocarlo; mientras tanto se ve dónde estás
                        .overlay { if !vacia { Text(lugar).lineLimit(1).allowsHitTesting(false) } }
                        .onSubmit {
                            if !texto.isEmpty { nav.ir(texto: texto) }
                            texto = ""
                        }
                    if escribiendo { Button("Cerrar", systemImage: "xmark.circle.fill") { texto = ""; escribiendo = false }.labelStyle(.iconOnly).foregroundStyle(.secondary) }
                }
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16)
                .frame(height: 48)
                .glassEffect(.regular.interactive(), in: .capsule)
                if !escribiendo, nav.direccion != nil {
                    Button {
                        buscando = true
                        Task {
                            if let e = await nav.enlaceDeAhora() {
                                _ = try? await nav.web?.evaluateJavaScript("document.querySelectorAll('video,audio').forEach(v => v.pause())")
                                central.ver(e)
                            } else {
                                aconsejar()
                            }
                            buscando = false
                        }
                    } label: {
                        Image(systemName: "arrow.down").font(.title3.bold()).foregroundStyle(Color.sobreAcento).frame(width: 54, height: 48)
                            .symbolEffect(.pulse, isActive: buscando)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(.acento.opacity(0.92)).interactive(), in: .capsule)
                    .accessibilityLabel("Bajar lo que estoy viendo")
                    .accessibilityIdentifier("bajar-esto")
                }
            }
            .animation(.snappy(duration: 0.25), value: escribiendo)
        }
        .padding(.vertical, 8)
    }

    private func aconsejar() {
        withAnimation(.spring(duration: 0.4)) { consejo = true }
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            withAnimation(.easeOut(duration: 0.3)) { consejo = false }
        }
    }

    private var vacia: Bool { escribiendo || nav.direccion == nil }
    private var lugar: String { (nav.direccion?.host() ?? "").replacingOccurrences(of: "www.", with: "").replacingOccurrences(of: "m.", with: "", options: .anchored) }
}
