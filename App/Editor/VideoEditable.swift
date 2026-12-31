import AVFoundation
import CoreImage
import Photos
import UIKit

/// Lo que se le hace al tiempo y al sonido de un video.
struct Tiempo: Equatable {
    /// Lo que dura el original.
    var total = 0.0
    var desde = 0.0
    var hasta = 0.0
    var velocidad = 1.0
    var volumen: Float = 1
    var cancion: UUID?
    var volumenCancion: Float = 0.8
    /// Desde qué segundo de la canción.
    var desdeCancion = 0.0

    var intacto: Bool { desde < 0.02 && abs(hasta - total) < 0.02 && velocidad == 1 && volumen == 1 && cancion == nil }
    /// Solo se cortó: se puede guardar sin volver a comprimir.
    var soloCorte: Bool { velocidad == 1 && volumen == 1 && cancion == nil }
    /// Cuánto dura ya terminado.
    var dura: Double { max(0, hasta - desde) / velocidad }
}

/// El video que se está editando.
final class VideoEditable {
    let asset: AVAsset
    let pista: AVAssetTrack
    let sonido: AVAssetTrack?
    /// Tamaño ya derecho.
    let tam: CGSize
    let dura: Double
    let ritmo: Double
    let brilla: Bool
    /// Viene en HEVC (como graba la cámara): se guarda igual, que pesa la mitad.
    private let ligero: Bool
    private let natural: CGSize
    private let giro: CGAffineTransform
    /// Canciones listas para meter en un video (las Opus se pasan antes a otro formato).
    private var canciones: [UUID: AVURLAsset] = [:]

    init?(_ a: AVAsset) async {
        guard let p = try? await a.loadTracks(withMediaType: .video).first, let (n, g, r, f) = try? await p.load(.naturalSize, .preferredTransform, .nominalFrameRate, .formatDescriptions),
              let d = try? await a.load(.duration), d.isNumeric, d.seconds > 0.05 else { return nil }
        asset = a
        pista = p
        sonido = try? await a.loadTracks(withMediaType: .audio).first
        natural = n
        giro = g
        let c = CGRect(origin: .zero, size: n).applying(g)
        tam = CGSize(width: abs(c.width).rounded(), height: abs(c.height).rounded())
        dura = d.seconds
        ritmo = r > 1 ? Double(r) : 30
        brilla = f.first.map(GuardarLento.esHDR) ?? false
        ligero = f.first.map { ![kCMVideoCodecType_H264, kCMVideoCodecType_MPEG4Video].contains(CMFormatDescriptionGetMediaSubType($0)) } ?? false
    }

