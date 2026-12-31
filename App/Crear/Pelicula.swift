import AVFoundation
import CoreImage
import Photos
import SwiftUI
import UIKit

/// Una película con fotos y videos, con música y pasos suaves entre una cosa y otra.
@MainActor @Observable
final class Pelicula {
    enum Paso: String, CaseIterable, Hashable {
        case fundido, desliza, zoom, cortina, corte
        var nombre: String { ["fundido": "Fundido", "desliza": "Deslizar", "zoom": "Zoom", "cortina": "Cortina", "corte": "Sin paso"][rawValue]! }
        var dura: Double { self == .corte ? 0 : 0.6 }
    }

    final class Cosa: Identifiable {
        let id = UUID()
        let asset: PHAsset
        var chica: CIImage?
        var cara: UIImage?
        var video: AVAsset?
        var duraVideo = 0.0
        init(_ a: PHAsset) { asset = a }
        var esVideo: Bool { asset.mediaType == .video }
    }

    var cosas: [Cosa]
    var listas = 0
    var segundos = 3.0
    var paso = Paso.fundido
    var forma: CGFloat = 9.0 / 16
    var mueve = true
    var cancion: Cancion?
    var sonidoVideos = true
    var guardando = false
    var avance = 0.0
    var va = 0.0
    var andando = false

    init(_ a: [PHAsset]) {
        cosas = a.map(Cosa.init)
        let anchas = a.filter { $0.pixelWidth > $0.pixelHeight }.count
        forma = anchas * 2 > a.count ? 16.0 / 9 : 9.0 / 16
    }

    var lista: Bool { listas >= cosas.count }

    #if DEBUG
    static weak var paraProbar: Pelicula?
    #endif

    func cargar() async {
        #if DEBUG
        Pelicula.paraProbar = self
        #endif
        for c in cosas where c.chica == nil {
            if c.esVideo {
                c.video = await Traer.video(c.asset)
                if let v = c.video {
                    c.duraVideo = (try? await v.load(.duration).seconds) ?? c.asset.duration
                    let g = AVAssetImageGenerator(asset: v)
                    g.appliesPreferredTrackTransform = true
                    g.maximumSize = CGSize(width: 900, height: 900)
                    if let i = try? await g.image(at: CMTime(seconds: min(0.1, c.duraVideo / 2), preferredTimescale: 600)).image {
                        c.chica = CIImage(cgImage: i)
                        c.cara = UIImage(cgImage: i)
                    }
                }
            } else if let i = await Traer.foto(c.asset, lado: cosas.count > 24 ? 800 : 1200)?.derecha() {
                c.chica = CIImage(cgImage: i)
                c.cara = UIImage(cgImage: i).preparingThumbnail(of: CGSize(width: 160, height: 160 * CGFloat(i.height) / CGFloat(i.width)))
            }
            listas += 1
        }
        cosas.removeAll { $0.chica == nil }
        listas = cosas.count
    }

    /// Cuándo entra y sale cada cosa. Se pisan un poco: ahí va el paso.
    struct Turno {
        let i: Int
        let entra: Double
        let sale: Double
    }
    var turnos: [Turno] {
        var r: [Turno] = [], t = 0.0
        let p = paso.dura
        for (i, c) in cosas.enumerated() {
            let d = c.esVideo ? min(max(c.duraVideo, 0.7), 20) : segundos
            r.append(Turno(i: i, entra: t, sale: t + d))
            t += max(0.2, d - (i + 1 < cosas.count ? min(p, d * 0.45) : 0))
        }
        return r
    }
    var dura: Double { turnos.last?.sale ?? 0 }
    var pintor: Pintor { Pintor(tam: .zero, turnos: turnos, paso: paso, mueve: mueve, videos: cosas.map(\.esVideo)) }
}

