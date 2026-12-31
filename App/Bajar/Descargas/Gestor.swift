import BackgroundTasks
import Observation
import SwiftUI
import UserNotifications

/// Algo que ya se bajó. Los videos y las fotos viven en Fotos; aquí solo queda el recuerdo.
struct Hecha: Codable, Identifiable, Hashable {
    var id = UUID()
    var fecha = Date()
    var titulo: String
    var autor: String
    var sitio: String
    var enlace: String
    var tipo: String          // video, foto, fotos, viva, audio
    var cantidad: Int
    var peso: Int
    var medida: String
    var ids: [String]
    var cancion: UUID?
    var miniatura: String?
    /// En una canción: opus, m4a, alac, mp3…
    var formato: String?

    var icono: String {
        switch tipo {
        case "audio": "music.note"
        case "foto": "photo"
        case "fotos": "photo.on.rectangle"
        case "viva": "livephoto"
        default: "play.fill"
        }
    }
}

@MainActor @Observable
final class Tarea: Identifiable {
    enum Estado: Equatable { case espera, bajando, guardando, falla(String, sesion: String?) }
    let id = UUID().uuidString
    let hallazgo: Hallazgo
    let opcion: String
    let nombre: String
    let elementos: [Int]?
    /// En qué formato se quiere la música.
    let formato: String?
    var estado: Estado = .espera
    var fraccion = 0.0
    var texto = "En espera"
    var rapidez = 0.0

    init(_ h: Hallazgo, opcion: String, nombre: String, elementos: [Int]?, formato: String?) {
        hallazgo = h
        self.opcion = opcion
        self.nombre = nombre
        self.elementos = elementos
        self.formato = formato
    }
    var fallada: Bool { if case .falla = estado { true } else { false } }
}

/// Baja de a dos, guarda y recuerda.
@MainActor @Observable
final class Gestor {
    static let uno = Gestor()
    /// Avisa a la barra de abajo cuántas descargas hay andando.
    nonisolated static let cambio = Notification.Name("bajar.cambio")
    private(set) var tareas: [Tarea] = []
    private(set) var hechas: [Hecha] = []
    /// La última que terminó, para avisar en pantalla.
    var recien: Hecha?
    private let archivo = Motor.datos.appending(path: "descargas.json")
    static let miniaturas = Motor.datos.appending(path: "miniaturas", directoryHint: .isDirectory)
    private var fondo: UIBackgroundTaskIdentifier = .invalid
    private var deLargo: BGContinuedProcessingTask?
    private var pediSeguir = false
    private let aLaVez = 2

    private init() {
        try? FileManager.default.createDirectory(at: Self.miniaturas, withIntermediateDirectories: true)
        if let d = try? Data(contentsOf: archivo) { hechas = (try? JSONDecoder().decode([Hecha].self, from: d)) ?? [] }
    }

    @discardableResult
    func bajar(_ h: Hallazgo, opcion: String, nombre: String, elementos: [Int]? = nil, formato: String? = nil) -> Tarea {
        let t = Tarea(h, opcion: opcion, nombre: nombre, elementos: elementos, formato: formato)
        tareas.append(t)
        avanzarCola()
        return t
    }

    func reintentar(_ t: Tarea) {
        guard t.fallada else { return }
        t.estado = .espera
        t.fraccion = 0
        t.texto = "En espera"
        avanzarCola()
    }

    func cancelar(_ t: Tarea) {
        Avisos.uno.cancelar(t.id)
        tareas.removeAll { $0.id == t.id }
        avanzarCola()
    }

    func quitar(_ h: Hecha) {
        hechas.removeAll { $0.id == h.id }
        if let m = h.miniatura { try? FileManager.default.removeItem(at: Self.miniaturas.appending(path: m)) }
        guardarLista()
    }

    func vaciar() {
        hechas = []
        try? FileManager.default.removeItem(at: Self.miniaturas)
        try? FileManager.default.createDirectory(at: Self.miniaturas, withIntermediateDirectories: true)
        guardarLista()
    }

    func tarea(de clave: String) -> Tarea? { tareas.last { $0.hallazgo.clave == clave } }

