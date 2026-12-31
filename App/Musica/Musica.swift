import AVFoundation
import MediaPlayer
import Observation
import SwiftUI

/// En qué formato se guarda la música.
enum FormatoMusica: String, CaseIterable, Identifiable {
    case original, alac, mp3, m4a, flac, wav
    var id: String { rawValue }

    /// Los que se ofrecen al bajar.
    static let alBajar: [FormatoMusica] = [.original, .alac, .mp3, .m4a]

    var nombre: String {
        switch self {
        case .original: "Original"
        case .alac: "ALAC"
        case .mp3: "MP3 320"
        case .m4a: "M4A"
        case .flac: "FLAC"
        case .wav: "WAV"
        }
    }

    /// Cómo se llama lo que ya está guardado.
    static func insignia(_ f: String) -> String { f == "opus" ? "OPUS" : f.uppercased() }
}

struct Cancion: Codable, Identifiable, Hashable {
    var id = UUID()
    var fecha = Date()
    var titulo: String
    var autor: String
    var sitio: String
    var enlace: String
    var archivo: String
    var portada: String?
    var duracion: Double
    var peso: Int
    /// opus, m4a, alac, mp3, flac o wav.
    var formato: String?

    var ruta: URL { Musica.carpeta.appending(path: archivo) }
    var caratula: URL? { portada.map { Musica.portadas.appending(path: $0) } }
    var tipo: String { formato ?? (archivo as NSString).pathExtension.lowercased() }
}

/// La música guardada y su reproductor, que sigue sonando con la pantalla apagada.
@MainActor @Observable
final class Musica {
    static let uno = Musica()
    /// Avisa cuando aparece o se va lo que está sonando.
    nonisolated static let cambio = Notification.Name("musica.cambio")
    /// Se saben sin tener que cargar la música.
    private(set) static var hayAlgo = false
    private(set) static var suena = false

    /// Se ve también en la app Archivos.
    nonisolated static let carpeta = URL.documentsDirectory.appending(path: "Música", directoryHint: .isDirectory)
    nonisolated static let portadas = Motor.datos.appending(path: "portadas", directoryHint: .isDirectory)
    nonisolated static let sirven: Set<String> = ["opus", "ogg", "m4a", "mp3", "aac", "flac", "wav", "aif", "aiff", "caf", "mp4"]

    enum Repetir: Int { case no, todas, una }

    private(set) var canciones: [Cancion] = []
    private(set) var actual: Cancion? {
        didSet {
            let hay = actual != nil
            guard hay != Self.hayAlgo else { return }
            Self.hayAlgo = hay
            NotificationCenter.default.post(name: Self.cambio, object: nil)
        }
    }
    private(set) var sonando = false { didSet { Self.suena = sonando } }
    private(set) var va = 0.0
    private(set) var dura = 0.0
    /// Las que se están pasando a otro formato y cuánto llevan.
    private(set) var convirtiendo: [UUID: Double] = [:]
    private(set) var importando = false
    var repetir = Repetir(rawValue: UserDefaults.standard.integer(forKey: "repetir")) ?? .no { didSet { UserDefaults.standard.set(repetir.rawValue, forKey: "repetir") } }
    var mezclar = UserDefaults.standard.bool(forKey: "mezclar") {
        didSet {
            UserDefaults.standard.set(mezclar, forKey: "mezclar")
            if mezclar != oldValue, let actual { armarOrden(actual) }
        }
    }
    let ecualizacion = Ecualizacion()

    @ObservationIgnored private let lista = Motor.datos.appending(path: "musica.json")
    @ObservationIgnored let parlante = Parlante()
    @ObservationIgnored private var reloj: Timer?
    @ObservationIgnored private var orden: [UUID] = []
    @ObservationIgnored private var entrando: Set<String> = []
    @ObservationIgnored private var fallas = 0
    @ObservationIgnored private var sonabaAntes = false
    @ObservationIgnored private var callada = false

    private init() {
        for c in [Self.carpeta, Self.portadas] { try? FileManager.default.createDirectory(at: c, withIntermediateDirectories: true) }
        if let d = try? Data(contentsOf: lista) { canciones = (try? JSONDecoder().decode([Cancion].self, from: d)) ?? [] }
        canciones.removeAll { !FileManager.default.fileExists(atPath: $0.ruta.path) }
        parlante.alTerminar = { [weak self] in MainActor.assumeIsolated { self?.termino() } }
        parlante.alFallar = { [weak self] t in
            MainActor.assumeIsolated {
                self?.quedarseQuieta()
                Central.uno.avisar(t)
            }
        }
        ecualizacion.alCambiar = { [weak self] g, si in self?.parlante.ecualizar(g, prendido: si) }
        ecualizacion.aplicar()
        prepararMandos()
        escucharAlIphone()
    }

