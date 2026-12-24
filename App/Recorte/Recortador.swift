import CoreImage
import UIKit
import Vision

/// Lo que se recortó: la imagen sin fondo y el lugar que ocupaba en la foto.
struct Recorte {
    let imagen: CGImage
    /// De 0 a 1 dentro de la foto, contando desde arriba a la izquierda.
    let caja: CGRect
}

/// Lee una máscara sin importar en qué formato la entregue el iPhone.
private struct Lector {
    let w: Int
    let h: Int
    private let fila: Int
    private let base: UnsafeRawPointer
    private let formato: OSType
    /// Lo que vale un punto totalmente marcado.
    var lleno: Float { formato == kCVPixelFormatType_OneComponent8 ? 255 : 1 }

    /// La máscara tiene que estar bloqueada para leer.
    init?(_ m: CVPixelBuffer) {
        guard let b = CVPixelBufferGetBaseAddress(m) else { return nil }
        formato = CVPixelBufferGetPixelFormatType(m)
        guard [kCVPixelFormatType_OneComponent8, kCVPixelFormatType_OneComponent16Half, kCVPixelFormatType_OneComponent32Float].contains(formato) else { return nil }
        base = UnsafeRawPointer(b)
        w = CVPixelBufferGetWidth(m)
        h = CVPixelBufferGetHeight(m)
        fila = CVPixelBufferGetBytesPerRow(m)
    }

    func valor(_ x: Int, _ y: Int) -> Float {
        let l = base + y * fila
        switch formato {
        case kCVPixelFormatType_OneComponent8: return Float(l.load(fromByteOffset: x, as: UInt8.self))
        case kCVPixelFormatType_OneComponent16Half: return Float(l.load(fromByteOffset: x * 2, as: Float16.self))
        default: return l.load(fromByteOffset: x * 4, as: Float.self)
        }
    }
}

/// Encuentra a la persona, animal u objeto que está debajo del dedo y lo separa del fondo.
/// Usa el motor de recorte del propio iPhone: no necesita internet.
final class Recortador {
    static let unico = Recortador()
    static let dibujo = CIContext(options: [.cacheIntermediates: false])

    private let cola = DispatchQueue(label: "galeria.recorte", qos: .userInitiated)

    private final class Analisis {
        let id: String
        let imagen: CGImage
        let manejador: VNImageRequestHandler
        var cosas: VNInstanceMaskObservation?
        var personas: VNInstanceMaskObservation?
        var buscoPersonas = false
        /// Lo que ya se recortó de esta foto.
        var hechos: [String: Recorte] = [:]

        init(id: String, imagen: CGImage) {
            self.id = id
            self.imagen = imagen
            manejador = VNImageRequestHandler(cgImage: imagen, orientation: .up)
        }
    }
    private var ultimo: Analisis?
    /// Si el iPhone no pudo analizar la foto, aquí queda el motivo.
    private(set) var falla: String?

    /// Mira la foto de antemano para que el recorte salga al instante.
    func preparar(_ id: String, _ imagen: CGImage) {
        cola.async { _ = self.analizar(id, imagen) }
    }

    /// Apenas el dedo toca la foto se va recortando, para que al mantener presionado ya esté listo.
    func adelantar(_ id: String, _ imagen: CGImage, en punto: CGPoint) {
        #if !targetEnvironment(simulator)
        cola.async { _ = self.hacer(id, imagen, punto) }
        #endif
    }

    func recortar(_ id: String, _ imagen: CGImage, en punto: CGPoint, listo: @escaping (Recorte?) -> Void) {
        cola.async {
            let r = self.hacer(id, imagen, punto)
            DispatchQueue.main.async { listo(r) }
        }
    }

    private func analizar(_ id: String, _ imagen: CGImage) -> Analisis {
        if let u = ultimo, u.id == id, u.imagen.width == imagen.width { return u }
        let a = Analisis(id: id, imagen: imagen)
        #if !targetEnvironment(simulator)
        let p = VNGenerateForegroundInstanceMaskRequest()
        do {
            try a.manejador.perform([p])
            falla = nil
        } catch {
            falla = "\((error as NSError).domain) \((error as NSError).code)"
        }
        a.cosas = p.results?.first
        #endif
        ultimo = a
        return a
    }

