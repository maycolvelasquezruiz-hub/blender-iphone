import Photos
import UIKit

/// Una foto de la cuadrícula.
final class Celda: UICollectionViewCell {
    static let id = "celda"

    let imagen = UIImageView()
    private let sombra = CAGradientLayer()
    private let tiempo = UILabel()
    private let simbolo = UIImageView()
    private let corazon = UIImageView()
    private let marca = UIView()
    private let numero = UILabel()
    private let aro = CALayer()
    private var pedido = PHInvalidImageRequestID
    private var tamPedido: CGFloat = 0
    private(set) var asset: PHAsset?
    private var version: Date?

    var eligiendo = false { didSet { if eligiendo != oldValue { pintar() } } }
    var orden: Int? { didSet { pintar() } }

    private static let opciones: PHImageRequestOptions = {
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = true
        return o
    }()
    static var opcionesCache: PHImageRequestOptions { opciones }

    /// Las últimas miniaturas vistas, para que la lista no parpadee al actualizarse.
    private static let memoria: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 160
        c.totalCostLimit = 48 * 1024 * 1024
        return c
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Las esquinas van en la propia foto: así el iPhone la dibuja de una pasada y la lista corre más suave.
        imagen.backgroundColor = Tono.hueco
        imagen.contentMode = .scaleAspectFill
        imagen.clipsToBounds = true
        imagen.layer.cornerRadius = 6
        imagen.layer.cornerCurve = .continuous
        contentView.addSubview(imagen)

