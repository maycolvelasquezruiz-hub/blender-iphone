import AVFoundation
import Photos
import UIKit

/// Lo que va encima de un video: captura a la izquierda, pausa con el tiempo al centro y sonido a la derecha.
final class MandosVideo: UIView {
    static let alto: CGFloat = 44
    var alCapturar: (() -> Void)?
    var alJugar: (() -> Void)?
    var alSonido: (() -> Void)?

    private let capturar = UIButton.redondo("photo", etiqueta: "Capturar este cuadro")
    private let jugar = UIButton(configuration: .glass())
    private let sonido = UIButton.redondo("speaker.slash.fill", etiqueta: "Poner sonido", tam: 16)
    private var corriendo = false
    private var tiempo = ""
    private var total = ""
    private var pintado = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        capturar.configuration?.image = Icono.captura
        capturar.configuration?.contentInsets = .zero
        capturar.accessibilityIdentifier = "capturar"
        capturar.addAction(UIAction { [weak self] _ in self?.alCapturar?() }, for: .touchUpInside)
        jugar.configuration?.cornerStyle = .capsule
        jugar.configuration?.imagePadding = 10
        jugar.configuration?.titleLineBreakMode = .byClipping
        jugar.configuration?.baseForegroundColor = .label
        jugar.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12)
        jugar.accessibilityIdentifier = "jugar"
        jugar.addAction(UIAction { [weak self] _ in self?.alJugar?() }, for: .touchUpInside)
        sonido.configuration?.contentInsets = .zero
        sonido.accessibilityIdentifier = "sonido"
        sonido.addAction(UIAction { [weak self] _ in self?.alSonido?() }, for: .touchUpInside)
        for b in [capturar, jugar, sonido] { addSubview(b) }
        vaciar()
        poner(corriendo: false, conSonido: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height
        capturar.frame = CGRect(x: 0, y: 0, width: h, height: h)
        sonido.frame = CGRect(x: bounds.width - h, y: 0, width: h, height: h)
        // El ancho no baila con cada segundo.
        let w: CGFloat = total.count > 5 ? 206 : 168
        jugar.frame = CGRect(x: (bounds.width - w) / 2, y: 1, width: w, height: h - 2)
    }

    /// Entre un botón y otro, el dedo toca el video.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        return v === self ? nil : v
    }

    /// Dónde está cada botón.
    func marcos(en v: UIView) -> [CGRect] { [capturar, jugar, sonido].map { convert($0.frame, to: v) } }

    func toca(_ p: CGPoint) -> Bool {
        [capturar, jugar, sonido].contains { $0.frame.insetBy(dx: -5, dy: -5).contains(p) }
    }

    func poner(corriendo si: Bool, conSonido: Bool) {
        if si != corriendo || jugar.configuration?.image == nil {
            corriendo = si
            jugar.configuration?.image = Icono.de(si ? "pause.fill" : "play.fill", 15, .bold)
            jugar.accessibilityLabel = si ? "Pausar" : "Reproducir"
        }
        let n = conSonido ? "speaker.wave.2.fill" : "speaker.slash.fill"
        guard sonido.accessibilityValue != n else { return }
        sonido.accessibilityValue = n
        sonido.configuration?.image = Icono.de(n, 15.5, .semibold)
        sonido.accessibilityLabel = conSonido ? "Quitar sonido" : "Poner sonido"
    }

    func avanzar(_ segundos: Double, de todo: Double) {
        guard todo > 0 else { return }
        tiempo = MandosVideo.reloj(min(segundos, todo), largo: todo)
        let t = MandosVideo.reloj(todo, largo: todo)
        if t != total {
            total = t
            setNeedsLayout()
        }
        pintar()
    }

    func vaciar() {
        tiempo = "00:00"
        total = "00:00"
        pintar()
    }

    private func pintar() {
        guard pintado != tiempo + total else { return }
        pintado = tiempo + total
        let letra = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        var a = AttributedString(tiempo, attributes: AttributeContainer([.font: letra, .foregroundColor: UIColor.label]))
        a.append(AttributedString(" / " + total, attributes: AttributeContainer([.font: letra, .foregroundColor: UIColor.label.withAlphaComponent(0.62)])))
        jugar.configuration?.attributedTitle = a
        jugar.accessibilityValue = "\(tiempo) de \(total)"
    }

    private static func reloj(_ s: Double, largo: Double) -> String {
        guard s.isFinite, s >= 0 else { return "00:00" }
        let n = Int(s.rounded(.down))
        if largo >= 3600 { return String(format: "%d:%02d:%02d", n / 3600, (n / 60) % 60, n % 60) }
        return String(format: "%02d:%02d", n / 60, n % 60)
    }
}

