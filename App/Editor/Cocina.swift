import CoreImage
import CoreImage.CIFilterBuiltins
import Metal
import UIKit

/// Pinta el color de las fotos con el procesador gráfico: la misma receta sirve para la vista rápida y para la foto entera.
final class Cocina {
    static let unica = Cocina()

    static let espacio = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
    static let p3 = CGColorSpace(name: CGColorSpace.displayP3)!

    let aparato: MTLDevice
    let cola: MTLCommandQueue
    let contexto: CIContext
    fileprivate let programa: MTLComputePipelineState?
    private let llave = NSLock()
    private var texturas: [String: MTLTexture] = [:]
    private var turno = 0

    private init() {
        aparato = MTLCreateSystemDefaultDevice()!
        cola = aparato.makeCommandQueue()!
        contexto = CIContext(mtlCommandQueue: cola, options: [.workingColorSpace: Cocina.espacio, .workingFormat: CIFormat.RGBAh, .cacheIntermediates: false, .name: "editor"])
        var p: MTLComputePipelineState?
        if let u = Bundle.main.url(forResource: "Color", withExtension: "msl"), let t = try? String(contentsOf: u, encoding: .utf8) {
            do {
                let b = try aparato.makeLibrary(source: t, options: nil)
                if let f = b.makeFunction(name: "color") { p = try aparato.makeComputePipelineState(function: f) }
            } catch { NSLog("editor: el color no compila \(error)") }
        }
        programa = p
        // Un mapa que no separa zonas: para los videos.
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: 1, height: 1, mipmapped: false)
        d.usage = .shaderRead
        if let t = aparato.makeTexture(descriptor: d) {
            var uno: [Float16] = [1, 0]
            t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &uno, bytesPerRow: 4)
            texturas[Cocina.mapaGlobal] = t
        }
    }

    // MARK: Texturas que usa el color

    func guardar(_ t: MTLTexture, nombre: String) { llave.withLock { texturas[nombre] = t } }
    func textura(_ n: String) -> MTLTexture? { llave.withLock { texturas[n] } }
    func olvidar(_ n: String) { llave.withLock { texturas[n] = nil } }
    func nombreNuevo(_ de: String) -> String { llave.withLock { turno += 1; return "\(de)-\(turno)" } }

    /// Los colores de un filtro, en un cubo que se arma la primera vez que se usa.
    func tabla(_ filtro: Int) -> String? {
        guard filtro > 0, filtro < Filtro.todos.count else { return nil }
        let n = "filtro-\(filtro)"
        if textura(n) != nil { return n }
        let lado = Filtro.lado
        let d = MTLTextureDescriptor()
        d.textureType = .type3D
        d.pixelFormat = .rgba16Float
        d.width = lado
        d.height = lado
        d.depth = lado
        d.usage = .shaderRead
        guard let t = aparato.makeTexture(descriptor: d) else { return nil }
        let datos = Filtro.todos[filtro].cubo()
        datos.withUnsafeBytes {
            t.replace(region: MTLRegionMake3D(0, 0, 0, lado, lado, lado), mipmapLevel: 0, slice: 0, withBytes: $0.baseAddress!, bytesPerRow: lado * 8, bytesPerImage: lado * lado * 8)
        }
        guardar(t, nombre: n)
        return n
    }

    // MARK: Pintar

    /// Aplica luz y filtro. `entero` es el ancho de la foto original: de ahí sale la escala de lo que se está pintando.
    func colorear(_ i: CIImage, _ r: Receta, mapa: String?, entero: CGSize) -> CIImage {
        guard programa != nil, !(r.luz.quieta && r.filtro == 0) else { return i }
        let k = i.extent.width / entero.width
        var p = Perillas()
        withUnsafeMutableBytes(of: &p) { b in
            let f = b.bindMemory(to: Float.self)
            for (n, v) in r.luz.v.enumerated() { f[n] = v }
        }
        p.fuerza = r.fuerza
        // El grano y la nitidez se miden contra una foto de 2000 puntos de largo.
        p.escala = Float(max(i.extent.width, i.extent.height) / 2000)
        let c = r.corte.tam.width > 0 ? r.corte : Corte(entera: entero)
        let cx = r.espejo ? entero.width - c.centro.x : c.centro.x
        let derecho = c.cuartos % 2 == 0
        p.centro = SIMD2(Float(cx * k), Float(c.centro.y * k))
        p.medio = SIMD2(Float((derecho ? c.tam.width : c.tam.height) * k / 2), Float((derecho ? c.tam.height : c.tam.width) * k / 2))
        p.foto = SIMD2(Float(i.extent.width), Float(i.extent.height))
        let t = r.fuerza > 0 ? tabla(r.filtro) : nil
        p.conTabla = t == nil ? 0 : 1
        let datos = withUnsafeBytes(of: &p) { Data($0) }
        var a: [String: Any] = ["perillas": datos, "margen": r.luz[.nitidez] > 0 ? Int(max(1, (p.escala * 0.9).rounded())) + 1 : 0]
        if let mapa { a["mapa"] = mapa }
        if let t { a["tabla"] = t }
        return (try? ProcesadorColor.apply(withExtent: i.extent, inputs: [i], arguments: a)) ?? i
    }

    /// Deja una imagen ya lista en la memoria, para no volver a leer el archivo en cada cuadro.
    func fijar(_ i: CIImage, ancho: Int, alto: Int) -> CIImage? {
        let atributos: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [String: Any](), kCVPixelBufferMetalCompatibilityKey: true]
        var b: CVPixelBuffer?
        CVPixelBufferCreate(nil, ancho, alto, kCVPixelFormatType_64RGBAHalf, atributos as CFDictionary, &b)
        guard let b, (try? pintar(i, en: b, color: Cocina.espacio)) != nil else { return nil }
        return CIImage(cvPixelBuffer: b, options: [.colorSpace: Cocina.espacio])
    }

    /// Pinta y avisa si algo falla. Con las otras formas de pintar, si el iPhone le quita el procesador gráfico
    /// (por ejemplo, porque la app quedó atrás), la app se cierra sola.
    func pintar(_ i: CIImage, en b: CVPixelBuffer, color: CGColorSpace?) throws {
        let d = CIRenderDestination(pixelBuffer: b)
        d.colorSpace = color
        try contexto.startTask(toRender: i, from: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(b), height: CVPixelBufferGetHeight(b)), to: d, at: .zero).waitUntilCompleted()
    }

    /// Lo mismo, pero deja los números a la vista: cuatro por punto.
    func medir(_ i: CIImage, _ d: inout [Float], ancho: Int, alto: Int, color: CGColorSpace) throws {
        try d.withUnsafeMutableBytes { p in
            let x = CIRenderDestination(bitmapData: p.baseAddress!, width: ancho, height: alto, bytesPerRow: ancho * 16, format: .RGBAf)
            x.colorSpace = color
            try contexto.startTask(toRender: i, from: CGRect(x: 0, y: 0, width: ancho, height: alto), to: x, at: .zero).waitUntilCompleted()
        }
    }

    /// La misma imagen a otro tamaño, bien achicada.
    func escalar(_ i: CIImage, a t: CGSize) -> CIImage {
        let ancho = t.width.rounded(), alto = t.height.rounded()
        guard abs(i.extent.width - ancho) > 0.5 || abs(i.extent.height - alto) > 0.5 else { return i }
        let f = CIFilter.lanczosScaleTransform()
        f.inputImage = i.clampedToExtent()
        f.scale = Float(alto / i.extent.height)
        f.aspectRatio = Float((ancho / i.extent.width) / (alto / i.extent.height))
        return (f.outputImage ?? i).cropped(to: CGRect(x: 0, y: 0, width: ancho, height: alto))
    }

    func imagen(_ i: CIImage, hdr: Bool = false) -> CGImage? {
        contexto.createCGImage(i, from: i.extent, format: hdr ? .RGBAh : .BGRA8, colorSpace: hdr ? Cocina.espacio : Cocina.p3)
    }
}

