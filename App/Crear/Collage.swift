import Photos
import SwiftUI
import UIKit

/// Cómo se reparten las fotos: filas (o columnas) con cuántas lleva cada una y cuánto ocupa.
struct Plantilla: Hashable {
    var grupos: [Int]
    var pesos: [CGFloat]
    var columnas = false

    /// El lugar de cada foto, de 0 a 1.
    var marcos: [CGRect] {
        var r: [CGRect] = [], va: CGFloat = 0
        let total = pesos.reduce(0, +)
        for (i, n) in grupos.enumerated() {
            let alto = pesos[i] / total
            for k in 0..<n {
                let a = CGFloat(k) / CGFloat(n), b = 1 / CGFloat(n)
                r.append(columnas ? CGRect(x: va, y: a, width: alto, height: b) : CGRect(x: a, y: va, width: b, height: alto))
            }
            va += alto
        }
        return r
    }

    static func para(_ n: Int) -> [Plantilla] {
        let base: [[Int]] = switch n {
        case 2: [[1, 1]]
        case 3: [[1, 2], [2, 1], [1, 1, 1]]
        case 4: [[2, 2], [1, 3], [3, 1], [1, 2, 1], [1, 1, 1, 1]]
        case 5: [[2, 3], [3, 2], [1, 2, 2], [2, 1, 2], [1, 4]]
        case 6: [[3, 3], [2, 2, 2], [1, 2, 3], [3, 2, 1], [2, 4]]
        case 7: [[2, 3, 2], [3, 1, 3], [3, 4], [1, 3, 3], [2, 2, 3]]
        case 8: [[2, 3, 3], [3, 2, 3], [4, 4], [2, 2, 2, 2], [1, 3, 4]]
        default: [[3, 3, 3], [2, 3, 4], [4, 1, 4], [1, 4, 4], [2, 5, 2]]
        }
        var r: [Plantilla] = []
        for g in base {
            for c in [false, true] {
                r.append(Plantilla(grupos: g, pesos: g.map { _ in 1 }, columnas: c))
                // La que va sola se ve mejor más grande.
                if let i = g.firstIndex(of: 1), g.count > 1, g.count < 4 {
                    var p = g.map { _ in CGFloat(1) }
                    p[i] = 1.7
                    r.append(Plantilla(grupos: g, pesos: p, columnas: c))
                }
            }
        }
        return r
    }
}

@MainActor @Observable
final class Collage {
    struct Pieza: Identifiable {
        let id = UUID()
        let asset: PHAsset
        var imagen: UIImage?
        var zoom: CGFloat = 1
        /// Cuánto se corrió, en partes de lo que sobra (−1 a 1).
        var corre = CGPoint.zero
    }
    enum Fondo: Hashable { case color(UIColor), foto }

    var piezas: [Pieza]
    var plantilla: Plantilla
    var forma: CGFloat = 4.0 / 5
    var espacio = 0.25
    var puntas = 0.2
    var fondo = Fondo.color(.white)
    var elegida: UUID?
    var guardando = false

    init(_ a: [PHAsset]) {
        piezas = a.map { Pieza(asset: $0) }
        plantilla = Plantilla.para(a.count)[0]
    }

    func cargar() async {
        for p in piezas where p.imagen == nil {
            let im = await Traer.foto(p.asset, lado: 1300)
            if let i = piezas.firstIndex(where: { $0.id == p.id }) { piezas[i].imagen = im }
        }
    }

    func tocar(_ id: UUID) {
        guard let e = elegida, e != id, let a = piezas.firstIndex(where: { $0.id == e }), let b = piezas.firstIndex(where: { $0.id == id }) else {
            elegida = elegida == id ? nil : id
            return
        }
        piezas.swapAt(a, b)
        for i in [a, b] { piezas[i].zoom = 1; piezas[i].corre = .zero }
        elegida = nil
    }

