import CoreMedia
import CoreVideo
import Metal
import QuartzCore

/// Crea los cuadros que faltan entre dos cuadros de un video, usando la GPU del iPhone.
final class MotorFlujo {
    static let unico = MotorFlujo()

    private struct ParamNivel {
        var rejilla: SIMD2<UInt32>
        var primero: Float
        var paso: Float
    }
    private struct ParamMezcla {
        var t: Float
        var corte: Float
        var base: SIMD2<Float>
    }

    private let equipo: MTLDevice
    private let cola: MTLCommandQueue
    private var cache: CVMetalTextureCache
    private let achicarLuma: MTLComputePipelineState
    private let achicarMitad: MTLComputePipelineState
    private let buscarParches: MTLComputePipelineState
    private let repartir: MTLComputePipelineState
    private let alisar: MTLComputePipelineState
    private let resumir: MTLComputePipelineState
    private let ubicar: MTLComputePipelineState
    private let dibujarPlano: MTLComputePipelineState

    static let niveles = 5
    static let lado = 512

    /// Un cuadro del video, listo para usarse en la GPU.
    final class Cuadro {
        let buffer: CVPixelBuffer
        let tiempo: CMTime
        let y: MTLTexture
        let c: MTLTexture
        fileprivate let refs: [CVMetalTexture]
        fileprivate var piramide: [MTLTexture] = []

        fileprivate init(buffer: CVPixelBuffer, tiempo: CMTime, y: MTLTexture, c: MTLTexture, refs: [CVMetalTexture]) {
            self.buffer = buffer
            self.tiempo = tiempo
            self.y = y
            self.c = c
            self.refs = refs
        }
    }

    /// Dos cuadros seguidos y el movimiento entre ellos.
    final class Par {
        let a: Cuadro
        let b: Cuadro
        fileprivate var ida: MTLTexture?
        fileprivate var vuelta: MTLTexture?
        fileprivate(set) var listo = false
        fileprivate(set) var corte = false
        fileprivate(set) var demora: Double = 0

        fileprivate init(_ a: Cuadro, _ b: Cuadro) {
            self.a = a
            self.b = b
        }
    }

