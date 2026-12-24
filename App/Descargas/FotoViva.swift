import AVFoundation
import Photos
import UIKit

/// Junta la foto y su movimiento para que el iPhone los guarde como una sola Live Photo.
enum FotoViva {
    static func armar(foto: URL, movimiento: URL) async throws -> (foto: URL, video: URL) {
        let identidad = UUID().uuidString
        let jpg = foto.deletingPathExtension().appendingPathExtension("viva.jpg")
        if foto.pathExtension == "jpg" {
            try? FileManager.default.removeItem(at: jpg)
            try FileManager.default.copyItem(at: foto, to: jpg)
        } else {
            guard let i = UIImage(contentsOfFile: foto.path), let d = i.jpegData(compressionQuality: 0.97) else { throw Fallo(texto: "La foto llegó dañada.") }
            try d.write(to: jpg)
        }
        _ = try await Motor.uno.pedir("viva", ["foto": jpg.path, "identidad": identidad], como: Nada.self)
        let mov = foto.deletingPathExtension().appendingPathExtension("viva.mov")
        try await pasar(movimiento, a: mov, identidad: identidad)
        return (jpg, mov)
    }

    /// Copia el video sin volver a comprimirlo y le agrega las dos marcas que pide Apple.
    private static func pasar(_ de: URL, a: URL, identidad: String) async throws {
        try? FileManager.default.removeItem(at: a)
        let obra = AVURLAsset(url: de)
        guard let pista = try await obra.loadTracks(withMediaType: .video).first else { throw Fallo(texto: "El movimiento llegó vacío.") }
        let (formatos, giro, dura) = try await (pista.load(.formatDescriptions), pista.load(.preferredTransform), obra.load(.duration))
        let lee = try AVAssetReader(asset: obra)
        let sale = AVAssetReaderTrackOutput(track: pista, outputSettings: nil)
        sale.alwaysCopiesSampleData = false
        lee.add(sale)

        let escribe = try AVAssetWriter(outputURL: a, fileType: .mov)
        let id = AVMutableMetadataItem()
        id.keySpace = .quickTimeMetadata
        id.key = "com.apple.quicktime.content.identifier" as NSString
        id.value = identidad as NSString
        id.dataType = kCMMetadataBaseDataType_UTF8 as String
        escribe.metadata = [id]
        let entra = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: formatos.first)
        entra.transform = giro
        entra.expectsMediaDataInRealTime = false
        escribe.add(entra)

        let clave = "com.apple.quicktime.still-image-time"
        var desc: CMFormatDescription?
        CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: kCFAllocatorDefault, metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [[
                kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: "mdta/" + clave,
                kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: kCMMetadataBaseDataType_SInt8 as String,
            ]] as CFArray, formatDescriptionOut: &desc)
        let marca = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: desc)
        let pegar = AVAssetWriterInputMetadataAdaptor(assetWriterInput: marca)
        escribe.add(marca)

        guard lee.startReading(), escribe.startWriting() else { throw escribe.error ?? lee.error ?? Fallo(texto: "No pude armar la Live Photo.") }
        escribe.startSession(atSourceTime: .zero)
        let quieta = AVMutableMetadataItem()
        quieta.keySpace = .quickTimeMetadata
        quieta.key = clave as NSString
        quieta.value = 0 as NSNumber
        quieta.dataType = kCMMetadataBaseDataType_SInt8 as String
        let medio = CMTime(seconds: max(0, dura.seconds * 0.5), preferredTimescale: 600)
        pegar.append(AVTimedMetadataGroup(items: [quieta], timeRange: CMTimeRange(start: medio, duration: CMTime(value: 1, timescale: 600))))
        marca.markAsFinished()

        while let m = sale.copyNextSampleBuffer() {
            while !entra.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            if !entra.append(m) { break }
        }
        entra.markAsFinished()
        await escribe.finishWriting()
        if escribe.status != .completed || lee.status == .failed { throw escribe.error ?? lee.error ?? Fallo(texto: "No pude armar la Live Photo.") }
    }
}
