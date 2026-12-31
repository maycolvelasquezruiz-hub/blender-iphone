import SwiftUI
import UIKit

/// Arriba: salir, deshacer, rehacer y guardar.
struct BarraEditor: View {
    @Environment(Taller.self) private var t

    var body: some View {
        HStack {
            Button { t.alCancelar?() } label: { Text("Cancelar").font(.system(size: 16, weight: .semibold)).padding(.horizontal, 17).frame(height: 44).contentShape(.capsule) }
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityIdentifier("editorCancelar")
            Spacer()
            HStack(spacing: 0) {
                vuelta("arrow.uturn.backward", "Deshacer", t.puedeDeshacer) { t.deshacer() }
                vuelta("arrow.uturn.forward", "Rehacer", t.puedeRehacer) { t.rehacer() }
            }
            .glassEffect(.regular.interactive(), in: .capsule)
            Spacer()
            guardar
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .disabled(t.guardando || t.borrando)
        .environment(\.colorScheme, .dark)
    }

    private func vuelta(_ i: String, _ n: String, _ si: Bool, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) { Image(systemName: i).font(.system(size: 17, weight: .semibold)).frame(width: 50, height: 44).contentShape(.rect) }
            .opacity(si ? 1 : 0.35).disabled(!si).accessibilityLabel(n).accessibilityIdentifier(n.lowercased())
    }

    @ViewBuilder private var guardar: some View {
        let cara = ZStack {
            Text("Guardar").font(.system(size: 16, weight: .semibold)).opacity(t.guardando ? 0 : 1)
            if t.guardando { if let a = t.avance { Text("\(Int(a * 100)) %").font(.system(size: 16, weight: .semibold)).monospacedDigit() } else { ProgressView().tint(.black) } }
        }
        .foregroundStyle(.black).padding(.horizontal, 17).frame(height: 44)
        .background(.white.opacity(t.tocada ? 1 : 0.45), in: .capsule).contentShape(.capsule)
        Group {
            if t.puedeReemplazar {
                Menu {
                    Button("Guardar una copia", systemImage: "plus.square.on.square") { t.alGuardar?(true) }
                    Button("Reemplazar la original", systemImage: "arrow.triangle.2.circlepath") { t.alGuardar?(false) }
                    Text("Si la reemplazas, siempre puedes volver a la original.")
                } label: { cara }
            } else {
                Button { t.alGuardar?(true) } label: { cara }
            }
        }
        .glassEffect(.clear.interactive(), in: .capsule)
        .disabled(!t.tocada)
        .accessibilityLabel("Guardar").accessibilityIdentifier("editorGuardar")
    }
}

/// Abajo: las herramientas y lo que tiene cada una.
struct MandosEditor: View {
    static let rojo = UIColor(red: 1, green: 0.2, blue: 0.3, alpha: 1)
    @Environment(Taller.self) private var t
    @Namespace private var burbuja

    var body: some View {
        VStack(spacing: 12) {
            Group {
                switch t.modo {
                case .cortar: PanelCortar()
                case .sonido: PanelSonido()
                case .girar: PanelGirar()
                case .luz: PanelLuz()
                case .filtros: PanelFiltros()
                case .dibujar: PanelDibujar()
                case .texto: PanelTexto()
                case .sticker: PanelSticker()
                case .borrar: PanelBorrar()
                }
            }
            .transition(.opacity)
            modos
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .disabled(t.guardando || t.borrando)
        .environment(\.colorScheme, .dark)
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .topTrailing) { comparar.offset(y: -58) }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { t.alMedir?($0) }
    }