/// Igual que en Color.msl.
struct Perillas {
    var luz: (Float, Float, Float, Float, Float, Float, Float, Float, Float, Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    var fuerza: Float = 1
    var escala: Float = 1
    var centro = SIMD2<Float>()
    var medio = SIMD2<Float>()
    var origen = SIMD2<Float>()
    var foto = SIMD2<Float>()
    var corre = SIMD2<Int32>()
    var conTabla: UInt32 = 0
    var sobra: UInt32 = 0
}

final class ProcesadorColor: CIImageProcessorKernel {
    override class var outputFormat: CIFormat { .RGBAh }
    override class func formatForInput(at input: Int32) -> CIFormat { .RGBAh }
    override class var synchronizeInputs: Bool { false }

    override class func roi(forInput input: Int32, arguments: [String: Any]?, outputRect: CGRect) -> CGRect {
        let m = CGFloat(arguments?["margen"] as? Int ?? 0)
        return outputRect.insetBy(dx: -m, dy: -m)
    }

    override class func process(with inputs: [any CIImageProcessorInput]?, arguments: [String: Any]?, output: any CIImageProcessorOutput) throws {
        let c = Cocina.unica
        guard let entra = inputs?.first, let de = entra.metalTexture, let a = output.metalTexture, let b = output.metalCommandBuffer,
              let programa = c.programa, let datos = arguments?["perillas"] as? Data, let e = b.makeComputeCommandEncoder() else { return }
        var p = Perillas()
        _ = withUnsafeMutableBytes(of: &p) { datos.copyBytes(to: $0) }
        let ri = entra.region, ro = output.region
        p.corre = SIMD2(Int32(ro.minX - ri.minX), Int32(ri.maxY - ro.maxY))
        p.origen = SIMD2(Float(ro.minX), p.foto.y - Float(ro.maxY))
        e.setComputePipelineState(programa)
        e.setTexture(de, index: 0)
        e.setTexture((arguments?["mapa"] as? String).flatMap(c.textura) ?? c.mapaVacio, index: 1)
        e.setTexture((arguments?["tabla"] as? String).flatMap(c.textura) ?? c.tablaVacia, index: 2)
        e.setTexture(a, index: 3)
        e.setBytes(&p, length: MemoryLayout<Perillas>.stride, index: 0)
        let w = programa.threadExecutionWidth, h = programa.maxTotalThreadsPerThreadgroup / w
        e.dispatchThreadgroups(MTLSize(width: (a.width + w - 1) / w, height: (a.height + h - 1) / h, depth: 1), threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
        e.endEncoding()
    }
}

extension Cocina {
    fileprivate var mapaVacio: MTLTexture? {
        if let t = textura("mapa-vacio") { return t }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: 1, height: 1, mipmapped: false)
        d.usage = .shaderRead
        guard let t = aparato.makeTexture(descriptor: d) else { return nil }
        var cero: [Float16] = [0, 0.5]
        t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &cero, bytesPerRow: 4)
        guardar(t, nombre: "mapa-vacio")
        return t
    }
    fileprivate var tablaVacia: MTLTexture? {
        if let t = textura("tabla-vacia") { return t }
        let d = MTLTextureDescriptor()
        d.textureType = .type3D
        d.pixelFormat = .rgba16Float
        d.usage = .shaderRead
        guard let t = aparato.makeTexture(descriptor: d) else { return nil }
        guardar(t, nombre: "tabla-vacia")
        return t
    }