    // MARK: Guardar canciones

    /// Un nombre de archivo que no choque con otro.
    private func nombreLibre(_ titulo: String, _ autor: String, _ ext: String) -> String {
        let base = "\(titulo) - \(autor)".replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").prefix(110)
        var nombre = "\(base).\(ext)", n = 2
        while FileManager.default.fileExists(atPath: Self.carpeta.appending(path: nombre).path) || entrando.contains(nombre) {
            nombre = "\(base) \(n).\(ext)"
            n += 1
        }
        return nombre
    }

    func agregar(_ a: Archivo, sitio: String, enlace: String, despuesDe otra: UUID? = nil) async throws -> Cancion {
        let de = URL(filePath: a.ruta)
        let titulo = a.titulo ?? "Música", autor = a.autor ?? sitio
        let nombre = nombreLibre(titulo, autor, de.pathExtension)
        entrando.insert(nombre)
        defer { entrando.remove(nombre) }
        try FileManager.default.moveItem(at: de, to: Self.carpeta.appending(path: nombre))
        var c = Cancion(titulo: titulo, autor: autor, sitio: sitio, enlace: enlace, archivo: nombre, duracion: a.duracion ?? 0, peso: a.peso, formato: a.formato)
        if let p = a.portada, let i = await Imagenes.deArchivo(URL(filePath: p), video: false, lado: 900), let d = i.jpegData(compressionQuality: 0.88) {
            let f = c.id.uuidString + ".jpg"
            if (try? d.write(to: Self.portadas.appending(path: f))) != nil { c.portada = f }
        }
        if let s = await Self.cuantoDura(c.ruta) { c.duracion = s }
        let donde = otra.flatMap { o in canciones.firstIndex { $0.id == o } }.map { $0 + 1 } ?? 0
        canciones.insert(c, at: donde)
        guardar()
        return c
    }

    nonisolated static func cuantoDura(_ u: URL) async -> Double? {
        if let a = try? AVAudioFile(forReading: u), a.length > 0 { return Double(a.length) / a.processingFormat.sampleRate }
        guard let s = try? await AVURLAsset(url: u).load(.duration).seconds, s.isFinite, s > 0 else { return nil }
        return s
    }

    func borrar(_ c: Cancion) {
        if actual?.id == c.id { parar() }
        try? FileManager.default.removeItem(at: c.ruta)
        if let p = c.caratula { try? FileManager.default.removeItem(at: p) }
        canciones.removeAll { $0.id == c.id }
        orden.removeAll { $0 == c.id }
        guardar()
    }

    private func guardar() { if let d = try? JSONEncoder().encode(canciones) { try? d.write(to: lista, options: .atomic) } }

    // MARK: Otro formato

    /// Hace una copia de la canción en otro formato y la deja al lado de la original.
    func convertir(_ c: Cancion, a f: FormatoMusica) {
        guard convirtiendo[c.id] == nil else { return }
        convirtiendo[c.id] = 0
        let id = "cancion-" + UUID().uuidString
        let carpeta = Motor.temporal.appending(path: id, directoryHint: .isDirectory)
        Avisos.uno.escuchar(id) { [weak self] parte, _, _ in
            guard let self, self.convirtiendo[c.id] != nil else { return }
            self.convirtiendo[c.id] = parte
        }
        Task {
            defer {
                convirtiendo[c.id] = nil
                Avisos.uno.soltar(id)
                try? FileManager.default.removeItem(at: carpeta)
            }
            do {
                Motor.uno.prender()
                var p: [String: Any] = ["ruta": c.ruta.path, "carpeta": carpeta.path, "formato": f.rawValue, "titulo": c.titulo, "autor": c.autor, "duracion": c.duracion]
                if let u = c.caratula { p["portada"] = u.path }
                let a = try await Motor.uno.pedir("convertir_cancion", p, como: Archivo.self, id: id)
                let n = try await agregar(a, sitio: c.sitio, enlace: c.enlace, despuesDe: c.id)
                Central.uno.avisar("Lista en \(f.nombre) · \(Medida.peso(n.peso))", icono: "checkmark.circle.fill")
            } catch { Central.uno.avisar((error as? Fallo)?.texto ?? "No pude convertirla") }
        }
    }