/// Pinta cada instante de la película. Lo usan la vista previa y el guardado.
struct Pintor {
    var tam: CGSize
    var turnos: [Pelicula.Turno]
    var paso: Pelicula.Paso
    var mueve: Bool
    var videos: [Bool]

    func pintar(_ t: Double, imagen: (Int, Double) -> CIImage?) -> CIImage {
        let marco = CGRect(origin: .zero, size: tam), W = tam.width, H = tam.height
        var r = CIImage(color: .black).cropped(to: marco)
        for u in turnos where t >= u.entra && t < u.sale + (u.i == turnos.count - 1 ? 0.2 : 0) {
            guard let cruda = imagen(u.i, t - u.entra) else { continue }
            let parte = min(max((t - u.entra) / max(0.01, u.sale - u.entra), 0), 1)
            var x = encajar(cruda, u.i, parte)
            // El que entra se pone encima del que se va.
            let anterior = u.i > 0 ? turnos[u.i - 1].sale : u.entra
            let cruce = anterior - u.entra
            if u.i > 0, cruce > 0.01, t < anterior {
                let a = suave((t - u.entra) / cruce)
                func crecer(_ i: CIImage, _ z: Double) -> CIImage {
                    i.transformed(by: CGAffineTransform(translationX: W / 2, y: H / 2).scaledBy(x: z, y: z).translatedBy(x: -W / 2, y: -H / 2))
                }
                switch paso {
                case .fundido: x = transparente(x, a)
                case .desliza:
                    x = x.transformed(by: CGAffineTransform(translationX: W * (1 - a), y: 0))
                    r = r.transformed(by: CGAffineTransform(translationX: -W * 0.3 * a, y: 0))
                case .zoom:
                    x = transparente(crecer(x, 0.72 + 0.28 * a), min(1, a * 1.4))
                    r = crecer(r, 1 + 0.35 * a)
                case .cortina: x = x.cropped(to: CGRect(x: 0, y: H * (1 - a), width: W, height: H * a))
                case .corte: break
                }
            }
            r = x.composited(over: r).cropped(to: marco)
        }
        // Termina en negro, sin golpes. Empieza de frente con la primera foto: esa es la cara que tendrá en la galería.
        let fin = turnos.last?.sale ?? 0, luz = min(1, max(0, fin - t) / 0.6)
        return luz < 0.999 ? transparente(r, suave(luz)).composited(over: CIImage(color: .black).cropped(to: marco)) : r
    }

    private func suave(_ x: Double) -> Double { let v = min(max(x, 0), 1); return v * v * (3 - 2 * v) }

    private func transparente(_ i: CIImage, _ a: Double) -> CIImage {
        a >= 0.999 ? i : i.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: a)])
    }

    /// Llena el cuadro. Si la forma es muy distinta, entra completa sobre su propio borrón. Las fotos se mueven despacito.
    private func encajar(_ i: CIImage, _ n: Int, _ parte: Double) -> CIImage {
        let e = i.extent, marco = CGRect(origin: .zero, size: tam)
        let base = i.transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))
        let llena = max(tam.width / e.width, tam.height / e.height), entra = min(tam.width / e.width, tam.height / e.height)
        let distinta = llena / entra > 1.55
        let k = distinta ? entra : llena
        var z: CGFloat = 1, dx: CGFloat = 0, dy: CGFloat = 0
        if mueve, !videos[n] {
            // Cada foto se mueve hacia otro lado.
            let p = CGFloat(suave(parte) * 0.6 + parte * 0.4)
            z = n % 2 == 0 ? 1 + 0.1 * p : 1.1 - 0.1 * p
            let sobraX = max(0, e.width * k * z - tam.width) / 2, sobraY = max(0, e.height * k * z - tam.height) / 2
            let ladoX: [CGFloat] = [0.6, -0.6, 0.35, -0.35], ladoY: [CGFloat] = [0.35, 0.5, -0.5, -0.35]
            dx = sobraX * ladoX[n % 4] * (2 * p - 1)
            dy = sobraY * ladoY[n % 4] * (2 * p - 1)
        }
        let foto = base.transformed(by: CGAffineTransform(translationX: tam.width / 2 + dx, y: tam.height / 2 + dy).scaledBy(x: k * z, y: k * z).translatedBy(x: -e.width / 2, y: -e.height / 2))
        guard distinta else { return foto.cropped(to: marco) }
        let c = 48 / max(tam.width, tam.height), chico = CGSize(width: tam.width * c, height: tam.height * c), kc = max(chico.width / e.width, chico.height / e.height) * 1.1
        let caja = CGRect(origin: .zero, size: chico)
        let mini = base.transformed(by: CGAffineTransform(translationX: chico.width / 2, y: chico.height / 2).scaledBy(x: kc, y: kc).translatedBy(x: -e.width / 2, y: -e.height / 2), highQualityDownsample: true).cropped(to: caja)
        let borron = mini.clampedToExtent().applyingGaussianBlur(sigma: 2.4).cropped(to: caja).transformed(by: CGAffineTransform(scaleX: 1 / c, y: 1 / c)).cropped(to: marco)
            .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -0.75])
        return foto.composited(over: borron).cropped(to: marco)
    }
}

