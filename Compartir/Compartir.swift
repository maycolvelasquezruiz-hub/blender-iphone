import UIKit
import UniformTypeIdentifiers

/// Bajador en el menú Compartir de cualquier app: recibe el enlace y abre la vista previa.
final class Compartir: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        Task {
            if let e = await enlace(), let u = direccion(e) { abrir(u) }
            try? await Task.sleep(for: .milliseconds(250))
            extensionContext?.completeRequest(returningItems: nil)
        }
    }

    private func enlace() async -> String? {
        let cosas = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
        for c in cosas {
            for p in c.attachments ?? [] where p.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                if let u = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL, u.scheme?.hasPrefix("http") == true { return u.absoluteString }
            }
        }
        for c in cosas {
            for p in c.attachments ?? [] where p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                if let t = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String, t.contains("http") { return t }
            }
            if let t = c.attributedContentText?.string, t.contains("http") { return t }
        }
        return nil
    }

    private func direccion(_ t: String) -> URL? {
        var c = URLComponents()
        c.scheme = "bajador"
        c.host = "abrir"
        c.queryItems = [URLQueryItem(name: "u", value: t)]
        return c.url
    }

    /// Una extensión no puede abrir su app directamente: se lo pide a la aplicación que está más arriba.
    private func abrir(_ u: URL) {
        let pedido = NSSelectorFromString("openURL:options:completionHandler:")
        typealias Abrir = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, (@convention(block) (Bool) -> Void)?) -> Void
        var r: UIResponder? = self
        while let x = r {
            if x is UIApplication, x.responds(to: pedido), let f = x.method(for: pedido) {
                unsafeBitCast(f, to: Abrir.self)(x, pedido, u as NSURL, [:], nil)
                return
            }
            r = x.next
        }
    }
}
