import AVFoundation
import CoreImage
import Photos
import SwiftUI
import UIKit

/// La película en vivo, mientras se arma: lo mismo que se va a guardar, pero en chico.
@MainActor
final class Funcion: NSObject {
    let p: Pelicula
    let lienzo = LienzoMetal(brilla: false, transparente: false)
    private var reloj: CADisplayLink?
    private var inicio = 0.0
    private var musica: AVPlayer?
    private var cual: UUID?
    private var vivos: [Int: Vivo] = [:]
    private var pintado = ""

    /// Un video de la película mientras se ve.
    private final class Vivo {
        let jugador: AVPlayer
        let salida: AVPlayerItemVideoOutput
        var editable: VideoEditable?
        var cuadro: CIImage?
        init(_ a: AVAsset) {
            salida = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()])
            let i = AVPlayerItem(asset: a)
            i.add(salida)
            jugador = AVPlayer(playerItem: i)
            Task { @MainActor in self.editable = await VideoEditable(a) }
        }
        func ver() -> CIImage? {
            let t = salida.itemTime(forHostTime: CACurrentMediaTime())
            if salida.hasNewPixelBuffer(forItemTime: t), let b = salida.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: nil), let e = editable { cuadro = e.enderezar(CIImage(cvPixelBuffer: b, options: e.brilla ? [.toneMapHDRtoSDR: true] : nil)) }
            return cuadro
        }
    }

    init(_ p: Pelicula) {
        self.p = p
        super.init()
        lienzo.isUserInteractionEnabled = false
    }

    func prender() {
        guard reloj == nil else { return }
        let r = CADisplayLink(target: self, selector: #selector(tic))
        r.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        r.add(to: .main, forMode: .common)
        reloj = r
        Musica.callar()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    func apagar() {
        reloj?.invalidate()
        reloj = nil
        musica?.pause()
        musica = nil
        for v in vivos.values { v.jugador.pause() }
        vivos = [:]
        Sonido.soltar()
    }

    func jugar(_ si: Bool) {
        p.andando = si
        if si {
            if p.va >= p.dura - 0.05 { p.va = 0 }
            inicio = CACurrentMediaTime() - p.va
            sonar()
        } else {
            musica?.pause()
            for v in vivos.values { v.jugador.pause() }
        }
    }

    func ir(_ t: Double) {
        p.va = min(max(0, t), p.dura)
        inicio = CACurrentMediaTime() - p.va
        vivos = [:]
        pintado = ""
        if p.andando { sonar() }
    }

    /// La canción, desde donde va la película.
    func sonar() {
        guard let c = p.cancion else {
            musica?.pause()
            musica = nil
            cual = nil
            return
        }
        if cual != c.id {
            cual = c.id
            musica?.pause()
            musica = nil
            Task {
                guard let u = await VideoEditable.leible(c), cual == c.id else { return }
                musica = AVPlayer(url: u)
                sonar()
            }
            return
        }
        guard let m = musica else { return }
        let t = p.va.truncatingRemainder(dividingBy: max(1, c.duracion))
        m.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        if p.andando { m.play() }
    }

    @objc private func tic() {
        guard p.lista, !p.cosas.isEmpty, !p.guardando else { return }
        if p.andando {
            p.va = CACurrentMediaTime() - inicio
            if p.va >= p.dura {
                p.va = 0
                inicio = CACurrentMediaTime()
                vivos = [:]
                sonar()
            }
        }
        let t = p.va, turnos = p.turnos
        var pintor = p.pintor
        let largo: CGFloat = 960
        pintor.tam = p.forma >= 1 ? CGSize(width: largo, height: (largo / p.forma).rounded()) : CGSize(width: (largo * p.forma).rounded(), height: largo)
        var hayVideo = false
        for u in turnos where p.cosas[u.i].esVideo {
            let cerca = t > u.entra - 1 && t < u.sale
            if cerca, let a = p.cosas[u.i].video {
                let v = vivos[u.i] ?? Vivo(a)
                vivos[u.i] = v
                v.jugador.isMuted = !p.sonidoVideos
                if t >= u.entra {
                    hayVideo = true
                    let va = v.jugador.currentTime().seconds
                    if p.andando { if v.jugador.rate == 0 { v.jugador.play() } } else if abs(va - (t - u.entra)) > 0.15 { v.jugador.seek(to: CMTime(seconds: t - u.entra, preferredTimescale: 600)) }
                }
            } else if let v = vivos[u.i] {
                v.jugador.pause()
                vivos[u.i] = nil
            }
        }
        // En pausa y sin cambios no hace falta volver a pintar.
        let clave = "\(t) \(p.paso) \(p.forma) \(p.mueve) \(p.segundos) \(p.cosas.map(\.id))"
        guard p.andando || hayVideo || clave != pintado else { return }
        pintado = clave
        lienzo.mostrar(pintor.pintar(t) { n, _ in
            guard p.cosas.indices.contains(n) else { return nil }
            return vivos[n]?.ver() ?? p.cosas[n].chica
        })
    }
}

private struct VistaFuncion: UIViewRepresentable {
    var f: Funcion
    func makeUIView(context: Context) -> LienzoMetal { f.lienzo }
    func updateUIView(_ v: LienzoMetal, context: Context) {}
}

struct TallerPelicula: View {
    @State private var p: Pelicula
    @State private var f: Funcion
    @State private var parte = 0
    @State private var elegida: UUID?
    @State private var eligiendoMusica = false
    @State private var borroso: UIImage?
    @State private var moviendo = false

    init(_ a: [PHAsset]) {
        let p = Pelicula(a)
        _p = State(initialValue: p)
        _f = State(initialValue: Funcion(p))
    }

    var body: some View {
        VStack(spacing: 12) {
            BarraCrear(titulo: "Película", guardando: p.guardando, avance: p.avance, puede: p.lista && !p.cosas.isEmpty) { guardar() }
            GeometryReader { x in
                let k = min(x.size.width / p.forma, x.size.height), t = CGSize(width: k * p.forma, height: k)
                VistaFuncion(f: f).frame(width: t.width, height: t.height)
                    .overlay { if !p.lista { ZStack { Color.black.opacity(0.4); ProgressView(value: Double(p.listas), total: Double(max(1, p.cosas.count))).tint(.white).frame(width: 140) } } }
                    .overlay { if p.lista, !p.andando { Image(systemName: "play.fill").font(.system(size: 30, weight: .bold)).padding(24).glassEffect(.regular, in: .circle).allowsHitTesting(false) } }
                    .clipShape(.rect(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
                    .contentShape(.rect).onTapGesture { f.jugar(!p.andando) }
                    .position(x: x.size.width / 2, y: x.size.height / 2)
                    .accessibilityIdentifier("funcion")
            }
            .padding(.horizontal, 14)
            HStack(spacing: 12) {
                Text(Fecha.duracion(p.va)).frame(width: 38, alignment: .leading)
                Slider(value: Binding(get: { min(p.va, max(0.1, p.dura)) }, set: { f.ir($0) }), in: 0...max(0.1, p.dura)) { tocando in
                    if tocando { moviendo = p.andando; f.jugar(false) } else if moviendo { f.jugar(true) }
                }
                .tint(.white)
                Text(Fecha.duracion(p.dura)).frame(width: 38, alignment: .trailing)
            }
            .font(.system(size: 12.5, weight: .semibold)).monospacedDigit().padding(.horizontal, 20)
            panel.frame(height: 124)
            pestanas
        }
        .foregroundStyle(.white)
        .background { FondoDe(imagen: borroso) }
        .environment(\.colorScheme, .dark)
        .task {
            f.prender()
            await p.cargar()
            borroso = p.cosas.first?.cara.flatMap { Imagenes.borrosa($0) }
            f.jugar(true)
        }
        .onDisappear { f.apagar() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in f.jugar(false) }
        .sheet(isPresented: $eligiendoMusica) {
            ElegirMusica { c in
                eligiendoMusica = false
                p.cancion = c
                f.sonar()
            }
            .presentationDetents([.medium, .large]).preferredColorScheme(.dark)
        }
    }

    @ViewBuilder private var panel: some View {
        switch parte {
        case 0: orden
        case 1:
            VStack(spacing: 10) {
                FilaOpciones(opciones: Pelicula.Paso.allCases.map { ($0.nombre, $0) }, elegida: p.paso) { p.paso = $0; f.ir(max(0, (p.turnos.dropFirst().first?.entra ?? 0) - 0.6)); if !p.andando { f.jugar(true) } }
                Interruptor(texto: "Fotos con movimiento suave", icono: "viewfinder", si: Bindable(p).mueve)
            }
        case 2: Deslizante(texto: "Cada foto", icono: "clock", valor: Bindable(p).segundos, rango: 1...8) { String(format: "%.1f s", $0) }
        case 3: FilaOpciones(opciones: [("9:16", 9.0 / 16), ("16:9", 16.0 / 9), ("1:1", 1), ("4:5", 0.8), ("4:3", 4.0 / 3)], elegida: p.forma) { p.forma = $0 }
        default:
            VStack(spacing: 10) {
                Button { eligiendoMusica = true } label: {
                    HStack(spacing: 12) {
                        if let c = p.cancion { Caratula(cancion: c, lado: 38); Text(c.titulo).lineLimit(1) } else { Image(systemName: "music.note"); Text("Elegir una canción de tu música") }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.weight(.bold)).opacity(0.6)
                    }
                    .font(.system(size: 15.5, weight: .semibold)).padding(.leading, p.cancion == nil ? 18 : 9).padding(.trailing, 18).frame(height: 54).contentShape(.capsule)
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule).padding(.horizontal, 14).accessibilityIdentifier("musicaPelicula")
                if p.cosas.contains(where: \.esVideo) { Interruptor(texto: "Dejar el sonido de los videos", icono: "speaker.wave.2", si: Bindable(p).sonidoVideos) }
            }
        }
    }

    /// Las fotos en su orden. Al tocar una se puede correr o quitar.
    private var orden: some View {
        VStack(spacing: 10) {
            ScrollViewReader { sv in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(p.cosas) { c in
                            Button { withAnimation(.snappy) { elegida = elegida == c.id ? nil : c.id } } label: {
                                Group { if let i = c.cara { Image(uiImage: i).resizable().scaledToFill() } else { Color.white.opacity(0.12) } }
                                    .frame(width: 58, height: 72).clipShape(.rect(cornerRadius: 13, style: .continuous))
                                    .overlay(alignment: .bottomLeading) { if c.esVideo { Image(systemName: "play.fill").font(.caption2.bold()).padding(6).shadow(radius: 3) } }
                                    .overlay { RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(.white, lineWidth: elegida == c.id ? 3 : 0) }
                            }
                            .buttonStyle(.plain).id(c.id).accessibilityIdentifier("cosa")
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .onChange(of: p.cosas.map(\.id)) { _, _ in if let elegida { withAnimation { sv.scrollTo(elegida, anchor: .center) } } }
            }
            if let e = elegida, let i = p.cosas.firstIndex(where: { $0.id == e }) {
                HStack(spacing: 10) {
                    accion("chevron.left", "Antes", i > 0) { p.cosas.swapAt(i, i - 1) }
                    accion("trash", "Quitar", p.cosas.count > 1) { p.cosas.remove(at: i); p.listas = p.cosas.count; elegida = nil }
                    accion("chevron.right", "Después", i + 1 < p.cosas.count) { p.cosas.swapAt(i, i + 1) }
                }
                .padding(.horizontal, 14).transition(.opacity)
            } else {
                Text("Toca una para cambiarla de lugar o quitarla").font(.footnote.weight(.medium)).opacity(0.7).frame(height: 42)
            }
        }
    }

    private func accion(_ i: String, _ n: String, _ vale: Bool, _ hacer: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { hacer() }; f.ir(p.va) } label: { Label(n, systemImage: i).font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 42).contentShape(.capsule) }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule).disabled(!vale).opacity(vale ? 1 : 0.4)
    }

    private var pestanas: some View {
        HStack(spacing: 0) {
            ForEach(Array([("photo.stack", "Orden"), ("rectangle.2.swap", "Pasos"), ("clock", "Tiempo"), ("aspectratio", "Forma"), ("music.note", "Música")].enumerated()), id: \.offset) { i, x in
                Button { withAnimation(.snappy(duration: 0.25)) { parte = i } } label: {
                    VStack(spacing: 4) {
                        Image(systemName: x.0).font(.system(size: 19, weight: .medium)).frame(height: 23)
                        Text(x.1).font(.system(size: 11, weight: .semibold))
                    }
                    .opacity(parte == i ? 1 : 0.75).frame(maxWidth: .infinity).frame(height: 54)
                    .background { if parte == i { Capsule().fill(.white.opacity(0.2)) } }.contentShape(.capsule)
                }
                .accessibilityIdentifier("pelicula-\(x.1)")
            }
        }
        .buttonStyle(.plain).padding(5).glassEffect(.regular.interactive(), in: .capsule).padding(.horizontal, 14).padding(.bottom, 6)
    }

    private func guardar() {
        f.jugar(false)
        p.guardando = true
        p.avance = 0
        UIApplication.shared.isIdleTimerDisabled = true
        let tarea = UIApplication.shared.beginBackgroundTask(withName: "película")
        Task {
            let u = await p.hacer()
            UIApplication.shared.isIdleTimerDisabled = false
            UIApplication.shared.endBackgroundTask(tarea)
            guard let u else {
                p.guardando = false
                Central.uno.avisar("No se pudo hacer la película")
                return
            }
            Biblioteca.unica.guardarCopia(u, de: nil, video: true, nombre: "Película.mov") { id in
                p.guardando = false
                if let id { Creador.listo?(id) }
            }
        }
    }
}

private struct Interruptor: View {
    var texto: String
    var icono: String
    @Binding var si: Bool
    var body: some View {
        Toggle(isOn: $si) { Label(texto, systemImage: icono).font(.system(size: 14.5, weight: .semibold)) }.tint(.green)
            .padding(.leading, 18).padding(.trailing, 12).frame(height: 50).glassEffect(.regular, in: .capsule).padding(.horizontal, 14)
    }
}
