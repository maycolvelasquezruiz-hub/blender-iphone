import AVFoundation
import Observation
import SwiftUI

/// Muestra un video de internet sin bajarlo.
@MainActor @Observable
final class Pantallita {
    enum Estado { case cargando, listo, falla }
    @ObservationIgnored private(set) lazy var aparato = AVPlayer()   // recién al usarlo: SwiftUI arma esta clase muchas veces
    private(set) var estado: Estado = .cargando {
        didSet {
            #if DEBUG
            Recorrido.video = "\(estado)"
            #endif
        }
    }
    private(set) var andando = false
    private(set) var va = 0.0
    private(set) var dura = 0.0
    /// Ancho entre alto del video, cuando ya se sabe.
    private(set) var forma: CGFloat?
    var mudo = false { didSet { aparato.isMuted = mudo; callarMusica() } }
    private var conSonido = false
    private var calle = false
    private var vigias: [Any] = []
    private var reloj: Any?
    private var moviendo = false

    func cargar(_ v: Vista, sonar: Bool, mudo: Bool, andar: Bool = true) async {
        conSonido = sonar && andar
        self.mudo = mudo
        aparato.actionAtItemEnd = .none
        if sonar || !Musica.uno.sonando {
            try? AVAudioSession.sharedInstance().setCategory(sonar ? .playback : .ambient, options: sonar ? [] : [.mixWithOthers])
        }
        guard let url = URL(string: v.url) else { estado = .falla; return }
        var o: [String: Any] = [:]
        if let c = v.cabeceras, !c.isEmpty { o["AVURLAssetHTTPHeaderFieldsKey"] = c }
        let principal = AVURLAsset(url: url, options: o)
        var cosa: AVPlayerItem = AVPlayerItem(asset: principal)
        if let a = v.audio, let ua = URL(string: a), let junta = await juntar(principal, AVURLAsset(url: ua, options: o)) { cosa = AVPlayerItem(asset: junta) }
        poner(cosa, andar)
    }

    func cargar(archivo: AVPlayerItem, andar: Bool) {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        conSonido = andar
        mudo = UserDefaults.standard.bool(forKey: "mudo")
        aparato.actionAtItemEnd = .none
        poner(archivo, andar)
    }

    /// Si suena la música de la app, se calla mientras dura el video y después sigue.
    private func callarMusica() {
        guard conSonido, !mudo, Musica.uno.sonando else { return }
        Musica.uno.pausar()
        calle = true
    }

    private func poner(_ cosa: AVPlayerItem, _ andar: Bool) {
        vigias.append(cosa.observe(\.status, options: [.initial, .new]) { [weak self] i, _ in
            Task { @MainActor in
                guard let self else { return }
                if i.status == .readyToPlay {
                    self.estado = .listo
                    let s = i.duration.seconds
                    self.dura = s.isFinite ? s : 0
                    let m = i.presentationSize
                    if m.width > 0, m.height > 0 { self.forma = m.width / m.height }
                } else if i.status == .failed {
                    NSLog("vista previa: \(String(describing: i.error))")
                    self.estado = .falla
                }
            }
        })
        vigias.append(NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: cosa, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.aparato.seek(to: .zero)
                self?.aparato.play()
            }
        })
        vigias.append(aparato.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
            Task { @MainActor in self?.andando = p.timeControlStatus != .paused }
        })
        reloj = aparato.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { if let self, !self.moviendo { self.va = t.seconds } }
        }
        aparato.replaceCurrentItem(with: cosa)
        if andar { aparato.play() }
    }

    private func juntar(_ v: AVURLAsset, _ a: AVURLAsset) async -> AVAsset? {
        guard let pv = try? await v.loadTracks(withMediaType: .video).first, let d = try? await v.load(.duration) else { return nil }
        let c = AVMutableComposition()
        let rango = CMTimeRange(start: .zero, duration: d)
        guard let cv = c.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              (try? cv.insertTimeRange(rango, of: pv, at: .zero)) != nil else { return nil }
        if let g = try? await pv.load(.preferredTransform) { cv.preferredTransform = g }
        if let pa = try? await a.loadTracks(withMediaType: .audio).first, let ca = c.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try? ca.insertTimeRange(rango, of: pa, at: .zero)
        }
        return c
    }

    func alternar() { aparato.timeControlStatus == .paused ? seguir() : pausar() }
    func pausar() { aparato.pause() }
    func seguir() {
        conSonido = true
        callarMusica()
        aparato.play()
    }

    func arrastrar(a f: Double, soltar: Bool) {
        moviendo = !soltar
        va = f * dura
        let t = CMTime(seconds: va, preferredTimescale: 600)
        let margen = soltar ? CMTime.zero : CMTime(value: 1, timescale: 8)
        aparato.seek(to: t, toleranceBefore: margen, toleranceAfter: margen)
    }

    func cerrar() {
        aparato.pause()
        conSonido = false
        if calle { Musica.uno.seguir() }
        calle = false
        if let reloj { aparato.removeTimeObserver(reloj) }
        reloj = nil
        for v in vigias { if let n = v as? NSObjectProtocol, !(v is NSKeyValueObservation) { NotificationCenter.default.removeObserver(n) } }
        vigias.removeAll()
        aparato.replaceCurrentItem(with: nil)
        estado = .cargando
    }
}

