import CoreImage
import CoreML
import UIKit

/// Lo que se marcó para borrar: una lámina en blanco y negro con la forma de la foto.
final class Marca {
    let ancho: Int
    let alto: Int
    let lienzo: CGContext

    init(_ foto: CGSize) {
        let k = min(1, 1280 / max(foto.width, foto.height))
        ancho = max(8, Int(foto.width * k))
        alto = max(8, Int(foto.height * k))
        lienzo = CGContext(data: nil, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: ancho, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        // El dedo cuenta desde arriba; el lienzo, desde abajo.
        lienzo.translateBy(x: 0, y: CGFloat(alto))
        lienzo.scaleBy(x: CGFloat(ancho), y: -CGFloat(alto))
        lienzo.setLineCap(.round)
        lienzo.setLineJoin(.round)
        vaciar()
    }

    func vaciar() {
        lienzo.setFillColor(gray: 0, alpha: 1)
        lienzo.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    var imagen: CGImage? { lienzo.makeImage() }

    /// Los lugares van de 0 a 1. El grosor, en partes del ancho.
    func trazo(_ p: [CGPoint], grosor: CGFloat, quitar: Bool = false) {
        guard let a = p.first else { return }
        lienzo.saveGState()
        // Se dibuja en puntos de verdad para que el pincel sea redondo.
        lienzo.scaleBy(x: 1 / CGFloat(ancho), y: 1 / CGFloat(alto))
        func q(_ c: CGPoint) -> CGPoint { CGPoint(x: c.x * CGFloat(ancho), y: c.y * CGFloat(alto)) }
        lienzo.setStrokeColor(gray: quitar ? 0 : 1, alpha: 1)
        lienzo.setLineWidth(max(2, grosor * CGFloat(ancho)))
        lienzo.move(to: q(a))
        if p.count == 1 { lienzo.addLine(to: CGPoint(x: q(a).x + 0.1, y: q(a).y)) }
        for c in p.dropFirst() { lienzo.addLine(to: q(c)) }
        lienzo.strokePath()
        lienzo.restoreGState()
    }

    func lazo(_ p: [CGPoint]) {
        guard p.count > 2 else { return }
        lienzo.setFillColor(gray: 1, alpha: 1)
        lienzo.addLines(between: p)
        lienzo.closePath()
        lienzo.fillPath()
    }

    /// Marca la silueta de un recorte.
    func silueta(_ r: Recorte) {
        lienzo.saveGState()
        lienzo.translateBy(x: r.caja.minX, y: r.caja.maxY)
        lienzo.scaleBy(x: r.caja.width, y: -r.caja.height)
        let c = CGRect(x: 0, y: 0, width: 1, height: 1)
        lienzo.clip(to: c, mask: r.imagen.soloSilueta ?? r.imagen)
        lienzo.setFillColor(gray: 1, alpha: 1)
        lienzo.fill(c)
        lienzo.restoreGState()
    }

    /// Dónde empieza y termina lo marcado, de 0 a 1. Nada, si no hay nada.
    var caja: CGRect? {
        guard let d = lienzo.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let f = lienzo.bytesPerRow
        var x0 = ancho, x1 = -1, y0 = alto, y1 = -1
        for y in 0..<alto {
            let l = d + y * f
            for x in 0..<ancho where l[x] > 90 {
                if x < x0 { x0 = x }
                if x > x1 { x1 = x }
                if y < y0 { y0 = y }
                y1 = y
            }
        }
        guard x1 >= x0, y1 >= y0 else { return nil }
        return CGRect(x: CGFloat(x0) / CGFloat(ancho), y: CGFloat(y0) / CGFloat(alto), width: CGFloat(x1 - x0 + 1) / CGFloat(ancho), height: CGFloat(y1 - y0 + 1) / CGFloat(alto))
    }

    var copia: Marca {
        let m = Marca(CGSize(width: ancho, height: alto))
        if let a = lienzo.data, let b = m.lienzo.data { memcpy(b, a, lienzo.bytesPerRow * alto) }
        return m
    }
}

private extension CGImage {
    /// Solo la transparencia, como imagen gris: blanco donde hay algo.
    var soloSilueta: CGImage? {
        guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return nil }
        c.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let d = c.data, let p = CGDataProvider(data: Data(bytes: d, count: c.bytesPerRow * height) as CFData) else { return nil }
        // Los mismos bytes, leídos como gris.
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: c.bytesPerRow, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// Quita objetos de la foto y pinta lo que habría detrás. Todo dentro del iPhone.
final class Borrador {
    static let unico = Borrador()
    private let cola = DispatchQueue(label: "editor.borrador", qos: .userInitiated)
    private var modelo: MLModel?
    private let lado = 512

    /// Lo deja listo mientras la persona marca: así el primer borrado no espera.
    func preparar() { cola.async { _ = try? self.abrir() } }

    private func abrir() throws -> MLModel {
        if let modelo { return modelo }
        guard let u = Bundle.main.url(forResource: "Borrador", withExtension: "mlmodelc") else { throw FotoEditable.Falla.noSePudo }
        let c = MLModelConfiguration()
        #if targetEnvironment(simulator)
        c.computeUnits = .cpuOnly
        #else
        c.computeUnits = UserDefaults.standard.bool(forKey: "borradorSeguro") ? .cpuOnly : .all
        #endif
        let m = try MLModel(contentsOf: u, configuration: c)
        modelo = m
        return m
    }

    /// Borra lo marcado. Devuelve el pedazo nuevo, del tamaño de la foto real.
    func borrar(_ marca: Marca, de foto: FotoEditable, borrados: Int, espejo: Bool, listo: @escaping (FotoEditable.Parche?) -> Void) {
        cola.async {
            let t = Date()
            let p = autoreleasepool { try? self.hacer(marca, foto, borrados, espejo) }
            NSLog("borrador: \(p == nil ? "no pudo" : "listo") en \(String(format: "%.2f", Date().timeIntervalSince(t))) s")
            DispatchQueue.main.async { listo(p) }
        }
    }

    private func hacer(_ marca: Marca, _ foto: FotoEditable, _ borrados: Int, _ espejo: Bool) throws -> FotoEditable.Parche? {
        guard let c = marca.caja, let mascara = marca.imagen else { return nil }
        var modelo = try abrir()
        let W = foto.tam.width, H = foto.tam.height
        // Lo marcado se ve en la foto ya volteada: se devuelve al derecho.
        var caja = CGRect(x: c.minX * W, y: c.minY * H, width: c.width * W, height: c.height * H)
        if espejo { caja.origin.x = W - caja.maxX }

        // Un cuadrado con lo marcado y bastante de lo que lo rodea.
        let mayor = max(caja.width, caja.height)
        var q = max(mayor * 1.9, 512).rounded()
        q = max(min(q, min(W, H)), (mayor + 40).rounded())
        let x = q >= W ? ((W - q) / 2).rounded() : min(max(caja.midX - q / 2, 0), W - q).rounded()
        let y = q >= H ? ((H - q) / 2).rounded() : min(max(caja.midY - q / 2, 0), H - q).rounded()
        let zona = CGRect(x: x, y: H - y - q, width: q, height: q)   // en Core Image la altura crece hacia arriba
        let t = Int(min(q, 2048)), n = lado
        let k = Cocina.unica
        let color = Cocina.p3

        func sacar(_ i: CIImage, _ a: Int) -> CIImage {
            k.escalar(i.clampedToExtent().cropped(to: zona).transformed(by: CGAffineTransform(translationX: -zona.minX, y: -zona.minY)), a: CGSize(width: a, height: a))
        }
        let base = foto.base(borrados, hdr: false)

        // La foto y la marca, en chico, para el modelo.
        guard let entra = buffer(n, kCVPixelFormatType_32BGRA), let hueco = buffer(n, kCVPixelFormatType_OneComponent8) else { return nil }
        try k.pintar(sacar(base, n), en: entra, color: color)
        var m = CIImage(cgImage: mascara, options: [.colorSpace: NSNull()])
        if espejo { m = m.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: m.extent.width, ty: 0)) }
        m = m.transformed(by: CGAffineTransform(scaleX: W / m.extent.width, y: H / m.extent.height))
        let mz = m.cropped(to: zona).transformed(by: CGAffineTransform(translationX: -zona.minX, y: -zona.minY)).transformed(by: CGAffineTransform(scaleX: CGFloat(n) / q, y: CGFloat(n) / q))
        // Se agranda un poquito: el borde de las cosas siempre deja una sombra.
        let gorda = mz.applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: 4.0]).composited(over: CIImage(color: .black)).cropped(to: CGRect(x: 0, y: 0, width: n, height: n))
        try k.pintar(gorda, en: hueco, color: nil)
        umbral(hueco)

