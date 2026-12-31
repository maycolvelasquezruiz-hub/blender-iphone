import CoreImage
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

/// La foto que se está editando: la original completa, con su brillo HDR si lo tiene, y los pedazos que se borraron.
final class FotoEditable {
    let asset: PHAsset?
    let tam: CGSize
    private let sdr: CIImage
    private let hdr: CIImage?
    private let datos: [String: Any]
    let transparente: Bool
    /// Lo que se fue borrando, en orden. La receta dice cuántos valen.
    var parches: [Parche] = []

    /// Un pedazo de la foto que se volvió a pintar.
    struct Parche {
        let sdr: CIImage
        let hdr: CIImage?
    }

    init?(_ u: URL, asset: PHAsset?) {
        guard let f = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CIImage(contentsOf: u, options: [.applyOrientationProperty: true]) else { return nil }
        self.asset = asset
        let base = i.transformed(by: CGAffineTransform(translationX: -i.extent.minX, y: -i.extent.minY))
        sdr = base
        tam = base.extent.size
        datos = (CGImageSourceCopyPropertiesAtIndex(f, 0, nil) as? [String: Any]) ?? [:]
        transparente = (datos[kCGImagePropertyHasAlpha as String] as? Bool) ?? false
        var brillante: CIImage?
        if let h = CIImage(contentsOf: u, options: [.applyOrientationProperty: true, .expandToHDR: true]), h.contentHeadroom > 1.05, h.extent.size == i.extent.size {
            brillante = h.transformed(by: CGAffineTransform(translationX: -h.extent.minX, y: -h.extent.minY))
        }
        hdr = brillante
        guard tam.width >= 8, tam.height >= 8 else { return nil }
    }

    init(_ im: CGImage, asset: PHAsset?) {
        self.asset = asset
        sdr = CIImage(cgImage: im)
        hdr = nil
        tam = CGSize(width: im.width, height: im.height)
        datos = [:]
        transparente = false
    }

    var brilla: Bool { hdr != nil }

    /// La foto entera con lo que se borró hasta ese momento.
    func base(_ borrados: Int, hdr quiere: Bool) -> CIImage {
        var i = quiere ? (hdr ?? sdr) : sdr
        for p in parches.prefix(borrados) { i = ((quiere ? p.hdr : nil) ?? p.sdr).composited(over: i) }
        return i.cropped(to: CGRect(origin: .zero, size: tam))
    }

    // MARK: Terminar la foto

    enum Falla: Error { case noSePudo }

