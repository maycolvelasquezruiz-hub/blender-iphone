import Observation
import SwiftUI

/// Cuánto sube o baja cada parte del sonido, de los graves a los agudos.
@MainActor @Observable
final class Ecualizacion {
    nonisolated static let frecuencias: [Float] = [60, 150, 400, 1000, 2400, 4500, 8000, 14000]
    static let nombres = ["60", "150", "400", "1k", "2.4k", "4.5k", "8k", "14k"]
    nonisolated static let alcance: Float = 9

    struct Ajuste: Identifiable, Hashable {
        let id: String
        let nombre: String
        let icono: String
        let explica: String
        let ganancias: [Float]
    }

    static let listos: [Ajuste] = [
        .init(id: "normal", nombre: "Normal", icono: "equal", explica: "La música tal cual viene, sin tocarla.", ganancias: [0, 0, 0, 0, 0, 0, 0, 0]),
        .init(id: "nitido", nombre: "Nítido", icono: "sparkles", explica: "Quita lo opaco y aclara voces, cuerdas y platillos.", ganancias: [1, 0, -1.5, 0, 2, 3.5, 4, 4.5]),
        .init(id: "graves", nombre: "Graves", icono: "hifispeaker.fill", explica: "Más golpe en el bajo y el bombo.", ganancias: [6, 4.5, 1, 0, 0, 0.5, 1, 1]),
        .init(id: "voces", nombre: "Voces", icono: "music.mic", explica: "Pone al que canta más adelante.", ganancias: [-2, -1, 0.5, 2.5, 4, 3, 1, 0]),
        .init(id: "calido", nombre: "Cálido", icono: "sun.max.fill", explica: "Suave y llenito, para escuchar mucho rato.", ganancias: [2.5, 2.5, 1.5, 0, -1, -1.5, -1.5, -2]),
        .init(id: "fiesta", nombre: "Fiesta", icono: "party.popper.fill", explica: "Graves fuertes y brillo, para parlantes.", ganancias: [6, 4, 0, -1, 0, 2, 3.5, 4]),
    ]

    private(set) var cual = UserDefaults.standard.string(forKey: "ecualizador") ?? "normal"
    private(set) var ganancias: [Float] = Ecualizacion.leer()
    /// Mientras se mantiene presionado «Comparar» se oye sin tocar nada.
    var comparando = false { didSet { if comparando != oldValue { aplicar() } } }
    @ObservationIgnored var alCambiar: (([Float], Bool) -> Void)?

    var plano: Bool { ganancias.allSatisfy { abs($0) < 0.05 } }
    var nombre: String { Self.listos.first { $0.id == cual }?.nombre ?? "A mi gusto" }

    private static func leer() -> [Float] {
        let g = (UserDefaults.standard.array(forKey: "ganancias") as? [Double])?.map(Float.init) ?? []
        return g.count == frecuencias.count ? g : listos[0].ganancias
    }

    func elegir(_ a: Ajuste) {
        cual = a.id
        ganancias = a.ganancias
        guardar()
    }

    func mover(_ i: Int, a g: Float) {
        guard ganancias.indices.contains(i) else { return }
        var x = min(max(g, -Self.alcance), Self.alcance)
        if abs(x) < 0.35 { x = 0 }   // el cero se siente
        ganancias[i] = x
        cual = Self.listos.first { $0.ganancias == ganancias }?.id ?? "mio"
        aplicar()
    }

    func guardar() {
        UserDefaults.standard.set(cual, forKey: "ecualizador")
        UserDefaults.standard.set(ganancias.map(Double.init), forKey: "ganancias")
        aplicar()
    }

    func aplicar() { alCambiar?(ganancias, !plano && !comparando) }
}