    private var modos: some View {
        HStack(spacing: 0) {
            ForEach(t.modos) { m in
                let si = t.modo == m
                Button { withAnimation(.snappy(duration: 0.3)) { t.modo = m } } label: {
                    VStack(spacing: 4) {
                        Image(systemName: m.icono).font(.system(size: 19, weight: .medium)).frame(height: 23)
                        Text(m.nombre).font(.system(size: 10.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .opacity(si ? 1 : 0.78)
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .background { if si { Capsule().fill(.white.opacity(0.2)).matchedGeometryEffect(id: "modo", in: burbuja) } }
                    .contentShape(.capsule)
                }
                .accessibilityLabel(m.nombre).accessibilityIdentifier("modo-\(m.nombre)").accessibilityAddTraits(si ? .isSelected : [])
            }
        }
        .padding(5)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.horizontal, 12)
    }

    /// Mantener presionado para ver cómo era.
    @ViewBuilder private var comparar: some View {
        if t.video != nil {
            Button { t.alJugar?() } label: {
                Image(systemName: t.andando ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .bold)).contentTransition(.symbolEffect(.replace)).frame(width: 46, height: 46).contentShape(.circle)
            }
            .glassEffect(.regular.interactive(), in: .circle).padding(.trailing, 14)
            .accessibilityLabel(t.andando ? "Pausar" : "Reproducir").accessibilityIdentifier("jugarEditor")
        } else if t.tocada, [.luz, .filtros, .borrar].contains(t.modo) {
            Image(systemName: "square.split.2x1").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).contentShape(.circle)
                .glassEffect(.regular.interactive(), in: .circle)
                .onLongPressGesture(minimumDuration: 60, maximumDistance: 200) {} onPressingChanged: { t.comparando = $0 }
                .padding(.trailing, 14)
                .accessibilityLabel("Mantén para ver la original").accessibilityIdentifier("comparar")
        }
    }
}

// MARK: - Piezas

/// Una regla de vidrio: se arrasta hacia los lados. Dos toques la devuelven a cero.
struct Regla: View {
    var valor: Float
    var minimo: Float = -1
    var maximo: Float = 1
    var pasos = 40
    var mover: (Float) -> Void
    var fin: () -> Void
    @State private var inicio: Float?
    @State private var golpe = 0

    var body: some View {
        GeometryReader { g in
            let m: CGFloat = 26, w = g.size.width - m * 2
            let x: (Float) -> CGFloat = { m + CGFloat(($0 - minimo) / (maximo - minimo)) * w }
            ZStack(alignment: .topLeading) {
                Canvas { c, t in
                    let cero = x(0)
                    for i in 0...pasos {
                        let px = m + w * CGFloat(i) / CGFloat(pasos), fuerte = i % 5 == 0
                        let dentro = (px >= min(cero, x(valor)) - 0.5) && (px <= max(cero, x(valor)) + 0.5)
                        let h: CGFloat = fuerte ? 18 : 11
                        c.fill(Path(roundedRect: CGRect(x: px - 0.75, y: (t.height - h) / 2, width: 1.5, height: h), cornerRadius: 0.75), with: .color(.white.opacity(dentro ? 0.95 : fuerte ? 0.6 : 0.34)))
                    }
                }
                Capsule().fill(.white).frame(width: 4, height: 32).shadow(color: .black.opacity(0.35), radius: 3)
                    .scaleEffect(inicio == nil ? 1 : 1.12).offset(x: x(valor) - 2, y: (g.size.height - 32) / 2)
            }
            .contentShape(.capsule)
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { d in
                    if inicio == nil { inicio = valor }
                    var v = min(max((inicio ?? 0) + Float(d.translation.width / w) * (maximo - minimo), minimo), maximo)
                    if abs(v) < (maximo - minimo) * 0.009 { v = 0 }
                    let antes = Int((valor / (maximo - minimo) * Float(pasos)).rounded()), ahora = Int((v / (maximo - minimo) * Float(pasos)).rounded())
                    if antes != ahora { golpe += 1 }
                    if v != valor { mover(v) }
                }
                .onEnded { _ in
                    inicio = nil
                    fin()
                })
            .onTapGesture(count: 2) {
                mover(0)
                fin()
                golpe += 1
            }
        }
        .frame(height: 54)
        .glassEffect(.regular.interactive(), in: .capsule)
        .sensoryFeedback(.selection, trigger: golpe)
        .accessibilityElement()
        .accessibilityIdentifier("regla")
        .accessibilityValue("\(Int((valor * 100).rounded()))")
        .accessibilityAdjustableAction { d in
            mover(min(max(valor + (d == .increment ? 0.05 : -0.05) * (maximo - minimo), minimo), maximo))
            fin()
        }
    }
}

private struct BotonRedondo: View {
    var icono: String
    var nombre: String
    var activo = false
    var hacer: () -> Void
    var body: some View {
        Button(action: hacer) {
            Image(systemName: icono).font(.system(size: 18, weight: .semibold)).foregroundStyle(activo ? .black : .white).frame(width: 50, height: 50)
                .background { if activo { Circle().fill(.white) } }.contentShape(.circle)
        }
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(nombre)
    }
}

