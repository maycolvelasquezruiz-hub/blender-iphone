import Photos
import UIKit

/// Las fotos y los videos del iPhone. Todo pasa por aquí: leer, ordenar, crear álbumes, guardar y borrar.
final class Biblioteca: NSObject, PHPhotoLibraryChangeObserver {
    static let unica = Biblioteca()
    static let cambio = Notification.Name("galeria.cambio")

    let imagenes = PHCachingImageManager()
    private var vigilando = false

    static var permiso: PHAuthorizationStatus { PHPhotoLibrary.authorizationStatus(for: .readWrite) }

    func vigilar() {
        guard !vigilando else { return }
        vigilando = true
        PHPhotoLibrary.shared().register(self)
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Biblioteca.cambio, object: changeInstance)
        }
    }

    // MARK: Cambios

    /// La persona tocó «No permitir» en la pregunta del iPhone: no es una falla.
    private(set) var dijoQueNo = false

    private func cambiar(_ que: @escaping () -> Void, _ fin: ((Bool) -> Void)?) {
        PHPhotoLibrary.shared().performChanges(que) { bien, falla in
            if let falla { NSLog("biblioteca: \(falla)") }
            DispatchQueue.main.async {
                self.dijoQueNo = (falla as? PHPhotosError)?.code == .userCancelled
                fin?(bien)
            }
        }
    }

    func favorito(_ fotos: [PHAsset], _ si: Bool, fin: ((Bool) -> Void)? = nil) {
        cambiar({
            for f in fotos where f.isFavorite != si { PHAssetChangeRequest(for: f).isFavorite = si }
        }, fin)
    }

    /// El iPhone muestra su propia pregunta antes de borrar y lo manda a "Eliminado".
    func borrar(_ fotos: [PHAsset], fin: ((Bool) -> Void)? = nil) {
        cambiar({ PHAssetChangeRequest.deleteAssets(fotos as NSArray) }, fin)
    }

    func crearAlbum(_ nombre: String, con fotos: [PHAsset] = [], fin: ((Bool) -> Void)? = nil) {
        cambiar({
            let a = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: nombre)
            if !fotos.isEmpty { a.addAssets(fotos as NSArray) }
        }, fin)
    }

    func agregar(_ fotos: [PHAsset], a album: PHAssetCollection, fin: ((Bool) -> Void)? = nil) {
        cambiar({ PHAssetCollectionChangeRequest(for: album)?.addAssets(fotos as NSArray) }, fin)
    }

    func quitar(_ fotos: [PHAsset], de album: PHAssetCollection, fin: ((Bool) -> Void)? = nil) {
        cambiar({ PHAssetCollectionChangeRequest(for: album)?.removeAssets(fotos as NSArray) }, fin)
    }

    func renombrar(_ album: PHAssetCollection, _ nombre: String, fin: ((Bool) -> Void)? = nil) {
        cambiar({ PHAssetCollectionChangeRequest(for: album)?.title = nombre }, fin)
    }

    func eliminar(_ album: PHAssetCollection, fin: ((Bool) -> Void)? = nil) {
        cambiar({ PHAssetCollectionChangeRequest.deleteAssetCollections([album] as NSArray) }, fin)
    }

    func guardarImagen(_ png: Data, nombre: String, fin: @escaping (Bool) -> Void) {
        cambiar({
            let o = PHAssetResourceCreationOptions()
            o.originalFilename = nombre
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: o)
        }, fin)
    }

    /// Una foto o un video editado, como copia: queda junto al original, con su misma fecha y lugar. Devuelve cuál es.
    func guardarCopia(_ archivo: URL, de a: PHAsset?, video: Bool = false, nombre: String? = nil, fin: @escaping (String?) -> Void) {
        var id: String?
        cambiar({
            let o = PHAssetResourceCreationOptions()
            o.originalFilename = nombre ?? archivo.lastPathComponent
            o.shouldMoveFile = true
            let r = PHAssetCreationRequest.forAsset()
            r.addResource(with: video ? .video : .photo, fileURL: archivo, options: o)
            // Un segundo después: así sale justo al lado.
            r.creationDate = a?.creationDate.map { $0.addingTimeInterval(1) } ?? Date()
            r.location = a?.location
            id = r.placeholderForCreatedAsset?.localIdentifier
        }) { bien in fin(bien ? id : nil) }
    }

    /// Cambia la foto por la editada. El iPhone guarda la original: siempre se puede volver.
    func reemplazar(_ a: PHAsset, con s: PHContentEditingOutput, fin: @escaping (Bool) -> Void) {
        cambiar({ PHAssetChangeRequest(for: a).contentEditingOutput = s }, fin)
    }

    func volverAlOriginal(_ a: PHAsset, fin: @escaping (Bool) -> Void) {
        cambiar({ PHAssetChangeRequest(for: a).revertAssetContentToOriginal() }, fin)
    }

    func guardarVideo(_ archivo: URL, nombre: String, fin: @escaping (Bool) -> Void) {
        cambiar({
            let o = PHAssetResourceCreationOptions()
            o.originalFilename = nombre
            o.shouldMoveFile = true
            PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: archivo, options: o)
        }, fin)
    }
}