    // MARK: Música de otro lado

    /// Copia canciones elegidas en Archivos.
    func importar(_ cuales: [URL]) async {
        var quedan = 0
        for u in cuales {
            let abierta = u.startAccessingSecurityScopedResource()
            defer { if abierta { u.stopAccessingSecurityScopedResource() } }
            let base = u.deletingPathExtension().lastPathComponent, ext = u.pathExtension.lowercased()
            guard Self.sirven.contains(ext) else { continue }
            var nombre = "\(base).\(ext)", n = 2
            while FileManager.default.fileExists(atPath: Self.carpeta.appending(path: nombre).path) {
                nombre = "\(base) \(n).\(ext)"
                n += 1
            }
            if (try? FileManager.default.copyItem(at: u, to: Self.carpeta.appending(path: nombre))) != nil { quedan += 1 }
        }
        await reconocer()
        Central.uno.avisar(quedan == 0 ? "No pude copiar esa música" : quedan == 1 ? "1 canción agregada" : "\(quedan) canciones agregadas", icono: quedan == 0 ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
    }

    private struct Etiquetas: Codable {
        var titulo: String?
        var autor: String?
        var portada: String?
        var formato: String?
        var peso: Int
    }

    /// Lo que alguien dejó en la carpeta Música desde la app Archivos también aparece aquí.
    func reconocer() async {
        guard !importando else { return }
        importando = true
        defer { importando = false }
        let hay = (try? FileManager.default.contentsOfDirectory(at: Self.carpeta, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        let faltan = canciones.filter { c in !hay.contains { $0.lastPathComponent.precomposedStringWithCanonicalMapping == c.archivo.precomposedStringWithCanonicalMapping } }
        for c in faltan where actual?.id != c.id && !FileManager.default.fileExists(atPath: c.ruta.path) { canciones.removeAll { $0.id == c.id } }
        let tengo = Set(canciones.map { $0.archivo.precomposedStringWithCanonicalMapping })
        var nuevas = 0
        for u in hay where Self.sirven.contains(u.pathExtension.lowercased()) {
            let n = u.lastPathComponent
            guard !tengo.contains(n.precomposedStringWithCanonicalMapping), !entrando.contains(n), let s = await Self.cuantoDura(u) else { continue }
            Motor.uno.prender()
            let e = try? await Motor.uno.pedir("etiquetas", ["ruta": u.path, "carpeta": Motor.temporal.path], como: Etiquetas.self)
            let base = u.deletingPathExtension().lastPathComponent
            var c = Cancion(titulo: e?.titulo ?? base, autor: e?.autor ?? "Tu música", sitio: "Archivos", enlace: "", archivo: n, duracion: s, peso: e?.peso ?? 0, formato: e?.formato)
            if let p = e?.portada, let i = await Imagenes.deArchivo(URL(filePath: p), video: false, lado: 900), let d = i.jpegData(compressionQuality: 0.88) {
                let f = c.id.uuidString + ".jpg"
                if (try? d.write(to: Self.portadas.appending(path: f))) != nil { c.portada = f }
                try? FileManager.default.removeItem(atPath: p)
            }
            guard !canciones.contains(where: { $0.archivo == n }) else { continue }
            canciones.insert(c, at: 0)
            nuevas += 1
        }
        if nuevas > 0 || !faltan.isEmpty { guardar() }
    }

    // MARK: Reproducir

    private func armarOrden(_ c: Cancion) {
        orden = mezclar ? [c.id] + canciones.map(\.id).filter { $0 != c.id }.shuffled() : canciones.map(\.id)
    }

    func tocar(_ c: Cancion, nuevaLista: Bool = true) {
        if nuevaLista {
            armarOrden(c)
            fallas = 0
        }
        callada = false
        actual = c
        va = 0
        dura = c.duracion
        sonando = true
        parlante.abrir(c.ruta, sonar: true) { [weak self] d in
            MainActor.assumeIsolated {
                guard let self, self.actual?.id == c.id else { return }
                guard let d else { return self.noSePudo(c) }
                self.fallas = 0
                self.dura = d
                self.contar()
            }
        }
        marcarTiempo()
        contar()
    }

    private func noSePudo(_ c: Cancion) {
        fallas += 1
        if fallas < min(orden.count, 4) { return siguiente() }
        quedarseQuieta()
        Central.uno.avisar("No pude abrir «\(c.titulo)»")
    }

    func alternar() { sonando ? pausar() : seguir() }

    func seguir() {
        guard actual != nil else { return }
        callada = false
        sonando = true
        parlante.seguir()
        marcarTiempo()
        contar()
    }

    func pausar() {
        callada = false
        parlante.pausar()
        quedarseQuieta()
    }

    private func quedarseQuieta() {
        sonando = false
        reloj?.invalidate()
        reloj = nil
        contar()
    }

    func parar() {
        callada = false
        parlante.cerrar()
        sonando = false
        actual = nil
        reloj?.invalidate()
        reloj = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func ir(a s: Double) {
        let t = max(0, min(s, dura))
        parlante.ir(a: t)
        va = t
        contar()
    }

    func siguiente() { mover(1) }
    func anterior() { va > 4 ? ir(a: 0) : mover(-1) }

    private func mover(_ n: Int) {
        guard let id = actual?.id, let i = orden.firstIndex(of: id), !orden.isEmpty else { return }
        let j = (i + n + orden.count) % orden.count
        if let c = canciones.first(where: { $0.id == orden[j] }) { tocar(c, nuevaLista: false) }
    }

    private func termino() {
        guard let actual else { return }
        if repetir == .una { return tocar(actual, nuevaLista: false) }
        if repetir == .no, orden.last == actual.id {
            quedarseQuieta()
            ir(a: 0)
        } else { siguiente() }
    }

    private func marcarTiempo() {
        reloj?.invalidate()
        let r = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.parlante.tiempo { t in
                    MainActor.assumeIsolated { if let self, self.sonando { self.va = t } }
                }
            }
        }
        r.tolerance = 0.05
        RunLoop.main.add(r, forMode: .common)
        reloj = r
    }

    // MARK: Convivir con los videos

    /// Empezó un video con sonido: la música se calla mientras dura.
    static func callar() {
        guard suena else { return }
        uno.pausar()
        uno.callada = true
    }

    /// Se cerró el video: si la música sonaba antes, sigue.
    static func devolver() {
        guard hayAlgo, uno.callada else { return }
        uno.seguir()
    }

    /// Llamadas, alarmas y audífonos que se desconectan.
    private func escucharAlIphone() {
        let n = NotificationCenter.default
        n.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] x in
            let que = (x.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let puede = AVAudioSession.InterruptionOptions(rawValue: x.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0).contains(.shouldResume)
            MainActor.assumeIsolated {
                guard let self else { return }
                if que == .began {
                    self.sonabaAntes = self.sonando
                    if self.sonando { self.pausar() }
                } else if self.sonabaAntes {
                    self.sonabaAntes = false
                    if puede { self.seguir() }
                }
            }
        }
        n.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] x in
            let por = (x.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            MainActor.assumeIsolated {
                // Se quitaron los audífonos: no hay que sonar de golpe por el parlante.
                if por == .oldDeviceUnavailable, let self, self.sonando { self.pausar() }
            }
        }
    }