/// El video actual, abierto dentro de la tira: sus cuadros, la aguja y el pedazo que va lento.
/// Se arrastra para adelantar o retroceder.
final class VideoAbierto: UIView {
    /// Fracción del video y en qué va el dedo.
    var alMover: ((Double, UIGestureRecognizer.State) -> Void)?
    /// Se abre más mientras el dedo lo mueve, para elegir mejor el momento.
    var alAgarrar: ((Bool) -> Void)?
    static let anchoAgarrado: CGFloat = 264

    private let caja = UIView()
    private let fotos = UIStackView()
    private let lento = UIView()
    private let aguja = UIView()
    private var generador: AVAssetImageGenerator?
    private var cual: AVAsset?
    private(set) var parte = 0.0
    private var desdeLento: Double?
    private(set) var arrastrando = false
    private var dedo: CGFloat = 0
    private let toque = UISelectionFeedbackGenerator()

    override init(frame: CGRect) {
        super.init(frame: frame)
        fotos.distribution = .fillEqually
        fotos.isUserInteractionEnabled = false
        caja.isUserInteractionEnabled = false
        caja.clipsToBounds = true
        caja.layer.cornerRadius = 8
        caja.layer.cornerCurve = .continuous
        caja.backgroundColor = UIColor(white: 0.2, alpha: 1)
        caja.addSubview(fotos)
        lento.backgroundColor = UIColor.white.withAlphaComponent(0.28)
        lento.layer.borderColor = UIColor.white.cgColor
        lento.layer.borderWidth = 2.2
        lento.layer.cornerRadius = 8
        lento.layer.cornerCurve = .continuous
        lento.isUserInteractionEnabled = false
        lento.isHidden = true
        aguja.backgroundColor = .white
        aguja.layer.cornerRadius = 1.8
        aguja.layer.shadowColor = UIColor.black.cgColor
        aguja.layer.shadowOpacity = 0.5
        aguja.layer.shadowRadius = 2.5
        aguja.layer.shadowOffset = .zero
        aguja.isUserInteractionEnabled = false
        for v in [caja, lento, aguja] { addSubview(v) }
        let g = UILongPressGestureRecognizer(target: self, action: #selector(mover(_:)))
        g.minimumPressDuration = 0
        addGestureRecognizer(g)
        isAccessibilityElement = true
        accessibilityLabel = "Adelantar o retroceder"
        accessibilityIdentifier = "tiraVideo"
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let alto = Tira.altoGrande
        caja.frame = CGRect(x: 0, y: (bounds.height - alto) / 2, width: bounds.width, height: alto)
        fotos.frame = caja.bounds
        marcar()
    }

    private func marcar() {
        let w = bounds.width, x = CGFloat(min(max(parte, 0), 1)) * w
        aguja.frame = CGRect(x: min(max(x, 1.8), max(w - 1.8, 1.8)) - 1.8, y: 0, width: 3.6, height: bounds.height)
        if let d = desdeLento {
            let a = CGFloat(min(max(d, 0), 1)) * w
            lento.frame = CGRect(x: a, y: caja.frame.minY, width: max(8, x - a), height: caja.frame.height)
        }
    }

    func avanzar(_ segundos: Double, de total: Double) {
        guard total > 0, !arrastrando else { return }
        parte = segundos / total
        marcar()
    }

    func marcarLento(_ desde: Double?) {
        desdeLento = desde
        lento.isHidden = desde == nil
        marcar()
    }

    /// Saca los cuadritos del video.
    func preparar(_ v: AVAsset, segundos: Double) {
        guard cual !== v else { return }
        cual = v
        generador?.cancelAllCGImageGeneration()
        fotos.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let n = 6
        var vistas: [UIImageView] = []
        for _ in 0..<n {
            let i = UIImageView()
            i.contentMode = .scaleAspectFill
            i.clipsToBounds = true
            fotos.addArrangedSubview(i)
            vistas.append(i)
        }
        let g = AVAssetImageGenerator(asset: v)
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 180, height: 180)
        g.requestedTimeToleranceBefore = .positiveInfinity
        g.requestedTimeToleranceAfter = .positiveInfinity
        generador = g
        let t = (0..<n).map { NSValue(time: CMTime(seconds: segundos * (Double($0) + 0.5) / Double(n), preferredTimescale: 600)) }
        var k = 0
        g.generateCGImagesAsynchronously(forTimes: t) { [weak self] _, im, _, _, _ in
            DispatchQueue.main.async {
                defer { k += 1 }
                guard let self, self.cual === v, let im, k < vistas.count else { return }
                vistas[k].image = UIImage(cgImage: im)
            }
        }
    }

    func vaciar() {
        cual = nil
        generador?.cancelAllCGImageGeneration()
        generador = nil
        fotos.arrangedSubviews.forEach { $0.removeFromSuperview() }
        parte = 0
        marcarLento(nil)
    }