    /// El cuadro tal como sale del video, puesto derecho.
    func enderezar(_ i: CIImage) -> CIImage {
        let volteo = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: i.extent.height)
        let k = i.extent.width / natural.width
        var g = giro
        g.tx *= k
        g.ty *= k
        let c = i.extent.applying(g)
        let x = i.transformed(by: volteo.concatenating(g).concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: c.height)))
        return x.transformed(by: CGAffineTransform(translationX: -x.extent.minX, y: -x.extent.minY))
    }

    func cuadro(en s: Double, lado: CGFloat = 0) async -> CGImage? {
        let g = AVAssetImageGenerator(asset: asset)
        g.appliesPreferredTrackTransform = true
        g.requestedTimeToleranceBefore = lado > 0 ? .positiveInfinity : .zero
        g.requestedTimeToleranceAfter = lado > 0 ? .positiveInfinity : .zero
        if lado > 0 { g.maximumSize = CGSize(width: lado, height: lado) }
        return try? await g.image(at: CMTime(seconds: s, preferredTimescale: 600)).image
    }

    // MARK: Armar el tiempo

    struct Armado {
        let mezcla: AVMutableComposition
        let sonido: AVAudioMix?
        /// Cuándo empieza y termina lo elegido, dentro de lo armado.
        let rango: CMTimeRange
    }

    /// Pone el video, su sonido y la canción en una sola línea de tiempo. Entero para la vista previa; solo lo elegido para guardar.
    func armar(_ t: Tiempo, entero: Bool) async throws -> Armado {
        let c = AVMutableComposition()
        let fin = try await asset.load(.duration)
        func m(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 90000) }
        let rango = entero ? CMTimeRange(start: .zero, duration: fin) : CMTimeRange(start: m(t.desde), end: CMTimeMinimum(m(t.hasta), fin))
        guard let v = c.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw FotoEditable.Falla.noSePudo }
        try v.insertTimeRange(rango, of: pista, at: .zero)
        v.preferredTransform = giro
        var mezclas: [AVMutableAudioMixInputParameters] = []
        if let sonido, t.volumen > 0, let s = c.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let suyo = try await sonido.load(.timeRange).intersection(rango)
            if suyo.duration > .zero {
                try s.insertTimeRange(suyo, of: sonido, at: suyo.start - rango.start)
                let p = AVMutableAudioMixInputParameters(track: s)
                p.setVolume(t.volumen, at: .zero)
                p.audioTimePitchAlgorithm = .spectral
                mezclas.append(p)
            }
        }
        if t.velocidad != 1 { c.scaleTimeRange(CMTimeRange(start: .zero, duration: rango.duration), toDuration: m(rango.duration.seconds / t.velocidad)) }
        let desde = entero ? m(t.desde / t.velocidad) : .zero, dura = m(t.dura)
        if let id = t.cancion, let a = canciones[id], let p = try? await a.loadTracks(withMediaType: .audio).first, let s = c.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            // Si la canción es más corta que el video, vuelve a empezar.
            let larga = try await a.load(.duration)
            var va = CMTime.zero, de = CMTimeMinimum(m(t.desdeCancion), larga - m(0.5))
            while va < dura {
                let d = CMTimeMinimum(larga - de, dura - va)
                guard d > m(0.02) else { break }
                try s.insertTimeRange(CMTimeRange(start: de, duration: d), of: p, at: desde + va)
                va = va + d
                de = .zero
            }
            let x = AVMutableAudioMixInputParameters(track: s)
            let baja = m(min(1.2, t.dura / 4))
            x.setVolume(t.volumenCancion, at: .zero)
            x.setVolumeRamp(fromStartVolume: t.volumenCancion, toEndVolume: 0, timeRange: CMTimeRange(start: desde + dura - baja, duration: baja))
            mezclas.append(x)
        }
        var mix: AVMutableAudioMix?
        if !mezclas.isEmpty {
            mix = AVMutableAudioMix()
            mix?.inputParameters = mezclas
        }
        return Armado(mezcla: c, sonido: mix, rango: CMTimeRange(start: desde, duration: dura))
    }

    /// Deja una canción lista para usarla en un video.
    func alistar(_ c: Cancion) async -> Bool {
        if canciones[c.id] != nil { return true }
        guard let u = await Self.leible(c) else { return false }
        canciones[c.id] = AVURLAsset(url: u, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        return true
    }

    /// Los videos no aceptan Opus: se hace una copia en AAC de alta calidad.
    static func leible(_ c: Cancion) async -> URL? {
        if ["m4a", "alac", "mp3", "wav", "aac"].contains(c.tipo), let n = try? await AVURLAsset(url: c.ruta).loadTracks(withMediaType: .audio).count, n > 0 { return c.ruta }
        return await Task.detached(priority: .userInitiated) { () -> URL? in
            let d = FileManager.default.temporaryDirectory.appending(path: "canciones", directoryHint: .isDirectory)
            let u = d.appending(path: c.id.uuidString + ".m4a")
            if FileManager.default.fileExists(atPath: u.path) { return u }
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            do {
                let e = try AVAudioFile(forReading: c.ruta), f = e.processingFormat
                let paso = u.appendingPathExtension("hecho")
                try? FileManager.default.removeItem(at: paso)
                do {
                    let s = try AVAudioFile(forWriting: paso.deletingPathExtension().deletingPathExtension().appendingPathExtension("tmp.m4a"),
                                            settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: f.sampleRate, AVNumberOfChannelsKey: f.channelCount, AVEncoderBitRateKey: 256000])
                    guard let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 32768) else { return nil }
                    while e.framePosition < e.length {
                        try e.read(into: b)
                        guard b.frameLength > 0 else { break }
                        try s.write(from: b)
                    }
                }
                try FileManager.default.moveItem(at: d.appending(path: c.id.uuidString + ".tmp.m4a"), to: u)
                return u
            } catch {
                NSLog("canción para video: \(error)")
                return nil
            }
        }.value
    }

    // MARK: Guardar

    /// Exporta el video terminado. Si solo se cortó, sale idéntico y al instante.
    func exportar(_ r: Receta, a u: URL, avance: @escaping (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: u)
        let soloTiempo = r.luz.quieta && r.filtro == 0 && !r.espejo && r.corte.esEntera(tam) && r.dibujo.strokes.isEmpty && r.adornos.isEmpty
        if soloTiempo, r.tiempo.soloCorte, let x = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) {
            x.timeRange = CMTimeRange(start: CMTime(seconds: r.tiempo.desde, preferredTimescale: 90000), end: CMTime(seconds: r.tiempo.hasta, preferredTimescale: 90000))
            do {
                try await exportar(x, u, avance)
                return
            } catch { try? FileManager.default.removeItem(at: u) }   // algunos videos no se dejan cortar así: se vuelve a comprimir
        }
        if soloTiempo, r.tiempo.velocidad == 1 {
            do {
                try await soloSonido(r.tiempo, u, avance)
                return
            } catch { try? FileManager.default.removeItem(at: u) }
        }
        let a = try await armar(r.tiempo, entero: false)
        guard let x = AVAssetExportSession(asset: a.mezcla, presetName: brilla || ligero ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality) else { throw FotoEditable.Falla.noSePudo }
        x.audioMix = a.sonido
        x.audioTimePitchAlgorithm = .spectral
        if !soloTiempo { x.videoComposition = try await pintura(a.mezcla, r) }
        try await exportar(x, u, avance)
    }

    /// Solo cambió el sonido: la imagen se copia tal cual, sin perder nada.
    private func soloSonido(_ t: Tiempo, _ u: URL, _ avance: @escaping (Double) -> Void) async throws {
        let a = try await armar(t, entero: false), j = AVMutableComposition()
        let desde = CMTime(seconds: t.desde, preferredTimescale: 90000), hasta = CMTimeMinimum(CMTime(seconds: t.hasta, preferredTimescale: 90000), try await asset.load(.duration))
        guard let v = j.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw FotoEditable.Falla.noSePudo }
        try v.insertTimeRange(CMTimeRange(start: desde, end: hasta), of: pista, at: .zero)
        v.preferredTransform = giro
        if !(try await a.mezcla.loadTracks(withMediaType: .audio)).isEmpty {
            let son = Compartir.nuevo("sonido.m4a")
            guard let x = AVAssetExportSession(asset: a.mezcla, presetName: AVAssetExportPresetAppleM4A) else { throw FotoEditable.Falla.noSePudo }
            x.audioMix = a.sonido
            try await x.export(to: son, as: .m4a)
            let b = AVURLAsset(url: son, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            if let p = try await b.loadTracks(withMediaType: .audio).first, let s = j.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                try s.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(hasta - desde, try await b.load(.duration))), of: p, at: .zero)
            }
        }
        guard let x = AVAssetExportSession(asset: j, presetName: AVAssetExportPresetPassthrough) else { throw FotoEditable.Falla.noSePudo }
        try await exportar(x, u, avance)
    }

    private func exportar(_ x: AVAssetExportSession, _ u: URL, _ avance: @escaping (Double) -> Void) async throws {
        let mira = Task {
            for await s in x.states(updateInterval: 0.15) {
                if case let .exporting(p) = s { avance(p.fractionCompleted) }
            }
        }
        defer { mira.cancel() }
        try await x.export(to: u, as: .mov)
    }

    /// Cada cuadro pasa por la misma cocina que las fotos.
    private func pintura(_ a: AVAsset, _ r: Receta) async throws -> AVVideoComposition {
        guard let p = try await a.loadTracks(withMediaType: .video).first else { throw FotoEditable.Falla.noSePudo }
        let encima = FotoEditable.adornos(r, tam: tam), t = tam, c = r.corte
        // Los videos solo aceptan medidas pares.
        let sale = CGSize(width: max(16, (c.tam.width / 2).rounded(.down) * 2), height: max(16, (c.tam.height / 2).rounded(.down) * 2))
        let v = AVMutableVideoComposition()
        v.customVideoCompositorClass = brilla ? PintorVivo.self : PintorDeVideo.self
        v.renderSize = sale
        v.frameDuration = CMTime(value: 1, timescale: CMTimeScale(min(60, max(24, (ritmo * min(1, r.tiempo.velocidad)).rounded()))))
        v.colorPrimaries = brilla ? AVVideoColorPrimaries_ITU_R_2020 : AVVideoColorPrimaries_ITU_R_709_2
        v.colorTransferFunction = brilla ? AVVideoTransferFunction_ITU_R_2100_HLG : AVVideoTransferFunction_ITU_R_709_2
        v.colorYCbCrMatrix = brilla ? AVVideoYCbCrMatrix_ITU_R_2020 : AVVideoYCbCrMatrix_ITU_R_709_2
        v.instructions = [OrdenDeVideo(rango: CMTimeRange(start: .zero, duration: try await a.load(.duration)), pista: p.trackID, color: CGColorSpace(name: brilla ? CGColorSpace.itur_2100_HLG : CGColorSpace.itur_709)!) { [self] b in
            FotoEditable.armar(enderezar(CIImage(cvPixelBuffer: b)), r, mapa: Cocina.mapaGlobal, entero: t, encima: encima).cropped(to: CGRect(origin: .zero, size: sale))
        }]
        return v
    }
}