    /// Dónde va la foto dentro de su marco: lo llena siempre, sin dejar huecos.
    static func lugar(_ foto: CGSize, en m: CGSize, zoom: CGFloat, corre: CGPoint) -> CGRect {
        guard foto.width > 0, foto.height > 0 else { return CGRect(origin: .zero, size: m) }
        let k = max(m.width / foto.width, m.height / foto.height) * zoom
        let w = foto.width * k, h = foto.height * k
        return CGRect(x: (m.width - w) / 2 * (1 - corre.x), y: (m.height - h) / 2 * (1 - corre.y), width: w, height: h)
    }

    func marcos(en t: CGSize) -> [CGRect] {
        let e = min(t.width, t.height) * 0.055 * espacio
        let r = CGRect(origin: .zero, size: t).insetBy(dx: e / 2, dy: e / 2)
        return plantilla.marcos.map { CGRect(x: r.minX + $0.minX * r.width, y: r.minY + $0.minY * r.height, width: $0.width * r.width, height: $0.height * r.height).insetBy(dx: e / 2, dy: e / 2) }
    }
    func radio(_ t: CGSize) -> CGFloat { min(t.width, t.height) * 0.14 * puntas }

    /// El collage en grande.
    func hacer() async -> Data? {
        let largo: CGFloat = 3240
        let t = forma >= 1 ? CGSize(width: largo, height: (largo / forma).rounded()) : CGSize(width: (largo * forma).rounded(), height: largo)
        let m = marcos(en: t), r = radio(t)
        var grandes: [UIImage?] = []
        for (i, p) in piezas.enumerated() {
            let falta = max(m[i].width, m[i].height) * p.zoom
            let a = await Traer.foto(p.asset, lado: min(4000, falta * 1.6))
            grandes.append(a ?? p.imagen)
        }
        let quietas = piezas, fondo = fondo
        return await Task.detached(priority: .userInitiated) {
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            f.opaque = true
            f.preferredRange = .extended
            let im = UIGraphicsImageRenderer(size: t, format: f).image { x in
                let todo = CGRect(origin: .zero, size: t)
                switch fondo {
                case let .color(c):
                    c.setFill()
                    x.fill(todo)
                case .foto:
                    UIColor.black.setFill()
                    x.fill(todo)
                    if let g = grandes.first ?? nil, let b = Imagenes.borrosa(g) {
                        x.cgContext.interpolationQuality = .high
                        b.draw(in: Collage.lugar(b.size, en: t, zoom: 1.1, corre: .zero))
                    }
                }
                for (i, p) in quietas.enumerated() {
                    guard let g = grandes[i] else { continue }
                    x.cgContext.saveGState()
                    UIBezierPath(roundedRect: m[i], cornerRadius: r).addClip()
                    let l = Collage.lugar(g.size, en: m[i].size, zoom: p.zoom, corre: p.corre)
                    x.cgContext.interpolationQuality = .high
                    g.draw(in: l.offsetBy(dx: m[i].minX, dy: m[i].minY))
                    x.cgContext.restoreGState()
                }
            }
            return im.heicData() ?? im.jpegData(compressionQuality: 0.95)
        }.value
    }
}

struct TallerCollage: View {
    @State private var c: Collage
    @State private var parte = 0
    init(_ a: [PHAsset]) { _c = State(initialValue: Collage(a)) }

    var body: some View {
        VStack(spacing: 14) {
            BarraCrear(titulo: "Collage", guardando: c.guardando, puede: c.piezas.allSatisfy { $0.imagen != nil }) { guardar() }
            GeometryReader { g in
                let k = min(g.size.width / c.forma, g.size.height), t = CGSize(width: k * c.forma, height: k)
                LienzoCollage(c: c, t: t).frame(width: t.width, height: t.height).position(x: g.size.width / 2, y: g.size.height / 2)
            }
            .padding(.horizontal, 14)
            Text(c.elegida == nil ? "Mueve y agranda cada foto con los dedos" : "Toca otra foto para cambiarlas de lugar").font(.footnote.weight(.medium)).opacity(0.7)
            mandos
        }
        .foregroundStyle(.white)
        .background { FondoDe(imagen: borroso) }
        .task { await c.cargar(); borroso = c.piezas.first?.imagen.flatMap { Imagenes.borrosa($0) } }
        .environment(\.colorScheme, .dark)
    }
    @State private var borroso: UIImage?

