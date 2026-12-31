import Observation
import Photos
import SwiftUI
import UIKit

/// Un enlace que se está mirando antes de bajar.
struct Mirando: Identifiable, Equatable {
    let id = UUID()
    var enlace: String
}

/// Lo que une las pantallas de Bajar: qué enlace se mira, qué se abre encima y a dónde se vuelve.
@MainActor @Observable
final class Central {
    static let uno = Central()

    enum Lugar: Hashable { case descargas }
    /// Lo que está abierto dentro de la pestaña Bajar.
    var ruta: [Lugar] = []
    /// Se queda puesto mientras la pantalla baja, para que no se vea vacía.
    private(set) var mirado: Mirando?
    var mirando: Mirando? { hoja?.presentingViewController != nil && hoja?.isBeingDismissed == false ? mirado : nil }
    /// La página que hay que abrir en el navegador (por ejemplo, para iniciar sesión).
    var irA: URL?
    /// El enlace que quedó esperando a que se inicie sesión, y en qué página.
    var pendiente: (enlace: String, dominio: String)?
    /// Un enlace copiado de una página que no conozco: se ofrece, pero no se abre solo.
    var copiado: String?
    @ObservationIgnored private weak var hoja: UIViewController?
    @ObservationIgnored private weak var navegador: UIViewController?

    // MARK: Abrir y cerrar

