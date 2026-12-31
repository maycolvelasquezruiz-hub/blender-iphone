import AVFoundation
import ImageIO
import Photos
import PhotosUI
import UIKit

/// Donde se ve el video. Encima lleva otra capa que solo aparece en cámara lenta.
final class VistaVideo: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var capa: AVPlayerLayer { layer as! AVPlayerLayer }
    let lenta = AVSampleBufferDisplayLayer()
    /// Cómo está girado el video por dentro.
    var giro = CGAffineTransform.identity { didSet { setNeedsLayout() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        capa.videoGravity = .resizeAspect
        lenta.videoGravity = .resize
        lenta.isHidden = true
        layer.addSublayer(lenta)
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let m = capa.videoRect.width > 1 ? capa.videoRect : bounds
        let t = CGAffineTransform(a: giro.a, b: giro.b, c: giro.c, d: giro.d, tx: 0, ty: 0)
        let acostado = abs(t.b) > 0.5
        lenta.setAffineTransform(.identity)
        lenta.bounds = CGRect(x: 0, y: 0, width: acostado ? m.height : m.width, height: acostado ? m.width : m.height)
        lenta.position = CGPoint(x: m.midX, y: m.midY)
        lenta.setAffineTransform(t)
        CATransaction.commit()
    }
}

/// Una página del visor: una foto o un video, con zoom.
final class Pagina: UICollectionViewCell, UIScrollViewDelegate, PHLivePhotoViewDelegate {
    static let id = "pagina"

    let zoom = UIScrollView()
    let contenido = UIView()
    let imagen = UIImageView()
    let video = VistaVideo()
    private let espera = UIActivityIndicatorView(style: .large)
    private(set) var asset: PHAsset?
    private var pedido = PHInvalidImageRequestID
    private var pedidoGrande = PHInvalidImageRequestID
    private var pedidoVideo = PHInvalidImageRequestID
    private(set) var completa = false
    private var proporcion: CGFloat = 1
    private var ultimoTam = CGSize.zero
    private var animando = 0
    private var live: PHLivePhotoView?

