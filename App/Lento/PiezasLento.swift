import UIKit

/// Capa blanca que se prende encima del vidrio, para lo que queda fijo.
private final class Blanco: UIView {
    init() {
        super.init(frame: .zero)
        backgroundColor = .white
        alpha = 0
        isUserInteractionEnabled = false
        cornerConfiguration = .capsule()
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Avisa que el video va lento. Con el candado puesto se vuelve blanca y al tocarla se sale de lento.
final class PildoraLento: UIControl {
    static let alto: CGFloat = 48
    private static let ancho: CGFloat = 164, anchoFija: CGFloat = 198

    private let vidrio = Vidrio(vivo: false, armado: false)
    private let blanco = Blanco()
    private let icono = UIImageView()
    private let texto = UILabel()
    private let equis = UIImageView(image: Icono.de("xmark", 12.5, .heavy))
    private(set) var fija = false
    private var visible = false

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: PildoraLento.ancho, height: PildoraLento.alto))
        vidrio.isUserInteractionEnabled = false
        texto.text = "Lento ¼×"
        texto.font = .systemFont(ofSize: 17, weight: .bold)
        for i in [icono, equis] { i.contentMode = .center }
        equis.alpha = 0
        addSubview(vidrio)
        for v in [blanco, icono, texto, equis] as [UIView] { vidrio.contentView.addSubview(v) }
        isHidden = true
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityIdentifier = "lento"
        pintar()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func pintar() {
        let c: UIColor = fija ? .black : .white
        icono.image = Icono.de(fija ? "lock.fill" : "gauge.with.dots.needle.33percent", fija ? 15 : 17, .bold)
        icono.tintColor = c
        texto.textColor = c
        equis.tintColor = c
        accessibilityLabel = fija ? "Lento fijo. Toca para volver a normal" : "Lento"
        accessibilityTraits = fija ? .button : .staticText
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        vidrio.frame = bounds
        blanco.frame = bounds
        let h = bounds.height, t = ceil(texto.intrinsicContentSize.width)
        // El candado es más angosto que el reloj: va más pegado al texto.
        let aire: CGFloat = fija ? 2 : 8
        let x = (bounds.width - (fija ? 34 : 0) - (24 + aire + t)) / 2
        icono.frame = CGRect(x: x, y: 0, width: 24, height: h)
        texto.frame = CGRect(x: x + 24 + aire, y: 0, width: t, height: h)
        equis.frame = CGRect(x: bounds.width - 40, y: 0, width: 26, height: h)
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.95, y: 0.95) : .identity
            }
        }
    }

    func mostrar(_ si: Bool) {
        guard si != visible else { return }
        visible = si
        if si {
            fija = false
            blanco.alpha = 0
            equis.alpha = 0
            isUserInteractionEnabled = false
            bounds.size.width = PildoraLento.ancho
            pintar()
            setNeedsLayout()
            layoutIfNeeded()
            isHidden = false
            vidrio.armar(false)
            transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
            UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0, options: [.allowUserInteraction]) {
                self.vidrio.armar(true)
                self.transform = .identity
            }
        } else {
            isUserInteractionEnabled = false
            UIView.animate(withDuration: 0.25, animations: {
                self.vidrio.armar(false)
                self.transform = CGAffineTransform(scaleX: 0.85, y: 0.85)
            }, completion: { _ in
                guard !self.visible else { return }
                self.isHidden = true
                self.transform = .identity
            })
        }
    }

    /// Queda puesto el candado.
    func fijar() {
        guard visible, !fija else { return }
        fija = true
        isUserInteractionEnabled = true
        UIView.transition(with: self, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.pintar() }
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0, options: [.allowUserInteraction]) {
            self.bounds.size.width = PildoraLento.anchoFija
            self.blanco.alpha = 0.92
            self.equis.alpha = 1
            self.setNeedsLayout()
            self.layoutIfNeeded()
        }
    }
}

/// Gota con un candado abierto: sale cerca del dedo mientras el video va lento. Si el dedo llega hasta ella, queda lento.
final class Candado: UIView {
    static let lado: CGFloat = 60
    /// Qué tan lejos del dedo sale.
    static let distancia: CGFloat = 128

    /// Hacia dónde tiene que ir el dedo para llegar.
    enum Lado {
        case arriba, abajo, izquierda, derecha

        var rumbo: CGVector {
            switch self {
            case .arriba: CGVector(dx: 0, dy: -1)
            case .abajo: CGVector(dx: 0, dy: 1)
            case .izquierda: CGVector(dx: -1, dy: 0)
            case .derecha: CGVector(dx: 1, dy: 0)
            }
        }
        /// Las flechas están dibujadas hacia arriba.
        var giro: CGFloat {
            switch self {
            case .arriba: 0
            case .abajo: .pi
            case .izquierda: -.pi / 2
            case .derecha: .pi / 2
            }
        }
        var frase: String {
            switch self {
            case .arriba: "Sube el dedo al candado y se queda lento"
            case .abajo: "Baja el dedo al candado y se queda lento"
            case .izquierda, .derecha: "Lleva el dedo al candado y se queda lento"
            }
        }
    }