        guard let queda = buffer(n, kCVPixelFormatType_OneComponent8) else { return nil }
        invertir(hueco, en: queda)
        let datos = try MLDictionaryFeatureProvider(dictionary: ["imagen": MLFeatureValue(pixelBuffer: entra), "mascara": MLFeatureValue(pixelBuffer: queda)])
        var r = try? modelo.prediction(from: datos)
        let antes = compacto(entra, 4), donde = compacto(hueco, 1)
        // El modelo también repinta lo que no se marcó: si eso no se parece a la foto, el procesador rápido se equivocó y se hace por el camino seguro.
        if !UserDefaults.standard.bool(forKey: "borradorSeguro"), r?.featureValue(for: "relleno")?.imageBufferValue.map({ desvio(compacto($0, 4), antes, donde) > 0.24 }) ?? true {
            NSLog("borrador: paso al camino seguro")
            UserDefaults.standard.set(true, forKey: "borradorSeguro")
            self.modelo = nil
            modelo = try abrir()
            r = try modelo.prediction(from: datos)
        }
        guard let sale = r?.featureValue(for: "relleno")?.imageBufferValue else { return nil }

        // Y ahora en grande, con textura de verdad.
        var grande = [Float](repeating: 0, count: t * t * 4)
        try k.medir(sacar(base, t), &grande, ancho: t, alto: t, color: color)
        var brillo: [Float] = []
        let lb = 96
        if foto.brilla { brillo = try medirBrillo(sacar(base, lb), sacar(foto.base(borrados, hdr: true), lb), hueco, lb) }