    private func hacer(_ id: String, _ imagen: CGImage, _ punto: CGPoint) -> Recorte? {
        #if targetEnvironment(simulator)
        // El iPhone simulado no trae el motor de recorte: aquí solo se prueban los gestos con un óvalo.
        guard let m = Recortador.ovalo(imagen.width, imagen.height, punto) else { return nil }
        return Recortador.componer(imagen, m)
        #else
        let a = analizar(id, imagen)
        if let o = a.cosas, let n = Recortador.etiqueta(o.instanceMask, punto) {
            if let r = a.hechos["cosa\(n)"] { return r }
            if let m = try? o.generateScaledMaskForImage(forInstances: IndexSet(integer: n), from: a.manejador), let r = Recortador.componer(imagen, m) {
                a.hechos["cosa\(n)"] = r
                return r
            }
        }
        // Segundo intento: buscar personas una por una.
        if !a.buscoPersonas {
            a.buscoPersonas = true
            let p = VNGeneratePersonInstanceMaskRequest()
            try? a.manejador.perform([p])
            a.personas = p.results?.first
        }
        if let o = a.personas, let n = Recortador.etiqueta(o.instanceMask, punto) {
            if let r = a.hechos["persona\(n)"] { return r }
            if let m = try? o.generateScaledMaskForImage(forInstances: IndexSet(integer: n), from: a.manejador), let r = Recortador.componer(imagen, m) {
                a.hechos["persona\(n)"] = r
                return r
            }
        }
        return nil
        #endif
    }

    /// Qué cosa hay en ese punto (o muy cerca, por si el dedo cayó en el borde).
    private static func etiqueta(_ m: CVPixelBuffer, _ p: CGPoint) -> Int? {
        CVPixelBufferLockBaseAddress(m, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(m, .readOnly) }
        guard let l = Lector(m), l.w > 0, l.h > 0 else { return nil }
        let w = l.w, h = l.h
        let cx = min(max(Int(p.x * CGFloat(w)), 0), w - 1), cy = min(max(Int(p.y * CGFloat(h)), 0), h - 1)
        func v(_ x: Int, _ y: Int) -> Int { x >= 0 && y >= 0 && x < w && y < h ? Int(l.valor(x, y).rounded()) : 0 }
        if v(cx, cy) > 0 { return v(cx, cy) }
        for r in 1...max(2, max(w, h) * 4 / 100) {
            for k in -r...r {
                for n in [v(cx + k, cy - r), v(cx + k, cy + r), v(cx - r, cy + k), v(cx + r, cy + k)] where n > 0 { return n }
            }
        }
        return nil
    }