/// Qué hacer con cada cuadro.
private final class OrdenDeVideo: NSObject, AVVideoCompositionInstructionProtocol {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let pista: CMPersistentTrackID
    let color: CGColorSpace
    let pintar: (CVPixelBuffer) -> CIImage

    init(rango: CMTimeRange, pista: CMPersistentTrackID, color: CGColorSpace, pintar: @escaping (CVPixelBuffer) -> CIImage) {
        timeRange = rango
        self.pista = pista
        self.color = color
        self.pintar = pintar
        requiredSourceTrackIDs = [NSNumber(value: pista)]
    }
}

/// Pinta los cuadros uno por uno. Si el procesador gráfico falla, el guardado avisa; la app no se cierra.
private class PintorDeVideo: NSObject, AVVideoCompositing {
    class var formatos: [OSType] { [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange] }
    private let cola = DispatchQueue(label: "galeria.pintor", qos: .userInitiated)
    private let llave = NSLock()
    private var vuelta = 0

    private var atributos: [String: Any] {
        [kCVPixelBufferPixelFormatTypeKey as String: Self.formatos, kCVPixelBufferMetalCompatibilityKey as String: true, kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
    }
    var sourcePixelBufferAttributes: [String: Any]? { atributos }
    var requiredPixelBufferAttributesForRenderContext: [String: Any] { atributos }
    var supportsWideColorSourceFrames: Bool { true }
    var supportsHDRSourceFrames: Bool { true }
    func renderContextChanged(_ c: AVVideoCompositionRenderContext) {}

    func startRequest(_ q: AVAsynchronousVideoCompositionRequest) {
        let v = llave.withLock { vuelta }
        cola.async {
            guard self.llave.withLock({ self.vuelta }) == v else { return q.finishCancelledRequest() }
            autoreleasepool {
                guard let o = q.videoCompositionInstruction as? OrdenDeVideo, let de = q.sourceFrame(byTrackID: o.pista), let a = q.renderContext.newPixelBuffer() else {
                    return q.finish(with: FotoEditable.Falla.noSePudo)
                }
                let i = o.pintar(de)
                for intento in 0..<3 {
                    do {
                        try Cocina.unica.pintar(i, en: a, color: o.color)
                        return q.finish(withComposedVideoFrame: a)
                    } catch {
                        // Con el teléfono muy ocupado puede fallar un cuadro: se intenta de nuevo.
                        if intento == 2 { return q.finish(with: error) }
                        Thread.sleep(forTimeInterval: 0.05)
                    }
                }
            }
        }
    }

    func cancelAllPendingVideoCompositionRequests() { llave.withLock { vuelta += 1 } }
}

/// Para los videos con brillo HDR: diez bits de principio a fin.
private final class PintorVivo: PintorDeVideo {
    override class var formatos: [OSType] { [kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange] }
}

/// Si la app queda atrás a medio guardar, el iPhone le quita el procesador gráfico y el video se corta: se espera a que vuelva y se empieza de nuevo.
@MainActor
enum Insistir {
    private static var veces = 0
    private static var mirando = false

    static func hasta<T>(_ hacer: () async throws -> T) async throws -> T {
        if !mirando {
            mirando = true
            NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { veces += 1 } }
        }
        for _ in 0..<4 {
            let antes = veces
            do { return try await hacer() } catch {
                guard veces != antes else { throw error }
                while UIApplication.shared.applicationState == .background { try await Task.sleep(for: .milliseconds(300)) }
            }
        }
        return try await hacer()
    }
}

extension Cocina {
    /// En un video cada cuadro es distinto: sombras y luces se mueven parejo en toda la imagen.
    static let mapaGlobal = "mapa-global"
}
