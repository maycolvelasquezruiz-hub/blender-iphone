import AVFoundation
import CoreImage
import ImageIO
import Photos
import UIKit

/// Saca una foto de un cuadro del video: en la resolución real del video y con la mejor calidad.
enum Captura {
    struct Foto {
        let datos: Data
        let nombre: String
        let ancho: Int
        let alto: Int
    }

    /// Usa siempre el video original, aunque en pantalla se esté viendo una copia más liviana.
    static func hacer(_ a: PHAsset, en t: CMTime, listo: @escaping (Foto?) -> Void) {
        let o = PHVideoRequestOptions()
        o.deliveryMode = .highQualityFormat
        o.version = .current
        o.isNetworkAccessAllowed = true
        Biblioteca.unica.imagenes.requestAVAsset(forVideo: a, options: o) { v, _, _ in
            guard let v else { return DispatchQueue.main.async { listo(nil) } }
            Task.detached(priority: .userInitiated) {
                let f = await foto(v, en: t)
                await MainActor.run { listo(f) }
            }
        }
    }

    static func foto(_ video: AVAsset, en t: CMTime) async -> Foto? {
        guard let normal = await cuadro(video, t, vivo: false) else { return nil }
        let calidad = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        var opciones: [CIImageRepresentationOption: Any] = [calidad: 1.0]
        // Si el video es HDR, la foto guarda también ese brillo: en la galería se ve igual que el video.
        let pista = try? await video.loadTracks(withMediaType: .video).first
        if let f = (try? await pista?.load(.formatDescriptions))?.first, GuardarLento.esHDR(f), let brillante = await cuadro(video, t, vivo: true) {
            opciones[.hdrImage] = CIImage(cgImage: brillante)
        }
        let dibujo = CIContext(options: [.cacheIntermediates: false])
        let color = normal.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        if let d = dibujo.heifRepresentation(of: CIImage(cgImage: normal), format: .RGBA8, colorSpace: color, options: opciones) {
            return Foto(datos: d, nombre: "Captura.heic", ancho: normal.width, alto: normal.height)
        }
        guard let d = UIImage(cgImage: normal).jpegData(compressionQuality: 1) else { return nil }
        return Foto(datos: d, nombre: "Captura.jpg", ancho: normal.width, alto: normal.height)
    }

    /// El cuadro exacto, sin achicarlo.
    private static func cuadro(_ video: AVAsset, _ t: CMTime, vivo: Bool) async -> CGImage? {
        let g = AVAssetImageGenerator(asset: video)
        g.appliesPreferredTrackTransform = true
        g.requestedTimeToleranceBefore = .zero
        g.requestedTimeToleranceAfter = .zero
        g.dynamicRangePolicy = vivo ? .matchSource : .forceSDR
        if let r = try? await g.image(at: t) { return r.image }
        // Justo en el último instante no hay cuadro: sirve el anterior.
        g.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 2)
        return try? await g.image(at: t).image
    }
}
