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

    private static func todas() async -> [HTTPCookie] { await WKWebsiteDataStore.default().httpCookieStore.allCookies() }

    private static func de(_ dominio: String, _ todas: [HTTPCookie]) -> [HTTPCookie] {
        todas.filter {
            let d = $0.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return d == dominio || d.hasSuffix("." + dominio)
        }
    }

    private static func hay(_ dominio: String, _ todas: [HTTPCookie]) -> Bool {
        guard let s = senal[dominio] else { return false }
        return de(dominio, todas).contains { s.contains($0.name) && !$0.value.isEmpty && $0.value != "0" }
    }

    static func hay(_ dominio: String) async -> Bool { hay(dominio, await todas()) }

    static func abiertas() async -> [String] {
        let t = await todas()
        return Sitio.todos.map(\.dominio).filter { hay($0, t) }
    }

    /// Archivos con la sesión de cada página abierta, para el motor.
    static func paraElMotor() async -> [String: String] {
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        var r: [String: String] = [:]
        let todas = await todas()
        for d in senal.keys {
            let archivo = carpeta.appending(path: d + ".txt")
            guard hay(d, todas) else {
                try? FileManager.default.removeItem(at: archivo)
                continue
            }
            var t = "# Netscape HTTP Cookie File\n"
            for c in de(d, todas) {
                let vence = Int(c.expiresDate?.timeIntervalSince1970 ?? 0)
                t += [c.domain, c.domain.hasPrefix(".") ? "TRUE" : "FALSE", c.path, c.isSecure ? "TRUE" : "FALSE", "\(vence)", c.name, c.value]
                    .joined(separator: "\t") + "\n"
            }
            do {
                try Data(t.utf8).write(to: archivo, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                r[d] = archivo.path
            } catch {}
        }
        return r
    }

    static func cerrar(_ dominio: String) async {
        let guarda = WKWebsiteDataStore.default()
        let tipos = WKWebsiteDataStore.allWebsiteDataTypes()
        let suyos = await guarda.dataRecords(ofTypes: tipos).filter { $0.displayName.hasSuffix(dominio) || dominio.hasSuffix($0.displayName) }
        await guarda.removeData(ofTypes: tipos, for: suyos)
        for c in de(dominio, await todas()) { await guarda.httpCookieStore.deleteCookie(c) }
        try? FileManager.default.removeItem(at: carpeta.appending(path: dominio + ".txt"))
    }
}
