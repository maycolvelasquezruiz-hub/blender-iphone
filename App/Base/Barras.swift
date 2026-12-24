import UIKit

/// Título grande a la izquierda, con una línea chica debajo (el día que se está viendo).
final class TituloGrande: UIView {
    let titulo = UILabel()
    let detalle = UILabel()

    init(_ t: String) {
        super.init(frame: .zero)
        titulo.text = t
        titulo.font = .systemFont(ofSize: 27, weight: .bold)
        titulo.textColor = .label
        titulo.accessibilityTraits = .header
        detalle.font = .systemFont(ofSize: 12.5, weight: .semibold)
        detalle.textColor = .label
        detalle.isHidden = true
        let p = UIStackView(arrangedSubviews: [titulo, detalle])
        p.axis = .vertical
        // La barra mide 44: el nombre y el día tienen que caber los dos.
        p.spacing = -3
        p.translatesAutoresizingMaskIntoConstraints = false
        addSubview(p)
        NSLayoutConstraint.activate([
            p.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            p.trailingAnchor.constraint(equalTo: trailingAnchor),
            p.topAnchor.constraint(equalTo: topAnchor),
            p.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 150),
        ])
        for l in [titulo, detalle] {
            l.setContentCompressionResistancePriority(.required, for: .vertical)
            l.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func detallar(_ t: String?) {
        guard detalle.text != t else { return }
        detalle.text = t
        detalle.isHidden = (t ?? "").isEmpty
    }

    /// Lo pone a la izquierda de la barra, sin vidrio detrás.
    func colocar(en item: UINavigationItem) {
        let b = UIBarButtonItem(customView: self)
        b.hidesSharedBackground = true
        item.leftBarButtonItem = b
        item.title = nil
        item.largeTitleDisplayMode = .never
    }
}

struct Accion {
    let id: String
    let titulo: String
    let icono: String
    var activa = true
    let hacer: () -> Void
}

/// Barra de abajo: una cápsula de vidrio con un ícono en cada opción, con su nombre o sin él.
final class BarraAcciones: UIView {
    static let alto: CGFloat = 64
    /// Sin nombres es más baja y angosta.
    static let altoChico: CGFloat = 52
    private let conNombres: Bool
    private let vidrio = Vidrio()
    private let fila = UIStackView()
    private var botones: [String: UIButton] = [:]

    init(conNombres: Bool = true) {
        self.conNombres = conNombres
        super.init(frame: .zero)
        fila.distribution = .fillEqually
        vidrio.contentView.addSubview(fila)
        addSubview(vidrio)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        vidrio.frame = bounds
        fila.frame = vidrio.bounds.insetBy(dx: 8, dy: 2)
    }

    func poner(_ acciones: [Accion]) {
        fila.arrangedSubviews.forEach { $0.removeFromSuperview() }
        botones = [:]
        for a in acciones {
            var c = UIButton.Configuration.plain()
            c.imagePlacement = .top
            c.imagePadding = 4
            c.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)
            c.baseForegroundColor = .label
            c.titleLineBreakMode = .byClipping
            let b = UIButton(configuration: c)
            b.accessibilityIdentifier = a.id
            b.addAction(UIAction { _ in a.hacer() }, for: .touchUpInside)
            b.isEnabled = a.activa
            botones[a.id] = b
            fila.addArrangedSubview(b)
            vestir(a.id, a.titulo, a.icono)
        }
    }

    func vestir(_ id: String, _ titulo: String, _ icono: String, color: UIColor? = nil) {
        guard let b = botones[id], var c = b.configuration else { return }
        c.image = Icono.de(icono, conNombres ? 19 : 21, .medium)
        if conNombres { c.attributedTitle = AttributedString(titulo, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 11.5, weight: .semibold)])) }
        c.baseForegroundColor = color ?? .label
        b.configuration = c
        b.accessibilityLabel = titulo
    }

    func activar(_ id: String, _ si: Bool) { botones[id]?.isEnabled = si }
    func vista(_ id: String) -> UIView? { botones[id] }
}

/// Manija para bajar rápido por miles de fotos; muestra el mes por donde va.
final class Deslizador: UIView {
    var alMover: ((CGFloat) -> String)?
    var alEmpezar: (() -> Void)?
    private let manija = Vidrio()
    private let globo = Vidrio(vivo: false)
    private let mes = UILabel()
    private var temporizador: Timer?
    private(set) var arrastrando = false
    private var agarre: CGFloat = 0
    private var parte: CGFloat = 0
    private let altoManija: CGFloat = 54

    override init(frame: CGRect) {
        super.init(frame: frame)
        let i = UIImageView(image: Icono.de("chevron.up.chevron.down", 13, .bold))
        i.tintColor = .label
        i.contentMode = .center
        i.frame = CGRect(x: 0, y: 0, width: 34, height: altoManija)
        manija.contentView.addSubview(i)
        mes.font = .systemFont(ofSize: 16, weight: .bold)
        mes.textColor = .label
        mes.textAlignment = .center
        globo.contentView.addSubview(mes)
        globo.isHidden = true
        addSubview(globo)
        addSubview(manija)
        alpha = 1
        isHidden = true
        let g = UIPanGestureRecognizer(target: self, action: #selector(mover(_:)))
        manija.addGestureRecognizer(g)
        manija.isAccessibilityElement = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, manija.frame.insetBy(dx: -14, dy: -10).contains(point) else { return nil }
        return manija
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        acomodar()
    }

    private func acomodar() {
        let y = parte * max(0, bounds.height - altoManija)
        manija.frame = CGRect(x: bounds.width - 38, y: y, width: 34, height: altoManija)
        let a = min(230, mes.sizeThatFits(CGSize(width: 400, height: 40)).width + 36)
        globo.frame = CGRect(x: bounds.width - 38 - 14 - a, y: y + 6, width: a, height: 42)
        mes.frame = globo.bounds
    }

    /// La lista se movió sola: acompaña y se esconde al rato.
    func seguir(_ p: CGFloat, visible: Bool) {
        guard !arrastrando else { return }
        parte = min(max(p, 0), 1)
        acomodar()
        guard visible else { return }
        if isHidden {
            isHidden = false
            manija.transform = CGAffineTransform(translationX: 50, y: 0)
            UIView.animate(withDuration: 0.3, delay: 0, options: [.allowUserInteraction]) { self.manija.transform = .identity }
        }
        dormir()
    }

    private func dormir() {
        temporizador?.invalidate()
        temporizador = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            guard let self, !self.arrastrando else { return }
            UIView.animate(withDuration: 0.3, animations: { self.manija.transform = CGAffineTransform(translationX: 50, y: 0) }, completion: { _ in
                guard !self.arrastrando else { return }
                self.isHidden = true
                self.manija.transform = .identity
            })
        }
    }

    @objc private func mover(_ g: UIPanGestureRecognizer) {
        let y = g.location(in: self).y
        switch g.state {
        case .began:
            arrastrando = true
            temporizador?.invalidate()
            manija.transform = .identity
            agarre = y - manija.frame.minY
            globo.isHidden = false
            alEmpezar?()
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            fallthrough
        case .changed:
            parte = min(max((y - agarre) / max(1, bounds.height - altoManija), 0), 1)
            let t = alMover?(parte) ?? ""
            if t != mes.text {
                if mes.text != nil { UISelectionFeedbackGenerator().selectionChanged() }
                mes.text = t
            }
            acomodar()
        default:
            arrastrando = false
            globo.isHidden = true
            mes.text = nil
            dormir()
        }
    }
}