    /// Junta la foto con la máscara y la ajusta a su caja.
    static func componer(_ foto: CGImage, _ m: CVPixelBuffer) -> Recorte? {
        let w = CVPixelBufferGetWidth(m), h = CVPixelBufferGetHeight(m)
        var x0 = w, x1 = -1, y0 = h, y1 = -1
        CVPixelBufferLockBaseAddress(m, .readOnly)
        if let l = Lector(m) {
            let paso = max(1, max(w, h) / 900), corte = l.lleno * 0.25
            for y in stride(from: 0, to: h, by: paso) {
                for x in stride(from: 0, to: w, by: paso) where l.valor(x, y) > corte {
                    x0 = min(x0, x); x1 = max(x1, x)
                    y0 = min(y0, y); y1 = max(y1, y)
                }
            }
        } else {
            // Formato desconocido: se usa la foto completa, sin ajustar la caja.
            (x0, y0, x1, y1) = (0, 0, w - 1, h - 1)
        }
        CVPixelBufferUnlockBaseAddress(m, .readOnly)
        guard x1 - x0 > 6, y1 - y0 > 6 else { return nil }
        let aire = max(4, max(w, h) / 250)
        x0 = max(0, x0 - aire); y0 = max(0, y0 - aire)
        x1 = min(w - 1, x1 + aire); y1 = min(h - 1, y1 + aire)

        let W = CGFloat(foto.width), H = CGFloat(foto.height)
        let kx = W / CGFloat(w), ky = H / CGFloat(h)
        let marco = CGRect(x: CGFloat(x0) * kx, y: CGFloat(y0) * ky, width: CGFloat(x1 - x0 + 1) * kx, height: CGFloat(y1 - y0 + 1) * ky)
            .integral.intersection(CGRect(x: 0, y: 0, width: W, height: H))

        let base = CIImage(cgImage: foto)
        // El borde se cierra un poco para que no quede rastro del fondo.
        let mascara = CIImage(cvPixelBuffer: m, options: [.colorSpace: NSNull()])
            .transformed(by: CGAffineTransform(scaleX: kx, y: ky))
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1.35, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 1.35, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: 1.35, y: 0, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: -0.22, y: -0.22, z: -0.22, w: 0),
            ])
            .applyingFilter("CIColorClamp")
        let junto = base.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: CIImage.empty(),
            kCIInputMaskImageKey: mascara,
        ])
        let ci = CGRect(x: marco.minX, y: H - marco.maxY, width: marco.width, height: marco.height)
        let color = foto.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let sale = dibujo.createCGImage(junto.cropped(to: ci), from: ci, format: .RGBA8, colorSpace: color) else { return nil }
        return Recorte(imagen: sale, caja: CGRect(x: marco.minX / W, y: marco.minY / H, width: marco.width / W, height: marco.height / H))
    }

    private static func ovalo(_ w: Int, _ h: Int, _ p: CGPoint) -> CVPixelBuffer? {
        var m: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_OneComponent32Float, [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &m)
        guard let m else { return nil }
        CVPixelBufferLockBaseAddress(m, [])
        defer { CVPixelBufferUnlockBaseAddress(m, []) }
        guard let b = CVPixelBufferGetBaseAddress(m)?.assumingMemoryBound(to: Float.self) else { return nil }
        let fila = CVPixelBufferGetBytesPerRow(m) / 4
        let cx = Float(p.x) * Float(w), cy = Float(p.y) * Float(h), rx = Float(w) * 0.27, ry = Float(min(w, h)) * 0.3
        for y in 0..<h {
            for x in 0..<w {
                let dx = (Float(x) - cx) / rx, dy = (Float(y) - cy) / ry
                let ang = atan2(dy, dx)
                let r = (dx * dx + dy * dy).squareRoot() * (1 + 0.07 * sin(ang * 7))
                b[y * fila + x] = min(max((1 - r) * 60 + 0.5, 0), 1)
            }
        }
        return m
    }

    // MARK: Borde de luz y sticker

    private static func blanco(_ c: CIImage) -> CIImage {
        c.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: 1, y: 1, z: 1, w: 0),
        ])
    }

    /// Un filo fino y un brillo suave alrededor del recorte. `margen` va en píxeles.
    static func borde(_ r: CGImage, tam: CGSize, margen: CGFloat, filo: CGFloat, brillo: CGFloat) -> (filo: CGImage, brillo: CGImage)? {
        let k = CGAffineTransform(scaleX: tam.width / CGFloat(r.width), y: tam.height / CGFloat(r.height))
        let b = blanco(CIImage(cgImage: r).transformed(by: k))
        let area = CGRect(origin: .zero, size: tam).insetBy(dx: -margen, dy: -margen).integral
        let gordo = b.applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: filo])
        let linea = gordo.applyingGaussianBlur(sigma: 0.9).applyingFilter("CISourceOutCompositing", parameters: [kCIInputBackgroundImageKey: b])
        let halo = gordo.applyingGaussianBlur(sigma: brillo).applyingFilter("CISourceOutCompositing", parameters: [kCIInputBackgroundImageKey: b])
        guard let x = dibujo.createCGImage(linea.cropped(to: area), from: area), let y = dibujo.createCGImage(halo.cropped(to: area), from: area) else { return nil }
        return (x, y)
    }

    /// El recorte con borde blanco, como una calcomanía.
    static func sticker(_ r: CGImage) -> CGImage? {
        let lado: CGFloat = 1024
        let k = min(1, lado / CGFloat(max(r.width, r.height)))
        let c = CIImage(cgImage: r).transformed(by: CGAffineTransform(scaleX: k, y: k))
        let grosor = max(c.extent.width, c.extent.height) * 0.018
        let fondo = blanco(c).applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: grosor]).applyingGaussianBlur(sigma: 1.2)
        let area = c.extent.insetBy(dx: -grosor * 1.6, dy: -grosor * 1.6).integral
        return dibujo.createCGImage(c.composited(over: fondo).cropped(to: area), from: area)
    }

    static func png(_ c: CGImage) -> Data? { UIImage(cgImage: c).pngData() }
}

extension UIImage {
    /// La imagen con la orientación ya aplicada.
    func derecha() -> CGImage? {
        if imageOrientation == .up, let c = cgImage { return c }
        let f = UIGraphicsImageRendererFormat()
        f.scale = scale
        f.preferredRange = .automatic
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in self.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }
}
