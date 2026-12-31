import AVFoundation
import ImageIO
import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Fotos seguidas, o un pedazo de video, que se repiten solas.
@MainActor @Observable
final class Gif {
    enum Sentido: Hashable { case normal, vuelta, reves }

    let fotos: [PHAsset]
    let video: PHAsset?
    var cuadros: [CGImage] = []
    var cargando = true
    var sentido = Sentido.normal
    /// Cuadros por segundo.
    var ritmo: Double
    var lado = 720
    /// Ancho entre alto; nada, la de la primera foto.
    var forma: CGFloat?
    var desde = 0.0
    var dura = 3.0
    var total = 0.0
    var guardando = false
    var avance = 0.0
    private var origen: AVAsset?
    private var vuelta = 0

    init(fotos: [PHAsset]) {
        self.fotos = fotos
        video = nil
        ritmo = fotos.count > 12 ? 8 : 3
    }
    init(video: PHAsset) {
        self.video = video
        fotos = []
        ritmo = 12
        total = video.duration
        dura = min(3, video.duration)
    }

    var natural: CGFloat {
        if let c = cuadros.first { return CGFloat(c.width) / CGFloat(c.height) }
        return 1
    }
    var proporcion: CGFloat { forma ?? natural }

    /// Cuántos cuadros por segundo salen de verdad. Con videos largos se sacan menos, para que no se corte ni falte memoria.
    var ritmoReal: Double { ritmo(para: CGSize(width: 640, height: 640)) }
    private func ritmo(para t: CGSize) -> Double {
        guard video != nil else { return ritmo }
        let caben = min(150, max(24, Int(3e8 / (t.width * t.height * 4))))
        return min(ritmo, Double(caben) / max(0.1, dura))
    }

    /// El orden en que se ven.
    var orden: [Int] { Self.orden(cuadros.count, sentido) }
    nonisolated private static func orden(_ n: Int, _ sentido: Sentido) -> [Int] {
        switch sentido {
        case .normal: return Array(0..<n)
        case .reves: return Array((0..<n).reversed())
        case .vuelta: return n > 2 ? Array(0..<n) + Array((1..<(n - 1)).reversed()) : Array(0..<n)
        }
    }

    #if DEBUG
    static weak var paraProbar: Gif?
    #endif

    func cargar() async {
        #if DEBUG
        Gif.paraProbar = self
        #endif
        vuelta += 1
        let v = vuelta
        cargando = true
        var r: [CGImage] = []
        if let video {
            if origen == nil { origen = await Traer.video(video) }
            guard let origen else { cargando = false; return }
            r = await Self.sacar(origen, desde: desde, dura: dura, ritmo: ritmoReal, lado: 640) { $0 }
        } else {
            for f in fotos {
                if let c = await Traer.foto(f, lado: 760)?.derecha() { r.append(c) }
                if v != vuelta { return }
            }
        }
        guard v == vuelta else { return }
        cuadros = r
        cargando = false
    }