private struct Pastilla: View {
    var texto: String
    var activa: Bool
    var hacer: () -> Void
    var body: some View {
        Button(action: hacer) {
            Text(texto).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(activa ? .black : .white).padding(.horizontal, 15).frame(height: 38)
                .background { if activa { Capsule().fill(.white) } }.contentShape(.capsule)
        }
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityAddTraits(activa ? .isSelected : [])
    }
}

/// Una línea gruesa para elegir un tamaño.
private struct Grosor: View {
    var texto: String
    @Binding var valor: CGFloat
    var body: some View {
        HStack(spacing: 14) {
            Text(texto).font(.system(size: 14.5, weight: .semibold))
            Slider(value: $valor, in: 0...1).tint(.white)
            Circle().fill(.white).frame(width: 5 + 19 * valor, height: 5 + 19 * valor).frame(width: 26, height: 26)
        }
        .padding(.horizontal, 18).frame(height: 50)
        .glassEffect(.regular, in: .capsule)
    }
}

private struct BotonBlanco: View {
    var texto: String
    var icono: String
    var ocupado = false
    var hacer: () -> Void
    @Environment(\.isEnabled) private var vale
    var body: some View {
        Button(action: hacer) {
            Group { if ocupado { HStack(spacing: 10) { ProgressView().tint(.black); Text("Borrando…") } } else { Label(texto, systemImage: icono) } }
                .font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 52)
                .background(.white.opacity(vale || ocupado ? 1 : 0.4), in: .capsule).contentShape(.capsule)
        }
        .glassEffect(.clear.interactive(), in: .capsule)
    }
}

// MARK: - Cortar y sonido (videos)

private struct PanelCortar: View {
    @Environment(Taller.self) private var t
    private static let velocidades: [(String, Double)] = [("0.25×", 0.25), ("0.5×", 0.5), ("0.75×", 0.75), ("1×", 1), ("1.25×", 1.25), ("1.5×", 1.5), ("2×", 2), ("3×", 3), ("4×", 4)]

    var body: some View {
        let x = t.receta.tiempo
        VStack(spacing: 13) {
            HStack {
                Text(Fecha.duracion(x.desde) + " – " + Fecha.duracion(x.hasta)).opacity(0.75)
                Spacer()
                Text("Queda de \(reloj(x.dura))")
            }
            .font(.system(size: 13, weight: .semibold)).monospacedDigit().padding(.horizontal, 20)
            TiraCorte().frame(height: 56).padding(.horizontal, 14)
            ScrollViewReader { sv in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Image(systemName: "speedometer").font(.system(size: 17, weight: .semibold)).opacity(0.8).padding(.trailing, 2)
                        ForEach(Self.velocidades, id: \.1) { v in
                            Pastilla(texto: v.0, activa: x.velocidad == v.1) { withAnimation(.snappy(duration: 0.2)) { t.hacer { $0.tiempo.velocidad = v.1 } } }.id(v.1)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollClipDisabled()
                .onAppear { sv.scrollTo(x.velocidad, anchor: .center) }
            }
        }
        .sensoryFeedback(.selection, trigger: x.velocidad)
    }

    private func reloj(_ s: Double) -> String { s < 60 ? String(format: "%.1f s", s) : Fecha.duracion(s) }
}

/// Los cuadros del video con una manija en cada punta.
private struct TiraCorte: View {
    @Environment(Taller.self) private var t
    @State private var inicio: Double?