    private init?() {
        // Las instrucciones para la GPU viajan como texto y el iPhone las prepara al abrir la app.
        guard let e = MTLCreateSystemDefaultDevice(), let q = e.makeCommandQueue(),
              let u = Bundle.main.url(forResource: "Flujo", withExtension: "msl"), let texto = try? String(contentsOf: u, encoding: .utf8),
              let l = try? e.makeLibrary(source: texto, options: nil) else { return nil }
        var c: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, e, nil, &c) == kCVReturnSuccess, let c else { return nil }
        func p(_ n: String) throws -> MTLComputePipelineState {
            guard let f = l.makeFunction(name: n) else { throw NSError(domain: "motor", code: 1) }
            return try e.makeComputePipelineState(function: f)
        }
        do {
            achicarLuma = try p("achicar_luma")
            achicarMitad = try p("achicar_mitad")
            buscarParches = try p("buscar_parches")
            repartir = try p("repartir")
            alisar = try p("alisar")
            resumir = try p("resumir")
            ubicar = try p("ubicar")
            dibujarPlano = try p("dibujar")
        } catch {
            return nil
        }
        equipo = e
        cola = q
        cache = c
    }

    // MARK: Texturas

    private func esDiez(_ f: OSType) -> Bool {
        f == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange || f == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange
    }

    private func plano(_ b: CVPixelBuffer, _ n: Int, escribir: Bool) -> (MTLTexture, CVMetalTexture)? {
        let diez = esDiez(CVPixelBufferGetPixelFormatType(b))
        let f: MTLPixelFormat = n == 0 ? (diez ? .r16Unorm : .r8Unorm) : (diez ? .rg16Unorm : .rg8Unorm)
        let uso: MTLTextureUsage = escribir ? [.shaderRead, .shaderWrite] : [.shaderRead]
        let atributos = [kCVMetalTextureUsage as String: NSNumber(value: uso.rawValue)] as CFDictionary
        var t: CVMetalTexture?
        let r = CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, b, atributos, f,
                                                          CVPixelBufferGetWidthOfPlane(b, n), CVPixelBufferGetHeightOfPlane(b, n), n, &t)
        guard r == kCVReturnSuccess, let t, let m = CVMetalTextureGetTexture(t) else { return nil }
        return (m, t)
    }

    private func textura(_ w: Int, _ h: Int, _ f: MTLPixelFormat) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: max(w, 1), height: max(h, 1), mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .private
        return equipo.makeTexture(descriptor: d)
    }

    func cuadro(_ b: CVPixelBuffer, _ tiempo: CMTime) -> Cuadro? {
        guard CVPixelBufferGetPlaneCount(b) == 2, let y = plano(b, 0, escribir: false), let c = plano(b, 1, escribir: false) else { return nil }
        return Cuadro(buffer: b, tiempo: tiempo, y: y.0, c: c.0, refs: [y.1, c.1])
    }

    /// Tamaño en que se mide el movimiento.
    private func base(_ c: Cuadro) -> (Int, Int) {
        let w = Double(c.y.width), h = Double(c.y.height)
        let k = Double(MotorFlujo.lado) / max(w, h)
        let q = Double(1 << (MotorFlujo.niveles - 1))
        return (max(Int(q) * 4, Int((w * k / q).rounded() * q)), max(Int(q) * 4, Int((h * k / q).rounded() * q)))
    }

    // MARK: Pasos

    private func correr(_ e: MTLComputeCommandEncoder, _ p: MTLComputePipelineState, _ w: Int, _ h: Int) {
        e.setComputePipelineState(p)
        let gw = p.threadExecutionWidth
        let gh = max(1, min(p.maxTotalThreadsPerThreadgroup / gw, 8))
        e.dispatchThreadgroups(MTLSize(width: (w + gw - 1) / gw, height: (h + gh - 1) / gh, depth: 1),
                               threadsPerThreadgroup: MTLSize(width: gw, height: gh, depth: 1))
    }

    private func armarPiramide(_ e: MTLComputeCommandEncoder, _ c: Cuadro) -> Bool {
        if !c.piramide.isEmpty { return true }
        let (w, h) = base(c)
        var p: [MTLTexture] = []
        for n in 0..<MotorFlujo.niveles {
            guard let t = textura(w >> n, h >> n, .r16Float) else { return false }
            e.setTexture(n == 0 ? c.y : p[n - 1], index: 0)
            e.setTexture(t, index: 1)
            correr(e, n == 0 ? achicarLuma : achicarMitad, t.width, t.height)
            p.append(t)
        }
        c.piramide = p
        return true
    }

    private func medir(_ e: MTLComputeCommandEncoder, _ a: [MTLTexture], _ b: [MTLTexture]) -> MTLTexture? {
        var previo: MTLTexture?
        for n in stride(from: MotorFlujo.niveles - 1, through: 0, by: -1) {
            let w = a[n].width, h = a[n].height
            let rx = (w + 4) / 4, ry = (h + 4) / 4
            guard let parches = textura(rx, ry, .rgba16Float), let uno = textura(w, h, .rgba16Float), let dos = textura(w, h, .rgba16Float) else { return nil }
            var q = ParamNivel(rejilla: SIMD2(UInt32(rx), UInt32(ry)), primero: previo == nil ? 1 : 0, paso: 1)
            e.setTexture(a[n], index: 0)
            e.setTexture(b[n], index: 1)
            e.setTexture(previo ?? a[n], index: 2)
            e.setTexture(parches, index: 3)
            e.setBytes(&q, length: MemoryLayout<ParamNivel>.stride, index: 0)
            correr(e, buscarParches, rx, ry)
            e.setTexture(parches, index: 2)
            e.setTexture(uno, index: 3)
            correr(e, repartir, w, h)
            var x = uno, y = dos
            for paso in [Float(1), 2, 4] {
                q.paso = paso
                e.setBytes(&q, length: MemoryLayout<ParamNivel>.stride, index: 0)
                e.setTexture(x, index: 2)
                e.setTexture(y, index: 3)
                correr(e, alisar, w, h)
                swap(&x, &y)
            }
            previo = x
        }
        return previo
    }

    /// Mide el movimiento entre dos cuadros. Avisa en el hilo principal cuando está listo.
    @discardableResult
    func preparar(_ a: Cuadro, _ b: Cuadro, listo: @escaping (Par) -> Void) -> Bool {
        let par = Par(a, b)
        guard let buf = cola.makeCommandBuffer(), let e = buf.makeComputeCommandEncoder(),
              let nota = equipo.makeBuffer(length: 32 * 32 * MemoryLayout<SIMD2<Float>>.stride, options: .storageModeShared) else { return false }
        guard armarPiramide(e, a), armarPiramide(e, b),
              a.piramide[0].width == b.piramide[0].width, a.piramide[0].height == b.piramide[0].height,
              let ida = medir(e, a.piramide, b.piramide), let vuelta = medir(e, b.piramide, a.piramide) else {
            e.endEncoding()
            return false
        }
        e.setTexture(a.piramide[2], index: 0)
        e.setTexture(b.piramide[2], index: 1)
        e.setTexture(ida, index: 2)
        e.setBuffer(nota, offset: 0, index: 1)
        correr(e, resumir, 32, 32)
        e.endEncoding()
        par.ida = ida
        par.vuelta = vuelta
        let t0 = CACurrentMediaTime()
        buf.addCompletedHandler { b in
            let bien = b.status == .completed
            let p = nota.contents().bindMemory(to: SIMD2<Float>.self, capacity: 1024)
            var s = SIMD2<Float>(0, 0)
            for i in 0..<1024 { s += p[i] }
            s /= 1024
            DispatchQueue.main.async {
                par.corte = !bien || (s.x > 0.09 && s.x > s.y * 0.55)
                par.demora = CACurrentMediaTime() - t0
                par.listo = true
                listo(par)
            }
        }
        buf.commit()
        return true
    }

    /// Dibuja el cuadro del momento `t` (0 = primero, 1 = segundo) dentro de `salida`.
    @discardableResult
    func dibujar(_ par: Par, _ t: Float, en salida: CVPixelBuffer, listo: @escaping (Bool) -> Void) -> Bool {
        guard let ida = par.ida, let vuelta = par.vuelta,
              let y = plano(salida, 0, escribir: true), let c = plano(salida, 1, escribir: true),
              let mapa = textura(ida.width, ida.height, .rgba16Float),
              let buf = cola.makeCommandBuffer(), let e = buf.makeComputeCommandEncoder() else { return false }
        var p = ParamMezcla(t: t, corte: par.corte ? 1 : 0, base: SIMD2(Float(ida.width), Float(ida.height)))
        e.setBytes(&p, length: MemoryLayout<ParamMezcla>.stride, index: 0)
        if !par.corte {
            e.setTexture(par.a.piramide[0], index: 0)
            e.setTexture(par.b.piramide[0], index: 1)
            e.setTexture(ida, index: 2)
            e.setTexture(vuelta, index: 3)
            e.setTexture(mapa, index: 4)
            correr(e, ubicar, mapa.width, mapa.height)
        }
        e.setTexture(mapa, index: 2)
        e.setTexture(par.a.y, index: 0)
        e.setTexture(par.b.y, index: 1)
        e.setTexture(y.0, index: 3)
        correr(e, dibujarPlano, y.0.width, y.0.height)
        e.setTexture(par.a.c, index: 0)
        e.setTexture(par.b.c, index: 1)
        e.setTexture(c.0, index: 3)
        correr(e, dibujarPlano, c.0.width, c.0.height)
        e.endEncoding()
        buf.addCompletedHandler { b in
            _ = (y.1, c.1, par)
            listo(b.status == .completed)
        }
        buf.commit()
        return true
    }

    func descansar() { CVMetalTextureCacheFlush(cache, 0) }

    /// Buffers de salida con el mismo formato del video.
    static func banco(ancho: Int, alto: Int, formato: OSType) -> CVPixelBufferPool? {
        let a: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: formato,
            kCVPixelBufferWidthKey as String: ancho,
            kCVPixelBufferHeightKey as String: alto,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
        var p: CVPixelBufferPool?
        CVPixelBufferPoolCreate(kCFAllocatorDefault, [kCVPixelBufferPoolMinimumBufferCountKey as String: 4] as CFDictionary, a as CFDictionary, &p)
        return p
    }

    static func nuevo(_ p: CVPixelBufferPool) -> CVPixelBuffer? {
        var b: CVPixelBuffer?
        return CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, p, &b) == kCVReturnSuccess ? b : nil
    }
}