struct PantallaEcualizador: View {
    @Environment(Musica.self) private var musica
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        let e = musica.ecualizacion
        VStack(spacing: 22) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ecualizador").font(.title2.bold())
                    Text(Ecualizacion.listos.first { $0.id == e.cual }?.explica ?? "Tu propio ajuste.").font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer()
                Button("Listo", systemImage: "checkmark") { cerrar() }.labelStyle(.iconOnly).font(.body.weight(.semibold))
                    .frame(width: 44, height: 44).buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityIdentifier("cerrar")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 4) {
                    HStack(spacing: 10) {
                        ForEach(Ecualizacion.listos) { a in
                            let si = e.cual == a.id
                            Button { withAnimation(.spring(duration: 0.4, bounce: 0.25)) { e.elegir(a) } } label: {
                                Label(a.nombre, systemImage: a.icono).font(.subheadline.weight(.semibold)).foregroundStyle(si ? Color.sobreAcento : .primary)
                                    .padding(.horizontal, 16).frame(height: 42)
                                    .background { if si { Capsule().fill(Color.acento) } }
                                    .contentShape(.capsule)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .accessibilityIdentifier("eq-\(a.id)")
                            .accessibilityAddTraits(si ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .scrollClipDisabled()
            .toque(e.cual)
            barras(e)
            Text(e.comparando ? "Así suena sin el ecualizador" : "Mantén para comparar")
                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 48)
                .glassEffect(.regular.interactive(), in: .capsule)
                .onLongPressGesture(minimumDuration: 60, maximumDistance: 200) {} onPressingChanged: { e.comparando = $0 }
                .opacity(e.plano ? 0.45 : 1).disabled(e.plano)
                .accessibilityIdentifier("comparar")
        }
        .padding(.horizontal, 22)
        .padding(.top, 24)
        .padding(.bottom, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .background { FondoSuave() }
    }

    private func barras(_ e: Ecualizacion) -> some View {
        VStack(spacing: 10) {
            ZStack {
                Curva(valores: e.ganancias).stroke(.primary.opacity(0.35), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)).padding(.vertical, 14)
                HStack(spacing: 0) {
                    ForEach(e.ganancias.indices, id: \.self) { i in Barrita(valor: e.ganancias[i]) { e.mover(i, a: $0) } fin: { e.guardar() }.accessibilityLabel(Ecualizacion.nombres[i]) }
                }
            }
            .frame(height: 210)
            HStack(spacing: 0) {
                ForEach(Ecualizacion.nombres, id: \.self) { Text($0).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
            }
            HStack {
                Text("Graves")
                Spacer()
                Text("Agudos")
            }
            .font(.caption.weight(.medium)).foregroundStyle(.secondary).padding(.horizontal, 8)
        }
        .padding(.horizontal, 10).padding(.vertical, 16)
        .tarjeta(28)
    }
}

/// Una de las barras: se arrastra hacia arriba o hacia abajo.
private struct Barrita: View {
    var valor: Float
    var mover: (Float) -> Void
    var fin: () -> Void
    @State private var antes: Float?

    var body: some View {
        GeometryReader { g in
            let medio = g.size.height / 2, tramo = medio - 14
            let y = medio - CGFloat(valor / Ecualizacion.alcance) * tramo
            ZStack(alignment: .top) {
                Capsule().fill(.primary.opacity(0.12)).frame(width: 5)
                Capsule().fill(Color.acento.opacity(0.85)).frame(width: 5, height: max(1, abs(y - medio))).offset(y: min(y, medio))
                Circle().fill(Color.acento).frame(width: 26, height: 26).shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                    .scaleEffect(antes == nil ? 1 : 1.18).offset(y: y - 13)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { d in
                    let a = antes ?? valor
                    if antes == nil { withAnimation(.snappy(duration: 0.15)) { antes = valor } }
                    mover(a - Float(d.translation.height / tramo) * Ecualizacion.alcance)
                }
                .onEnded { _ in
                    withAnimation(.snappy(duration: 0.2)) { antes = nil }
                    fin()
                })
        }
        .accessibilityElement()
        .accessibilityValue(String(format: "%+.1f", valor))
        .accessibilityAdjustableAction { d in
            mover(valor + (d == .increment ? 1 : -1))
            fin()
        }
    }
}

/// La línea suave que une las barras.
private struct Curva: Shape {
    var valores: [Float]
    var animatableData: Vector8 {
        get { Vector8(valores) }
        set { valores = newValue.lista }
    }

    func path(in r: CGRect) -> Path {
        let n = valores.count
        guard n > 1 else { return Path() }
        let paso = r.width / CGFloat(n)
        let p = valores.enumerated().map { i, v in CGPoint(x: r.minX + paso * (CGFloat(i) + 0.5), y: r.midY - CGFloat(v / Ecualizacion.alcance) * r.height / 2) }
        var c = Path()
        c.move(to: CGPoint(x: r.minX, y: p[0].y))
        c.addLine(to: p[0])
        for i in 1..<n {
            let m = (p[i].x + p[i - 1].x) / 2
            c.addCurve(to: p[i], control1: CGPoint(x: m, y: p[i - 1].y), control2: CGPoint(x: m, y: p[i].y))
        }
        c.addLine(to: CGPoint(x: r.maxX, y: p[n - 1].y))
        return c
    }

    struct Vector8: VectorArithmetic {
        var v: SIMD8<Float> = .zero
        init(_ l: [Float]) { for i in 0..<min(8, l.count) { v[i] = l[i] } }
        init(v: SIMD8<Float>) { self.v = v }
        var lista: [Float] { (0..<8).map { v[$0] } }
        static var zero: Vector8 { Vector8(v: .zero) }
        static func + (a: Vector8, b: Vector8) -> Vector8 { Vector8(v: a.v + b.v) }
        static func - (a: Vector8, b: Vector8) -> Vector8 { Vector8(v: a.v - b.v) }
        mutating func scale(by k: Double) { v *= Float(k) }
        var magnitudeSquared: Double { Double((v * v).sum()) }
    }
}