    /// Hace la foto final en su tamaño completo y la deja en un archivo.
    /// Con `tipos`, solo en alguno de esos formatos: al reemplazar una foto, el iPhone no acepta todos.
    func cocinar(_ r: Receta, estudio: Cocina.Estudio?, tipos: [UTType]? = nil, en u: (UTType) throws -> URL) throws -> (url: URL, tipo: UTType, tam: CGSize) {
        let c = Cocina.unica
        let vale: (UTType) -> Bool = { t in tipos?.contains { $0 == t } ?? true }
        let encima = Self.adornos(r, tam: tam)
        let normal = Self.armar(base(r.borrados, hdr: false), r, mapa: estudio?.mapa, entero: tam, encima: encima)
        var brillante: CIImage?
        if hdr != nil { brillante = Self.armar(base(r.borrados, hdr: true), r, mapa: estudio?.mapa, entero: tam, encima: encima) }

        var p = datos
        for k in [kCGImagePropertyMakerAppleDictionary, kCGImagePropertyOrientation, kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight, kCGImagePropertyDepth, kCGImagePropertyProfileName] { p[k as String] = nil }
        var tiff = p[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        tiff[kCGImagePropertyTIFFOrientation as String] = 1
        tiff[kCGImagePropertyTIFFSoftware as String] = "Galería"
        p[kCGImagePropertyTIFFDictionary as String] = tiff
        // Una foto normal no lleva canal transparente: pesaría más para nada.
        let opaca: (CIImage) -> CIImage = { self.transparente ? $0 : $0.settingAlphaOne(in: $0.extent) }
        let i = opaca(normal).settingProperties(p)
        #if DEBUG
        NSLog("editor: opaca \(normal.isOpaque) → \(opaca(normal).isOpaque) → \(i.isOpaque), transparente \(transparente)")
        #endif

        let espacio = Cocina.p3
        let calidad = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        if transparente, vale(.png) {
            guard let d = c.contexto.pngRepresentation(of: i, format: .RGBA8, colorSpace: espacio, options: [:]) else { throw Falla.noSePudo }
            return try dejar(d, .png, u, i)
        }
        var o: [CIImageRepresentationOption: Any] = [calidad: 0.94]
        if let brillante { o[.hdrImage] = opaca(brillante) }
        if vale(.heic), let d = c.contexto.heifRepresentation(of: i, format: transparente ? .RGBA8 : .RGBX8, colorSpace: espacio, options: o) { return try dejar(d, .heic, u, i) }
        o[calidad] = 0.96
        guard let d = c.contexto.jpegRepresentation(of: i, colorSpace: espacio, options: o) else { throw Falla.noSePudo }
        return try dejar(d, .jpeg, u, i)
    }

    private func dejar(_ d: Data, _ t: UTType, _ u: (UTType) throws -> URL, _ i: CIImage) throws -> (url: URL, tipo: UTType, tam: CGSize) {
        let a = try u(t)
        try d.write(to: a, options: .atomic)
        return (a, t, i.extent.size)
    }

    /// Color → espejo → dibujos y textos → giro y recorte.
    static func armar(_ i: CIImage, _ r: Receta, mapa: String?, entero: CGSize, encima: CIImage?) -> CIImage {
        var x = Cocina.unica.colorear(i, r, mapa: mapa, entero: entero)
        if r.espejo { x = x.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: x.extent.width, ty: 0)) }
        if let encima { x = encima.composited(over: x).cropped(to: x.extent) }
        return recortar(x, r.corte, entero: entero)
    }

    static func recortar(_ i: CIImage, _ c: Corte, entero: CGSize) -> CIImage {
        guard c.tam.width > 0, !c.esEntera(entero) else { return i }
        let k = i.extent.width / entero.width
        let w = max(1, (c.tam.width * k).rounded()), h = max(1, (c.tam.height * k).rounded())
        // En Core Image la altura crece hacia arriba.
        let cx = c.centro.x * k, cy = i.extent.height - c.centro.y * k
        var t = CGAffineTransform(translationX: w / 2, y: h / 2).rotated(by: c.angulo).translatedBy(x: -cx, y: -cy)
        if c.fino == 0 {   // sin inclinar no hace falta mezclar puntos vecinos: queda idéntica
            t.tx.round()
            t.ty.round()
        }
        return i.clampedToExtent().transformed(by: t).cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
    }

    /// Dibujos, textos, emojis y recortes en una sola lámina transparente del tamaño de la foto.
    static func adornos(_ r: Receta, tam: CGSize) -> CIImage? {
        guard !r.dibujo.strokes.isEmpty || !r.adornos.isEmpty else { return nil }
        let k = min(1, 4096 / max(tam.width, tam.height))
        let t = CGSize(width: (tam.width * k).rounded(), height: (tam.height * k).rounded())
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = false
        f.preferredRange = .extended
        let im = UIGraphicsImageRenderer(size: t, format: f).image { x in
            pintarAdornos(r, en: x.cgContext, tam: t)
        }
        guard let g = im.cgImage else { return nil }
        return Cocina.unica.escalar(CIImage(cgImage: g), a: tam)
    }

    /// El dibujo se hace en un lienzo de este ancho, sea cual sea el tamaño de la foto.
    static let anchoDibujo: CGFloat = 1000

    static func pintarAdornos(_ r: Receta, en x: CGContext, tam t: CGSize) {
        if !r.dibujo.strokes.isEmpty {
            let k = t.width / anchoDibujo
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                r.dibujo.image(from: CGRect(x: 0, y: 0, width: anchoDibujo, height: t.height / k), scale: k).draw(in: CGRect(origin: .zero, size: t))
            }
        }
        for a in r.adornos {
            let s = a.medida(ancho: a.ancho * t.width)
            x.saveGState()
            x.translateBy(x: a.centro.x * t.width, y: a.centro.y * t.height)
            x.rotate(by: a.giro)
            UIGraphicsPushContext(x)
            a.pintar(CGRect(x: -s.width / 2, y: -s.height / 2, width: s.width, height: s.height))
            UIGraphicsPopContext()
            x.restoreGState()
        }
    }
}

