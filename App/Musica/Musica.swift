import AVFoundation
import MediaPlayer
import Observation
import SwiftUI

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

    var ruta: URL { Musica.carpeta.appending(path: archivo) }
    var caratula: URL? { portada.map { Musica.portadas.appending(path: $0) } }
}

/// La música bajada y su reproductor, que sigue sonando con la pantalla apagada.
@MainActor @Observable
final class Musica {
    static let uno = Musica()
    /// Se ve también en la app Archivos.
    nonisolated static let carpeta = URL.documentsDirectory.appending(path: "Música", directoryHint: .isDirectory)
    nonisolated static let portadas = Motor.datos.appending(path: "portadas", directoryHint: .isDirectory)

    private(set) var canciones: [Cancion] = []
    private(set) var actual: Cancion?
    private(set) var sonando = false
    private(set) var va = 0.0
    private(set) var dura = 0.0
    var repetir = false
    var mezclar = false
    var abierta = false

    private let lista = Motor.datos.appending(path: "musica.json")
    private var aparato: AVAudioPlayer?
    private var reloj: Timer?
    private var orden: [UUID] = []
    private let fin = FinDeCancion()

    private init() {
        for c in [Self.carpeta, Self.portadas] { try? FileManager.default.createDirectory(at: c, withIntermediateDirectories: true) }
        if let d = try? Data(contentsOf: lista) { canciones = (try? JSONDecoder().decode([Cancion].self, from: d)) ?? [] }
        canciones.removeAll { !FileManager.default.fileExists(atPath: $0.ruta.path) }
        fin.alTerminar = { [weak self] in self?.termino() }
        prepararMandos()
    }

    func agregar(_ a: Archivo, sitio: String, enlace: String) async throws -> Cancion {
        let de = URL(filePath: a.ruta)
        let titulo = a.titulo ?? "Música", autor = a.autor ?? sitio
        let base = "\(titulo) - \(autor)".replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").prefix(110)
        var nombre = "\(base).\(de.pathExtension)", n = 2
        while FileManager.default.fileExists(atPath: Self.carpeta.appending(path: nombre).path) {
            nombre = "\(base) \(n).\(de.pathExtension)"
            n += 1
        }
        try FileManager.default.moveItem(at: de, to: Self.carpeta.appending(path: nombre))
        var c = Cancion(titulo: titulo, autor: autor, sitio: sitio, enlace: enlace, archivo: nombre, duracion: a.duracion ?? 0, peso: a.peso)
        if let p = a.portada, let i = await Imagenes.deArchivo(URL(filePath: p), video: false, lado: 900), let d = i.jpegData(compressionQuality: 0.88) {
            let f = c.id.uuidString + ".jpg"
            if (try? d.write(to: Self.portadas.appending(path: f))) != nil { c.portada = f }
        }
        if let s = try? await AVURLAsset(url: c.ruta).load(.duration).seconds, s.isFinite, s > 0 { c.duracion = s }
        canciones.insert(c, at: 0)
        guardar()
        return c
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

    // MARK: Reproducir

    func tocar(_ c: Cancion, nuevaLista: Bool = true) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
            let p = try AVAudioPlayer(contentsOf: c.ruta)
            p.delegate = fin
            aparato = p
            actual = c
            dura = p.duration
            va = 0
            if nuevaLista { orden = mezclar ? [c.id] + canciones.map(\.id).filter { $0 != c.id }.shuffled() : canciones.map(\.id) }
            seguir()
        } catch { siguiente() }
    }

    func alternar() { sonando ? pausar() : seguir() }

    func seguir() {
        guard let aparato else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        aparato.play()
        sonando = true
        reloj?.invalidate()
        reloj = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.va = self?.aparato?.currentTime ?? 0 }
        }
        contar()
    }

    func pausar() {
        aparato?.pause()
        sonando = false
        reloj?.invalidate()
        contar()
    }

    func parar() {
        aparato?.stop()
        aparato = nil
        actual = nil
        sonando = false
        abierta = false
        reloj?.invalidate()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func ir(a s: Double) {
        aparato?.currentTime = max(0, min(s, dura))
        va = aparato?.currentTime ?? 0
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
        if repetir, let actual { tocar(actual, nuevaLista: false) }
        else if let id = actual?.id, orden.last == id { pausar(); ir(a: 0) }
        else { siguiente() }
    }

    /// Lo que sale en la pantalla bloqueada.
    private func contar() {
        guard let c = actual else { return }
        var d: [String: Any] = [MPMediaItemPropertyTitle: c.titulo, MPMediaItemPropertyArtist: c.autor, MPMediaItemPropertyPlaybackDuration: dura,
                                MPNowPlayingInfoPropertyElapsedPlaybackTime: aparato?.currentTime ?? 0, MPNowPlayingInfoPropertyPlaybackRate: sonando ? 1.0 : 0.0]
        if let u = c.caratula, let i = UIImage(contentsOfFile: u.path) { d[MPMediaItemPropertyArtwork] = Self.arte(i) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = d
    }
    nonisolated private static func arte(_ i: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: i.size) { _ in i } }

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

private final class FinDeCancion: NSObject, AVAudioPlayerDelegate {
    var alTerminar: (@MainActor () -> Void)?
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.alTerminar?() }
    }
}