    private func avanzarCola() {
        let andando = tareas.filter { $0.estado == .bajando || $0.estado == .guardando }.count
        for t in tareas.filter({ $0.estado == .espera }).prefix(max(0, aLaVez - andando)) {
            t.estado = .bajando
            t.texto = "Preparando"
            Task { await hacer(t) }
        }
        let quedan = tareas.contains { !$0.fallada }
        if quedan, fondo == .invalid {   // si sales de la app, el iPhone da un rato para terminar
            fondo = UIApplication.shared.beginBackgroundTask(withName: "bajando") { [weak self] in self?.soltarFondo() }
        } else if !quedan {
            soltarFondo()
            pediSeguir = false
        }
        UIApplication.shared.isIdleTimerDisabled = quedan
        NotificationCenter.default.post(name: Self.cambio, object: tareas.filter { !$0.fallada }.count)
    }

    private func soltarFondo() {
        if fondo != .invalid { UIApplication.shared.endBackgroundTask(fondo) }
        fondo = .invalid
    }

    // MARK: Seguir aunque salgas

    /// Si una descarga va para largo, se le pide al iPhone seguir con la app cerrada; él muestra cómo va en la pantalla bloqueada.
    /// Si no lo permite, queda el rato normal que da a cualquier app.
    private func pedirSeguir(_ t: Tarea) {
        guard !pediSeguir, UIApplication.shared.applicationState == .active else { return }
        pediSeguir = true
        let id = "\(Bundle.main.bundleIdentifier ?? "com.jairo.galeria").bajando.\(Int(Date().timeIntervalSince1970))"
        // Pedirlo sin haberlo registrado cerraría la app: solo si el registro salió bien.
        guard BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main, launchHandler: { b in
            MainActor.assumeIsolated { Gestor.uno.seguirDeLargo(b) }
        }) else { return }
        let r = BGContinuedProcessingTaskRequest(identifier: id, title: "Bajando", subtitle: t.hallazgo.titulo.isEmpty ? t.hallazgo.sitio : t.hallazgo.titulo)
        r.strategy = .fail
        do { try BGTaskScheduler.shared.submit(r) } catch { NSLog("motor: seguir de fondo no se pudo: \(error)") }
    }

    private func seguirDeLargo(_ b: BGTask) {
        guard let b = b as? BGContinuedProcessingTask else { return b.setTaskCompleted(success: true) }
        deLargo = b
        b.progress.totalUnitCount = 1000
        b.expirationHandler = { Task { @MainActor in Gestor.uno.terminarDeLargo(false) } }
        Task {
            while deLargo != nil {
                let vivas = tareas.filter { !$0.fallada }
                guard let una = vivas.first else { break }
                b.progress.completedUnitCount = Int64(vivas.map(\.fraccion).reduce(0, +) / Double(vivas.count) * 1000)
                b.updateTitle(vivas.count > 1 ? "Bajando \(vivas.count)" : una.texto, subtitle: una.hallazgo.titulo.isEmpty ? una.hallazgo.sitio : una.hallazgo.titulo)
                try? await Task.sleep(for: .milliseconds(700))
            }
            terminarDeLargo(true)
        }
    }

    private func terminarDeLargo(_ bien: Bool) {
        deLargo?.setTaskCompleted(success: bien)
        deLargo = nil
    }

    private func hacer(_ t: Tarea) async {
        let carpeta = Motor.temporal.appending(path: t.id, directoryHint: .isDirectory)
        Task { [weak self, weak t] in
            try? await Task.sleep(for: .seconds(6))
            if let self, let t, tareas.contains(where: { $0.id == t.id }), !t.fallada { pedirSeguir(t) }
        }
        Avisos.uno.escuchar(t.id) { [weak t] f, texto, rapidez in
            guard let t, t.estado == .bajando else { return }
            t.fraccion = f
            t.texto = texto
            t.rapidez = rapidez
        }
        defer {
            Avisos.uno.soltar(t.id)
            try? FileManager.default.removeItem(at: carpeta)
            avanzarCola()
        }
        do {
            var p: [String: Any] = ["clave": t.hallazgo.clave, "enlace": t.hallazgo.enlace, "opcion": t.opcion, "nombre": t.nombre,
                                    "id": t.id, "carpeta": carpeta.path, "sesiones": Sesiones.paraElMotor()]
            if let e = t.elementos { p["elementos"] = e }
            if let f = t.formato { p["formato"] = f }
            let r = try await Motor.uno.pedir("bajar", p, como: Entrega.self)
            guard tareas.contains(where: { $0.id == t.id }) else { return }
            t.estado = .guardando
            t.texto = "Guardando"
            t.fraccion = max(t.fraccion, 0.97)
            let h = try await guardar(r, t)
            hechas.insert(h, at: 0)
            if hechas.count > 500 { hechas.removeLast(hechas.count - 500) }
            guardarLista()
            tareas.removeAll { $0.id == t.id }
            recien = h
            avisar(h)
            // Si ya cerraste la vista previa, un aviso corto donde estés.
            if Central.uno.mirando?.enlace != h.enlace, UIApplication.shared.applicationState == .active {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Central.uno.avisar(h.tipo == "audio" ? "Música lista" : "Guardado en \(Guardador.puedeAlbumes ? h.sitio : "Fotos")", icono: "checkmark.circle.fill")
            }
        } catch {
            guard tareas.contains(where: { $0.id == t.id }) else { return }
            let f = error as? Fallo
            if f?.cancelado == true {
                tareas.removeAll { $0.id == t.id }
            } else {
                t.estado = .falla(f?.texto ?? "No se pudo guardar. \(error.localizedDescription)", sesion: f?.sesion)
            }
        }
    }

    private func guardar(_ r: Entrega, _ t: Tarea) async throws -> Hecha {
        let primero = r.archivos.first
        let titulo = r.titulo.isEmpty ? "\(r.sitio)\(r.autor.isEmpty ? "" : " · " + r.autor)" : r.titulo
        let peso = r.archivos.reduce(0) { $0 + $1.peso }
        let id = UUID()
        var h = Hecha(id: id, titulo: titulo, autor: r.autor, sitio: r.sitio, enlace: r.enlace, tipo: "video",
                      cantidad: r.archivos.count, peso: peso, medida: "", ids: [])
        if let a = primero, a.tipo == "audio" {
            let c = try await Musica.uno.agregar(a, sitio: r.sitio, enlace: r.enlace)
            h.tipo = "audio"
            h.titulo = c.titulo
            h.autor = c.autor
            h.cancion = c.id
            h.formato = c.formato
            if let u = c.caratula, let i = UIImage(contentsOfFile: u.path) { h.miniatura = guardarMini(i, id) }
            return h
        }
        // La miniatura se saca antes: después los archivos se van a Fotos.
        if let a = primero, let i = await Imagenes.deArchivo(URL(filePath: a.ruta), video: a.tipo == "video") { h.miniatura = guardarMini(i, id) }
        if r.archivos.count > 1 { h.tipo = "fotos" } else if let a = primero { h.tipo = a.tipo }
        if let a = primero, r.archivos.count == 1, let w = a.ancho, let al = a.alto, w > 0, al > 0 { h.medida = "\(w)×\(al)" }
        h.ids = try await Guardador.guardar(r.archivos, album: r.sitio)
        return h
    }

    private func guardarMini(_ i: UIImage, _ id: UUID) -> String? {
        let n = id.uuidString + ".jpg"
        guard let d = i.jpegData(compressionQuality: 0.8), (try? d.write(to: Self.miniaturas.appending(path: n))) != nil else { return nil }
        return n
    }

    private func guardarLista() {
        if let d = try? JSONEncoder().encode(hechas) { try? d.write(to: archivo, options: .atomic) }
    }

    /// Un aviso callado en el centro de notificaciones si ya saliste de la app.
    private func avisar(_ h: Hecha) {
        guard UIApplication.shared.applicationState != .active else { return }
        Task {
            let c = UNUserNotificationCenter.current()
            guard (try? await c.requestAuthorization(options: [.alert, .provisional])) == true else { return }
            let n = UNMutableNotificationContent()
            n.title = h.tipo == "audio" ? "Música lista" : "Guardado en \(h.sitio)"
            n.body = h.titulo
            try? await c.add(UNNotificationRequest(identifier: h.id.uuidString, content: n, trigger: nil))
        }
    }
}