    var body: some View {
        GeometryReader { g in
            let x = t.receta.tiempo, m: CGFloat = 18, w = g.size.width - m * 2, h = g.size.height
            let px: (Double) -> CGFloat = { m + CGFloat($0 / max(x.total, 0.01)) * w }
            let a = px(x.desde), b = px(x.hasta)
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(0..<10, id: \.self) { i in
                        Group { if t.cuadros.indices.contains(i) { Image(uiImage: t.cuadros[i]).resizable().scaledToFill() } else { Color.white.opacity(0.1) } }
                            .frame(width: w / 10, height: h - 8).clipped()
                    }
                }
                .clipShape(.rect(cornerRadius: 9, style: .continuous))
                .offset(x: m, y: 4)
                Color.black.opacity(0.6).frame(width: max(0, a - m), height: h - 8).offset(x: m, y: 4)
                Color.black.opacity(0.6).frame(width: max(0, m + w - b), height: h - 8).offset(x: b, y: 4)
                // El marco blanco con sus manijas
                RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(.white, lineWidth: 4).frame(width: b - a + m * 2, height: h).offset(x: a - m)
                    .allowsHitTesting(false)
                manija("chevron.compact.left", redonda: .leading).offset(x: a - m)
                    .gesture(arrastre(w, x.total, { x.desde }) { s in t.cambiar { $0.tiempo.desde = min(max(0, s), $0.tiempo.hasta - minimo($0.tiempo)) }; t.alIr?(t.receta.tiempo.desde, false) })
                    .accessibilityIdentifier("manijaInicio")
                manija("chevron.compact.right", redonda: .trailing).offset(x: b)
                    .gesture(arrastre(w, x.total, { x.hasta }) { s in t.cambiar { $0.tiempo.hasta = max(min($0.tiempo.total, s), $0.tiempo.desde + minimo($0.tiempo)) }; t.alIr?(t.receta.tiempo.hasta, false) })
                    .accessibilityIdentifier("manijaFin")
                Capsule().fill(.white).frame(width: 4, height: h + 8).shadow(color: .black.opacity(0.5), radius: 2)
                    .offset(x: min(max(px(t.va), a), b) - 2, y: -4).allowsHitTesting(false)
            }
            // Siempre del ancho entero: si no, al correr una manija la otra quedaba fuera de alcance.
            .frame(width: g.size.width, height: h, alignment: .topLeading)
            .contentShape(.rect.inset(by: -14))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { d in
                    if t.andando { t.alJugar?() }
                    t.alIr?(min(max(Double((d.location.x - m) / w) * x.total, x.desde), x.hasta), false)
                }
                .onEnded { d in t.alIr?(min(max(Double((d.location.x - m) / w) * x.total, x.desde), x.hasta), true) })
        }
    }

    private func minimo(_ x: Tiempo) -> Double { min(0.3, x.total) }

    private func manija(_ i: String, redonda: HorizontalEdge) -> some View {
        UnevenRoundedRectangle(cornerRadii: redonda == .leading ? .init(topLeading: 13, bottomLeading: 13) : .init(bottomTrailing: 13, topTrailing: 13), style: .continuous).fill(.white)
            .overlay { Image(systemName: i).font(.system(size: 20, weight: .heavy)).foregroundStyle(.black.opacity(0.7)) }
            .frame(width: 18).contentShape(.rect.inset(by: -12))
    }

    private func arrastre(_ w: CGFloat, _ total: Double, _ de: @escaping () -> Double, _ mover: @escaping (Double) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { d in
                if inicio == nil {
                    inicio = de()
                    if t.andando { t.alJugar?() }
                }
                mover((inicio ?? 0) + Double(d.translation.width / w) * total)
            }
            .onEnded { _ in
                inicio = nil
                t.anotar()
                t.alIr?(t.receta.tiempo.desde, true)
                if !t.andando { t.alJugar?() }
            }
    }
}

private struct PanelSonido: View {
    @Environment(Taller.self) private var t

