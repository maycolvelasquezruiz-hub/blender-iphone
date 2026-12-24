import Foundation
import WebKit

/// Las cuentas donde la persona inició sesión en el navegador de la app.
/// Se quedan en el iPhone y solo se usan con su misma página cuando ella las pide.
@MainActor
enum Sesiones {
    /// La cookie que demuestra que hay sesión en cada página.
    static let senal: [String: Set<String>] = [
        "facebook.com": ["c_user"], "instagram.com": ["sessionid"], "tiktok.com": ["sessionid"], "x.com": ["auth_token"],
        "youtube.com": ["LOGIN_INFO", "SAPISID", "__Secure-3PSID"], "pinterest.com": ["_auth"], "threads.com": ["sessionid"],
        "reddit.com": ["reddit_session", "token_v2"], "soundcloud.com": ["oauth_token"],
    ]
    private static let carpeta = Motor.datos.appending(path: "sesiones", directoryHint: .isDirectory)
    private static func archivo(_ dominio: String) -> URL { carpeta.appending(path: dominio + ".txt") }

    static func hay(_ dominio: String) -> Bool { FileManager.default.fileExists(atPath: archivo(dominio).path) }
    static func abiertas() -> [String] { senal.keys.filter(hay).sorted() }

    /// Los archivos de las páginas con sesión, para el motor. Solo mira si están: preguntarle al navegador
    /// puede tardar varios segundos si no se ha usado, y cada enlace esperaría por eso.
    static func paraElMotor() -> [String: String] {
        Dictionary(uniqueKeysWithValues: abiertas().map { ($0, archivo($0).path) })
    }

    /// Copia lo que tiene el navegador. Se llama mientras se navega.
    static func actualizar() async {
        let todas = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        for (d, marcas) in senal {
            let suyas = de(d, todas)
            guard suyas.contains(where: { marcas.contains($0.name) && !$0.value.isEmpty && $0.value != "0" }) else {
                try? FileManager.default.removeItem(at: archivo(d))
                continue
            }
            var t = "# Netscape HTTP Cookie File\n"
            for c in suyas {
                let vence = Int(c.expiresDate?.timeIntervalSince1970 ?? 0)
                t += [c.domain, c.domain.hasPrefix(".") ? "TRUE" : "FALSE", c.path, c.isSecure ? "TRUE" : "FALSE", "\(vence)", c.name, c.value]
                    .joined(separator: "\t") + "\n"
            }
            try? Data(t.utf8).write(to: archivo(d), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    static func cerrar(_ dominio: String) async {
        try? FileManager.default.removeItem(at: archivo(dominio))
        let guarda = WKWebsiteDataStore.default()
        let tipos = WKWebsiteDataStore.allWebsiteDataTypes()
        let suyos = await guarda.dataRecords(ofTypes: tipos).filter { $0.displayName.hasSuffix(dominio) || dominio.hasSuffix($0.displayName) }
        await guarda.removeData(ofTypes: tipos, for: suyos)
        for c in de(dominio, await guarda.httpCookieStore.allCookies()) { await guarda.httpCookieStore.deleteCookie(c) }
    }

    private static func de(_ dominio: String, _ todas: [HTTPCookie]) -> [HTTPCookie] {
        todas.filter {
            let d = $0.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return d == dominio || d.hasSuffix("." + dominio)
        }
    }
}