        var nuevo = [Float](repeating: 0, count: t * t * 4)
        var nuevoHdr = [Float](repeating: 0, count: foto.brilla ? t * t * 4 : 0)
        let hecho = compacto(sale, 4)
        let bien: Int32 = hecho.withUnsafeBufferPointer { h in
            antes.withUnsafeBufferPointer { a in
                donde.withUnsafeBufferPointer { d in
                    grande.withUnsafeBufferPointer { g in
                        brillo.withUnsafeBufferPointer { b in
                            nuevo.withUnsafeMutableBufferPointer { s in
                                nuevoHdr.withUnsafeMutableBufferPointer { sh in
                                    var p = Relleno(n: Int32(n), hecho: h.baseAddress, antes: a.baseAddress, hueco: d.baseAddress, t: Int32(t), grande: g.baseAddress, m: Int32(foto.brilla ? lb : 0),
                                                    brillo: b.baseAddress, textura: 1, sale: s.baseAddress, saleHdr: foto.brilla ? sh.baseAddress : nil)
                                    return rellenar(&p)
                                }
                            }
                        }
                    }
                }
            }
        }
        guard bien == 1 else { return nil }
        func armar(_ d: [Float], _ e: CGColorSpace) -> CIImage? {
            let i = CIImage(bitmapData: d.withUnsafeBufferPointer { Data(buffer: $0) }, bytesPerRow: t * 16, size: CGSize(width: t, height: t), format: .RGBAf, colorSpace: e)
            // Queda en memoria a media precisión: ocupa la mitad.
            guard let b = k.fijar(i, ancho: t, alto: t) else { return nil }
            let g = CGFloat(t) == q ? b : b.transformed(by: CGAffineTransform(scaleX: q / CGFloat(t), y: q / CGFloat(t)))
            return g.transformed(by: CGAffineTransform(translationX: zona.minX, y: zona.minY))
        }
        guard let s = armar(nuevo, color) else { return nil }
        return FotoEditable.Parche(sdr: s, hdr: foto.brilla ? armar(nuevoHdr, Cocina.espacio) : nil)
    }

    // MARK: Piezas

    private func buffer(_ n: Int, _ f: OSType) -> CVPixelBuffer? {
        var b: CVPixelBuffer?
        CVPixelBufferCreate(nil, n, n, f, [kCVPixelBufferIOSurfacePropertiesKey: [String: Any](), kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &b)
        return b
    }

    private func compacto(_ b: CVPixelBuffer, _ canales: Int) -> [UInt8] {
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b), f = CVPixelBufferGetBytesPerRow(b)
        var r = [UInt8](repeating: 0, count: w * h * canales)
        guard let p = CVPixelBufferGetBaseAddress(b) else { return r }
        r.withUnsafeMutableBytes { d in for y in 0..<h { memcpy(d.baseAddress! + y * w * canales, p + y * f, w * canales) } }
        return r
    }

    /// Qué tan distinto quedó lo que no estaba marcado, de 0 a 1.
    private func desvio(_ a: [UInt8], _ b: [UInt8], _ hueco: [UInt8]) -> Double {
        var s = 0, n = 0
        for i in hueco.indices where hueco[i] == 0 {
            for c in 0..<3 { s += abs(Int(a[i * 4 + c]) - Int(b[i * 4 + c])) }
            n += 3
        }
        return n == 0 ? 0 : Double(s) / Double(n) / 255
    }

    private func umbral(_ b: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(b, [])
        defer { CVPixelBufferUnlockBaseAddress(b, []) }
        guard let p = CVPixelBufferGetBaseAddress(b)?.assumingMemoryBound(to: UInt8.self) else { return }
        let f = CVPixelBufferGetBytesPerRow(b)
        for y in 0..<lado { for x in 0..<lado { p[y * f + x] = p[y * f + x] > 60 ? 255 : 0 } }
    }

    private func invertir(_ a: CVPixelBuffer, en b: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(a, .readOnly)
        CVPixelBufferLockBaseAddress(b, [])
        defer {
            CVPixelBufferUnlockBaseAddress(a, .readOnly)
            CVPixelBufferUnlockBaseAddress(b, [])
        }
        guard let p = CVPixelBufferGetBaseAddress(a)?.assumingMemoryBound(to: UInt8.self), let q = CVPixelBufferGetBaseAddress(b)?.assumingMemoryBound(to: UInt8.self) else { return }
        let f = CVPixelBufferGetBytesPerRow(a), g = CVPixelBufferGetBytesPerRow(b)
        for y in 0..<lado { for x in 0..<lado { q[y * g + x] = 255 - p[y * f + x] } }
    }

    /// Cuánto más brilla la versión HDR en cada zona. En el hueco se continúa lo de alrededor.
    private func medirBrillo(_ a: CIImage, _ b: CIImage, _ hueco: CVPixelBuffer, _ n: Int) throws -> [Float] {
        var x = [Float](repeating: 0, count: n * n * 4), y = x
        try Cocina.unica.medir(a, &x, ancho: n, alto: n, color: Cocina.espacio)
        try Cocina.unica.medir(b, &y, ancho: n, alto: n, color: Cocina.espacio)
        let h = compacto(hueco, 1)
        var v = [Float](repeating: 1, count: n * n), sabe = [Bool](repeating: true, count: n * n)
        for j in 0..<n {
            for i in 0..<n {
                let p = j * n + i
                let l0 = x[p * 4] * 0.229 + x[p * 4 + 1] * 0.692 + x[p * 4 + 2] * 0.079, l1 = y[p * 4] * 0.229 + y[p * 4 + 1] * 0.692 + y[p * 4 + 2] * 0.079
                v[p] = min(max((l1 + 0.002) / (l0 + 0.002), 0.5), 16)
                sabe[p] = h[(j * lado / n) * lado + i * lado / n] == 0
            }
        }
        // De afuera hacia adentro, promediando a los vecinos que ya se saben.
        for _ in 0..<n {
            var falta = false
            var v2 = v, s2 = sabe
            for j in 0..<n {
                for i in 0..<n where !sabe[j * n + i] {
                    var s: Float = 0, c: Float = 0
                    for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                        let u = i + dx, w = j + dy
                        if u >= 0, w >= 0, u < n, w < n, sabe[w * n + u] { s += v[w * n + u]; c += 1 }
                    }
                    if c > 0 { v2[j * n + i] = s / c; s2[j * n + i] = true } else { falta = true }
                }
            }
            v = v2
            sabe = s2
            if !falta { break }
        }
        return v
    }
}