/// De dónde salen las fotos de una pantalla: todo, un álbum, los videos, un mes…
struct Fuente {
    enum Clase {
        case todo
        case tipo(PHAssetMediaType)
        case subtipo(PHAssetMediaSubtype)
        case favoritos
        case fechas(Date, Date)
        case album(PHAssetCollection)
        case elegidas([String])
    }

    var titulo: String
    var clase: Clase
    /// Condición extra, por ejemplo "solo videos" dentro de un álbum.
    var filtro: NSPredicate?

    init(_ titulo: String, _ clase: Clase, filtro: NSPredicate? = nil) {
        self.titulo = titulo
        self.clase = clase
        self.filtro = filtro
    }

    static let todo = Fuente("Fotos", .todo)

    var album: PHAssetCollection? {
        if case .album(let a) = clase { return a }
        return nil
    }

    func opciones(limite: Int = 0) -> PHFetchOptions {
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        if limite > 0 { o.fetchLimit = limite }
        var p: [NSPredicate] = []
        switch clase {
        case .todo, .album, .elegidas: break
        case .tipo(let t): p.append(NSPredicate(format: "mediaType == %d", t.rawValue))
        case .subtipo(let s): p.append(NSPredicate(format: "(mediaSubtypes & %d) != 0", s.rawValue))
        case .favoritos: p.append(NSPredicate(format: "isFavorite == YES"))
        case .fechas(let a, let b): p.append(NSPredicate(format: "creationDate >= %@ AND creationDate < %@", a as NSDate, b as NSDate))
        }
        if let filtro { p.append(filtro) }
        if p.count == 1 { o.predicate = p[0] }
        if p.count > 1 { o.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: p) }
        return o
    }

    func buscar(limite: Int = 0) -> PHFetchResult<PHAsset> {
        let o = opciones(limite: limite)
        switch clase {
        case .album(let a): return PHAsset.fetchAssets(in: a, options: o)
        case .elegidas(let ids): return PHAsset.fetchAssets(withLocalIdentifiers: ids, options: o)
        default: return PHAsset.fetchAssets(with: o)
        }
    }
}

/// Un día (o un mes) con su lugar dentro de la lista.
struct Tramo {
    let fecha: Date
    let inicio: Int
    let cantidad: Int
}

/// La lista ya ordenada y separada por días y por meses.
struct Contenido {
    var fotos: PHFetchResult<PHAsset>
    var dias: [Tramo]
    var meses: [Tramo]
    /// Cuántos son videos. Falta el dato mientras solo se ha leído el comienzo.
    var videos: Int?

    static let vacio = Contenido(fotos: PHFetchResult<PHAsset>(), dias: [], meses: [], videos: nil)

    /// Con `tope` solo se leen las primeras, para mostrar algo al instante.
    static func separar(_ r: PHFetchResult<PHAsset>, tope: Int = .max) -> Contenido {
        let c = Calendar.current
        var dias: [Tramo] = [], meses: [Tramo] = []
        var iniDia = 0, iniMes = 0, videos = 0
        var dia: Date?, mes: Date?
        r.enumerateObjects { a, i, parar in
            if i >= tope {
                parar.pointee = true
                return
            }
            if a.mediaType == .video { videos += 1 }
            let f = a.creationDate ?? .distantPast
            if let d = dia, f < d {
                dias.append(Tramo(fecha: d, inicio: iniDia, cantidad: i - iniDia))
                iniDia = i
                dia = nil
            }
            if dia == nil { dia = f == .distantPast ? f : c.startOfDay(for: f) }
            if let m = mes, f < m {
                meses.append(Tramo(fecha: m, inicio: iniMes, cantidad: i - iniMes))
                iniMes = i
                mes = nil
            }
            if mes == nil { mes = f == .distantPast ? f : (c.dateInterval(of: .month, for: f)?.start ?? c.startOfDay(for: f)) }
        }
        let n = min(r.count, tope)
        if let d = dia, n > iniDia { dias.append(Tramo(fecha: d, inicio: iniDia, cantidad: n - iniDia)) }
        if let m = mes, n > iniMes { meses.append(Tramo(fecha: m, inicio: iniMes, cantidad: n - iniMes)) }
        return Contenido(fotos: r, dias: dias, meses: meses, videos: r.count > tope ? nil : videos)
    }
}