    private var mandos: some View {
        VStack(spacing: 12) {
            Group {
                switch parte {
                case 0: plantillas
                case 1:
                    FilaOpciones(opciones: [("4:5", 4.0 / 5), ("1:1", 1), ("9:16", 9.0 / 16), ("3:4", 0.75), ("4:3", 4.0 / 3), ("16:9", 16.0 / 9)], elegida: c.forma) { c.forma = $0 }.frame(height: 62)
                case 2:
                    VStack(spacing: 8) {
                        Deslizante(texto: "Espacio", icono: "square.split.2x2", valor: Bindable(c).espacio)
                        Deslizante(texto: "Puntas", icono: "square", valor: Bindable(c).puntas)
                    }
                default: fondos
                }
            }
            HStack(spacing: 0) {
                ForEach(Array([("rectangle.3.group", "Diseño"), ("aspectratio", "Forma"), ("slider.horizontal.3", "Bordes"), ("paintpalette", "Fondo")].enumerated()), id: \.offset) { i, x in
                    Button { withAnimation(.snappy(duration: 0.25)) { parte = i } } label: {
                        VStack(spacing: 4) {
                            Image(systemName: x.0).font(.system(size: 19, weight: .medium)).frame(height: 23)
                            Text(x.1).font(.system(size: 11, weight: .semibold))
                        }
                        .opacity(parte == i ? 1 : 0.75).frame(maxWidth: .infinity).frame(height: 54)
                        .background { if parte == i { Capsule().fill(.white.opacity(0.2)) } }.contentShape(.capsule)
                    }
                }
                Button {
                    withAnimation(.spring(duration: 0.5)) {
                        c.piezas.shuffle()
                        for i in c.piezas.indices { c.piezas[i].zoom = 1; c.piezas[i].corre = .zero }
                        c.elegida = nil
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "shuffle").font(.system(size: 19, weight: .medium)).frame(height: 23)
                        Text("Mezclar").font(.system(size: 11, weight: .semibold))
                    }
                    .opacity(0.75).frame(maxWidth: .infinity).frame(height: 54).contentShape(.capsule)
                }
            }
            .buttonStyle(.plain).padding(5).glassEffect(.regular.interactive(), in: .capsule).padding(.horizontal, 14)
        }
        .padding(.bottom, 6)
    }

    private var plantillas: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Plantilla.para(c.piezas.count), id: \.self) { p in
                    let si = p == c.plantilla
                    Button { withAnimation(.spring(duration: 0.45, bounce: 0.2)) { c.plantilla = p; c.elegida = nil } } label: {
                        Canvas { x, t in
                            for m in p.marcos {
                                let r = CGRect(x: m.minX * t.width, y: m.minY * t.height, width: m.width * t.width, height: m.height * t.height).insetBy(dx: 1.2, dy: 1.2)
                                x.fill(Path(roundedRect: r, cornerRadius: 2.5), with: .color(si ? .black.opacity(0.85) : .white.opacity(0.85)))
                            }
                        }
                        .frame(width: 34, height: 42).frame(width: 56, height: 62)
                        .background { if si { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white) } }.contentShape(.rect)
                    }
                    .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18, style: .continuous)).accessibilityIdentifier("plantilla")
                }
            }
            .padding(.horizontal, 14)
        }
        .scrollClipDisabled()
        .sensoryFeedback(.selection, trigger: c.plantilla)
    }

    private var fondos: some View {
        HStack(spacing: 4) {
            Button { withAnimation { c.fondo = .foto } } label: {
                Image(systemName: "photo.fill").font(.system(size: 14, weight: .bold)).frame(width: 34, height: 34).background(.white.opacity(0.2), in: .circle)
                    .padding(3).overlay(Circle().strokeBorder(.white, lineWidth: c.fondo == .foto ? 2.5 : 0))
            }
            .buttonStyle(.plain).padding(.leading, 14).accessibilityLabel("Fondo con la foto borrosa")
            Colores(elegido: { if case let .color(x) = c.fondo { return x }; return .clear }()) { x in withAnimation { c.fondo = .color(x) } }
        }
        .frame(height: 62)
    }

    private func guardar() {
        c.guardando = true
        c.elegida = nil
        Task {
            let d = await c.hacer()
            let u = Compartir.nuevo("Collage.heic")
            guard let d, (try? d.write(to: u)) != nil else {
                c.guardando = false
                return Crear.noSePudo()
            }
            Biblioteca.unica.guardarCopia(u, de: nil) { id in
                c.guardando = false
                if let id { Creador.listo?(id) } else { Crear.noSePudo() }
            }
        }
    }
}

