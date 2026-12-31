import AVFoundation
import PencilKit
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// El editor de fotos y videos: cortar, girar, luz, filtros, dibujar, texto, stickers, música y borrar objetos.
final class EditorVC: UIViewController, UIScrollViewDelegate, PKCanvasViewDelegate, UIGestureRecognizerDelegate, PHPickerViewControllerDelegate {
    private let asset: PHAsset
    /// Llega cuando se guardó: la copia nueva, o nada si se reemplazó la original.
    var alTerminar: ((_ copia: String?) -> Void)?

    private var taller: Taller!
    private var foto: FotoEditable!
    private let fondo = UIImageView()
    private let velo = UIView()
    /// La foto que ya se estaba viendo, mientras se abre la original: así el editor aparece al instante.
    private let adelanto = UIImageView()
    private let espera = UIActivityIndicatorView(style: .large)
    private let aviso = UILabel()

    // La mesa: rollo (acerca) › ventana (recorta) › hoja (la foto entera, girada) › lienzo, dibujo, adornos y marca
    private let rollo = UIScrollView()
    private let ventana = UIView()
    private let hoja = UIView()
    private var lienzo: LienzoMetal!
    private let capaDibujo = UIImageView()
    private let capaMarca = CALayer()
    private let capaTrazo = CAShapeLayer()
    private var vistas: [UUID: VistaAdorno] = [:]
    private let corte = VistaCorte()
    private var plumas: PKCanvasView?
    private let seleccion = MarcoSeleccion()
    private var arriba: UIHostingController<AnyView>!
    private var abajo: UIHostingController<AnyView>!

    private var previaGrande: CIImage!
    private var previa: CIImage!
    private var anchoPrevia: CGFloat = 0
    private var preparando = false
    private var altoAbajo: CGFloat = 230
    private var area = CGRect.zero
    private var marca: Marca!
    private var pincel: Pincel!
    private var agarrado: Adorno?
    private let trabajo = DispatchQueue(label: "editor.trabajo", qos: .userInitiated)
    private var pedidoFoto: PHContentEditingInputRequestID?