    /// Lo que sale en la pantalla bloqueada.
    private func contar() {
        guard let c = actual else { return }
        var d: [String: Any] = [MPMediaItemPropertyTitle: c.titulo, MPMediaItemPropertyArtist: c.autor, MPMediaItemPropertyPlaybackDuration: dura,
                                MPNowPlayingInfoPropertyElapsedPlaybackTime: va, MPNowPlayingInfoPropertyPlaybackRate: sonando ? 1.0 : 0.0]
        if let u = c.caratula {
            if arte?.0 != u { arte = UIImage(contentsOfFile: u.path).map { (u, Self.hacerArte($0)) } }
            if let a = arte?.1 { d[MPMediaItemPropertyArtwork] = a }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = d
    }
    @ObservationIgnored private var arte: (URL, MPMediaItemArtwork)?
    nonisolated private static func hacerArte(_ i: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: i.size) { _ in i } }

    private func prepararMandos() {
        let m = MPRemoteCommandCenter.shared()
        func poner(_ c: MPRemoteCommand, _ f: @escaping @MainActor () -> Void) {
            c.addTarget { _ in
                Task { @MainActor in f() }
                return .success
            }
        }
        poner(m.playCommand) { [weak self] in self?.seguir() }
        poner(m.pauseCommand) { [weak self] in self?.pausar() }
        poner(m.togglePlayPauseCommand) { [weak self] in self?.alternar() }
        poner(m.nextTrackCommand) { [weak self] in self?.siguiente() }
        poner(m.previousTrackCommand) { [weak self] in self?.anterior() }
        m.changePlaybackPositionCommand.addTarget { e in
            guard let s = (e as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in Musica.uno.ir(a: s) }
            return .success
        }
    }
}