    var body: some View {
        let x = t.receta.tiempo, c = x.cancion.flatMap { id in Musica.uno.canciones.first { $0.id == id } }
        VStack(spacing: 11) {
            Button { t.alPedirMusica?() } label: {
                HStack(spacing: 12) {
                    if let c {
                        Caratula(cancion: c, lado: 38)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.titulo).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                            Text("Toca para cambiarla").font(.caption).opacity(0.7)
                        }
                    } else {
                        Image(systemName: "music.note").font(.system(size: 18, weight: .semibold))
                        Text("Ponerle una canción de tu música").font(.system(size: 15.5, weight: .semibold))
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.bold)).opacity(0.6)
                }
                .padding(.leading, c == nil ? 18 : 9).padding(.trailing, 18).frame(height: 54).contentShape(.capsule)
            }
            .glassEffect(.regular.interactive(), in: .capsule).accessibilityIdentifier("elegirMusica")
            if let c {
                volumen("Canción", "music.note", x.volumenCancion) { v in t.cambiar { $0.tiempo.volumenCancion = v } }
                if c.duracion > 5 {
                    HStack(spacing: 12) {
                        Text("Empieza en").font(.system(size: 14, weight: .semibold))
                        Desliza(valor: x.desdeCancion / c.duracion) { v in t.cambiar { $0.tiempo.desdeCancion = min(v * c.duracion, c.duracion - 2) } } fin: { t.anotar() }
                        Text(Fecha.duracion(x.desdeCancion)).font(.system(size: 13, weight: .semibold)).monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                    .padding(.horizontal, 18).frame(height: 48).glassEffect(.regular, in: .capsule)
                }
            }
            volumen("Video", x.volumen == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", x.volumen) { v in t.cambiar { $0.tiempo.volumen = v < 0.03 ? 0 : v } }
        }
        .padding(.horizontal, 14)
    }

    private func volumen(_ n: String, _ i: String, _ v: Float, _ mover: @escaping (Float) -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: i).font(.system(size: 15, weight: .semibold)).frame(width: 24)
            Text(n).font(.system(size: 14, weight: .semibold)).frame(width: 62, alignment: .leading)
            Desliza(valor: Double(v)) { mover(Float($0)) } fin: { t.anotar() }
            Text("\(Int((v * 100).rounded()))").font(.system(size: 13, weight: .semibold)).monospacedDigit().frame(width: 30, alignment: .trailing)
        }
        .padding(.horizontal, 18).frame(height: 48).glassEffect(.regular, in: .capsule)
    }
}

/// Un deslizador que recién avisa al soltar: rearmar el sonido a cada rato lo cortaría.
private struct Desliza: View {
    var valor: Double
    var mover: (Double) -> Void
    var fin: () -> Void
    @State private var moviendo: Double?
    var body: some View {
        Slider(value: Binding(get: { moviendo ?? valor }, set: { moviendo = $0 }), in: 0...1) { tocando in
            guard !tocando, let m = moviendo else { return }
            mover(m)
            fin()
            moviendo = nil
        }
        .tint(.white)
    }
}

/// La lista de tu música, para ponerle una al video.
struct ElegirMusica: View {
    @Environment(Musica.self) private var musica
    var elegir: (Cancion?) -> Void
    var body: some View {
        NavigationStack {
            List {
                Button { elegir(nil) } label: { Label("Sin música", systemImage: "speaker.slash").frame(height: 40) }
                ForEach(musica.canciones) { c in
                    Button { elegir(c) } label: {
                        HStack(spacing: 13) {
                            Caratula(cancion: c, lado: 46)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.titulo).lineLimit(1)
                                Text(c.autor).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Text(Medida.tiempo(c.duracion)).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .contentShape(.rect)
                    }
                    .accessibilityIdentifier("cancionVideo")
                }
                if musica.canciones.isEmpty { Text("Todavía no tienes canciones. En Bajar, elige «Solo música» y aparecerán aquí.").foregroundStyle(.secondary) }
            }
            .buttonStyle(.plain)
            .scrollContentBackground(.hidden)
            .navigationTitle("Tu música")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { await musica.reconocer() }
    }
}

// MARK: - Luz

private struct PanelLuz: View {
    @Environment(Taller.self) private var t

    var body: some View {
        VStack(spacing: 13) {
            ScrollViewReader { sv in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        boton("Auto", activo: t.esAuto, id: -1) { Image(systemName: "wand.and.sparkles") } hacer: { withAnimation(.snappy) { t.auto() } }
                        ForEach(Perilla.allCases, id: \.self) { p in
                            let v = Int((t.receta.luz[p] * 100).rounded()), si = t.perilla == p
                            boton(p.nombre, activo: si, id: p.rawValue) {
                                if v != 0 { Text(v > 0 ? "+\(v)" : "\(v)").font(.system(size: 16, weight: .bold)).monospacedDigit() } else { Image(systemName: p.icono) }
                            } hacer: { withAnimation(.snappy(duration: 0.25)) { t.perilla = p; sv.scrollTo(p.rawValue, anchor: .center) } }
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .scrollClipDisabled()
            }
            Regla(valor: t.receta.luz[t.perilla], minimo: t.perilla.minimo) { v in t.cambiar { $0.luz[t.perilla] = v } } fin: { t.anotar() }
                .padding(.horizontal, 14)
        }
    }

    private func boton(_ n: String, activo: Bool, id: Int, @ViewBuilder _ cara: () -> some View, hacer: @escaping () -> Void) -> some View {
        let c = cara()
        return Button(action: hacer) {
            VStack(spacing: 6) {
                c.font(.system(size: 19, weight: .medium)).foregroundStyle(activo ? .black : .white).frame(width: 52, height: 52)
                    .background { if activo { Circle().fill(.white) } }
                    .glassEffect(.regular.interactive(), in: .circle)
                Text(n).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).fixedSize().opacity(activo ? 1 : 0.8)
            }
            .frame(width: 64).contentShape(.rect)
        }
        .id(id)
        .accessibilityLabel(n).accessibilityIdentifier("luz-\(n)").accessibilityAddTraits(activo ? .isSelected : [])
    }
}

// MARK: - Filtros

private struct PanelFiltros: View {
    @Environment(Taller.self) private var t