        sombra.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.55).cgColor]
        sombra.cornerRadius = 6
        sombra.cornerCurve = .continuous
        sombra.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        sombra.masksToBounds = true
        contentView.layer.addSublayer(sombra)

        tiempo.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        tiempo.textColor = .white
        tiempo.textAlignment = .right
        simbolo.tintColor = .white
        simbolo.contentMode = .scaleAspectFit
        corazon.image = Icono.de("heart.fill", 12, .bold)
        corazon.tintColor = .white
        corazon.contentMode = .center
        [tiempo, simbolo, corazon].forEach { contentView.addSubview($0) }

        aro.borderWidth = 3
        aro.cornerRadius = 6
        aro.cornerCurve = .continuous
        contentView.layer.addSublayer(aro)

        marca.layer.cornerRadius = 12
        marca.layer.borderWidth = 1.8
        marca.isUserInteractionEnabled = false
        numero.font = .monospacedDigitSystemFont(ofSize: 13, weight: .bold)
        numero.textColor = Tono.sobreAcento
        numero.textAlignment = .center
        numero.adjustsFontSizeToFitWidth = true
        numero.minimumScaleFactor = 0.6
        marca.addSubview(numero)
        contentView.addSubview(marca)
        isAccessibilityElement = true
        accessibilityTraits = .image
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (c: Celda, _: UITraitCollection) in c.pintar() }
        pintar()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds
        imagen.frame = b
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sombra.frame = CGRect(x: 0, y: b.height - 34, width: b.width, height: 34)
        aro.frame = b
        CATransaction.commit()
        tiempo.frame = CGRect(x: 24, y: b.height - 21, width: b.width - 30, height: 16)
        simbolo.frame = CGRect(x: 6, y: b.height - 20, width: 15, height: 14)
        corazon.frame = CGRect(x: b.width - 24, y: 5, width: 20, height: 18)
        marca.frame = CGRect(x: 6, y: 6, width: 24, height: 24)
        numero.frame = marca.bounds.insetBy(dx: 2, dy: 0)
        if let a = asset, abs(b.width - tamPedido) > 12 { pedir(a) }
    }

    func poner(_ a: PHAsset) {
        let mismo = asset?.localIdentifier == a.localIdentifier
        asset = a
        var icono: String?
        if a.mediaType == .video {
            tiempo.text = Fecha.duracion(a.duration)
            icono = a.mediaSubtypes.contains(.videoHighFrameRate) ? "slowmo" : "play.fill"
        } else {
            tiempo.text = nil
            if a.mediaSubtypes.contains(.photoLive) { icono = "livephoto" }
            if a.representsBurst { icono = "square.stack.3d.down.right" }
        }
        simbolo.image = icono.flatMap { Icono.de($0, 12, .bold) }
        corazon.isHidden = !a.isFavorite
        sombra.isHidden = a.mediaType != .video && icono == nil
        if !mismo {
            imagen.image = Celda.memoria.object(forKey: a.localIdentifier as NSString)
            tamPedido = 0
        }
        // Si se editó, la miniatura es otra.
        let otra = mismo && version != a.modificationDate
        version = a.modificationDate
        if bounds.width > 1, abs(bounds.width - tamPedido) > 12 || imagen.image == nil || otra { pedir(a) }
    }

    private func pedir(_ a: PHAsset) {
        let g = Biblioteca.unica.imagenes
        if pedido != PHInvalidImageRequestID { g.cancelImageRequest(pedido) }
        tamPedido = bounds.width
        let e = max(traitCollection.displayScale, 1)
        let t = CGSize(width: bounds.width * e, height: bounds.height * e)
        let id = a.localIdentifier
        pedido = g.requestImage(for: a, targetSize: t, contentMode: .aspectFill, options: Celda.opciones) { [weak self] im, _ in
            guard let self, self.asset?.localIdentifier == id, let im else { return }
            self.imagen.image = im
            Celda.memoria.setObject(im, forKey: id as NSString, cost: Int(im.size.width * im.size.height * im.scale * im.scale) * 4)
        }
    }

    /// Se arma recién si alguien la pide: escribir la fecha de cada foto frenaría la lista.
    override var accessibilityLabel: String? {
        get { asset.map { ($0.mediaType == .video ? "Video, " : "Foto, ") + Fecha.dia($0.creationDate ?? .distantPast) + ($0.mediaType == .video ? ", " + Fecha.duracion($0.duration) : "") } }
        set {}
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        if pedido != PHInvalidImageRequestID { Biblioteca.unica.imagenes.cancelImageRequest(pedido) }
        pedido = PHInvalidImageRequestID
        asset = nil
        imagen.image = nil
        tamPedido = 0
        orden = nil
        alpha = 1
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.18, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.contentView.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.955, y: 0.955) : .identity
            }
        }
    }

    private func pintar() {
        let si = orden != nil
        marca.isHidden = !eligiendo
        let tono = Tono.acento.resolvedColor(with: traitCollection)
        marca.backgroundColor = si ? tono : UIColor.black.withAlphaComponent(0.22)
        marca.layer.borderColor = (si ? tono : UIColor.white.withAlphaComponent(0.92)).cgColor
        numero.text = orden.map { "\($0)" }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        aro.borderColor = tono.cgColor
        aro.isHidden = !(si && eligiendo)
        CATransaction.commit()
        accessibilityTraits = si ? [.image, .selected] : .image
    }
}

/// Título de un día o de un mes.
final class TituloDia: UICollectionReusableView {
    static let id = "tituloDia"
    let texto = UILabel()
    let todo = UIButton(type: .system)
    var alTocar: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        texto.font = .systemFont(ofSize: 19, weight: .bold)
        texto.textColor = .label
        texto.accessibilityTraits = .header
        todo.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        todo.setTitle("Elegir día", for: .normal)
        todo.addAction(UIAction { [weak self] _ in self?.alTocar?() }, for: .touchUpInside)
        addSubview(texto)
        addSubview(todo)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        todo.sizeToFit()
        todo.frame = CGRect(x: bounds.width - todo.bounds.width - 14, y: bounds.height - 40, width: todo.bounds.width, height: 36)
        texto.frame = CGRect(x: 14, y: bounds.height - 36, width: bounds.width - 28 - (todo.isHidden ? 0 : todo.bounds.width + 10), height: 26)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        alTocar = nil
    }
}