    @objc private func mover(_ g: UILongPressGestureRecognizer) {
        // Se mide sobre la pantalla: al abrirse, esta vista cambia de tamaño.
        let x = g.location(in: superview).x
        switch g.state {
        case .began:
            arrastrando = true
            parte = Double(min(max((x - frame.minX) / max(bounds.width, 1), 0), 1))
            dedo = x
            toque.prepare()
            toque.selectionChanged()
            alAgarrar?(true)
        case .changed:
            parte = min(max(parte + Double((x - dedo) / VideoAbierto.anchoAgarrado), 0), 1)
            dedo = x
        default:
            arrastrando = false
            alAgarrar?(false)
        }
        marcar()
        alMover?(parte, g.state)
    }
}

/// Tira de miniaturas para pasar rápido de una foto a otra. La del centro es la que se está viendo.
/// Si lo que se ve es un video, su miniatura se abre para adelantarlo.
final class Tira: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    static let alto: CGFloat = 52
    static let altoChico: CGFloat = 37, altoGrande: CGFloat = 44
    var alElegir: ((Int) -> Void)?
    var alTocar: ((Bool) -> Void)?

    private final class Disposicion: UICollectionViewLayout {
        static let chica: CGFloat = 36, foto: CGFloat = 58, video: CGFloat = 104, hueco: CGFloat = 3, aire: CGFloat = 4
        static var paso: CGFloat { chica + hueco }
        var esVideo: (Int) -> Bool = { _ in false }
        /// Ancho del video abierto: crece mientras el dedo lo adelanta.
        var abierto = Disposicion.video
        private var n = 0

        var posicion: CGFloat {
            guard let c = collectionView else { return 0 }
            return min(max((c.contentOffset.x + c.contentInset.left) / Disposicion.paso, 0), CGFloat(max(0, n - 1)))
        }
        override func prepare() {
            super.prepare()
            n = collectionView?.numberOfItems(inSection: 0) ?? 0
        }
        override var collectionViewContentSize: CGSize {
            CGSize(width: CGFloat(max(0, n - 1)) * Disposicion.paso + Disposicion.foto + Disposicion.aire * 2, height: collectionView?.bounds.height ?? 0)
        }
        private func grande(_ i: Int) -> CGFloat { i >= 0 && i < n && esVideo(i) ? abierto : Disposicion.foto }

        /// Entre una y otra (`p` con decimales), una se cierra mientras la otra se abre. Lo abierto queda siempre al centro.
        func marco(_ i: Int, _ p: CGFloat) -> CGRect {
            let f = Int(p.rounded(.down)), b = p - CGFloat(f), a = 1 - b
            let ga = grande(f), gb = grande(f + 1), chica = Disposicion.chica, aire = Disposicion.aire
            var x = CGFloat(i) * Disposicion.paso - (a * (ga - Disposicion.foto) + b * (gb - Disposicion.foto)) / 2
            var w = chica, e: CGFloat = 0
            if i == f {
                x += a * aire
                w += a * (ga - chica)
                e = a
            } else if i > f {
                x += a * (ga - chica + aire * 2)
                if i == f + 1 {
                    x += b * aire
                    w += b * (gb - chica)
                    e = b
                } else {
                    x += b * (gb - chica + aire * 2)
                }
            }
            let h = Tira.altoChico + e * (Tira.altoGrande - Tira.altoChico)
            return CGRect(x: x, y: ((collectionView?.bounds.height ?? Tira.alto) - h) / 2, width: w, height: h)
        }
        override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
            guard n > 0 else { return [] }
            let sobra = abierto + 40
            let a = max(0, Int((rect.minX - sobra) / Disposicion.paso) - 1)
            let b = min(n - 1, Int((rect.maxX + sobra) / Disposicion.paso) + 1)
            guard a <= b else { return [] }
            return (a...b).compactMap { layoutAttributesForItem(at: IndexPath(item: $0, section: 0)) }
        }
        override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
            let t = UICollectionViewLayoutAttributes(forCellWith: indexPath)
            t.frame = marco(indexPath.item, posicion)
            return t
        }
        override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool { true }
        override func targetContentOffset(forProposedContentOffset p: CGPoint, withScrollingVelocity velocity: CGPoint) -> CGPoint {
            guard let c = collectionView else { return p }
            let i = min(max(((p.x + c.contentInset.left) / Disposicion.paso).rounded(), 0), CGFloat(max(0, n - 1)))
            return CGPoint(x: i * Disposicion.paso - c.contentInset.left, y: p.y)
        }
    }

    private final class Mini: UICollectionViewCell {
        let foto = UIImageView()
        var id: String?
        var pedido = PHInvalidImageRequestID
        override init(frame: CGRect) {
            super.init(frame: frame)
            contentView.clipsToBounds = true
            contentView.layer.cornerRadius = 6
            contentView.layer.cornerCurve = .continuous
            contentView.backgroundColor = UIColor(white: 0.2, alpha: 1)
            foto.contentMode = .scaleAspectFill
            foto.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            foto.frame = contentView.bounds
            contentView.addSubview(foto)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func prepareForReuse() {
            super.prepareForReuse()
            if pedido != PHInvalidImageRequestID { Biblioteca.unica.imagenes.cancelImageRequest(pedido) }
            id = nil
            foto.image = nil
        }
    }

    private let disposicion = Disposicion()
    private lazy var lista = UICollectionView(frame: .zero, collectionViewLayout: disposicion)
    private var fotos = PHFetchResult<PHAsset>()
    private(set) var mandando = false
    private var ultima = -1
    /// El video actual, abierto encima de su miniatura.
    let video = VideoAbierto()

    override init(frame: CGRect) {
        super.init(frame: frame)
        lista.backgroundColor = .clear
        lista.showsHorizontalScrollIndicator = false
        lista.decelerationRate = .fast
        lista.dataSource = self
        lista.delegate = self
        lista.contentInsetAdjustmentBehavior = .never
        lista.register(Mini.self, forCellWithReuseIdentifier: "m")
        lista.accessibilityIdentifier = "tira"
        addSubview(lista)
        addSubview(video)
        video.isHidden = true
        disposicion.esVideo = { [weak self] i in
            guard let self, i < self.fotos.count else { return false }
            return self.fotos.object(at: i).mediaType == .video
        }
        video.alAgarrar = { [weak self] si in self?.abrir(si) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard lista.frame != bounds else { return }
        let p = max(0, ultima)
        lista.frame = bounds
        let m = bounds.width / 2 - Disposicion.aire - Disposicion.foto / 2
        lista.contentInset = UIEdgeInsets(top: 0, left: m, bottom: 0, right: m)
        ir(CGFloat(p))
        acomodarVideo()
    }

    var adelantando: Bool { video.arrastrando }

    /// El video abierto va justo encima de su miniatura, y solo se ve cuando la tira está quieta.
    private func acomodarVideo(animado: Bool = false) {
        let p = disposicion.posicion, i = Int(p.rounded())
        let si = i >= 0 && i < fotos.count && !mandando && abs(p - CGFloat(i)) < 0.02 && fotos.object(at: i).mediaType == .video
        video.isHidden = !si
        guard si else { return }
        let m = disposicion.marco(i, CGFloat(i))
        let r = CGRect(x: m.minX - lista.contentOffset.x, y: 0, width: m.width, height: bounds.height)
        if animado {
            video.frame = r
        } else {
            UIView.performWithoutAnimation {
                video.frame = r
                video.layoutIfNeeded()
            }
        }
    }

    private func abrir(_ si: Bool) {
        disposicion.abierto = si ? VideoAbierto.anchoAgarrado : Disposicion.video
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.disposicion.invalidateLayout()
            self.lista.layoutIfNeeded()
            self.acomodarVideo(animado: true)
            self.video.layoutIfNeeded()
        }
    }

    func poner(_ f: PHFetchResult<PHAsset>, en i: Int) {
        fotos = f
        ultima = i
        lista.reloadData()
        lista.layoutIfNeeded()
        ir(CGFloat(i))
        acomodarVideo()
    }

    /// La página se está moviendo: la tira acompaña.
    func ir(_ p: CGFloat) {
        guard !mandando, bounds.width > 0 else { return }
        ultima = Int(p.rounded())
        lista.contentOffset = CGPoint(x: p * Disposicion.paso - lista.contentInset.left, y: 0)
        acomodarVideo()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { fotos.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let c = collectionView.dequeueReusableCell(withReuseIdentifier: "m", for: indexPath) as! Mini
        guard indexPath.item < fotos.count else { return c }
        let a = fotos.object(at: indexPath.item)
        c.id = a.localIdentifier
        let id = a.localIdentifier
        c.pedido = Biblioteca.unica.imagenes.requestImage(for: a, targetSize: CGSize(width: 174, height: 174), contentMode: .aspectFill, options: Celda.opcionesCache) { [weak c] im, _ in
            guard let c, c.id == id, let im else { return }
            c.foto.image = im
        }
        return c
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        ultima = indexPath.item
        alElegir?(indexPath.item)
        UIView.animate(withDuration: 0.25) { self.ir(CGFloat(indexPath.item)); self.lista.layoutIfNeeded() }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        mandando = true
        acomodarVideo()
        alTocar?(true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard mandando else { return }
        let i = Int(disposicion.posicion.rounded())
        guard i != ultima, i >= 0, i < fotos.count else { return }
        ultima = i
        alElegir?(i)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { fin() } }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { fin() }
    private func fin() {
        mandando = false
        acomodarVideo()
        alTocar?(false)
    }
}