    var body: some View {
        VStack(spacing: 13) {
            ScrollViewReader { sv in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        ForEach(Filtro.todos.indices, id: \.self) { i in
                            let si = t.receta.filtro == i
                            Button {
                                withAnimation(.snappy(duration: 0.25)) {
                                    t.hacer { r in
                                        if r.filtro != i { r.fuerza = 1 }
                                        r.filtro = i
                                    }
                                    sv.scrollTo(i, anchor: .center)
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    Group {
                                        if t.miniaturas.indices.contains(i) { Image(uiImage: t.miniaturas[i]).resizable().scaledToFill() } else { Color.white.opacity(0.12) }
                                    }
                                    .frame(width: 62, height: 62).clipShape(.rect(cornerRadius: 17, style: .continuous))
                                    .overlay { RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(.white, lineWidth: si ? 2.5 : 0) }
                                    .padding(1)
                                    Text(Filtro.todos[i].nombre).font(.system(size: 11.5, weight: .semibold)).opacity(si ? 1 : 0.75)
                                }
                                .contentShape(.rect)
                            }
                            .id(i)
                            .accessibilityLabel(Filtro.todos[i].nombre).accessibilityIdentifier("filtro-\(i)").accessibilityAddTraits(si ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .onAppear { sv.scrollTo(t.receta.filtro, anchor: .center) }
            }
            Regla(valor: t.receta.fuerza, minimo: 0) { v in t.cambiar { $0.fuerza = v } } fin: { t.anotar() }
                .padding(.horizontal, 14)
                .opacity(t.receta.filtro == 0 ? 0.35 : 1).disabled(t.receta.filtro == 0)
        }
        .sensoryFeedback(.selection, trigger: t.receta.filtro)
    }
}

// MARK: - Girar

private struct PanelGirar: View {
    @Environment(Taller.self) private var t
    private static let formas: [(String, CGFloat)] = [("1:1", 1), ("4:5", 0.8), ("3:4", 0.75), ("9:16", 9.0 / 16), ("2:3", 2.0 / 3), ("5:4", 1.25), ("4:3", 4.0 / 3), ("16:9", 16.0 / 9), ("3:2", 1.5)]

    var body: some View {
        let c = t.receta.corte
        VStack(spacing: 24) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Pastilla(texto: "Libre", activa: c.forma == nil) { withAnimation { t.forma(nil) } }
                    Pastilla(texto: "Original", activa: c.forma.map { abs($0 - original) < 0.001 } ?? false) { withAnimation { t.forma(original) } }
                    ForEach(Self.formas, id: \.0) { f in
                        Pastilla(texto: f.0, activa: c.forma.map { abs($0 - f.1) < 0.001 } ?? false) { withAnimation { t.forma(f.1) } }
                    }
                }
                .padding(.horizontal, 14)
            }
            .scrollClipDisabled()
            HStack(spacing: 10) {
                BotonRedondo(icono: "rotate.left", nombre: "Girar un cuarto") { t.cuarto() }.accessibilityIdentifier("cuarto")
                VStack(spacing: 0) {
                    Regla(valor: Float(c.fino / (.pi / 4)), pasos: 36) { v in
                        t.cambiar { $0.corte.inclinar(CGFloat(v) * .pi / 4, en: t.foto.tam) }
                    } fin: { t.anotar() }
                }
                .overlay(alignment: .top) {
                    if abs(c.fino) > 0.0005 {
                        Text(String(format: "%.1f°", c.fino * 180 / .pi)).font(.system(size: 12, weight: .bold)).monospacedDigit().offset(y: -17).allowsHitTesting(false)
                    }
                }
                BotonRedondo(icono: "arrow.trianglehead.left.and.right.righttriangle.left.righttriangle.right", nombre: "Voltear", activo: t.receta.espejo) { t.voltear() }.accessibilityIdentifier("voltear")
            }
            .padding(.horizontal, 14)
        }
    }