    // Video
    private(set) var jugador: AVPlayer?
    private(set) var item: AVPlayerItem?
    private(set) var salida: AVPlayerItemVideoOutput?
    private(set) var cuadrosPorSegundo = 30.0
    private var mirones: [NSKeyValueObservation] = []
    private(set) var activa = false
    private(set) var termino = false
    private var buscando = false
    private var pendiente: Double?
    private var saltos = 0
    var alCambiarVideo: (() -> Void)?
    var alTenerFoto: ((Pagina) -> Void)?
    var alAcercar: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        zoom.delegate = self
        zoom.maximumZoomScale = 6
        zoom.minimumZoomScale = 1
        zoom.showsVerticalScrollIndicator = false
        zoom.showsHorizontalScrollIndicator = false
        zoom.contentInsetAdjustmentBehavior = .never
        zoom.decelerationRate = .fast
        zoom.alwaysBounceVertical = false
        zoom.alwaysBounceHorizontal = false
        contentView.addSubview(zoom)
        zoom.addSubview(contenido)
        imagen.contentMode = .scaleAspectFill
        imagen.clipsToBounds = true
        contenido.addSubview(imagen)
        contenido.addSubview(video)
        video.isHidden = true
        espera.color = .white
        espera.hidesWhenStopped = true
        contentView.addSubview(espera)
    }
    required init?(coder: NSCoder) { fatalError() }

    var esVideo: Bool { asset?.mediaType == .video }

    // MARK: Tamaño y zoom

    override func layoutSubviews() {
        super.layoutSubviews()
        let m = contentView.bounds.insetBy(dx: VisorVC.hueco / 2, dy: 0)
        espera.center = CGPoint(x: m.midX, y: m.midY)
        guard m.size != ultimoTam || zoom.frame != m else { return }
        ultimoTam = m.size
        zoom.zoomScale = 1
        zoom.frame = m
        acomodar()
    }

    private func acomodar() {
        let b = zoom.bounds.size
        guard b.width > 0, b.height > 0 else { return }
        zoom.zoomScale = 1
        var w = b.width, h = b.width / proporcion
        if h > b.height {
            h = b.height
            w = h * proporcion
        }
        contenido.frame = CGRect(x: 0, y: 0, width: w, height: h)
        imagen.frame = contenido.bounds
        video.frame = contenido.bounds
        zoom.contentSize = contenido.bounds.size
        let llenar = max(b.width / w, b.height / h)
        zoom.maximumZoomScale = max(6, llenar * 2)
        centrar()
    }

    private func centrar() {
        let b = zoom.bounds.size, c = zoom.contentSize
        let x = max(0, (b.width - c.width) / 2), y = max(0, (b.height - c.height) / 2)
        zoom.contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { contenido }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { centrar() }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { alAcercar?(true) }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        alAcercar?(scale > 1.01)
        if scale > 1.8 { pedirGrande() }
    }

    var acercada: Bool { zoom.zoomScale > 1.01 }

    func dobleToque(_ g: UITapGestureRecognizer) {
        if acercada {
            zoom.setZoomScale(1, animated: true)
            return
        }
        let b = zoom.bounds.size, c = contenido.bounds.size
        let llenar = max(b.width / max(c.width, 1), b.height / max(c.height, 1))
        let k = llenar > 1.25 && llenar < 4 ? llenar : 2.5
        let p = g.location(in: contenido)
        let t = CGSize(width: b.width / k, height: b.height / k)
        zoom.zoom(to: CGRect(x: p.x - t.width / 2, y: p.y - t.height / 2, width: t.width, height: t.height), animated: true)
    }

    /// Dónde está la foto en la pantalla.
    func marco(en v: UIView) -> CGRect { contenido.convert(contenido.bounds, to: v) }

    // MARK: Foto

    func poner(_ a: PHAsset) {
        guard asset?.localIdentifier != a.localIdentifier || imagen.image == nil else {
            asset = a
            return
        }
        limpiar()
        asset = a
        proporcion = a.pixelHeight > 0 ? CGFloat(a.pixelWidth) / CGFloat(a.pixelHeight) : 1
        acomodar()
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.resizeMode = .exact
        o.isNetworkAccessAllowed = true
        let id = a.localIdentifier
        let lado: CGFloat = a.mediaType == .video ? 1400 : 2400
        let k = min(1, lado / CGFloat(max(a.pixelWidth, a.pixelHeight, 1)))
        let t = CGSize(width: max(1, CGFloat(a.pixelWidth) * k), height: max(1, CGFloat(a.pixelHeight) * k))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self, self.asset?.localIdentifier == id, !self.completa else { return }
            self.espera.startAnimating()
        }
        pedido = Biblioteca.unica.imagenes.requestImage(for: a, targetSize: t, contentMode: .aspectFit, options: o) { [weak self] im, info in
            guard let self, self.asset?.localIdentifier == id else { return }
            if let im { self.imagen.image = im }
            let chica = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            if !chica {
                self.completa = true
                self.espera.stopAnimating()
                self.alTenerFoto?(self)
            }
        }
    }

    /// La foto se editó: se vuelve a pedir sin que parpadee.
    func refrescar(_ a: PHAsset) {
        let antes = imagen.image
        asset = nil
        poner(a)
        if imagen.image == nil { imagen.image = antes }
    }

    private func pedirGrande() {
        guard let a = asset, a.mediaType == .image, a.playbackStyle != .imageAnimated, completa, pedidoGrande == PHInvalidImageRequestID,
              let c = imagen.image?.cgImage, max(a.pixelWidth, a.pixelHeight) > max(c.width, c.height) * 11 / 10 else { return }
        let o = PHImageRequestOptions()
        o.deliveryMode = .highQualityFormat
        o.isNetworkAccessAllowed = true
        o.resizeMode = .exact
        let id = a.localIdentifier
        let k = min(1, 6000 / CGFloat(max(a.pixelWidth, a.pixelHeight, 1)))
        pedidoGrande = Biblioteca.unica.imagenes.requestImage(for: a, targetSize: CGSize(width: CGFloat(a.pixelWidth) * k, height: CGFloat(a.pixelHeight) * k), contentMode: .aspectFit, options: o) { [weak self] im, _ in
            guard let self, self.asset?.localIdentifier == id, let im else { return }
            self.imagen.image = im
        }
    }

    private func animar(_ a: PHAsset) {
        animando += 1
        let n = animando
        let o = PHImageRequestOptions()
        o.isNetworkAccessAllowed = true
        Biblioteca.unica.imagenes.requestImageDataAndOrientation(for: a, options: o) { [weak self] d, _, _, _ in
            guard let d, let self, self.animando == n else { return }
            CGAnimateImageDataWithBlock(d as CFData, nil) { [weak self] _, cuadro, parar in
                guard let self, self.animando == n else {
                    parar.pointee = true
                    return
                }
                self.imagen.image = UIImage(cgImage: cuadro)
            }
        }
    }

    // MARK: Live Photo

    var esLive: Bool { asset?.mediaSubtypes.contains(.photoLive) ?? false }

    func verLive() {
        guard let a = asset, esLive, live == nil else { return }
        let v = PHLivePhotoView(frame: contenido.bounds)
        v.contentMode = .scaleAspectFill
        v.clipsToBounds = true
        v.isUserInteractionEnabled = false
        v.isMuted = !Ajustes.conSonido
        v.delegate = self
        contenido.addSubview(v)
        live = v
        let o = PHLivePhotoRequestOptions()
        o.deliveryMode = .highQualityFormat
        o.isNetworkAccessAllowed = true
        let e = max(traitCollection.displayScale, 2)
        Biblioteca.unica.imagenes.requestLivePhoto(for: a, targetSize: CGSize(width: contenido.bounds.width * e, height: contenido.bounds.height * e), contentMode: .aspectFit, options: o) { [weak self, weak v] foto, _ in
            guard let self, let v, self.live === v else { return }
            guard let foto else { return self.quitarLive() }
            v.livePhoto = foto
            v.startPlayback(with: .full)
        }
    }

    func livePhotoView(_ livePhotoView: PHLivePhotoView, didEndPlaybackWith playbackStyle: PHLivePhotoViewPlaybackStyle) { quitarLive() }

    private func quitarLive() {
        guard let v = live else { return }
        live = nil
        UIView.animate(withDuration: 0.25, animations: { v.alpha = 0 }, completion: { _ in v.removeFromSuperview() })
    }

    // MARK: Video

    /// La página quedó al centro: empieza el video o la animación.
    func activar() {
        guard !activa, let a = asset else { return }
        activa = true
        if a.playbackStyle == .imageAnimated { animar(a) }
        guard a.mediaType == .video, jugador == nil else { return }
        DispatchQueue.global(qos: .utility).async { _ = MotorFlujo.unico }   // deja lista la cámara lenta
        let o = PHVideoRequestOptions()
        o.isNetworkAccessAllowed = true
        o.deliveryMode = .automatic
        let id = a.localIdentifier
        pedidoVideo = Biblioteca.unica.imagenes.requestPlayerItem(forVideo: a, options: o) { [weak self] it, _ in
            guard let it else { return }
            Task {
                // Cómo viene el video: si es HDR, cuántos cuadros por segundo y si está girado.
                let pista = try? await it.asset.loadTracks(withMediaType: .video).first
                let giro = (try? await pista?.load(.preferredTransform)) ?? .identity
                let ritmo = (try? await pista?.load(.nominalFrameRate)) ?? 30
                let f = (try? await pista?.load(.formatDescriptions))?.first
                let hdr = f.map(GuardarLento.esHDR) ?? false
                await MainActor.run {
                    guard let self, self.activa, self.asset?.localIdentifier == id else { return }
                    self.armar(it, giro: giro, ritmo: Double(ritmo), hdr: hdr)
                }
            }
        }
    }

    private func armar(_ it: AVPlayerItem, giro: CGAffineTransform, ritmo: Double, hdr: Bool) {
        let s = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: hdr ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        it.add(s)
        it.audioTimePitchAlgorithm = .varispeed
        let j = AVPlayer(playerItem: it)
        j.actionAtItemEnd = .pause
        j.preventsDisplaySleepDuringVideoPlayback = true
        Sonido.aplicar(j)
        salida = s
        item = it
        jugador = j
        cuadrosPorSegundo = ritmo > 1 ? ritmo : 30
        termino = false
        video.giro = giro
        video.capa.player = j
        mirones = [
            video.capa.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] c, _ in
                guard c.isReadyForDisplay else { return }
                DispatchQueue.main.async {
                    guard let self, self.jugador === j else { return }
                    self.video.isHidden = false
                    self.video.setNeedsLayout()
                }
            },
            j.observe(\.timeControlStatus) { [weak self] _, _ in DispatchQueue.main.async { self?.alCambiarVideo?() } },
            it.observe(\.status) { [weak self] _, _ in DispatchQueue.main.async { self?.alCambiarVideo?() } },
        ]
        NotificationCenter.default.addObserver(self, selector: #selector(llegoAlFin), name: AVPlayerItem.didPlayToEndTimeNotification, object: it)
        j.play()
        alCambiarVideo?()
    }

    @objc private func llegoAlFin() {
        termino = true
        alCambiarVideo?()
    }

    var corriendo: Bool { (jugador?.rate ?? 0) > 0 }

    /// El video ya está en su último cuadro.
    var alFinal: Bool {
        guard let j = jugador, let it = item, it.duration.isNumeric else { return termino }
        return termino || j.currentTime() >= CMTimeSubtract(it.duration, CMTime(value: 1, timescale: 20))
    }

    /// Reproduce a la velocidad que toque: la normal, o la lenta si está puesta.
    func jugar() {
        guard let j = jugador else { return }
        if alFinal { j.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) }
        termino = false
        j.play()
    }

    func pausar() { jugador?.pause() }

    /// Salta a otro momento. Mientras el dedo se mueve no se amontonan los pedidos: al terminar uno va directo al último.
    func buscar(_ s: Double, exacto: Bool, listo: (() -> Void)? = nil) {
        guard let j = jugador else { return }
        termino = false
        guard exacto || !buscando else {
            pendiente = s
            return
        }
        pendiente = nil
        buscando = true
        saltos += 1
        let n = saltos
        let m = exacto ? CMTime.zero : CMTime(value: 1, timescale: 12)
        j.seek(to: CMTime(seconds: s, preferredTimescale: 600), toleranceBefore: m, toleranceAfter: m) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.saltos == n, self.jugador === j else { return }
                self.buscando = false
                if let p = self.pendiente { self.buscar(p, exacto: false) }
                listo?()
            }
        }
    }

    /// El cuadro que se está viendo (o el de ese momento), tal cual.
    func cuadroActual(en momento: CMTime? = nil, _ listo: @escaping (CGImage?) -> Void) {
        guard let it = item else { return listo(imagen.image?.derecha()) }
        let g = AVAssetImageGenerator(asset: it.asset)
        g.appliesPreferredTrackTransform = true
        g.requestedTimeToleranceBefore = .zero
        g.requestedTimeToleranceAfter = .zero
        g.maximumSize = CGSize(width: 2400, height: 2400)
        g.generateCGImageAsynchronously(for: momento ?? it.currentTime()) { im, _, _ in
            _ = g
            DispatchQueue.main.async { listo(im) }
        }
    }

    func desactivar() {
        guard activa else { return }
        activa = false
        animando += 1
        quitarLive()
        apagarVideo()
        if zoom.zoomScale != 1 { zoom.setZoomScale(1, animated: false) }
    }

    private func apagarVideo() {
        if pedidoVideo != PHInvalidImageRequestID { Biblioteca.unica.imagenes.cancelImageRequest(pedidoVideo) }
        pedidoVideo = PHInvalidImageRequestID
        mirones = []
        if let item { NotificationCenter.default.removeObserver(self, name: AVPlayerItem.didPlayToEndTimeNotification, object: item) }
        jugador?.pause()
        video.capa.player = nil
        video.isHidden = true
        video.lenta.isHidden = true
        jugador = nil
        item = nil
        salida = nil
        termino = false
        buscando = false
        pendiente = nil
        saltos += 1
    }

    private func limpiar() {
        let g = Biblioteca.unica.imagenes
        for p in [pedido, pedidoGrande] where p != PHInvalidImageRequestID { g.cancelImageRequest(p) }
        pedido = PHInvalidImageRequestID
        pedidoGrande = PHInvalidImageRequestID
        activa = false
        animando += 1
        live?.removeFromSuperview()
        live = nil
        apagarVideo()
        completa = false
        espera.stopAnimating()
        imagen.image = nil
        zoom.zoomScale = 1
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        limpiar()
        asset = nil
    }
}

/// Sonido de los videos: apagado hasta que él lo prenda. Si estaba sonando la música de la app, se calla y después sigue.
@MainActor
enum Sonido {
    static func aplicar(_ j: AVPlayer) {
        j.isMuted = !Ajustes.conSonido
        let s = AVAudioSession.sharedInstance()
        if Ajustes.conSonido {
            Musica.callar()
            try? s.setCategory(.playback, mode: .moviePlayback)
            try? s.setActive(true)
        } else if !Musica.suena {
            try? s.setCategory(.ambient, options: [.mixWithOthers])
        }
    }

    static func soltar() {
        if Musica.hayAlgo { return Musica.devolver() }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