    nonisolated private static func sacar(_ a: AVAsset, desde: Double, dura: Double, ritmo: Double, lado: CGFloat, dejar: @Sendable (CGImage) -> CGImage?) async -> [CGImage] {
        let g = AVAssetImageGenerator(asset: a)
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: lado, height: lado)
        g.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 60)
        g.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 60)
        let n = max(2, Int((dura * ritmo).rounded()))
        var r: [CGImage] = []
        for await x in g.images(for: (0..<n).map { CMTime(seconds: desde + Double($0) / ritmo, preferredTimescale: 600) }) {
            if let i = try? x.image, let c = autoreleasepool(invoking: { dejar(i) }) { r.append(c) }
        }
        return r
    }

    /// Escribe el archivo GIF.
    func hacer() async -> URL? {
        let f = proporcion, l = CGFloat(lado)
        let t = f >= 1 ? CGSize(width: l, height: (l / f).rounded()) : CGSize(width: (l * f).rounded(), height: l)
        // Cada cuadro se deja de una vez en su tamaño final: así entran muchos sin llenar la memoria.
        var listos: [CGImage] = []
        let ritmo = ritmo(para: t)
        if let origen, video != nil {
            listos = await Self.sacar(origen, desde: desde, dura: dura, ritmo: ritmo, lado: max(t.width, t.height) * 1.2) { Self.recortar($0, a: t) }
        } else {
            for (i, a) in fotos.enumerated() {
                if let c = await Traer.foto(a, lado: max(t.width, t.height) * 1.6)?.derecha(), let x = autoreleasepool(invoking: { Self.recortar(c, a: t) }) { listos.append(x) }
                avance = Double(i + 1) / Double(fotos.count) * 0.5
            }
        }
        guard listos.count > 1 else { return nil }
        let orden = Self.orden(listos.count, sentido), espera = 1 / ritmo, cuadros = listos
        let u = Compartir.nuevo("Animada.gif")
        let paso: @Sendable (Double) -> Void = { p in Task { @MainActor in self.avance = 0.5 + p * 0.5 } }
        return await Task.detached(priority: .userInitiated) { () -> URL? in
            guard let d = CGImageDestinationCreateWithURL(u as CFURL, UTType.gif.identifier as CFString, orden.count, nil) else { return nil }
            CGImageDestinationSetProperties(d, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            for (n, i) in orden.enumerated() {
                CGImageDestinationAddImage(d, cuadros[i], [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: espera, kCGImagePropertyGIFDelayTime: espera]] as CFDictionary)
                if n % 3 == 0 { paso(Double(n) / Double(orden.count)) }
            }
            return CGImageDestinationFinalize(d) ? u : nil
        }.value
    }

    /// Llena el tamaño sin deformar.
    nonisolated private static func recortar(_ i: CGImage, a t: CGSize) -> CGImage? {
        guard let c = CGContext(data: nil, width: Int(t.width), height: Int(t.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        let k = max(t.width / CGFloat(i.width), t.height / CGFloat(i.height)), w = CGFloat(i.width) * k, h = CGFloat(i.height) * k
        c.draw(i, in: CGRect(x: (t.width - w) / 2, y: (t.height - h) / 2, width: w, height: h))
        return c.makeImage()
    }
}

struct TallerGif: View {
    @State private var g: Gif
    @State private var borroso: UIImage?
    init(fotos: [PHAsset]) { _g = State(initialValue: Gif(fotos: fotos)) }
    init(video: PHAsset) { _g = State(initialValue: Gif(video: video)) }

    var body: some View {
        VStack(spacing: 14) {
            BarraCrear(titulo: "GIF", guardando: g.guardando, avance: g.avance, puede: g.cuadros.count > 1 && !g.cargando) { guardar() }
            GeometryReader { x in
                let k = min(x.size.width / g.proporcion, x.size.height), t = CGSize(width: k * g.proporcion, height: k)
                ZStack {
                    if g.cuadros.isEmpty { ProgressView().controlSize(.large) } else {
                        TimelineView(.animation(minimumInterval: 1 / 60, paused: g.guardando)) { c in
                            let o = g.orden, n = o.isEmpty ? 0 : o[Int(c.date.timeIntervalSinceReferenceDate * g.ritmoReal) % o.count]
                            if g.cuadros.indices.contains(n) { Image(decorative: g.cuadros[n], scale: 1).resizable().scaledToFill().frame(width: t.width, height: t.height).clipped() }
                        }
                        .opacity(g.cargando ? 0.5 : 1)
                    }
                }
                .frame(width: t.width, height: t.height)
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
                .position(x: x.size.width / 2, y: x.size.height / 2)
            }
            .padding(.horizontal, 14)
            VStack(spacing: 10) {
                if g.video != nil, g.total > 0.6 {
                    Deslizante(texto: "Empieza", icono: "scissors", valor: Bindable(g).desde, rango: 0...max(0.1, g.total - g.dura)) { String(format: "%.1f s", $0) }
                    Deslizante(texto: "Dura", icono: "clock", valor: Bindable(g).dura, rango: 0.5...min(10, g.total)) { String(format: "%.1f s", $0) }
                }
                Deslizante(texto: "Velocidad", icono: "speedometer", valor: Bindable(g).ritmo, rango: g.video == nil ? 0.5...15 : 5...25) { $0 < 1 ? String(format: "%.1f s", 1 / $0) : "\(Int($0.rounded())) / s" }
                FilaOpciones(opciones: [("Normal", Gif.Sentido.normal), ("Ida y vuelta", .vuelta), ("Al revés", .reves)], elegida: g.sentido) { g.sentido = $0 }
                FilaOpciones(opciones: [("Original", nil), ("1:1", 1), ("4:5", 0.8), ("9:16", 9.0 / 16), ("16:9", 16.0 / 9)] as [(String, CGFloat?)], elegida: g.forma) { g.forma = $0 }
                FilaOpciones(opciones: [("Liviano", 480), ("Normal", 720), ("Grande", 1080)], elegida: g.lado) { g.lado = $0 }
            }
            .padding(.bottom, 8)
        }
        .foregroundStyle(.white)
        .background { FondoDe(imagen: borroso) }
        .environment(\.colorScheme, .dark)
        .task(id: clave) {
            if !g.cuadros.isEmpty { try? await Task.sleep(for: .milliseconds(260)) }
            guard !Task.isCancelled else { return }
            await g.cargar()
            if borroso == nil, let c = g.cuadros.first { borroso = Imagenes.borrosa(UIImage(cgImage: c)) }
        }
    }

    /// Lo que obliga a sacar otra vez los cuadros.
    private var clave: String { g.video == nil ? "fotos" : "\(g.desde) \(g.dura) \(Int(g.ritmo))" }

    private func guardar() {
        g.guardando = true
        g.avance = 0
        Task {
            guard let u = await g.hacer() else {
                g.guardando = false
                return Crear.noSePudo()
            }
            Biblioteca.unica.guardarCopia(u, de: nil) { id in
                g.guardando = false
                if let id { Creador.listo?(id) } else { Crear.noSePudo() }
            }
        }
    }
}