    init(_ a: PHAsset, previa im: UIImage?) {
        asset = a
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .crossDissolve
        fondo.image = im
    }
    required init?(coder: NSCoder) { fatalError() }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .bottom }

    // MARK: Abrir

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = .black
        view.accessibilityIdentifier = "editor"
        let chica = fondo.image
        fondo.image = chica.flatMap { Imagenes.borrosa($0) }
        fondo.contentMode = .scaleAspectFill
        fondo.clipsToBounds = true
        fondo.alpha = 0.5
        velo.backgroundColor = UIColor.black.withAlphaComponent(0.38)
        for v in [fondo, velo] {
            v.frame = view.bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(v)
        }
        adelanto.image = chica
        adelanto.contentMode = .scaleAspectFill
        adelanto.clipsToBounds = true
        view.addSubview(adelanto)
        espera.color = .white
        espera.hidesWhenStopped = true
        DispatchQueue.main.asyncAfter(deadline: .now() + (chica == nil ? 0 : 0.6)) { [weak self] in if let self, self.taller == nil { self.espera.startAnimating() } }
        espera.center = view.center
        espera.autoresizingMask = [.flexibleTopMargin, .flexibleBottomMargin, .flexibleLeftMargin, .flexibleRightMargin]
        view.addSubview(espera)
        aviso.font = .systemFont(ofSize: 15, weight: .medium)
        aviso.textColor = .white
        aviso.textAlignment = .center
        aviso.numberOfLines = 0
        aviso.alpha = 0
        aviso.frame = CGRect(x: 40, y: view.bounds.midY + 34, width: view.bounds.width - 80, height: 50)
        view.addSubview(aviso)
        traer()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard taller == nil, let t = adelanto.image?.size, t.width > 0 else { return }
        // El mismo lugar donde va a quedar la foto cuando estén los botones.
        let y0 = max(view.safeAreaInsets.top, 20) + 62, y1 = view.bounds.height - max(view.safeAreaInsets.bottom - 12, 12) - 215 - 14
        let k = min(view.bounds.width / t.width, (y1 - y0) / t.height), w = t.width * k, h = t.height * k
        adelanto.frame = CGRect(x: (view.bounds.width - w) / 2, y: (y0 + y1 - h) / 2, width: w, height: h)
    }

    private func traer() {
        if asset.mediaType == .video { return traerVideo() }
        let o = PHContentEditingInputRequestOptions()
        o.isNetworkAccessAllowed = true
        o.canHandleAdjustmentData = { _ in false }
        o.progressHandler = { [weak self] p, _ in
            DispatchQueue.main.async {
                guard let self, self.taller == nil else { return }
                self.aviso.text = "Trayendo la foto original… \(Int(p * 100)) %"
                self.aviso.alpha = 1
            }
        }
        pedidoFoto = asset.requestContentEditingInput(with: o) { [weak self] e, _ in
            guard let self else { return }
            self.pedidoFoto = nil
            guard let u = e?.fullSizeImageURL else { return self.noSePudo() }
            let a = self.asset
            self.trabajo.async {
                let f = FotoEditable(u, asset: a)
                var grande: CIImage?, estudio: Cocina.Estudio?
                if let f {
                    let k = min(1, 3000 / max(f.tam.width, f.tam.height))
                    let t = CGSize(width: (f.tam.width * k).rounded(), height: (f.tam.height * k).rounded())
                    grande = Cocina.unica.fijar(Cocina.unica.escalar(f.base(0, hdr: f.brilla), a: t), ancho: Int(t.width), alto: Int(t.height))
                    estudio = grande.flatMap { Cocina.unica.estudiar($0) }
                }
                DispatchQueue.main.async {
                    guard let f, let grande else { return self.noSePudo() }
                    self.entrada = e
                    self.armar(f, grande, estudio)
                }
            }
        }
    }
    private var entrada: PHContentEditingInput?

    private func traerVideo() {
        let o = PHVideoRequestOptions()
        o.isNetworkAccessAllowed = true
        o.deliveryMode = .highQualityFormat
        o.progressHandler = { [weak self] p, _, _, _ in
            DispatchQueue.main.async {
                guard let self, self.taller == nil else { return }
                self.aviso.text = "Trayendo el video original… \(Int(p * 100)) %"
                self.aviso.alpha = 1
            }
        }
        PHImageManager.default().requestAVAsset(forVideo: asset, options: o) { [weak self] a, _, _ in
            Task { @MainActor in
                guard let self else { return }
                guard let a, let v = await VideoEditable(a), let c = await v.cuadro(en: min(0.05, v.dura / 2)) else { return self.noSePudo() }
                let f = FotoEditable(c, asset: self.asset)
                // Muchos videos empiezan en negro: los filtros se muestran con un cuadro del medio.
                let medio = await v.cuadro(en: v.dura / 2, lado: 640).map { CIImage(cgImage: $0) }
                self.trabajo.async {
                    let k = min(1, 1600 / max(f.tam.width, f.tam.height)), t = CGSize(width: (f.tam.width * k).rounded(), height: (f.tam.height * k).rounded())
                    guard let g = Cocina.unica.fijar(Cocina.unica.escalar(f.base(0, hdr: false), a: t), ancho: Int(t.width), alto: Int(t.height)) else { return }
                    let e = Cocina.unica.estudiar(medio ?? g).map { Cocina.Estudio(mapa: Cocina.mapaGlobal, auto: $0.auto) }
                    DispatchQueue.main.async {
                        self.video = v
                        self.muestra = medio
                        self.armar(f, g, e)
                    }
                }
            }
        }
    }

    private func noSePudo() {
        espera.stopAnimating()
        let a = UIAlertController(title: "No pude abrir esta foto", message: "Puede que esté en iCloud y no haya internet.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Entendido", style: .default) { [weak self] _ in self?.dismiss(animated: true) })
        a.view.tintColor = Tono.relleno
        present(a, animated: true)
    }

    private func armar(_ f: FotoEditable, _ grande: CIImage, _ estudio: Cocina.Estudio?) {
        foto = f
        previaGrande = grande
        taller = Taller(f, video: video)
        taller.estudio = estudio
        marca = Marca(f.tam)
        lienzo = LienzoMetal(brilla: f.brilla || video?.brilla == true, transparente: f.transparente)

        rollo.frame = view.bounds
        rollo.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        rollo.delegate = self
        rollo.maximumZoomScale = 8
        rollo.contentInsetAdjustmentBehavior = .never
        rollo.showsVerticalScrollIndicator = false
        rollo.showsHorizontalScrollIndicator = false
        rollo.decelerationRate = .fast
        rollo.alwaysBounceVertical = false
        view.insertSubview(rollo, belowSubview: espera)
        ventana.clipsToBounds = true
        rollo.addSubview(ventana)
        ventana.addSubview(hoja)
        let lado = FotoEditable.anchoDibujo
        hoja.bounds = CGRect(x: 0, y: 0, width: lado, height: lado * f.tam.height / f.tam.width)
        lienzo.frame = hoja.bounds
        hoja.addSubview(lienzo)
        capaDibujo.frame = hoja.bounds
        hoja.addSubview(capaDibujo)
        capaMarca.frame = hoja.bounds
        capaMarca.opacity = 0.55
        capaTrazo.frame = hoja.bounds
        capaTrazo.lineCap = .round
        capaTrazo.lineJoin = .round
        capaTrazo.opacity = 0.55

        corte.frame = view.bounds
        corte.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        corte.isHidden = true
        view.insertSubview(corte, aboveSubview: rollo)
        seleccion.isHidden = true
        seleccion.alBorrar = { [weak self] in if let id = self?.taller.elegido { self?.taller.quitarAdorno(id) } }
        view.insertSubview(seleccion, aboveSubview: corte)

        enlazarCorte()
        enlazarGestos()
        enlazarTaller()

        arriba = UIHostingController(rootView: AnyView(BarraEditor().environment(taller).tint(.white)))
        abajo = UIHostingController(rootView: AnyView(MandosEditor().environment(taller).tint(.white)))
        for h in [arriba!, abajo!] {
            h.sizingOptions = .intrinsicContentSize
            h.view.backgroundColor = .clear
            h.view.translatesAutoresizingMaskIntoConstraints = false
            h.safeAreaRegions = []
            addChild(h)
            view.addSubview(h.view)
            h.didMove(toParent: self)
        }
        NSLayoutConstraint.activate([
            arriba.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            arriba.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            arriba.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            abajo.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            abajo.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            abajo.view.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -max(view.safeAreaInsets.bottom - 12, 12)),
        ])
        view.layoutIfNeeded()
        medirArea()
        colocar()
        pintar()
        espera.stopAnimating()
        aviso.alpha = 0
        if fondo.image == nil { fondo.image = Cocina.unica.imagen(Cocina.unica.escalar(grande, a: CGSize(width: 240, height: 240))).flatMap { Imagenes.borrosa(UIImage(cgImage: $0)) } }
        for v in [rollo, arriba.view!, abajo.view!] as [UIView] { v.alpha = 0 }
        UIView.animate(withDuration: 0.25, animations: { for v in [self.rollo, self.arriba.view!, self.abajo.view!] as [UIView] { v.alpha = 1 } }, completion: { _ in self.adelanto.removeFromSuperview() })
        taller.cargando = false
        hacerMiniaturas()
        if video != nil { prenderVideo() }
        #if DEBUG
        Recorrido.editor = self
        #endif
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed { apagarVideo() }
    }

    // MARK: Video

    private var video: VideoEditable?
    private var jugador: AVPlayer?
    private var salida: AVPlayerItemVideoOutput?
    private var reloj: CADisplayLink?
    private var cuadro: CIImage?
    private var armado = 0
    private var arrastrando = false
    private var buscando = false
    private var porBuscar: (Double, Bool)?

    private func prenderVideo() {
        taller.alIr = { [weak self] s, exacto in self?.ir(s, exacto: exacto) }
        taller.alJugar = { [weak self] in self?.alternar() }
        taller.alTiempo = { [weak self] antes in self?.cambioDeTiempo(antes) }
        taller.alPedirMusica = { [weak self] in self?.elegirMusica() }
        let j = AVPlayer()
        j.actionAtItemEnd = .pause
        j.isMuted = false
        jugador = j
        let r = CADisplayLink(target: self, selector: #selector(tic))
        r.add(to: .main, forMode: .common)
        reloj = r
        Musica.callar()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        rearmar(andar: true)
        NotificationCenter.default.addObserver(self, selector: #selector(seFue), name: UIApplication.willResignActiveNotification, object: nil)
        guard let v = video else { return }
        Task { [weak self] in
            for i in 0..<10 {
                guard let c = await v.cuadro(en: v.dura * (Double(i) + 0.5) / 10, lado: 180) else { continue }
                self?.taller.cuadros.append(UIImage(cgImage: c))
            }
        }
    }

    private func apagarVideo() {
        reloj?.invalidate()
        reloj = nil
        jugador?.pause()
        jugador?.replaceCurrentItem(with: nil)
        jugador = nil
        if video != nil { Sonido.soltar() }
    }

    @objc private func seFue() { jugador?.pause(); taller?.andando = false }

    /// Vuelve a armar el video cuando cambia la velocidad, el volumen o la música.
    private func rearmar(andar: Bool? = nil) {
        guard let v = video else { return }
        armado += 1
        let n = armado, t = taller.receta.tiempo, corria = andar ?? taller.andando, donde = taller.va
        Task { [weak self] in
            guard let a = try? await v.armar(t, entero: true), let self, self.armado == n, let j = self.jugador else { return }
            let i = AVPlayerItem(asset: a.mezcla)
            i.audioMix = a.sonido
            i.audioTimePitchAlgorithm = .spectral
            let s = AVPlayerItemVideoOutput(pixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: v.brilla ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                kCVPixelBufferMetalCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ])
            i.add(s)
            self.salida = s
            self.buscando = false
            self.porBuscar = nil
            j.replaceCurrentItem(with: i)
            await j.seek(to: CMTime(seconds: min(max(donde, t.desde), t.hasta) / t.velocidad, preferredTimescale: 90000), toleranceBefore: .zero, toleranceAfter: .zero)
            if corria { j.play(); self.taller.andando = true }
        }
    }

    private func cambioDeTiempo(_ antes: Tiempo) {
        let t = taller.receta.tiempo
        if t.velocidad != antes.velocidad || t.cancion != antes.cancion || t.volumen != antes.volumen || t.volumenCancion != antes.volumenCancion || t.desdeCancion != antes.desdeCancion
            || (t.cancion != nil && !arrastrando) { rearmar() }
    }

    private func alternar() {
        guard let j = jugador else { return }
        if taller.andando {
            j.pause()
            taller.andando = false
        } else {
            let t = taller.receta.tiempo
            if taller.va >= t.hasta - 0.06 || taller.va < t.desde - 0.02 { ir(t.desde, exacto: true) }
            j.play()
            taller.andando = true
        }
    }

    /// Salta a un momento del original. Mientras el dedo se mueve no se amontonan los pedidos.
    private func ir(_ s: Double, exacto: Bool) {
        taller.va = s
        guard let j = jugador else { return }
        guard !buscando || exacto else {
            porBuscar = (s, exacto)
            return
        }
        buscando = true
        porBuscar = nil
        let m = exacto ? CMTime.zero : CMTime(value: 1, timescale: 20), n = armado
        j.seek(to: CMTime(seconds: s / taller.receta.tiempo.velocidad, preferredTimescale: 90000), toleranceBefore: m, toleranceAfter: m) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.armado == n else { return }
                self.buscando = false
                if let p = self.porBuscar { self.ir(p.0, exacto: p.1) }
            }
        }
    }

    @objc private func tic() {
        guard let s = salida, let j = jugador else { return }
        let ahora = s.itemTime(forHostTime: CACurrentMediaTime())
        if s.hasNewPixelBuffer(forItemTime: ahora), let b = s.copyPixelBuffer(forItemTime: ahora, itemTimeForDisplay: nil) {
            cuadro = CIImage(cvPixelBuffer: b)
            pintar()
        }
        guard taller.andando, !buscando else { return }
        let t = taller.receta.tiempo, va = j.currentTime().seconds * t.velocidad
        if va >= t.hasta - 0.01 || (j.rate == 0 && va >= t.total - 0.1) {
            ir(t.desde, exacto: true)
            j.play()
        } else if abs(va - taller.va) > 0.02 { taller.va = va }
    }

    private func elegirMusica() {
        let v = UIHostingController(rootView: ElegirMusica { [weak self] c in
            guard let self else { return }
            self.dismiss(animated: true)
            guard let c else { return self.taller.hacer { $0.tiempo.cancion = nil } }
            self.avisar("Preparando la canción…", "music.note", dura: 0)
            Task {
                let bien = await self.video?.alistar(c) == true
                Aviso.quitar()
                guard bien else { return self.avisar("No pude usar esa canción", "exclamationmark.triangle.fill") }
                self.taller.hacer {
                    $0.tiempo.cancion = c.id
                    $0.tiempo.desdeCancion = 0
                }
                if !self.taller.andando { self.alternar() }
            }
        }.environment(Musica.uno))
        v.overrideUserInterfaceStyle = .dark
        v.sheetPresentationController?.detents = [.medium(), .large()]
        v.sheetPresentationController?.prefersGrabberVisible = true
        present(v, animated: true)
    }

    /// El cuadro que se está viendo, derecho y del tamaño de la pantalla.
    private func cuadroChico() -> CIImage? {
        guard let c = cuadro, let v = video else { return nil }
        let i = v.enderezar(c), w = min(i.extent.width, max(320, (escala * foto.tam.width * view.traitCollection.displayScale * min(max(rollo.zoomScale, 1), 3)).rounded()))
        let k = w / i.extent.width
        guard k < 0.98 else { return i }
        let h = (i.extent.height * k).rounded()
        return i.transformed(by: CGAffineTransform(scaleX: k, y: h / i.extent.height), highQualityDownsample: true).cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
    }

    private func enlazarTaller() {
        taller.alPintar = { [weak self] in self?.pintar() }
        taller.alMover = { [weak self] animado in self?.colocar(animado: animado) }
        taller.alAdornar = { [weak self] in self?.adornar() }
        taller.alElegir = { [weak self] in self?.marcarElegido() }
        taller.alCambiarModo = { [weak self] antes in self?.cambioDeModo(antes) }
        taller.alCambiarPluma = { [weak self] in self?.ponerPluma() }
        taller.alPedirTexto = { [weak self] id in self?.escribir(id) }
        taller.alPedirSticker = { [weak self] in self?.buscarSticker() }
        taller.alBorrar = { [weak self] in self?.borrarMarcado() }
        taller.alSoltarMarca = { [weak self] in self?.limpiarMarca() }
        taller.alCancelar = { [weak self] in self?.cancelar() }
        taller.alGuardar = { [weak self] copia in self?.guardar(copia: copia) }
        taller.alMedir = { [weak self] h in
            guard let self, abs(h - self.altoAbajo) > 0.5 else { return }
            self.altoAbajo = h
            self.medirArea()
            self.colocar(animado: true)
        }
    }

    // MARK: Dónde va la foto

    private func medirArea() {
        let s = view.safeAreaInsets
        let y0 = max(s.top, 20) + 62
        let y1 = view.bounds.height - max(s.bottom - 12, 12) - altoAbajo - 14
        area = CGRect(x: 0, y: y0, width: view.bounds.width, height: max(120, y1 - y0))
    }

    /// El rectángulo más grande con esa forma que cabe en el lugar libre.
    private func caber(_ t: CGSize) -> CGRect {
        let a = taller.modo == .girar ? area.insetBy(dx: 26, dy: 14) : area
        let k = min(a.width / t.width, a.height / t.height)
        let w = t.width * k, h = t.height * k
        return CGRect(x: a.midX - w / 2, y: a.midY - h / 2, width: w, height: h)
    }

    /// Cuántos puntos de pantalla mide un punto de la foto original.
    private var escala: CGFloat { ventana.bounds.width / taller.receta.corte.tam.width }

    /// Pone la foto en su sitio según el recorte y el giro.
    private func colocar(animado: Bool = false) {
        guard taller != nil else { return }
        let c = taller.receta.corte
        let caja = caber(c.tam)
        let mover = {
            self.rollo.zoomScale = 1
            self.ventana.transform = .identity
            self.ventana.frame = CGRect(origin: .zero, size: caja.size)
            self.rollo.contentSize = caja.size
            self.rollo.contentInset = UIEdgeInsets(top: caja.minY, left: caja.minX, bottom: self.view.bounds.height - caja.maxY, right: self.view.bounds.width - caja.maxX)
            self.rollo.contentOffset = CGPoint(x: -caja.minX, y: -caja.minY)
            self.ubicar(c, en: caja.size)
            self.corte.poner(caja)
            self.moverSeleccion()
        }
        if animado {
            UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: mover) { _ in self.afinar() }
        } else {
            mover()
            afinar()
        }
        if let p = plumas { alistarPlumas(p) }
    }

    /// La hoja gira alrededor del centro del recorte y se agranda hasta llenar la ventana.
    private func ubicar(_ c: Corte, en t: CGSize) {
        let f = foto.tam
        let s = t.width / c.tam.width, k = s * f.width / hoja.bounds.width
        let dx = (f.width / 2 - c.centro.x) * s, dy = (f.height / 2 - c.centro.y) * s, co = cos(c.angulo), se = sin(c.angulo)
        hoja.center = CGPoint(x: t.width / 2 + dx * co + dy * se, y: t.height / 2 - dx * se + dy * co)
        hoja.transform = CGAffineTransform(rotationAngle: -c.angulo).scaledBy(x: k, y: k)
    }

    /// De la hoja (1000 de ancho) a la ventana sin acercar.
    private var haciaVentana: CGAffineTransform {
        let c = taller.receta.corte, f = foto.tam, t = ventana.bounds.size
        let u = f.width / FotoEditable.anchoDibujo, k = t.width / c.tam.width
        return CGAffineTransform(translationX: t.width / 2, y: t.height / 2).rotated(by: -c.angulo).scaledBy(x: k, y: k).translatedBy(x: -c.centro.x, y: -c.centro.y).scaledBy(x: u, y: u)
    }

    // MARK: Pintar

    /// Ajusta la vista previa a los puntos que de verdad se ven.
    private func afinar() {
        guard previaGrande != nil, video == nil else { return }
        let quiere = min(previaGrande.extent.width, (escala * foto.tam.width * view.traitCollection.displayScale * min(max(rollo.zoomScale, 1), 4)).rounded())
        guard previa == nil || abs(quiere - anchoPrevia) / max(anchoPrevia, 1) > 0.12, !preparando else { return }
        let grande = previaGrande!, alto = (quiere * foto.tam.height / foto.tam.width).rounded()
        if previa == nil { previa = grande; anchoPrevia = grande.extent.width }
        preparando = true
        trabajo.async { [weak self] in
            let p = Cocina.unica.fijar(Cocina.unica.escalar(grande, a: CGSize(width: quiere, height: alto)), ancho: Int(quiere), alto: Int(alto))
            DispatchQueue.main.async {
                guard let self else { return }
                self.preparando = false
                guard let p, self.previaGrande === grande else { return self.afinar() }
                self.previa = p
                self.anchoPrevia = quiere
                self.pintar()
            }
        }
    }

    private func pintar() {
        guard let p = cuadroChico() ?? previa ?? previaGrande else { return }
        let r = taller.receta
        let sin = taller.comparando
        var i = sin ? p : Cocina.unica.colorear(p, r, mapa: taller.estudio?.mapa, entero: foto.tam)
        if r.espejo { i = i.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: i.extent.width, ty: 0)) }
        lienzo.mostrar(i)
        capaDibujo.isHidden = sin
        for v in vistas.values { v.isHidden = sin }
        if video == nil, r.borrados != borradosVistos { cambioDeBase() }
    }
    private var borradosVistos = 0

    /// Se borró algo, o se deshizo: la foto de fondo es otra.
    private func cambioDeBase() {
        borradosVistos = taller.receta.borrados
        let n = borradosVistos, f = foto!, t = previaGrande.extent.size
        trabajo.async { [weak self] in
            guard let p = Cocina.unica.fijar(Cocina.unica.escalar(f.base(n, hdr: f.brilla), a: t), ancho: Int(t.width), alto: Int(t.height)) else { return }
            DispatchQueue.main.async {
                guard let self, self.borradosVistos == n else { return }
                self.previaGrande = p
                self.previa = nil
                self.anchoPrevia = 0
                self.preparando = false
                self.afinar()
                self.pintar()
            }
        }
    }

    private var muestra: CIImage?
    private func hacerMiniaturas() {
        let g = muestra ?? previaGrande!
        trabajo.async { [weak self] in
            let lado = min(g.extent.width, g.extent.height), m: CGFloat = 168
            let c = g.cropped(to: CGRect(x: (g.extent.width - lado) / 2, y: (g.extent.height - lado) / 2, width: lado, height: lado))
                .transformed(by: CGAffineTransform(translationX: -(g.extent.width - lado) / 2, y: -(g.extent.height - lado) / 2))
            guard let chica = Cocina.unica.fijar(Cocina.unica.escalar(c, a: CGSize(width: m, height: m)), ancho: Int(m), alto: Int(m)) else { return }
            let r: [UIImage] = Filtro.todos.indices.map { i in
                var x = Receta()
                x.filtro = i
                return Cocina.unica.imagen(Cocina.unica.colorear(chica, x, mapa: nil, entero: chica.extent.size)).map { UIImage(cgImage: $0) } ?? UIImage()
            }
            DispatchQueue.main.async { self?.taller.miniaturas = r }
        }
    }

    // MARK: Acercar

    func viewForZooming(in s: UIScrollView) -> UIView? { s === rollo ? ventana : nil }

    func scrollViewDidZoom(_ s: UIScrollView) {
        if s === plumas { return seguirPlumas() }
        centrar()
        moverSeleccion()
    }
    func scrollViewDidScroll(_ s: UIScrollView) {
        if s === plumas { return seguirPlumas() }
        moverSeleccion()
    }
    func scrollViewDidEndZooming(_ s: UIScrollView, with v: UIView?, atScale k: CGFloat) { if s === rollo { afinar() } }

    private func margenes(_ z: CGFloat) -> UIEdgeInsets {
        let t = CGSize(width: ventana.bounds.width * z, height: ventana.bounds.height * z)
        let x = max(0, (area.width - t.width) / 2), y = max(0, (area.height - t.height) / 2)
        return UIEdgeInsets(top: area.minY + y, left: area.minX + x, bottom: view.bounds.height - area.maxY + y, right: view.bounds.width - area.maxX + x)
    }
    private func centrar() { rollo.contentInset = margenes(rollo.zoomScale) }

    // MARK: Girar y recortar

    private func enlazarCorte() {
        corte.alEmpezar = { [weak self] in self?.corte.forma = self?.taller.receta.corte.forma }
        corte.alEstirar = { [weak self] r in
            guard let self else { return false }
            // La foto se queda quieta y el marco cambia: se calcula qué parte queda adentro.
            let k = self.escala, a = self.corteInicial
            let dx = r.midX - self.cajaInicial.midX, dy = r.midY - self.cajaInicial.midY
            let s = sin(a.angulo), c = cos(a.angulo)
            var n = a
            n.forma = self.corte.forma
            n.centro = CGPoint(x: a.centro.x + (dx * c - dy * s) / k, y: a.centro.y + (dx * s + dy * c) / k)
            n.tam = CGSize(width: r.width / k, height: r.height / k)
            n.amplio = n.tam
            guard n.cabe(en: self.foto.tam), n.tam.width >= 24, n.tam.height >= 24 else { return false }
            self.corteNuevo = n
            return true
        }
        corte.alMover = { [weak self] t in
            guard let self else { return }
            self.aplicarNuevo()
            let k = self.escala
            self.taller.cambiar { r in
                let s = sin(r.corte.angulo), c = cos(r.corte.angulo)
                r.corte.centro.x -= (t.x * c - t.y * s) / k
                r.corte.centro.y -= (t.x * s + t.y * c) / k
                r.corte.acomodar(en: self.foto.tam)
            }
        }
        corte.alAcercar = { [weak self] z, p in
            guard let self else { return }
            self.aplicarNuevo()
            let caja = self.corte.caja, k = self.escala, chico = min(self.foto.tam.width, self.foto.tam.height) * 0.04
            self.taller.cambiar { r in
                let antes = r.corte.tam
                let f = min(max(1 / z, chico / min(antes.width, antes.height)), 4)
                r.corte.tam = CGSize(width: antes.width * f, height: antes.height * f)
                // Lo que está entre los dedos no se mueve.
                let x = (p.x - caja.midX) * (1 - f) / k, y = (p.y - caja.midY) * (1 - f) / k
                let s = sin(r.corte.angulo), c = cos(r.corte.angulo)
                r.corte.centro.x += x * c - y * s
                r.corte.centro.y += x * s + y * c
                r.corte.acomodar(en: self.foto.tam)
                r.corte.amplio = r.corte.tam
            }
        }
        corte.alSoltar = { [weak self] in
            guard let self else { return }
            self.aplicarNuevo()
            self.colocar(animado: true)
            self.taller.anotar()
            self.cajaInicial = self.caber(self.taller.receta.corte.tam)
        }
    }
    private var corteNuevo: Corte?
    /// Con qué recorte y marco se empezó a estirar.
    private var corteInicial: Corte { taller.receta.corte }
    private var cajaInicial: CGRect {
        get { cajaGuardada ?? caber(taller.receta.corte.tam) }
        set { cajaGuardada = newValue }
    }
    private var cajaGuardada: CGRect?

    private func aplicarNuevo() {
        guard let n = corteNuevo else { return }
        corteNuevo = nil
        cajaGuardada = nil
        let mover = taller.alMover
        taller.alMover = nil
        taller.cambiar { $0.corte = n }
        taller.alMover = mover
    }

    // MARK: Cambiar de herramienta

    private func cambioDeModo(_ antes: Taller.Modo) {
        let m = taller.modo
        UISelectionFeedbackGenerator().selectionChanged()
        if antes == .dibujar { guardarDibujo(); quitarPlumas() }
        if antes == .borrar { limpiarMarca() }
        if m != .texto && m != .sticker { taller.elegido = nil }
        rollo.panGestureRecognizer.minimumNumberOfTouches = m == .borrar || m == .texto || m == .sticker ? 2 : 1
        pincel.isEnabled = m == .borrar
        corte.isHidden = m != .girar
        ventana.clipsToBounds = m != .girar
        rollo.isUserInteractionEnabled = m != .girar && m != .dibujar
        cajaGuardada = nil
        if m == .borrar { Borrador.unico.preparar() }
        if m == .dibujar, taller.andando { alternar() }
        medirArea()
        colocar(animado: true)
        if m == .dibujar { ponerPlumas() }
    }

    // MARK: Dibujar

    private func ponerPlumas() {
        let p = PKCanvasView(frame: view.bounds)
        p.backgroundColor = .clear
        p.isOpaque = false
        p.overrideUserInterfaceStyle = .light   // en modo oscuro PencilKit cambia los colores
        p.drawingPolicy = .anyInput
        p.contentInsetAdjustmentBehavior = .never
        p.maximumZoomScale = 6
        p.minimumZoomScale = 1
        p.showsVerticalScrollIndicator = false
        p.showsHorizontalScrollIndicator = false
        plumas = p
        view.insertSubview(p, belowSubview: arriba.view)
        alistarPlumas(p)
        p.delegate = self
        ponerPluma()
        capaDibujo.isHidden = true
        capaDibujo.image = nil
    }

    private func alistarPlumas(_ p: PKCanvasView) {
        let caja = caber(taller.receta.corte.tam)
        p.zoomScale = 1
        p.contentSize = caja.size
        p.contentInset = UIEdgeInsets(top: caja.minY, left: caja.minX, bottom: view.bounds.height - caja.maxY, right: view.bounds.width - caja.maxX)
        p.contentOffset = CGPoint(x: -caja.minX, y: -caja.minY)
        poniendo = true
        p.drawing = taller.receta.dibujo.transformed(using: haciaVentana)
        poniendo = false
        // Nada de lo dibujado se ve fuera de la foto.
        let m = CALayer()
        m.backgroundColor = UIColor.black.cgColor
        m.frame = CGRect(origin: .zero, size: caja.size)
        p.layer.mask = m
    }
    private var poniendo = false

    private func seguirPlumas() {
        guard let p = plumas else { return }
        let z = p.zoomScale
        p.contentInset = margenes(z)
        rollo.zoomScale = z
        rollo.contentInset = p.contentInset
        rollo.contentOffset = p.contentOffset
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        p.layer.mask?.frame = CGRect(x: 0, y: 0, width: ventana.bounds.width * z, height: ventana.bounds.height * z)
        CATransaction.commit()
    }

    private func ponerPluma() {
        guard let p = plumas else { return }
        let g = taller.grosorPluma, c = taller.colorPluma
        func tinta(_ t: PKInkingTool.InkType, _ a: CGFloat, _ b: CGFloat, _ alfa: CGFloat = 1) -> PKInkingTool {
            PKInkingTool(t, color: c.withAlphaComponent(alfa), width: a + (b - a) * g * g)
        }
        switch taller.pluma {
        case .lapicero: p.tool = tinta(.monoline, 2, 28)
        case .marcador: p.tool = tinta(.pen, 2, 30)
        case .resaltador: p.tool = tinta(.marker, 8, 60, 0.7)
        case .lapiz: p.tool = tinta(.pencil, 2, 20)
        case .goma: p.tool = PKEraserTool(.bitmap, width: 10 + 70 * g)
        }
    }

    func canvasViewDrawingDidChange(_ c: PKCanvasView) {
        guard !poniendo, c === plumas else { return }
        guardarDibujo()
    }

    private func guardarDibujo() {
        guard let p = plumas else { return }
        let d = p.drawing.transformed(using: haciaVentana.inverted())
        let adornar = taller.alAdornar
        taller.alAdornar = nil
        taller.hacer { $0.dibujo = d }
        taller.alAdornar = adornar
    }

    private func quitarPlumas() {
        plumas?.delegate = nil
        plumas?.removeFromSuperview()
        plumas = nil
        rollo.zoomScale = 1
        adornar()
    }

    // MARK: Adornos

    /// Pone al día el dibujo y los textos y stickers.
    private func adornar() {
        let r = taller.receta
        if let p = plumas {
            // Se deshizo algo mientras se dibuja.
            poniendo = true
            p.drawing = r.dibujo.transformed(using: haciaVentana)
            poniendo = false
        } else if r.dibujo.strokes.isEmpty {
            capaDibujo.image = nil
        } else {
            let k = min(3, max(1, ventana.bounds.width / hoja.bounds.width * view.traitCollection.displayScale * foto.tam.width / r.corte.tam.width))
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent { capaDibujo.image = r.dibujo.image(from: hoja.bounds, scale: k) }
            capaDibujo.isHidden = false
        }
        var quedan = Set<UUID>()
        for a in r.adornos {
            quedan.insert(a.id)
            let v = vistas[a.id] ?? VistaAdorno()
            if vistas[a.id] == nil { vistas[a.id] = v }
            v.poner(a, hoja: hoja.bounds.size, escala: view.traitCollection.displayScale * hoja.transform.crece)
            hoja.addSubview(v)
        }
        for (id, v) in vistas where !quedan.contains(id) {
            v.removeFromSuperview()
            vistas[id] = nil
        }
        moverSeleccion()
    }

    private func marcarElegido() { moverSeleccion(); if taller.elegido != nil { UISelectionFeedbackGenerator().selectionChanged() } }

    private func moverSeleccion() {
        guard let t = taller, let id = t.elegido, let v = vistas[id], t.adorno(id) != nil else {
            seleccion.isHidden = true
            return
        }
        let z = hoja.transform.crece * rollo.zoomScale
        seleccion.isHidden = false
        seleccion.rodear(centro: hoja.convert(v.center, to: view), tam: CGSize(width: v.bounds.width * z, height: v.bounds.height * z), giro: v.angulo - t.receta.corte.angulo)
    }

    private func adornoEn(_ p: CGPoint) -> UUID? {
        for a in taller.receta.adornos.reversed() {
            guard let v = vistas[a.id] else { continue }
            let q = view.convert(p, to: v), z = max(0.01, hoja.transform.crece * rollo.zoomScale)
            if v.bounds.insetBy(dx: -14 / z, dy: -14 / z).contains(q) { return a.id }
        }
        return nil
    }

    private func enlazarGestos() {
        pincel = Pincel(target: self, action: #selector(pintarMarca(_:)))
        pincel.isEnabled = false
        pincel.delegate = self
        rollo.addGestureRecognizer(pincel)
        let toque = UITapGestureRecognizer(target: self, action: #selector(tocar(_:)))
        let arrastre = UIPanGestureRecognizer(target: self, action: #selector(arrastrar(_:)))
        let pellizco = UIPinchGestureRecognizer(target: self, action: #selector(pellizcar(_:)))
        let giro = UIRotationGestureRecognizer(target: self, action: #selector(girar(_:)))
        arrastre.maximumNumberOfTouches = 2
        for g in [toque, arrastre, pellizco, giro] as [UIGestureRecognizer] {
            g.delegate = self
            rollo.addGestureRecognizer(g)
        }
        gestosAdorno = [arrastre, pellizco, giro]
        rollo.panGestureRecognizer.minimumNumberOfTouches = 1
        let doble = UITapGestureRecognizer(target: self, action: #selector(dobleToque(_:)))
        doble.numberOfTapsRequired = 2
        doble.delegate = self
        rollo.addGestureRecognizer(doble)
    }
    private var gestosAdorno: [UIGestureRecognizer] = []

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard gestosAdorno.contains(g) else { return true }
        guard taller.modo == .texto || taller.modo == .sticker, taller.elegido != nil || adornoEn(g.location(in: view)) != nil else { return false }
        return true
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive t: UITouch) -> Bool {
        // El tachito del marco de selección manda.
        !(t.view?.isDescendant(of: seleccion) ?? false)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool {
        if gestosAdorno.contains(g), gestosAdorno.contains(o) { return true }
        if g === pincel { return o === rollo.pinchGestureRecognizer || o === rollo.panGestureRecognizer }
        return false
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy o: UIGestureRecognizer) -> Bool {
        // Si hay algo elegido, dos dedos lo agrandan a él y no a la foto.
        gestosAdorno.contains(g) && (o === rollo.pinchGestureRecognizer || o === rollo.panGestureRecognizer)
    }

    @objc private func tocar(_ g: UITapGestureRecognizer) {
        let p = g.location(in: view)
        switch taller.modo {
        case .texto, .sticker:
            let id = adornoEn(p)
            if let id, id == taller.elegido, case .texto = taller.adorno(id)?.que { return escribir(id) }
            taller.elegido = id
            if id == nil, taller.modo == .texto, taller.receta.adornos.isEmpty { escribir(nil) }
        case .borrar where taller.marcador == .tocar: marcarObjeto(p)
        default: break
        }
    }

    @objc private func dobleToque(_ g: UITapGestureRecognizer) {
        guard [.luz, .filtros].contains(taller.modo) else { return }
        if rollo.zoomScale > 1.05 { return rollo.setZoomScale(1, animated: true) }
        let p = g.location(in: ventana), t = CGSize(width: area.width / 2.6, height: area.height / 2.6)
        rollo.zoom(to: CGRect(x: p.x - t.width / 2, y: p.y - t.height / 2, width: t.width, height: t.height), animated: true)
    }

    private func tomar(_ g: UIGestureRecognizer) -> UUID? {
        if g.state == .began, let id = adornoEn(g.location(in: view)) { taller.elegido = id }
        return taller.elegido
    }

    @objc private func arrastrar(_ g: UIPanGestureRecognizer) {
        guard let id = tomar(g) else { return }
        let t = g.translation(in: view)
        g.setTranslation(.zero, in: view)
        let k = escala * rollo.zoomScale, a = taller.receta.corte.angulo, f = foto.tam
        taller.tocarAdorno(id, anota: false) {
            $0.centro.x += (t.x * cos(a) - t.y * sin(a)) / k / f.width
            $0.centro.y += (t.x * sin(a) + t.y * cos(a)) / k / f.height
        }
        if [.ended, .cancelled].contains(g.state) { taller.anotar() }
    }

    @objc private func pellizcar(_ g: UIPinchGestureRecognizer) {
        guard let id = tomar(g) else { return }
        let z = g.scale
        g.scale = 1
        taller.tocarAdorno(id, anota: false) { $0.ancho = min(max($0.ancho * z, 0.03), 4) }
        if [.ended, .cancelled].contains(g.state) { taller.anotar(); adornar() }
    }

    @objc private func girar(_ g: UIRotationGestureRecognizer) {
        guard let id = tomar(g) else { return }
        let r = g.rotation
        g.rotation = 0
        if g.state == .began { agarrado = taller.adorno(id) }
        let base = taller.receta.corte.angulo
        guard var libre = agarrado else { return }
        libre.giro += r
        agarrado = libre
        // Cerca de derecho se endereza solo.
        let paso = CGFloat.pi / 4, n = ((libre.giro - base) / paso).rounded() * paso + base
        let justo = abs(libre.giro - n) < 0.045
        let antes = taller.adorno(id)?.giro
        taller.tocarAdorno(id, anota: false) { $0.giro = justo ? n : libre.giro }
        if justo, antes != n { UISelectionFeedbackGenerator().selectionChanged() }
        if [.ended, .cancelled].contains(g.state) { taller.anotar() }
    }

    private func escribir(_ id: UUID?) {
        var l = Letrero()
        if let id, case let .texto(x) = taller.adorno(id)?.que { l = x }
        let v = EscribirVC(l) { [weak self] nuevo in
            guard let self else { return }
            let vacio = nuevo.texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if let id {
                if vacio { return self.taller.quitarAdorno(id) }
                self.taller.tocarAdorno(id) { a in
                    guard case let .texto(antes) = a.que else { return }
                    a.ancho *= nuevo.medida.width / antes.medida.width   // la letra conserva su tamaño
                    a.que = .texto(nuevo)
                }
            } else if !vacio {
                let m = nuevo.medida
                self.taller.poner(.texto(nuevo), ancho: min(0.9, 0.62 * m.width / m.height * 0.2))
            }
        }
        present(v, animated: true)
    }

    // MARK: Un recorte de otra foto

    private func buscarSticker() {
        var c = PHPickerConfiguration(photoLibrary: .shared())
        c.filter = .images
        c.selectionLimit = 1
        c.preferredAssetRepresentationMode = .current
        let p = PHPickerViewController(configuration: c)
        p.delegate = self
        p.overrideUserInterfaceStyle = .dark
        present(p, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking r: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let x = r.first?.itemProvider, x.canLoadObject(ofClass: UIImage.self) else { return }
        avisar("Recortando…", "scissors", dura: 0)
        x.loadObject(ofClass: UIImage.self) { [weak self] o, _ in
            guard let im = (o as? UIImage)?.preparingThumbnail(of: CGSize(width: 1600, height: 1600)) ?? (o as? UIImage), let g = im.derecha() else { return }
            Recortador.unico.recortar(UUID().uuidString, g, en: CGPoint(x: 0.5, y: 0.5)) { c in
                Aviso.quitar()
                guard let self else { return }
                // Si no reconoce nada para recortar, va la foto entera con sus puntas redondas.
                let s = c.flatMap { Recortador.sticker($0.imagen) }.map { UIImage(cgImage: $0) } ?? im.redondeada
                self.taller.poner(.recorte(s), ancho: 0.5)
            }
        }
    }

    // MARK: Borrar objetos

    /// De la pantalla a la foto, de 0 a 1.
    private func lugar(_ p: CGPoint) -> CGPoint {
        let q = rollo.convert(p, to: hoja)
        return CGPoint(x: q.x / hoja.bounds.width, y: q.y / hoja.bounds.height)
    }
    /// Cuánto mide el pincel, en partes del ancho de la foto.
    private var grosor: CGFloat { (12 + 78 * taller.grosorPincel) / (escala * rollo.zoomScale) / foto.tam.width }

    @objc private func pintarMarca(_ g: Pincel) {
        guard !taller.borrando, taller.marcador != .tocar else { return }
        let lazo = taller.marcador == .lazo
        let q = g.puntos.map(lugar)
        let w = hoja.bounds.width, h = hoja.bounds.height
        switch g.state {
        case .began, .changed:
            let c = UIBezierPath()
            for (i, p) in q.enumerated() {
                let x = CGPoint(x: p.x * w, y: p.y * h)
                if i == 0 { c.move(to: x); c.addLine(to: CGPoint(x: x.x + 0.1, y: x.y)) } else { c.addLine(to: x) }
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            capaTrazo.strokeColor = MandosEditor.rojo.cgColor
            capaTrazo.fillColor = lazo ? MandosEditor.rojo.withAlphaComponent(0.35).cgColor : nil
            capaTrazo.lineWidth = lazo ? 3 / hoja.transform.crece / rollo.zoomScale : grosor * w
            capaTrazo.path = c.cgPath
            if capaTrazo.superlayer == nil { hoja.layer.addSublayer(capaTrazo) }
            CATransaction.commit()
        case .ended:
            if lazo { marca.lazo(q) } else { marca.trazo(q, grosor: grosor) }
            capaTrazo.path = nil
            verMarca()
        default: capaTrazo.path = nil
        }
    }

    private func verMarca() {
        taller.hayMarca = marca.caja != nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        capaMarca.contents = taller.hayMarca ? marca.imagen.flatMap { Self.tenir($0, MandosEditor.rojo) } : nil
        if capaMarca.superlayer == nil { hoja.layer.addSublayer(capaMarca) }
        CATransaction.commit()
    }

    /// La marca, de color y transparente donde no hay nada.
    private static func tenir(_ m: CGImage, _ c: UIColor) -> CGImage? {
        guard let x = CGContext(data: nil, width: m.width, height: m.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let r = CGRect(x: 0, y: 0, width: m.width, height: m.height)
        x.clip(to: r, mask: m)
        x.setFillColor(c.cgColor)
        x.fill(r)
        return x.makeImage()
    }

    private func limpiarMarca() {
        marca.vaciar()
        capaMarca.contents = nil
        capaTrazo.path = nil
        taller.hayMarca = false
    }

    private func marcarObjeto(_ p: CGPoint) {
        guard !taller.borrando else { return }
        let q = lugar(view.convert(p, to: rollo))
        guard (0...1).contains(q.x), (0...1).contains(q.y) else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        avisar("Buscando qué hay ahí…", "viewfinder", dura: 0)
        let n = taller.receta.borrados, espejo = taller.receta.espejo, f = foto!, id = "editor-\(asset.localIdentifier)-\(n)-\(espejo)"
        trabajo.async { [weak self] in
            let k = min(1, 2000 / max(f.tam.width, f.tam.height))
            var i = Cocina.unica.escalar(f.base(n, hdr: false), a: CGSize(width: (f.tam.width * k).rounded(), height: (f.tam.height * k).rounded()))
            if espejo { i = i.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: i.extent.width, ty: 0)) }
            guard let g = Cocina.unica.imagen(i) else { return }
            Recortador.unico.recortar(id, g, en: q) { r in
                Aviso.quitar()
                guard let self, self.taller.modo == .borrar else { return }
                guard let r else {
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                    return self.avisar("Ahí no reconozco nada. Píntalo con el pincel", "paintbrush.pointed")
                }
                self.marca.silueta(r)
                self.verMarca()
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
        }
    }

    private func borrarMarcado() {
        guard !taller.borrando, taller.hayMarca else { return }
        taller.borrando = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let late = CABasicAnimation(keyPath: "opacity")
        late.fromValue = 0.6
        late.toValue = 0.2
        late.duration = 0.5
        late.autoreverses = true
        late.repeatCount = .infinity
        capaMarca.add(late, forKey: "late")
        let n = taller.receta.borrados
        Borrador.unico.borrar(marca, de: foto, borrados: n, espejo: taller.receta.espejo) { [weak self] p in
            guard let self else { return }
            self.capaMarca.removeAnimation(forKey: "late")
            self.taller.borrando = false
            guard let p else { return self.avisar("No pude borrar eso", "exclamationmark.triangle.fill") }
            self.foto.parches.removeSubrange(n...)
            self.foto.parches.append(p)
            self.limpiarMarca()
            self.taller.hacer { $0.borrados = n + 1 }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func avisar(_ t: String, _ i: String, dura: TimeInterval = 2.4) { Aviso.mostrar(t, icono: i, en: view, abajo: altoAbajo + 6, dura: dura) }

    // MARK: Terminar

    private func cancelar() {
        guard taller.tocada else { return cerrar() }
        let a = UIAlertController(title: "¿Salir sin guardar?", message: "Se pierde lo que editaste. La foto original queda igual.", preferredStyle: .actionSheet)
        a.addAction(UIAlertAction(title: "Salir sin guardar", style: .destructive) { [weak self] _ in self?.cerrar() })
        a.addAction(UIAlertAction(title: "Seguir editando", style: .cancel))
        a.popoverPresentationController?.sourceView = arriba.view
        present(a, animated: true)
    }

    private func cerrar() {
        if let m = taller?.estudio?.mapa, m != Cocina.mapaGlobal { Cocina.unica.olvidar(m) }
        dismiss(animated: true)
    }

    private func guardar(copia: Bool) {
        guard !taller.guardando else { return }
        if taller.modo == .dibujar { guardarDibujo() }
        guard taller.tocada else { return cerrar() }
        taller.guardando = true
        taller.elegido = nil
        if video != nil { return guardarVideo(copia: copia) }
        let r = taller.receta, f = foto!, e = taller.estudio, a = asset, entrada = entrada
        let tarea = UIApplication.shared.beginBackgroundTask(withName: "guardar foto")
        let fin: (Bool, String?) -> Void = { [weak self] bien, id in
            UIApplication.shared.endBackgroundTask(tarea)
            guard let self else { return }
            self.taller.guardando = false
            guard bien else {
                if !Biblioteca.unica.dijoQueNo { self.avisar("No se pudo guardar", "exclamationmark.triangle.fill") }
                return
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            self.alTerminar?(id)
            self.cerrar()
        }
        trabajo.async {
            autoreleasepool {
                do {
                    if copia {
                        let x = try f.cocinar(r, estudio: e) { t in Compartir.nuevo("Editada." + (t.preferredFilenameExtension ?? "jpg")) }
                        Biblioteca.unica.guardarCopia(x.url, de: a) { id in fin(id != nil, id) }
                    } else {
                        guard let entrada else { throw FotoEditable.Falla.noSePudo }
                        let s = PHContentEditingOutput(contentEditingInput: entrada)
                        var falla = false
                        _ = try f.cocinar(r, estudio: e) { t in
                            guard let u = try? s.renderedContentURL(for: t) else { falla = true; return s.renderedContentURL }
                            return u
                        }
                        if falla { throw FotoEditable.Falla.noSePudo }
                        s.adjustmentData = PHAdjustmentData(formatIdentifier: "com.jairo.galeria.editor", formatVersion: "1", data: Data("1".utf8))
                        Biblioteca.unica.reemplazar(a, con: s) { bien in fin(bien, nil) }
                    }
                } catch {
                    NSLog("editor: no se pudo guardar \(error)")
                    DispatchQueue.main.async { fin(false, nil) }
                }
            }
        }
    }

    private func guardarVideo(copia: Bool) {
        guard let v = video else { return }
        if taller.andando { alternar() }
        taller.avance = 0
        let r = taller.receta, a = asset
        let tarea = UIApplication.shared.beginBackgroundTask(withName: "guardar video")
        UIApplication.shared.isIdleTimerDisabled = true
        Task { [weak self] in
            var bien = false, id: String?
            do {
                let paso: (Double) -> Void = { p in Task { @MainActor in self?.taller.avance = p } }
                if copia {
                    let u = Compartir.nuevo("Editado.mov")
                    try await Insistir.hasta { try await v.exportar(r, a: u, avance: paso) }
                    id = await withCheckedContinuation { c in Biblioteca.unica.guardarCopia(u, de: a, video: true) { c.resume(returning: $0) } }
                    bien = id != nil
                } else {
                    let o = PHContentEditingInputRequestOptions()
                    o.isNetworkAccessAllowed = true
                    o.canHandleAdjustmentData = { _ in false }
                    let e: PHContentEditingInput? = await withCheckedContinuation { c in a.requestContentEditingInput(with: o) { e, _ in c.resume(returning: e) } }
                    guard let e else { throw FotoEditable.Falla.noSePudo }
                    let s = PHContentEditingOutput(contentEditingInput: e)
                    try await Insistir.hasta { try await v.exportar(r, a: s.renderedContentURL, avance: paso) }
                    s.adjustmentData = PHAdjustmentData(formatIdentifier: "com.jairo.galeria.editor", formatVersion: "1", data: Data("1".utf8))
                    bien = await withCheckedContinuation { c in Biblioteca.unica.reemplazar(a, con: s) { c.resume(returning: $0) } }
                }
            } catch { NSLog("editor: no se pudo guardar el video \(error)") }
            UIApplication.shared.endBackgroundTask(tarea)
            UIApplication.shared.isIdleTimerDisabled = false
            guard let self else { return }
            self.taller.guardando = false
            self.taller.avance = nil
            guard bien else {
                if !Biblioteca.unica.dijoQueNo { self.avisar("No se pudo guardar", "exclamationmark.triangle.fill") }
                return
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            self.alTerminar?(id)
            self.cerrar()
        }
    }

    #if DEBUG
    var paraProbar: Taller? { taller }
    func marcarParaProbar(_ p: [CGPoint], grosor: CGFloat) {
        marca.trazo(p, grosor: grosor)
        verMarca()
    }
    #endif
}

/// El dedo pintando: junta todos los puntos, también los que el iPhone mide entre cuadro y cuadro.
final class Pincel: UIGestureRecognizer {
    private(set) var puntos: [CGPoint] = []
    private var dedo: UITouch?

    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent) {
        guard dedo == nil, t.count == 1, let a = t.first else {
            // Un segundo dedo es para acercar, no para pintar.
            if state == .possible || puntos.count < 12 { state = state == .possible ? .failed : .cancelled }
            return
        }
        dedo = a
        puntos = [a.location(in: view)]
    }

    override func touchesMoved(_ t: Set<UITouch>, with e: UIEvent) {
        guard let d = dedo, t.contains(d) else { return }
        for x in e.coalescedTouches(for: d) ?? [d] { puntos.append(x.location(in: view)) }
        if state == .possible {
            guard let a = puntos.first, let b = puntos.last, hypot(a.x - b.x, a.y - b.y) > 4 else { return }
            state = .began
        } else { state = .changed }
    }

    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent) {
        guard let d = dedo, t.contains(d) else { return }
        // Un toque corto también deja su punto.
        if state == .possible { state = .began }
        state = .ended
    }
    override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent) { state = state == .possible ? .failed : .cancelled }

    override func reset() {
        super.reset()
        dedo = nil
        puntos = []
    }
}

extension CGAffineTransform {
    /// Cuánto agranda.
    var crece: CGFloat { hypot(a, b) }
}

extension UIImage {
    /// Con las puntas redondas.
    var redondeada: UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = scale
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: min(size.width, size.height) * 0.08).addClip()
            draw(at: .zero)
        }
    }
}