private struct LienzoCollage: View {
    var c: Collage
    var t: CGSize

    var body: some View {
        let m = c.marcos(en: t), r = c.radio(t)
        ZStack(alignment: .topLeading) {
            switch c.fondo {
            case let .color(x): Color(uiColor: x)
            case .foto:
                Color.black.overlay { if let i = c.piezas.first?.imagen, let b = Imagenes.borrosa(i) { Image(uiImage: b).resizable().scaledToFill() } }.clipped()
            }
            ForEach(Array(c.piezas.enumerated()), id: \.element.id) { i, p in
                if m.indices.contains(i) {
                    Celdita(p: p, marco: m[i].size, radio: r, elegida: c.elegida == p.id) { zoom, corre in
                        if let k = c.piezas.firstIndex(where: { $0.id == p.id }) { c.piezas[k].zoom = zoom; c.piezas[k].corre = corre }
                    } tocar: { withAnimation(.spring(duration: 0.45)) { c.tocar(p.id) } }
                        .offset(x: m[i].minX, y: m[i].minY)
                }
            }
        }
        .frame(width: t.width, height: t.height)
        .clipShape(.rect(cornerRadius: 4))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        .accessibilityElement(children: .contain).accessibilityIdentifier("lienzoCollage")
    }
}

private struct Celdita: View {
    var p: Collage.Pieza
    var marco: CGSize
    var radio: CGFloat
    var elegida: Bool
    var mover: (CGFloat, CGPoint) -> Void
    var tocar: () -> Void
    @State private var antes: (CGFloat, CGPoint)?

    var body: some View {
        let l = Collage.lugar(p.imagen?.size ?? .zero, en: marco, zoom: p.zoom, corre: p.corre)
        ZStack(alignment: .topLeading) {
            Color.gray.opacity(0.35)
            if let i = p.imagen { Image(uiImage: i).resizable().frame(width: l.width, height: l.height).offset(x: l.minX, y: l.minY) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        // Pegada arriba a la izquierda: el corrimiento ya viene en la cuenta.
        .frame(width: marco.width, height: marco.height, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: radio))
        .overlay { RoundedRectangle(cornerRadius: radio).strokeBorder(.white, lineWidth: elegida ? 4 : 0).shadow(radius: elegida ? 4 : 0) }
        .contentShape(.rect)
        .onTapGesture(perform: tocar)
        .gesture(SimultaneousGesture(DragGesture(minimumDistance: 6), MagnifyGesture())
            .onChanged { g in
                if antes == nil { antes = (p.zoom, p.corre) }
                guard let a = antes, let i = p.imagen else { return }
                let z = min(max(a.0 * (g.second?.magnification ?? 1), 1), 5)
                let base = Collage.lugar(i.size, en: marco, zoom: z, corre: .zero)
                let sx = (base.width - marco.width) / 2, sy = (base.height - marco.height) / 2
                let d = g.first?.translation ?? .zero
                // Lo corrido se guarda en partes de lo que sobra: así vale para cualquier tamaño.
                func nuevo(_ antes: CGFloat, _ mueve: CGFloat, _ s: CGFloat, _ s0: CGFloat) -> CGFloat { s < 1 ? 0 : min(max((antes * s0 + mueve) / s, -1), 1) }
                let b0 = Collage.lugar(i.size, en: marco, zoom: a.0, corre: .zero)
                mover(z, CGPoint(x: nuevo(a.1.x, d.width, sx, (b0.width - marco.width) / 2), y: nuevo(a.1.y, d.height, sy, (b0.height - marco.height) / 2)))
            }
            .onEnded { _ in antes = nil })
    }
}