    private let vidrio = Vidrio(vivo: false, armado: false)
    private let blanco = Blanco()
    private let icono = UIImageView()
    private let flechas = (0..<3).map { _ in UIImageView() }
    private(set) var visible = false
    private(set) var hacia = Lado.arriba

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Candado.lado, height: Candado.lado))
        isUserInteractionEnabled = false
        isHidden = true
        vidrio.frame = bounds
        blanco.frame = bounds
        icono.frame = bounds
        icono.contentMode = .center
        for f in flechas {
            f.image = Icono.de("chevron.up", 15, .bold)
            f.bounds = CGRect(x: 0, y: 0, width: 24, height: 16)
            f.tintColor = .white
            f.contentMode = .center
            f.alpha = 0
            f.layer.shadowColor = UIColor.black.cgColor
            f.layer.shadowOpacity = 0.45
            f.layer.shadowRadius = 3
            f.layer.shadowOffset = .zero
            addSubview(f)
        }
        addSubview(vidrio)
        vidrio.contentView.addSubview(blanco)
        vidrio.contentView.addSubview(icono)
    }
    required init?(coder: NSCoder) { fatalError() }

    func aparecer(hacia l: Lado) {
        visible = true
        hacia = l
        icono.image = Icono.de("lock.open.fill", 21, .semibold)
        icono.tintColor = .white
        blanco.alpha = 0
        alpha = 1
        isHidden = false
        // Tres flechas entre el dedo y el candado.
        for (i, f) in flechas.enumerated() {
            let lejos = CGFloat(77 - i * 13)
            f.layer.removeAllAnimations()
            f.center = CGPoint(x: Candado.lado / 2 - l.rumbo.dx * lejos, y: Candado.lado / 2 - l.rumbo.dy * lejos)
            f.transform = CGAffineTransform(rotationAngle: l.giro)
            f.alpha = 0
        }
        vidrio.armar(false)
        transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.68, initialSpringVelocity: 0, options: [.allowUserInteraction]) {
            self.vidrio.armar(true)
            self.transform = .identity
        }
        for (i, f) in flechas.enumerated() {
            f.alpha = 0.25
            UIView.animate(withDuration: 0.55, delay: 0.15 * Double(i), options: [.repeat, .autoreverse, .curveEaseInOut]) { f.alpha = 1 }
        }
    }

    /// De 0 (lejos) a 1 (el dedo ya llegó).
    func acercar(_ c: CGFloat) {
        guard visible else { return }
        UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.transform = CGAffineTransform(scaleX: 1 + 0.14 * c, y: 1 + 0.14 * c)
            self.blanco.alpha = 0.3 * c
        }
    }

    /// Se cierra y vuela hasta la cápsula de arriba.
    func cerrar(hacia p: CGPoint) {
        guard visible else { return }
        visible = false
        flechas.forEach {
            $0.layer.removeAllAnimations()
            $0.alpha = 0
        }
        icono.image = Icono.de("lock.fill", 21, .semibold)
        icono.tintColor = .black
        UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState]) {
            self.blanco.alpha = 0.95
            self.transform = CGAffineTransform(scaleX: 1.2, y: 1.2)
        } completion: { _ in
            UIView.animate(withDuration: 0.32, delay: 0.02, options: [.curveEaseIn]) {
                self.center = p
                self.transform = CGAffineTransform(scaleX: 0.38, y: 0.38)
                self.alpha = 0.2
            } completion: { _ in
                if !self.visible { self.isHidden = true }
            }
        }
    }

    func quitar() {
        guard visible else { return }
        visible = false
        UIView.animate(withDuration: 0.2, animations: {
            self.vidrio.armar(false)
            self.alpha = 0
            self.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
        }, completion: { _ in if !self.visible { self.isHidden = true } })
    }
}

/// Pausa o sigue, en grande y al centro, mientras el video está fijo en lento.
final class BotonCentro: UIView {
    static let lado: CGFloat = 86
    private let vidrio = Vidrio(claro: true, vivo: false, armado: false)
    private let icono = UIImageView()
    private var turno = 0
    private var puesto = ""

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: BotonCentro.lado, height: BotonCentro.lado))
        isUserInteractionEnabled = false
        isHidden = true
        vidrio.frame = bounds
        icono.frame = bounds
        icono.contentMode = .center
        icono.tintColor = .white
        icono.layer.shadowColor = UIColor.black.cgColor
        icono.layer.shadowOpacity = 0.35
        icono.layer.shadowRadius = 5
        icono.layer.shadowOffset = .zero
        addSubview(vidrio)
        vidrio.contentView.addSubview(icono)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// `seQueda`: no se va solo (cuando está en pausa).
    func mostrar(_ nombre: String, seQueda: Bool) {
        turno += 1
        let t = turno
        if isHidden || puesto.isEmpty {
            vidrio.armar(false)
            transform = CGAffineTransform(scaleX: 0.75, y: 0.75)
            isHidden = false
        }
        icono.image = Icono.de(nombre, 34, .semibold)
        puesto = nombre
        UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.vidrio.armar(true)
            self.transform = .identity
        }
        guard !seQueda else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self, self.turno == t else { return }
            self.quitar()
        }
    }

    func quitar() {
        guard !puesto.isEmpty else { return }
        turno += 1
        puesto = ""
        UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
            self.vidrio.armar(false)
            self.transform = CGAffineTransform(scaleX: 1.08, y: 1.08)
        }, completion: { _ in if self.puesto.isEmpty { self.isHidden = true } })
    }
}
