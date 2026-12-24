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
    var mirando: Mirando?
    var ajustes = false
    /// La página que hay que abrir en el navegador (por ejemplo, para iniciar sesión).
    var irA: URL?
    /// El enlace que quedó esperando a que se inicie sesión, y en qué página.
    var pendiente: (enlace: String, dominio: String)?
    var copiado: String?
    private var ultimoCopiado = UserDefaults.standard.integer(forKey: "portapapeles")

    func ver(_ enlace: String) {
        guard let e = Self.enlace(en: enlace) else { return }
        copiado = nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        if mirando != nil {   // ya hay uno abierto: se cambia
            mirando = nil
            Task {
                try? await Task.sleep(for: .milliseconds(550))
                mirando = Mirando(enlace: e)
            }
        } else {
            mirando = Mirando(enlace: e)
        }
    }

    /// bajador://abrir?u=…  (desde Compartir o desde un atajo)
    func abrir(_ url: URL) {
        guard url.scheme == "bajador", let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        if let u = c.queryItems?.first(where: { $0.name == "u" || $0.name == "url" })?.value { ver(u) }
    }

    func iniciarSesion(_ dominio: String, despues enlace: String?) {
        if let enlace { pendiente = (enlace, dominio) }
        mirando = nil
        irA = URL(string: Sitio.deDominio(dominio)?.entrar ?? "https://www.\(dominio)/")
        pestana = .navegador
    }

    /// Al volver a la app: si copiaste un enlace nuevo, se abre solo su vista previa.
    func mirarPortapapeles() {
        guard UserDefaults.standard.object(forKey: "verCopiado") as? Bool ?? true else { return }
        let p = UIPasteboard.general
        guard p.changeCount != ultimoCopiado else { return }
        p.detectPatterns(for: [\.probableWebURL]) { r in
            guard case let .success(hay) = r, hay.contains(\.probableWebURL) else { return }
            Task { @MainActor in self.leerPortapapeles() }
        }
    }

    private func leerPortapapeles() {
        let p = UIPasteboard.general
        guard p.changeCount != ultimoCopiado, mirando == nil else { return }
        ultimoCopiado = p.changeCount
        UserDefaults.standard.set(ultimoCopiado, forKey: "portapapeles")
        // Aquí el iPhone pregunta si dejas pegar, salvo que en Ajustes lo hayas permitido siempre.
        guard let t = p.string, let e = Self.enlace(en: t) else { return }
        ver(e)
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