struct LienzoVideo: UIViewRepresentable {
    var aparato: AVPlayer
    var llenar = false
    final class Lienzo: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var capa: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> Lienzo {
        let v = Lienzo()
        v.capa.player = aparato
        v.isUserInteractionEnabled = false
        return v
    }
    func updateUIView(_ v: Lienzo, context: Context) {
        v.capa.player = aparato
        v.capa.videoGravity = llenar ? .resizeAspectFill : .resizeAspect
    }
}

/// Un video con lo justo: tocar para pausar, arrastrar para adelantar y el botón del sonido.
/// Toma la forma del propio video, lo más grande que quepa.
struct CajaVideo: View {
    var vista: Vista
    var miniatura: String?
    var mandos = true
    var ancho: CGFloat
    var alto: CGFloat
    var forma: CGFloat?
    @State private var p = Pantallita()
    @State private var formaDeMiniatura: CGFloat?
    @AppStorage("mudo") private var mudo = false

    var body: some View {
        let t = cabe(p.forma ?? forma ?? formaDeMiniatura ?? 9 / 16, ancho: ancho, alto: alto)
        ZStack {
            Miniatura(direccion: miniatura, lado: 1000) { formaDeMiniatura = $0.size.width / max(1, $0.size.height) }
            if p.estado == .listo { LienzoVideo(aparato: p.aparato).transition(.opacity) }
            if p.estado == .cargando { ProgressView().controlSize(.large).tint(.white).padding(18).glassEffect(.regular, in: .circle) }
            if p.estado == .listo, !p.andando { BotonGrande() }
        }
        .overlay(alignment: .bottom) { if mandos { BarraVideo(p: p).padding(10) } }
        .frame(width: t.width, height: t.height)
        .clipShape(.rect(cornerRadius: 26, style: .continuous))
        .animation(.spring(duration: 0.4), value: t)
        .animation(.easeOut(duration: 0.2), value: p.andando)
        .animation(.easeOut(duration: 0.25), value: p.estado)
        .contentShape(.rect)
        .onTapGesture { if p.estado == .listo { p.alternar() } }
        .task(id: vista) { await p.cargar(vista, sonar: mandos, mudo: mandos ? mudo : true) }
        .onDisappear { p.cerrar() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("video-\(String(describing: p.estado))")
    }
}

/// El triángulo que sale al pausar.
struct BotonGrande: View {
    var body: some View {
        Image(systemName: "play.fill").font(.system(size: 30, weight: .bold)).padding(24).glassEffect(.regular, in: .circle)
            .transition(.scale.combined(with: .opacity)).allowsHitTesting(false)
    }
}

/// El tiempo, la línea para adelantar y el sonido.
struct BarraVideo: View {
    var p: Pantallita
    @AppStorage("mudo") private var mudo = false

    var body: some View {
        if p.estado == .listo {
            HStack(spacing: 12) {
                Text(Medida.tiempo(max(0.5, p.va))).font(.caption.weight(.semibold)).monospacedDigit().frame(minWidth: 34, alignment: .leading)
                GeometryReader { g in
                    let f = p.dura > 0 ? min(1, p.va / p.dura) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.25)).frame(height: 4)
                        Capsule().fill(.primary).frame(width: max(4, g.size.width * f), height: 4)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { p.arrastrar(a: min(1, max(0, $0.location.x / g.size.width)), soltar: false) }
                        .onEnded { p.arrastrar(a: min(1, max(0, $0.location.x / g.size.width)), soltar: true) })
                }
                .frame(height: 34)
                Button(mudo ? "Prender el sonido" : "Quitar el sonido", systemImage: mudo ? "speaker.slash.fill" : "speaker.wave.2.fill") {
                    mudo.toggle()
                    p.mudo = mudo
                }
                .labelStyle(.iconOnly).font(.subheadline.weight(.semibold)).frame(width: 34, height: 34)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .frame(height: 42)
            .glassEffect(.regular, in: .capsule)
        }
    }
}