// MARK: - Textos, emojis y recortes

extension Letrero {
    /// El texto con su letra, para un cuerpo de letra dado.
    func atributos(_ cuerpo: CGFloat) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.alignment = lado
        p.lineBreakMode = .byWordWrapping
        var d: [NSAttributedString.Key: Any] = [.font: fuente(cuerpo), .paragraphStyle: p, .foregroundColor: color]
        if estilo == .fondo { d[.foregroundColor] = color.contraste }
        if estilo == .solo {
            let s = NSShadow()
            s.shadowColor = UIColor.black.withAlphaComponent(0.35)
            s.shadowBlurRadius = cuerpo * 0.12
            s.shadowOffset = CGSize(width: 0, height: cuerpo * 0.03)
            d[.shadow] = s
        }
        return d
    }

    /// Lo que mide con cuerpo 100, con su margen.
    var medida: CGSize {
        let t = (texto.isEmpty ? " " : texto) as NSString
        let r = t.boundingRect(with: CGSize(width: 1400, height: 6000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: atributos(100), context: nil)
        return CGSize(width: ceil(r.width) + 70, height: ceil(r.height) + 44)
    }

    func pintar(_ r: CGRect) {
        let m = medida, k = r.width / m.width
        let adentro = r.insetBy(dx: 35 * k, dy: 22 * k)
        if estilo == .fondo || estilo == .claro {
            (estilo == .fondo ? color : UIColor.black.withAlphaComponent(0.42)).setFill()
            UIBezierPath(roundedRect: r, cornerRadius: min(r.height / 2, 34 * k)).fill()
        }
        let t = texto as NSString, o: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        // Un poquito más ancho: así el redondeo no parte la última palabra.
        let caja = adentro.insetBy(dx: -4 * k, dy: 0)
        if estilo == .borde {
            var d = atributos(100 * k)
            d[.strokeColor] = color.contraste
            d[.strokeWidth] = 13
            t.draw(with: caja, options: o, attributes: d, context: nil)
        }
        t.draw(with: caja, options: o, attributes: atributos(100 * k), context: nil)
    }
}

extension UIColor {
    /// Negro o blanco: el que se lea mejor encima.
    var contraste: UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard getRed(&r, green: &g, blue: &b, alpha: &a) else { return .black }
        return r * 0.3 + g * 0.59 + b * 0.11 > 0.58 ? .black : .white
    }
}

extension Adorno {
    func medida(ancho: CGFloat) -> CGSize {
        switch que {
        case let .texto(l):
            let m = l.medida
            return CGSize(width: ancho, height: ancho * m.height / m.width)
        case .emoji: return CGSize(width: ancho, height: ancho)
        case let .recorte(i): return CGSize(width: ancho, height: ancho * i.size.height / max(1, i.size.width))
        }
    }

    func pintar(_ r: CGRect) {
        switch que {
        case let .texto(l): l.pintar(r)
        case let .emoji(e):
            let t = e as NSString
            let cuerpo = r.width * 0.84
            let d: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: cuerpo)]
            let m = t.size(withAttributes: d)
            t.draw(at: CGPoint(x: r.midX - m.width / 2, y: r.midY - m.height / 2), withAttributes: d)
        case let .recorte(i): i.draw(in: r)
        }
    }
}