    private var original: CGFloat {
        let f = t.foto.tam.width / t.foto.tam.height
        return t.receta.corte.cuartos % 2 == 0 ? f : 1 / f
    }
}

// MARK: - Dibujar

private struct PanelDibujar: View {
    @Environment(Taller.self) private var t
    @Namespace private var burbuja

    var body: some View {
        @Bindable var t = t
        VStack(spacing: 12) {
            Colores(elegido: t.colorPluma) { c in
                t.colorPluma = c
                if t.pluma == .goma { t.pluma = .lapicero }
            }
            HStack(spacing: 0) {
                pluma(.lapicero, "pencil.tip", "Lapicero")
                pluma(.marcador, "paintbrush.pointed.fill", "Pincel")
                pluma(.resaltador, "highlighter", "Resaltador")
                pluma(.lapiz, "pencil", "Lápiz")
                pluma(.goma, "eraser.fill", "Borrador")
            }
            .padding(4)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.horizontal, 14)
            Grosor(texto: "Tamaño", valor: $t.grosorPluma).padding(.horizontal, 14)
        }
    }

    private func pluma(_ p: Taller.Pluma, _ i: String, _ n: String) -> some View {
        let si = t.pluma == p
        return Button { withAnimation(.snappy(duration: 0.25)) { t.pluma = p } } label: {
            Image(systemName: i).font(.system(size: 19, weight: .medium)).foregroundStyle(si ? .black : .white).frame(maxWidth: .infinity).frame(height: 44)
                .background { if si { Capsule().fill(.white).matchedGeometryEffect(id: "pluma", in: burbuja) } }.contentShape(.capsule)
        }
        .accessibilityLabel(n).accessibilityAddTraits(si ? .isSelected : [])
    }
}

// MARK: - Texto

private struct PanelTexto: View {
    @Environment(Taller.self) private var t

    private var letrero: Letrero? {
        guard case let .texto(l)? = t.adorno(t.elegido)?.que else { return nil }
        return l
    }

    var body: some View {
        VStack(spacing: 13) {
            if let l = letrero, let id = t.elegido {
                Colores(elegido: l.color) { c in cambiar(id) { $0.color = c } }
                HStack(spacing: 8) {
                    accion("keyboard", "Editar") { t.alPedirTexto?(id) }
                    accion("textformat", "Letra") { cambiar(id) { $0.letra = ($0.letra + 1) % Letrero.letras.count } }
                    accion("character.textbox", "Estilo") { cambiar(id) { $0.estilo = Letrero.Estilo(rawValue: ($0.estilo.rawValue + 1) % 4) ?? .solo } }
                    accion("plus", "Otro") { t.elegido = nil; t.alPedirTexto?(nil) }
                }
                .padding(.horizontal, 14)
            } else {
                Text(t.receta.adornos.isEmpty ? "Escribe algo y ponlo donde quieras" : "Toca un texto para moverlo o cambiarlo").font(.subheadline).opacity(0.8)
                BotonBlanco(texto: "Agregar texto", icono: "plus") { t.alPedirTexto?(nil) }.padding(.horizontal, 14).accessibilityIdentifier("agregarTexto")
            }
        }
    }

    private func cambiar(_ id: UUID, _ f: (inout Letrero) -> Void) {
        t.tocarAdorno(id) { a in
            guard case var .texto(l) = a.que else { return }
            let antes = l.medida.width
            f(&l)
            a.ancho *= l.medida.width / antes
            a.que = .texto(l)
        }
    }

    private func accion(_ i: String, _ n: String, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) {
            Label(n, systemImage: i).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity).frame(height: 48).contentShape(.capsule)
        }
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

// MARK: - Stickers