    /// Pone una pantalla encima de todo. Si lo de arriba es una pregunta o un menú, primero se cierra.
    private func poner(_ v: UIViewController, _ intento: Int = 0) {
        guard let a = Ventana.arriba, a.viewIfLoaded?.window != nil, a.transitionCoordinator == nil || intento > 12 else {
            // La app se está abriendo o hay otra pantalla moviéndose: espera un instante.
            if intento < 60 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { self.poner(v, intento + 1) } }
            return
        }
        if a is UIAlertController || a is UIActivityViewController {
            a.dismiss(animated: true) { self.poner(v, intento + 1) }
        } else {
            a.present(v, animated: true)
        }
    }

    /// Abre la vista previa de un enlace. Si ya hay una abierta, cambia ahí mismo a la nueva.
    func ver(_ enlace: String) {
        guard let e = Self.enlace(en: enlace) else { return }
        copiado = nil
        if mirando?.enlace == e { return }
        Ventana.clave?.endEditing(true)
        let abierta = mirando != nil
        mirado = Mirando(enlace: e)
        guard !abierta else { return }
        let v = Alojada(HojaEnlace())
        hoja = v
        poner(v)
    }

    func dejarDeVer(despues: (() -> Void)? = nil) {
        guard let hoja, hoja.presentingViewController != nil else {
            despues?()
            return
        }
        hoja.presentingViewController?.dismiss(animated: true) { despues?() }
    }

    func ajustes() {
        let v = Alojada(PantallaAjustes())
        poner(v)
    }

    func reproductor() {
        guard Musica.uno.actual != nil else { return }
        poner(Alojada(Sonando()))
    }

    /// El navegador de la app, a pantalla completa. Se queda donde estaba aunque se cierre.
    func navegar(_ u: URL? = nil) {
        if let u { irA = u }
        guard navegador?.presentingViewController == nil else { return }
        let v = Alojada(PantallaNavegador())
        v.modalPresentationStyle = .fullScreen
        navegador = v
        poner(v)
    }

    func cerrarNavegador() { navegador?.presentingViewController?.dismiss(animated: true) }

    /// galeria://abrir?u=…  (desde Compartir o desde un atajo)
    func abrir(_ url: URL) {
        guard ["galeria", "bajador"].contains(url.scheme), let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        if let u = c.queryItems?.first(where: { $0.name == "u" || $0.name == "url" })?.value {
            Motor.uno.prender()
            ver(u)
        }
    }

    /// Toca algo ya bajado: la música suena; las fotos y los videos se abren en la galería.
    func abrir(_ h: Hecha) {
        if h.tipo == "audio" {
            if let c = Musica.uno.canciones.first(where: { $0.id == h.cancion }) { return Musica.uno.tocar(c) }
            return avisar("Esa canción ya no está en tu música")
        }
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let r = PHAsset.fetchAssets(withLocalIdentifiers: h.ids, options: o)
        guard Guardador.estado == .authorized || Guardador.estado == .limited, r.count > 0 else { return avisar("Ya no está en tus fotos") }
        let v = VisorVC(r, indice: 0, album: nil)
        v.modalPresentationStyle = .fullScreen
        v.modalTransitionStyle = .crossDissolve
        poner(v)
    }

    func avisar(_ t: String, icono: String = "exclamationmark.circle.fill") {
        guard let v = Ventana.arriba?.view else { return }
        Aviso.mostrar(t, icono: icono, en: v, abajo: 110, dura: 2.6)
    }

    func iniciarSesion(_ dominio: String, despues enlace: String?) {
        if let enlace { pendiente = (enlace, dominio) }
        let u = URL(string: Sitio.deDominio(dominio)?.entrar ?? "https://www.\(dominio)/")
        dejarDeVer { self.navegar(u) }
    }

    // MARK: Lo copiado

    /// Se llama al entrar a la pestaña Bajar: recién aquí se prende el motor y se mira si copiaste un enlace.
    func entroABajar() {
        Motor.uno.prender()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.mirarPortapapeles() }
    }

    func mirarPortapapeles() {
        guard Copiado.permitido, Pestanas.actual?.donde == .bajar else { return }
        let p = UIPasteboard.general
        #if DEBUG
        Recorrido.di("portapapeles: cambio \(p.changeCount), visto \(Copiado.ultimo), enlaces \(p.hasURLs), textos \(p.hasStrings)")
        #endif
        guard p.changeCount != Copiado.ultimo else { return }
        if p.hasURLs { return leerPortapapeles() }
        guard p.hasStrings else { return }
        // Mira si hay un enlace sin leerlo: así el iPhone no pregunta cuando copiaste otra cosa.
        p.detectPatterns(for: [\.probableWebURL, \.links]) { r in
            guard case let .success(hay) = r, !hay.isEmpty else { return }
            Task { @MainActor in self.leerPortapapeles() }
        }
    }

    private func leerPortapapeles() {
        let p = UIPasteboard.general
        guard p.changeCount != Copiado.ultimo else { return }
        Copiado.recordar()
        // Aquí el iPhone pregunta si dejas pegar, salvo que en Ajustes lo hayas permitido siempre.
        let t = p.string ?? p.url?.absoluteString ?? ""
        #if DEBUG
        Recorrido.di("portapapeles: leyó «\(t)»")
        #endif
        guard let e = Self.enlace(en: t) else { return }
        if Self.conocida(e) { ver(e) } else { copiado = e }
    }

    /// Lo que se copia desde la propia app no tiene que volver a abrirse.
    func copiar(_ t: String) {
        UIPasteboard.general.string = t
        Copiado.recordar()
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

/// La vista previa sigue al enlace que se está mirando.
struct HojaEnlace: View {
    @Environment(Central.self) private var central
    var body: some View {
        if let m = central.mirado { VistaPrevia(mirando: m).id(m.id) }
    }
}

/// Si copiaste un enlace, el botón de Bajar lo avisa. No lo lee ni abre nada: eso pasa recién al entrar a Bajar.
/// No es de la pantalla principal a propósito: preguntarle al portapapeles a veces demora.
enum Copiado {
    static var permitido: Bool { UserDefaults.standard.object(forKey: "verCopiado") as? Bool ?? true }
    static var ultimo: Int { UserDefaults.standard.integer(forKey: "portapapeles") }

    static func recordar() {
        UserDefaults.standard.set(UIPasteboard.general.changeCount, forKey: "portapapeles")
        avisar(false)
    }

    static func fijarse() {
        guard permitido else { return avisar(false) }
        let p = UIPasteboard.general
        guard p.changeCount != ultimo else { return avisar(false) }
        if p.hasURLs { return avisar(true) }
        guard p.hasStrings else { return avisar(false) }
        p.detectPatterns(for: [\.probableWebURL, \.links]) { r in
            if case let .success(hay) = r { avisar(!hay.isEmpty) }
        }
    }

    private static func avisar(_ si: Bool) {
        DispatchQueue.main.async {
            guard let p = Pestanas.actual else { return }
            // Si ya está en Bajar, se abre de una vez.
            if si, p.donde == .bajar { Central.uno.mirarPortapapeles() } else { p.avisarCopiado(si) }
        }
    }
}
