import Observation
import SwiftUI
import UIKit

enum Pestana: Hashable { case inicio, navegador, descargas, musica }

/// Un enlace que se está mirando antes de bajar.
struct Mirando: Identifiable, Equatable {
    let id = UUID()
    var enlace: String
}

/// Lo que une las pantallas: qué enlace se mira y en qué pestaña se está.
@MainActor @Observable
final class Central {
    static let uno = Central()

    var pestana: Pestana = .inicio
    var viendoEnlace = false
    /// Se queda puesto mientras la pantalla baja, para que no se vea vacía.
    private(set) var mirado: Mirando?
    var mirando: Mirando? { viendoEnlace ? mirado : nil }
    private var alCerrar: (() -> Void)?
    var ajustes = false
    /// Lo ya bajado que se está mirando.
    var viendo: Hecha?
    /// La página que hay que abrir en el navegador (por ejemplo, para iniciar sesión).
    var irA: URL?
    /// El enlace que quedó esperando a que se inicie sesión, y en qué página.
    var pendiente: (enlace: String, dominio: String)?
    /// Un enlace copiado de una página que no conozco: se ofrece, pero no se abre solo.
    var copiado: String?
    private var ultimoCopiado = UserDefaults.standard.integer(forKey: "portapapeles")

    /// Abre la vista previa de un enlace. Si ya hay una abierta, cambia ahí mismo a la nueva.
    func ver(_ enlace: String) {
        guard let e = Self.enlace(en: enlace) else { return }
        copiado = nil
        if mirando?.enlace == e { return }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let hayOtraEncima = ajustes || viendo != nil || Musica.uno.abierta
        ajustes = false
        viendo = nil
        Musica.uno.abierta = false
        Task {
            // Dos pantallas no pueden estar encima a la vez: primero termina de bajar la otra.
            if hayOtraEncima { try? await Task.sleep(for: .milliseconds(700)) }
            mirado = Mirando(enlace: e)
            viendoEnlace = true
        }
    }

    func dejarDeVer(despues: (() -> Void)? = nil) {
        alCerrar = despues
        viendoEnlace = false
    }

    func yaCerro() {
        alCerrar?()
        alCerrar = nil
    }

    /// bajador://abrir?u=…  (desde Compartir o desde un atajo)
    func abrir(_ url: URL) {
        guard url.scheme == "bajador", let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        if let u = c.queryItems?.first(where: { $0.name == "u" || $0.name == "url" })?.value { ver(u) }
    }

    /// Toca algo ya bajado: la música suena, lo demás se mira.
    func abrir(_ h: Hecha) {
        if h.tipo == "audio", let c = Musica.uno.canciones.first(where: { $0.id == h.cancion }) { Musica.uno.tocar(c) } else { viendo = h }
    }

    func iniciarSesion(_ dominio: String, despues enlace: String?) {
        if let enlace { pendiente = (enlace, dominio) }
        dejarDeVer()
        irA = URL(string: Sitio.deDominio(dominio)?.entrar ?? "https://www.\(dominio)/")
        pestana = .navegador
    }

    /// Al volver a la app: si copiaste un enlace nuevo, se abre solo su vista previa.
    func mirarPortapapeles() {
        guard UserDefaults.standard.object(forKey: "verCopiado") as? Bool ?? true else { return }
        let p = UIPasteboard.general
        #if DEBUG
        Recorrido.di("portapapeles: cambio \(p.changeCount), visto \(ultimoCopiado), enlaces \(p.hasURLs), textos \(p.hasStrings)")
        #endif
        guard p.changeCount != ultimoCopiado else { return }
        if p.hasURLs { return leerPortapapeles() }
        guard p.hasStrings else { return }
        // Mira si hay un enlace sin leerlo: así el iPhone no pregunta cuando copiaste otra cosa.
        p.detectPatterns(for: [\.probableWebURL, \.links]) { r in
            #if DEBUG
            Recorrido.di("portapapeles: detectó \(r)")
            #endif
            guard case let .success(hay) = r, !hay.isEmpty else { return }
            Task { @MainActor in self.leerPortapapeles() }
        }
    }

    private func leerPortapapeles() {
        let p = UIPasteboard.general
        guard p.changeCount != ultimoCopiado else { return }
        recordarCopiado()
        // Aquí el iPhone pregunta si dejas pegar, salvo que en Ajustes lo hayas permitido siempre.
        let t = p.string ?? p.url?.absoluteString ?? ""
        #if DEBUG
        Recorrido.di("portapapeles: leyó «\(t)»")
        #endif
        guard let e = Self.enlace(en: t) else { return }
        if Self.conocida(e) { ver(e) } else { copiado = e }
    }

    private func recordarCopiado() {
        ultimoCopiado = UIPasteboard.general.changeCount
        UserDefaults.standard.set(ultimoCopiado, forKey: "portapapeles")
    }

    /// Lo que se copia desde la propia app no tiene que volver a abrirse.
    func copiar(_ t: String) {
        UIPasteboard.general.string = t
        recordarCopiado()
    }

    private static let conocidas: Set<String> = [
        "tiktok.com", "facebook.com", "fb.watch", "fb.com", "instagram.com", "threads.com", "threads.net", "youtube.com", "youtu.be", "x.com", "twitter.com", "t.co",
        "pinterest.com", "pin.it", "soundcloud.com", "reddit.com", "redd.it", "vimeo.com", "dailymotion.com", "dai.ly", "tumblr.com", "twitch.tv", "kwai.com",
        "kwai-video.com", "likee.video", "snapchat.com", "capcut.com", "bandcamp.com", "mixcloud.com", "imgur.com", "9gag.com", "vk.com", "vkvideo.ru", "ok.ru",
        "rumble.com", "streamable.com", "bilibili.com", "b23.tv", "douyin.com", "bsky.app", "flickr.com", "deviantart.com", "artstation.com", "pixiv.net", "weibo.com",
    ]
    static func conocida(_ enlace: String) -> Bool {
        guard let h = URL(string: enlace)?.host()?.lowercased() else { return false }
        return h.hasPrefix("pinterest.") || h.contains(".pinterest.") || conocidas.contains { h == $0 || h.hasSuffix("." + $0) }
    }

    /// El primer enlace que haya en un texto.
    static func enlace(en texto: String) -> String? {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = t.range(of: #"https?://[^\s"'<>\\]+"#, options: .regularExpression) {
            return String(t[r]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}»”"))
        }
        if t.range(of: #"^(www\.|m\.|vt\.|vm\.)?[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}/\S+$"#, options: .regularExpression) != nil {
            return "https://" + t
        }
        return nil
    }
}
