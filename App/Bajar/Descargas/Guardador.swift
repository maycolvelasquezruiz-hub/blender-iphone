import Photos
import UIKit

/// Pone lo bajado en Fotos, en el álbum de cada página.
enum Guardador {
    static var estado: PHAuthorizationStatus { PHPhotoLibrary.authorizationStatus(for: .readWrite) }
    static var puedeAlbumes: Bool { estado == .authorized }

    /// Con acceso completo se usan álbumes; si solo dejas agregar, va a la galería sin álbum.
    static func permiso() async -> Bool {
        var e = estado
        if e == .notDetermined { e = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
        if e == .authorized || e == .limited { return true }
        var s = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if s == .notDetermined { s = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
        return s == .authorized || s == .limited
    }

    static func guardar(_ archivos: [Archivo], album: String) async throws -> [String] {
        guard await permiso() else {
            throw Fallo(texto: "Falta el permiso para guardar en Fotos. Actívalo en Ajustes › Galería › Fotos.")
        }
        let conAlbum = puedeAlbumes && (UserDefaults.standard.object(forKey: "albumes") as? Bool ?? true)
        let destino = conAlbum ? try? await elAlbum(album) : nil
        var ids: [String] = []
        for a in archivos {
            let u = URL(filePath: a.ruta)
            if a.tipo == "viva", let m = a.movimiento {
                if let id = try? await comoViva(foto: u, movimiento: URL(filePath: m), en: destino) {
                    ids.append(id)
                    continue
                }
                // Si el iPhone no la acepta como Live Photo, van la foto y su videíto por separado.
                ids.append(try await uno(u, video: false, en: destino))
                ids.append(try await uno(URL(filePath: m), video: true, en: destino))
            } else {
                ids.append(try await uno(u, video: a.tipo == "video", en: destino))
            }
        }
        return ids
    }

    private static func comoViva(foto: URL, movimiento: URL, en album: PHAssetCollection?) async throws -> String {
        let v = try await FotoViva.armar(foto: foto, movimiento: movimiento)
        return try await crear(en: album) { r in
            r.addResource(with: .photo, fileURL: v.foto, options: nil)
            r.addResource(with: .pairedVideo, fileURL: v.video, options: nil)
        }
    }

    private static func uno(_ u: URL, video: Bool, en album: PHAssetCollection?) async throws -> String {
        do {
            return try await crear(en: album) { $0.addResource(with: video ? .video : .photo, fileURL: u, options: nil) }
        } catch where !video {
            // Formatos que Fotos no conoce (WebP, AVIF): se pasan a JPEG.
            guard let d = UIImage(contentsOfFile: u.path)?.jpegData(compressionQuality: 0.97) else { throw error }
            let j = u.deletingPathExtension().appendingPathExtension("nueva.jpg")
            try d.write(to: j)
            return try await crear(en: album) { $0.addResource(with: .photo, fileURL: j, options: nil) }
        }
    }

    private static func crear(en album: PHAssetCollection?, _ llenar: @escaping (PHAssetCreationRequest) -> Void) async throws -> String {
        var id = ""
        try await PHPhotoLibrary.shared().performChanges {
            let r = PHAssetCreationRequest.forAsset()
            llenar(r)
            // Con la fecha de hoy: si no, un video viejo se perdería entre las fotos de ese año.
            r.creationDate = Date()
            if let nueva = r.placeholderForCreatedAsset {
                id = nueva.localIdentifier
                if let album { PHAssetCollectionChangeRequest(for: album)?.addAssets([nueva] as NSArray) }
            }
        }
        return id
    }

    private static func elAlbum(_ nombre: String) async throws -> PHAssetCollection? {
        let o = PHFetchOptions()
        o.predicate = NSPredicate(format: "title = %@", nombre)
        if let a = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: o).firstObject { return a }
        var id = ""
        try await PHPhotoLibrary.shared().performChanges {
            id = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: nombre).placeholderForCreatedAssetCollection.localIdentifier
        }
        return PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
    }

    static func cosas(_ ids: [String]) -> [PHAsset] {
        guard estado == .authorized || estado == .limited, !ids.isEmpty else { return [] }
        var r: [String: PHAsset] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { a, _, _ in r[a.localIdentifier] = a }
        return ids.compactMap { r[$0] }
    }
}