/// Va entregando los cuadros de un video en orden, sin tenerlo entero en memoria.
final class Proyector {
    private let lector: AVAssetReader
    private let salida: AVAssetReaderTrackOutput
    private let video: VideoEditable
    private var actual: CIImage?
    private var proximo: (CIImage, Double)?

    init?(_ v: VideoEditable) {
        guard let l = try? AVAssetReader(asset: v.asset) else { return nil }
        let s = AVAssetReaderTrackOutput(track: v.pista, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: v.brilla ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        s.alwaysCopiesSampleData = false
        guard l.canAdd(s) else { return nil }
        l.add(s)
        guard l.startReading() else { return nil }
        lector = l
        salida = s
        video = v
    }
    deinit { lector.cancelReading() }

    func cuadro(en t: Double) -> CIImage? {
        while proximo == nil || proximo!.1 <= t {
            if let p = proximo { actual = p.0 }
            guard let b = salida.copyNextSampleBuffer() else { proximo = nil; break }
            guard let i = CMSampleBufferGetImageBuffer(b) else { continue }
            proximo = (video.enderezar(CIImage(cvPixelBuffer: i, options: video.brilla ? [.toneMapHDRtoSDR: true] : nil)), CMSampleBufferGetPresentationTimeStamp(b).seconds)
        }
        return actual ?? proximo?.0
    }
}

extension Pelicula {
    /// Arma el archivo de video en alta calidad, con su música.
    func hacer() async -> URL? {
        let largo: CGFloat = 1920, f = forma
        let par: (CGFloat) -> CGFloat = { ($0 / 2).rounded() * 2 }
        let t = f >= 1 ? CGSize(width: largo, height: par(largo / f)) : CGSize(width: par(largo * f), height: largo)
        var pintor = pintor
        pintor.tam = t
        var videos: [VideoEditable?] = []
        for c in cosas { videos.append(c.esVideo ? await c.video.asyncMap { await VideoEditable($0) } ?? nil : nil) }
        // Las fotos, en grande, se traen recién cuando les toca: con muchas a la vez no alcanzaría la memoria.
        let lista = cosas.map { ($0.asset, $0.chica) }
        let traer: @Sendable (Int) async -> CIImage? = { n in
            let (a, chica) = lista[n], w = CGFloat(a.pixelWidth), h = CGFloat(a.pixelHeight)
            let im = await Traer.foto(a, lado: min(3400, max(t.width / w, t.height / h) * max(w, h) * 1.12))?.derecha()
            return im.flatMap { g in Cocina.unica.fijar(CIImage(cgImage: g), ancho: g.width, alto: g.height) } ?? chica
        }
        let mudo = Compartir.nuevo("muda.mov"), total = dura
        let avisar: @Sendable (Double) -> Void = { p in Task { @MainActor in self.avance = p * 0.9 } }
        let p = pintor, clips = videos
        do {
            return try await Insistir.hasta {
                try? FileManager.default.removeItem(at: mudo)
                let bien = await Task.detached(priority: .userInitiated) { await Self.filmar(p, total: total, traer: traer, videos: clips, en: mudo, avance: avisar) }.value
                guard bien else { throw FotoEditable.Falla.noSePudo }
                return try await self.sonorizar(mudo, p.turnos, clips, total)
            }
        } catch {
            NSLog("película: \(error)")
            return nil
        }
    }