private struct PanelSticker: View {
    @Environment(Taller.self) private var t
    private static let emojis = ["❤️", "😂", "😍", "🥰", "😎", "🤣", "😊", "😘", "🥳", "😭", "😮", "😡", "🤔", "🙄", "😴", "🤪", "😏", "🥺", "🤯", "😇", "👍", "👏", "🙌", "💪", "🙏", "✌️", "🤙", "👊", "👌", "🫶", "🔥", "✨", "⭐️", "🌟",
                                 "💯", "🎉", "🎊", "🎈", "🎁", "🎂", "🎄", "🎅", "👑", "💎", "💰", "🏆", "⚽️", "🎮", "🎵", "🎧", "📸", "🎬", "🌈", "☀️", "🌙", "🌊", "🌴", "🌵", "🌹", "🌻", "🦋", "🐶", "🐱", "🐼", "🦁", "🐠", "🦑",
                                 "🐙", "🦈", "🐬", "⚓️", "🚤", "⛵️", "🏝️", "✈️", "🚗", "🏍️", "🍕", "🍔", "🍟", "🌮", "🍣", "🍦", "🍩", "🍺", "🍹", "☕️", "🇵🇪", "💋", "💔", "💥", "💫", "💦", "👀", "🕶️", "🧢", "💀", "👻", "🤖", "👽"]

    var body: some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: [GridItem(.fixed(50), spacing: 4), GridItem(.fixed(50))], spacing: 4) {
                    ForEach(Self.emojis, id: \.self) { e in
                        Button { t.poner(.emoji(e), ancho: 0.24) } label: { Text(e).font(.system(size: 36)).frame(width: 50, height: 50).contentShape(.rect) }
                            .accessibilityIdentifier("emoji")
                    }
                }
                .padding(.horizontal, 14)
            }
            .frame(height: 104)
            Button { t.alPedirSticker?() } label: {
                Label("Hacer uno con una foto", systemImage: "person.crop.rectangle.badge.plus").font(.system(size: 15.5, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 50).contentShape(.capsule)
            }
            .glassEffect(.regular.interactive(), in: .capsule).padding(.horizontal, 14).accessibilityIdentifier("stickerDeFoto")
        }
        .sensoryFeedback(.impact(weight: .light), trigger: t.receta.adornos.count)
    }
}

// MARK: - Borrar

private struct PanelBorrar: View {
    @Environment(Taller.self) private var t
    @Namespace private var burbuja

    var body: some View {
        @Bindable var t = t
        VStack(spacing: 11) {
            Text(["Toca lo que quieres quitar", "Pinta lo que quieres quitar y toca Borrar", "Encierra lo que quieres quitar"][t.marcador.rawValue]).font(.subheadline).opacity(0.85)
            HStack(spacing: 0) {
                modo(.tocar, "hand.tap", "Tocar")
                modo(.pincel, "paintbrush.pointed", "Pincel")
                modo(.lazo, "lasso", "Lazo")
            }
            .padding(4)
            .glassEffect(.regular.interactive(), in: .capsule)
            if t.marcador == .pincel { Grosor(texto: "Tamaño", valor: $t.grosorPincel) }
            HStack(spacing: 10) {
                if t.hayMarca, !t.borrando { BotonRedondo(icono: "xmark", nombre: "Quitar la marca") { t.alSoltarMarca?() } }
                BotonBlanco(texto: "Borrar", icono: "eraser.fill", ocupado: t.borrando) { t.alBorrar?() }.disabled(!t.hayMarca || t.borrando).accessibilityIdentifier("borrarMarcado")
            }
        }
        .padding(.horizontal, 14)
        .animation(.snappy(duration: 0.25), value: t.hayMarca)
    }

    private func modo(_ m: Taller.Marcador, _ i: String, _ n: String) -> some View {
        let si = t.marcador == m
        return Button { withAnimation(.snappy(duration: 0.25)) { t.marcador = m } } label: {
            Label(n, systemImage: i).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(si ? .black : .white).frame(maxWidth: .infinity).frame(height: 40)
                .background { if si { Capsule().fill(.white).matchedGeometryEffect(id: "marcador", in: burbuja) } }.contentShape(.capsule)
        }
        .accessibilityIdentifier("marcador-\(n)").accessibilityAddTraits(si ? .isSelected : [])
    }
}
