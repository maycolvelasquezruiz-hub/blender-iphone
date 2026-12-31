import Foundation
import UIKit

// MARK: - Lo que responde el motor

struct Vista: Codable, Hashable {
    var url: String
    var cabeceras: [String: String]?
    var audio: String?
    /// Desde cuándo deja verse: YouTube entrega el enlace unos segundos antes.
    var desde: Double?
}

/// Qué tan buena es la mejor pista de sonido.
struct SonidoHallado: Codable, Hashable {
    var formato: String
    var kbps: Int
    var peso: Int
}

struct Opcion: Codable, Identifiable, Hashable {
    var id: String
    var nombre: String
    var peso: Int
    var convierte: Bool
    var detalle: String
    var fps: Int
}

struct Elemento: Codable, Identifiable, Hashable {
    var i: Int
    var tipo: String
    var url: String?
    var miniatura: String?
    var movimiento: String?
    var ancho: Int
    var alto: Int
    var peso: Int
    var duracion: Double
    var cabeceras: [String: String]?
    var id: Int { i }
    /// Lo que se puede mostrar como imagen (la dirección de un video no lo es).
    var imagen: String? { miniatura ?? (tipo == "video" ? nil : url) }
}

struct Entrada: Codable, Identifiable, Hashable {
    var enlace: String?
    var titulo: String
    var autor: String
    var duracion: Double
    var vistas: Int
    var miniatura: String?
    var id: String { enlace ?? titulo }
}

struct Hallazgo: Codable, Identifiable, Hashable {
    var clave: String
    var enlace: String
    var sitio: String
    var dominio: String
    var tipo: String
    var titulo: String
    var autor: String?
    var duracion: Double
    var miniatura: String?
    var vista: Vista?
    var aviso: String?
    var entradas: [Entrada]?
    var opciones: [Opcion]
    var elegida: String?
    var elementos: [Elemento]
    var musica: Bool
    var sonido: SonidoHallado?
    var id: String { clave }
}

struct Archivo: Codable {
    var tipo: String
    var ruta: String
    var movimiento: String?
    var peso: Int
    var ancho: Int?
    var alto: Int?
    var titulo: String?
    var autor: String?
    var portada: String?
    var duracion: Double?
    var formato: String?
}

struct Entrega: Codable {
    var archivos: [Archivo]
    var titulo: String
    var autor: String
    var sitio: String
    var enlace: String
    var miniatura: String?
}

struct Resultados: Codable { var entradas: [Entrada] }
struct Versiones: Codable { var python: String; var yt_dlp: String; var gallery_dl: String }
struct Cambios: Codable {
    struct Uno: Codable { var pieza: String; var antes: String; var ahora: String }
    var cambios: [Uno]
}
struct Nada: Codable {}
private struct Estado: Decodable { var ok: Bool; var error: String?; var sesion: String?; var detalle: String?; var cancelado: Bool? }

struct Fallo: LocalizedError, Equatable {
    var texto: String
    var sesion: String?
    var detalle = ""
    var cancelado = false
    var errorDescription: String? { texto }
}

// MARK: - Motor

/// La puerta del motor. Va en una pieza aparte (MotorBajador) que se carga recién cuando se usa, para que la galería abra sin esperarlo.
private enum Pieza {
    typealias Prender = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>, UnsafePointer<CChar>, AvisosMotor) -> UnsafeMutablePointer<CChar>?
    typealias Llamar = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?

    private static let mango = dlopen(Bundle.main.bundleURL.appending(path: "Frameworks/MotorBajador.framework/MotorBajador").path, RTLD_NOW)
    static let prender = dlsym(mango, "motorPrender").map { unsafeBitCast($0, to: Prender.self) }
    static let llamar = dlsym(mango, "motorLlamar").map { unsafeBitCast($0, to: Llamar.self) }
    static var falla: String { dlerror().map { String(cString: $0) } ?? "no está la pieza del motor" }
}

/// Prende el motor de Python una vez y le pasa los pedidos, cada uno en su propio hilo.
final class Motor: @unchecked Sendable {
    static let uno = Motor()