    /// Le pone el sonido de los videos y la canción.
    private func sonorizar(_ mudo: URL, _ turnos: [Turno], _ videos: [VideoEditable?], _ total: Double) async throws -> URL? {
        let v = AVURLAsset(url: mudo), m = AVMutableComposition()
        guard let pv = try await v.loadTracks(withMediaType: .video).first else { return nil }
        let entero = CMTimeRange(start: .zero, duration: try await v.load(.duration))
        func tiempo(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 48000) }
        var mezcla: [AVMutableAudioMixInputParameters] = []
        if sonidoVideos {
            for u in turnos {
                guard let e = videos[u.i], let s = e.sonido, let pista = m.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                let suyo = try await s.load(.timeRange).intersection(CMTimeRange(start: .zero, duration: tiempo(u.sale - u.entra)))
                guard suyo.duration > .zero else { continue }
                try pista.insertTimeRange(suyo, of: s, at: tiempo(u.entra) + suyo.start)
                let x = AVMutableAudioMixInputParameters(track: pista), r = tiempo(min(0.5, (u.sale - u.entra) / 3))
                x.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1, timeRange: CMTimeRange(start: tiempo(u.entra), duration: r))
                x.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: CMTimeRange(start: tiempo(u.sale) - r, duration: r))
                mezcla.append(x)
            }
        }
        if let cancion, let u = await VideoEditable.leible(cancion) {
            let c = AVURLAsset(url: u, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            if let pc = try await c.loadTracks(withMediaType: .audio).first, let pista = m.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let larga = try await c.load(.duration)
                var va = CMTime.zero
                while va < entero.duration {
                    let d = CMTimeMinimum(larga, entero.duration - va)
                    guard d.seconds > 0.02 else { break }
                    try pista.insertTimeRange(CMTimeRange(start: .zero, duration: d), of: pc, at: va)
                    va = va + d
                }
                let x = AVMutableAudioMixInputParameters(track: pista), fuerte: Float = 0.9, baja: Float = 0.3
                x.setVolume(fuerte, at: .zero)
                let cola = min(2, total / 4)
                // Mientras se oye un video, la música se hace a un lado.
                if sonidoVideos {
                    for u in turnos where videos[u.i]?.sonido != nil && u.sale < total - cola {
                        let r = tiempo(min(0.4, (u.sale - u.entra) / 4))
                        x.setVolumeRamp(fromStartVolume: fuerte, toEndVolume: baja, timeRange: CMTimeRange(start: tiempo(u.entra), duration: r))
                        x.setVolumeRamp(fromStartVolume: baja, toEndVolume: fuerte, timeRange: CMTimeRange(start: tiempo(u.sale) - r, duration: r))
                    }
                }
                x.setVolumeRamp(fromStartVolume: fuerte, toEndVolume: 0, timeRange: CMTimeRange(start: entero.duration - tiempo(cola), duration: tiempo(cola)))
                mezcla.append(x)
            }
        }
        guard !mezcla.isEmpty else { return mudo }
        // La imagen ya está comprimida: se copia tal cual y solo se comprime el sonido.
        let sonido = Compartir.nuevo("sonido.m4a")
        guard let s = AVAssetExportSession(asset: m, presetName: AVAssetExportPresetAppleM4A) else { return mudo }
        let mix = AVMutableAudioMix()
        mix.inputParameters = mezcla
        s.audioMix = mix
        try await s.export(to: sonido, as: .m4a)
        avance = 0.95
        let j = AVMutableComposition(), b = AVURLAsset(url: sonido)
        try j.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)?.insertTimeRange(entero, of: pv, at: .zero)
        if let q = try await b.loadTracks(withMediaType: .audio).first {
            let d = CMTimeMinimum(entero.duration, try await b.load(.duration))
            try j.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?.insertTimeRange(CMTimeRange(start: .zero, duration: d), of: q, at: .zero)
        }
        let fin = Compartir.nuevo("Película.mov")
        guard let e = AVAssetExportSession(asset: j, presetName: AVAssetExportPresetPassthrough) else { return mudo }
        try await e.export(to: fin, as: .mov)
        return fin
    }

    nonisolated private static func filmar(_ p: Pintor, total: Double, traer: @Sendable (Int) async -> CIImage?, videos: [VideoEditable?], en u: URL, avance: (Double) -> Void) async -> Bool {
        guard let e = try? AVAssetWriter(outputURL: u, fileType: .mov) else { return false }
        let w = Int(p.tam.width), h = Int(p.tam.height), ritmo = 30
        #if targetEnvironment(simulator)
        let codec = AVVideoCodecType.h264
        #else
        let codec = AVVideoCodecType.hevc
        #endif
        let i = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Int(Double(w * h) * 30 * (codec == .hevc ? 0.16 : 0.26)), AVVideoExpectedSourceFrameRateKey: ritmo],
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        ])
        i.expectsMediaDataInRealTime = false
        let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](), kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        guard e.canAdd(i) else { return false }
        e.add(i)
        guard e.startWriting() else { return false }
        e.startSession(atSourceTime: .zero)
        var proyectores: [Int: Proyector] = [:], fotos: [Int: CIImage] = [:]
        let n = max(1, Int((total * Double(ritmo)).rounded())), color = CGColorSpace(name: CGColorSpace.itur_709)!
        for k in 0..<n {
            while !i.isReadyForMoreMediaData {
                if e.status != .writing { return false }
                try? await Task.sleep(for: .milliseconds(4))
            }
            let t = Double(k) / Double(ritmo)
            for u in p.turnos where !p.videos[u.i] {
                if u.sale < t { fotos[u.i] = nil } else if u.entra <= t, fotos[u.i] == nil { fotos[u.i] = await traer(u.i) }
            }
            let bien = autoreleasepool { () -> Bool in
                // Los videos que ya pasaron se sueltan.
                for u in p.turnos where u.sale < t { proyectores[u.i] = nil }
                let c = p.pintar(t) { n, s in
                    if let f = fotos[n] { return f }
                    guard let v = videos[n] else { return nil }
                    if proyectores[n] == nil { proyectores[n] = Proyector(v) }
                    return proyectores[n]?.cuadro(en: s)
                }
                guard let pool = a.pixelBufferPool else { return false }
                var b: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &b)
                guard let b else { return false }
                do { try Cocina.unica.pintar(c, en: b, color: color) } catch {
                    NSLog("película: \(error)")
                    return false
                }
                return a.append(b, withPresentationTime: CMTime(value: CMTimeValue(k), timescale: CMTimeScale(ritmo)))
            }
            if !bien { NSLog("película: se cortó en \(k) \(String(describing: e.error))"); return false }
            if k % 6 == 0 { avance(Double(k) / Double(n)) }
        }
        i.markAsFinished()
        e.endSession(atSourceTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(ritmo)))
        await e.finishWriting()
        return e.status == .completed
    }
}

private extension Optional {
    func asyncMap<T>(_ f: (Wrapped) async -> T) async -> T? {
        guard let self else { return nil }
        return await f(self)
    }
}