    /// Mira una versión chiquita de la foto: de ahí salen el mapa de zonas (para sombras, luces y detalle) y los consejos de Auto.
    func estudiar(_ i: CIImage) -> Estudio? {
        let k = 320 / max(i.extent.width, i.extent.height)
        let w = max(8, Int((i.extent.width * k).rounded())), h = max(8, Int((i.extent.height * k).rounded()))
        var d = [Float](repeating: 0, count: w * h * 4)
        guard (try? medir(escalar(i, a: CGSize(width: w, height: h)), &d, ancho: w, alto: h, color: Cocina.espacio)) != nil else { return nil }
        var x = [Float](repeating: 0, count: w * h)
        for n in 0..<(w * h) {
            let a = max(d[n * 4 + 3], 0.001)
            let y = max(0, (0.2290 * d[n * 4] + 0.6917 * d[n * 4 + 1] + 0.0793 * d[n * 4 + 2]) / a)
            x[n] = pow(y, 0.4545454)
        }
        let r = max(3, max(w, h) / 26)
        let eps: Float = 0.012
        let m = Self.promediar(x, w, h, r), m2 = Self.promediar(zip(x, x).map(*), w, h, r)
        var a = [Float](repeating: 0, count: w * h), b = a
        for n in 0..<(w * h) {
            let v = max(0, m2[n] - m[n] * m[n])
            a[n] = v / (v + eps)
            b[n] = m[n] * (1 - a[n])
        }
        a = Self.promediar(a, w, h, r)
        b = Self.promediar(b, w, h, r)
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: w, height: h, mipmapped: false)
        t.usage = .shaderRead
        guard let tex = aparato.makeTexture(descriptor: t) else { return nil }
        var junto = [Float16](repeating: 0, count: w * h * 2)
        for n in 0..<(w * h) {
            junto[n * 2] = Float16(a[n])
            junto[n * 2 + 1] = Float16(b[n])
        }
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: &junto, bytesPerRow: w * 4)
        let n = nombreNuevo("mapa")
        guardar(tex, nombre: n)
        return Estudio(mapa: n, auto: Self.aconsejar(d, x))
    }

    struct Estudio {
        let mapa: String
        let auto: Luz
    }

    /// Promedio de cada punto con los de alrededor, en dos pasadas.
    private static func promediar(_ e: [Float], _ w: Int, _ h: Int, _ r: Int) -> [Float] {
        var t = [Float](repeating: 0, count: w * h), s = t
        e.withUnsafeBufferPointer { e in
            t.withUnsafeMutableBufferPointer { t in
                for y in 0..<h {
                    var suma: Float = 0
                    let f = y * w
                    for x in -r...r { suma += e[f + min(max(x, 0), w - 1)] }
                    for x in 0..<w {
                        t[f + x] = suma / Float(2 * r + 1)
                        suma += e[f + min(x + r + 1, w - 1)] - e[f + max(x - r, 0)]
                    }
                }
            }
        }
        t.withUnsafeBufferPointer { t in
            s.withUnsafeMutableBufferPointer { s in
                for x in 0..<w {
                    var suma: Float = 0
                    for y in -r...r { suma += t[min(max(y, 0), h - 1) * w + x] }
                    for y in 0..<h {
                        s[y * w + x] = suma / Float(2 * r + 1)
                        suma += t[min(y + r + 1, h - 1) * w + x] - t[max(y - r, 0) * w + x]
                    }
                }
            }
        }
        return s
    }

    /// Lo que le vendría bien a esta foto, sin exagerar.
    private static func aconsejar(_ d: [Float], _ x: [Float]) -> Luz {
        let o = x.sorted(), n = o.count
        func p(_ f: Double) -> Float { o[min(n - 1, Int(Double(n) * f))] }
        func entre(_ v: Float, _ a: Float, _ b: Float) -> Float { min(max(v, a), b) }
        let oscuro = Float(o.firstIndex { $0 > 0.22 } ?? n) / Float(n)
        let quemado = Float(n - (o.firstIndex { $0 > 0.965 } ?? n)) / Float(n)
        var satura: Float = 0, rojo: Float = 0, verde: Float = 0, azul: Float = 0, cuantos: Float = 0
        for i in 0..<n {
            let r = max(0, d[i * 4]), g = max(0, d[i * 4 + 1]), b = max(0, d[i * 4 + 2])
            let alto = max(r, max(g, b)), bajo = min(r, min(g, b))
            let s = alto > 0.002 ? (alto - bajo) / alto : 0
            satura += s
            if x[i] > 0.25, x[i] < 0.9, s < 0.45 { rojo += r; verde += g; azul += b; cuantos += 1 }
        }
        satura /= Float(n)
        var l = Luz()
        // Una hoja, una captura o la nieve son blancas a propósito: no se oscurecen.
        let blanca = entre((quemado - 0.15) * 5, 0, 1)
        l[.brillo] = p(0.5) > 0.45 ? entre((0.45 - p(0.5)) * 0.5, -0.1, 0) * (1 - blanca) : entre((0.45 - p(0.5)) * 1.1, 0, 0.4)
        l[.sombras] = entre((oscuro - 0.22) * 0.8, 0, 0.42)
        l[.luces] = -entre((quemado - 0.02) * 5, 0, 0.45) * (1 - blanca)
        l[.contraste] = entre((0.9 - (p(0.99) - p(0.01))) * 0.8, 0.04, 0.32)
        l[.negros] = entre((p(0.01) - 0.05) * 3, 0, 0.4)
        l[.color] = satura < 0.03 ? 0 : entre((0.42 - satura) * 0.7, 0, 0.24)
        if cuantos > Float(n) * 0.12, verde > 0 {
            // Solo corrige una parte: un atardecer tiene que seguir siendo cálido.
            l[.calidez] = entre((azul / verde - rojo / verde) * 0.35, -0.16, 0.16)
        }
        l[.nitidez] = 0.15
        for q in Perilla.allCases { l[q] = (l[q] * 100).rounded() / 100 }
        return l
    }
}