    static let datos: URL = {
        let u = URL.applicationSupportDirectory.appending(path: "Bajador", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static let temporal = FileManager.default.temporaryDirectory.appending(path: "bajando", directoryHint: .isDirectory)
    static var piezas: URL { datos.appending(path: "motor", directoryHint: .isDirectory) }

    private let listo = DispatchGroup()
    private let llave = NSLock()
    private var error: String?
    private var prendido = false

    /// Si ya se usó en esta sesión.
    var andando: Bool { llave.withLock { prendido } }

    /// Se llama al entrar a Bajar. No espera: el primer pedido espera solo si todavía no terminó.
    func prender() {
        let yaEstaba = llave.withLock {
            defer { prendido = true }
            if !prendido { listo.enter() }
            return prendido
        }
        guard !yaEstaba else { return }
        try? FileManager.default.removeItem(at: Self.temporal)
        hilo("prender") { [self] in
            let recursos = Bundle.main.bundleURL.appending(path: "python").path
            let avisos = AvisosMotor(avance: { q, f, t, r in
                guard let q, let t else { return }
                Avisos.uno.llego(String(cString: q), f, String(cString: t), r)
            }, cancelado: { q in
                guard let q else { return 0 }
                return Avisos.uno.estaCancelado(String(cString: q)) ? 1 : 0
            }, salidas: { Avisos.uno.salidas })
            if let arrancar = Pieza.prender, Pieza.llamar != nil {
                if let mal = arrancar(Bundle.main.bundlePath, recursos, Self.datos.path, avisos) {
                    error = String(cString: mal)
                    free(mal)
                }
            } else {
                error = Pieza.falla
            }
            listo.leave()
            if error == nil { _ = try? llamar("calentar", ["piezas": Self.piezas.path], como: Versiones.self) }
        }
    }

    /// Con `id`, si quien espera se va (se cerró la pantalla), el motor deja de trabajar en eso.
    func pedir<T: Decodable>(_ funcion: String, _ datos: [String: Any], como tipo: T.Type, id: String? = nil) async throws -> T {
        prender()
        var datos = datos
        if let id { datos["id"] = id }
        let lleva = datos
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { k in
                hilo(funcion) { [self] in
                    listo.wait()
                    k.resume(with: Result { try llamar(funcion, lleva, como: tipo) })
                }
            }
        } onCancel: { if let id { Avisos.uno.cancelar(id) } }
    }

    private func llamar<T: Decodable>(_ funcion: String, _ datos: [String: Any], como: T.Type) throws -> T {
        if let error { throw Fallo(texto: "El motor de descargas no prendió.", detalle: error) }
        let ida = try JSONSerialization.data(withJSONObject: datos)
        guard let c = Pieza.llamar?(funcion, String(decoding: ida, as: UTF8.self)) else { throw Fallo(texto: "El motor no respondió.") }
        defer { free(c) }
        let vuelta = Data(bytes: c, count: strlen(c))
        let e = try JSONDecoder().decode(Estado.self, from: vuelta)
        if !e.ok {
            if let d = e.detalle, !d.isEmpty { NSLog("motor \(funcion): \(d)") }
            throw Fallo(texto: e.error ?? "Se canceló.", sesion: e.sesion, detalle: e.detalle ?? "", cancelado: e.cancelado ?? false)
        }
        return try JSONDecoder().decode(T.self, from: vuelta)
    }

    /// Python y el JavaScript de YouTube necesitan una pila grande.
    private func hilo(_ nombre: String, _ hacer: @escaping () -> Void) {
        let h = Thread(block: hacer)
        h.name = "motor-" + nombre
        h.stackSize = 16 << 20
        h.qualityOfService = .userInitiated
        h.start()
    }
}

/// Reparte los avisos de avance y guarda qué se canceló.
final class Avisos: @unchecked Sendable {
    static let uno = Avisos()
    typealias Aviso = @MainActor (Double, String, Double) -> Void
    private let llave = NSLock()
    private var quienes: [String: Aviso] = [:]
    private var ultimos: [String: TimeInterval] = [:]
    private var cancelados: Set<String> = []
    private var veces: Int32 = 0
    private var afuera = false

    private init() {
        let c = NotificationCenter.default
        c.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { _ in
            self.llave.withLock { self.veces += 1; self.afuera = true }
        }
        c.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil) { _ in
            self.llave.withLock { self.afuera = false }
        }
    }
    /// Cuántas veces se salió de la app; en negativo si ahora mismo no está en pantalla.
    var salidas: Int32 { llave.withLock { afuera ? -veces : veces } }

    func escuchar(_ id: String, _ f: @escaping Aviso) { llave.withLock { quienes[id] = f } }
    func soltar(_ id: String) {
        llave.withLock {
            quienes[id] = nil
            ultimos[id] = nil
            cancelados.remove(id)
        }
    }
    func cancelar(_ id: String) { llave.withLock { _ = cancelados.insert(id) } }
    func estaCancelado(_ id: String) -> Bool { llave.withLock { cancelados.contains(id) } }

    func llego(_ id: String, _ f: Double, _ texto: String, _ rapidez: Double) {
        let ahora = ProcessInfo.processInfo.systemUptime
        let aviso: Aviso? = llave.withLock {
            if f < 0.999, let u = ultimos[id], ahora - u < 0.08 { return nil }
            ultimos[id] = ahora
            return quienes[id]
        }
        guard let aviso else { return }
        Task { @MainActor in aviso(f, texto, rapidez) }
    }
}
