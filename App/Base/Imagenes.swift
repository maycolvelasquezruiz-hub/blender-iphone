import AVFoundation
import SwiftUI

/// Trae miniaturas de internet, las achica y las recuerda.
actor Imagenes {
    static let uno = Imagenes()
    private let guardadas = NSCache<NSString, UIImage>()
    private var trayendo: [String: Task<UIImage?, Never>] = [:]
    private let red: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 120 << 20)
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.timeoutIntervalForRequest = 20
        c.httpMaximumConnectionsPerHost = 8
        return URLSession(configuration: c)
    }()

    func traer(_ direccion: String?, lado: CGFloat, cabeceras: [String: String]? = nil) async -> UIImage? {
        guard let direccion, let url = URL(string: direccion) else { return nil }
        let clave = "\(Int(lado)) \(direccion)"
        if let g = guardadas.object(forKey: clave as NSString) { return g }
        if let t = trayendo[clave] { return await t.value }
        let t = Task<UIImage?, Never> { [red] in
            var p = URLRequest(url: url)
            p.setValue(Navegador.comoSafari, forHTTPHeaderField: "User-Agent")
            for (k, v) in cabeceras ?? [:] { p.setValue(v, forHTTPHeaderField: k) }
            guard let (d, _) = try? await red.data(for: p) else { return nil }
            return Self.achicar(d, lado)
        }
        trayendo[clave] = t
        let r = await t.value
        trayendo[clave] = nil
        if let r { guardadas.setObject(r, forKey: clave as NSString) }
        return r
    }

    /// Lee la imagen ya reducida: una foto 4K entera ocuparía 30 MB de memoria.
    static func achicar(_ d: Data, _ lado: CGFloat) -> UIImage? {
        guard let f = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return achicar(f, lado)
    }
    static func achicar(_ f: CGImageSource, _ lado: CGFloat) -> UIImage? {
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: lado]
        return CGImageSourceCreateThumbnailAtIndex(f, 0, o as CFDictionary).map { UIImage(cgImage: $0) }
    }

    /// Miniatura de un archivo ya bajado.
    static func deArchivo(_ u: URL, video: Bool, lado: CGFloat = 480) async -> UIImage? {
        if video {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: u))
            g.appliesPreferredTrackTransform = true
            g.maximumSize = CGSize(width: lado, height: lado)
            for s in [0.4, 0.0] {
                if let r = try? await g.image(at: CMTime(seconds: s, preferredTimescale: 600)) { return UIImage(cgImage: r.image) }
            }
            return nil
        }
        guard let f = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        return achicar(f, lado)
    }
}

/// Imagen de internet que llena su espacio.
struct Miniatura: View {
    var direccion: String?
    var lado: CGFloat = 600
    var cabeceras: [String: String]?
    var alLlegar: ((UIImage) -> Void)?
    @State private var imagen: UIImage?
    @State private var fallo = false

    var body: some View {
        Color.hueco
            .overlay {
                if let imagen {
                    Image(uiImage: imagen).resizable().scaledToFill().transition(.opacity)
                } else if fallo {
                    Image(systemName: "photo").font(.title2).foregroundStyle(.tertiary)
                }
            }
            .clipped()
            .animation(.easeOut(duration: 0.2), value: imagen)
            .task(id: direccion) {
                fallo = false
                imagen = await Imagenes.uno.traer(direccion, lado: lado, cabeceras: cabeceras)
                fallo = imagen == nil
                if let imagen { alLlegar?(imagen) }
            }
    }
}
