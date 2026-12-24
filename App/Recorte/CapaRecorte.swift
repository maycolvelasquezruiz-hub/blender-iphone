import UIKit

/// Lo que se ve al mantener presionado: la cosa se despega, sigue al dedo y, al soltar,
/// vuelve a su sitio con un borde de luz y las opciones en gotas de vidrio.
final class CapaRecorte: UIView {
    enum Opcion: CaseIterable {
        case copiar, guardar, compartir, sticker
        var nombre: String {
            switch self {
            case .copiar: return "Copiar"
            case .guardar: return "Guardar"
            case .compartir: return "Compartir"
            case .sticker: return "Sticker"
            }
        }
        var icono: String {
            switch self {
            case .copiar: return "doc.on.doc"
            case .guardar: return "square.and.arrow.down"
            case .compartir: return "square.and.arrow.up"
            case .sticker: return "face.smiling"
            }
        }
    }

    var alElegir: ((Opcion, Recorte, UIView) -> Void)?
    var alCerrar: (() -> Void)?
    private(set) var activa = false
    private(set) var enMano = false

    private let velo = UIView()
    private let luz = UIView()
    private let colores = CAGradientLayer()
    private let filo = CALayer()
    private let brillo = UIView()
    private let coloresBrillo = CAGradientLayer()
    private let mascaraBrillo = CALayer()
    private let sujeto = UIImageView()
    private let grupo = GrupoVidrio(union: 13)
    private var gotas: [Vidrio] = []
    private var recorte: Recorte?
    private var marco = CGRect.zero
    private var agarre = CGPoint.zero
    private var viajando = false
    private var turno = 0

    private static let lado: CGFloat = 78
    private static let achicado: CGFloat = 0.56

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        overrideUserInterfaceStyle = .dark
        velo.backgroundColor = .black
        velo.alpha = 0
        addSubview(velo)

        let suave = UIColor.white.withAlphaComponent(0.5)
        let tonos: [UIColor] = [suave, .white, suave, .white, suave]
        for (vista, capa, mascara) in [(brillo, coloresBrillo, mascaraBrillo), (luz, colores, filo)] {
            capa.type = .conic
            capa.colors = tonos.map(\.cgColor)
            capa.startPoint = CGPoint(x: 0.5, y: 0.5)
            capa.endPoint = CGPoint(x: 1, y: 0.5)
            vista.layer.addSublayer(capa)
            vista.layer.mask = mascara
            vista.isUserInteractionEnabled = false
            vista.alpha = 0
            addSubview(vista)
        }
        sujeto.contentMode = .scaleToFill
        sujeto.layer.shadowColor = UIColor.black.cgColor
        sujeto.layer.shadowRadius = 16
        sujeto.layer.shadowOffset = CGSize(width: 0, height: 10)
        sujeto.accessibilityIdentifier = "recorte"
        sujeto.isAccessibilityElement = true
        sujeto.accessibilityLabel = "Recorte"
        addSubview(sujeto)
        addSubview(grupo)

        for o in Opcion.allCases {
            let g = Vidrio(claro: true, armado: false)
            g.bounds = CGRect(x: 0, y: 0, width: CapaRecorte.lado, height: CapaRecorte.lado)
            var c = UIButton.Configuration.plain()
            c.imagePlacement = .top
            c.imagePadding = 5
            c.contentInsets = .zero
            c.baseForegroundColor = .white
            c.image = Icono.de(o.icono, 20, .medium)
            c.attributedTitle = AttributedString(o.nombre, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 12, weight: .semibold)]))
            c.titleLineBreakMode = .byClipping
            let b = UIButton(configuration: c)
            b.frame = g.bounds
            b.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            b.accessibilityIdentifier = "opcion" + o.nombre
            b.accessibilityLabel = o.nombre
            b.addAction(UIAction { [weak self, weak g] _ in
                guard let self, let r = self.recorte, let g else { return }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                self.alElegir?(o, r, g)
            }, for: .touchUpInside)
            g.contentView.addSubview(b)
            g.isHidden = true
            grupo.contentView.addSubview(g)
            gotas.append(g)
        }
        let t = UITapGestureRecognizer(target: self, action: #selector(afuera(_:)))
        t.cancelsTouchesInView = false
        addGestureRecognizer(t)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        velo.frame = bounds
        grupo.frame = bounds
    }

    /// ¿El dedo está sobre lo recortado?
    func toca(_ p: CGPoint) -> Bool { activa && sujeto.frame.insetBy(dx: -8, dy: -8).contains(p) }

    // MARK: Despegar

    func levantar(_ r: Recorte, marco m: CGRect, dedo: CGPoint, conElDedo: Bool) {
        turno += 1
        recorte = r
        marco = m
        agarre = dedo
        viajando = false
        enMano = conElDedo
        activa = true
        isHidden = false
        layoutIfNeeded()
        ocultarGotas(animado: false)
        luz.alpha = 0
        brillo.alpha = 0
        sujeto.transform = .identity
        sujeto.image = UIImage(cgImage: r.imagen)
        sujeto.frame = m
        sujeto.alpha = 1
        sujeto.layer.shadowOpacity = 0
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        UIView.animate(withDuration: 0.25) { self.velo.alpha = 0.52 }
        UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.58, initialSpringVelocity: 0.6, options: [.allowUserInteraction]) {
            self.sujeto.transform = CGAffineTransform(scaleX: 1.05, y: 1.05)
            self.sujeto.layer.shadowOpacity = 0.55
        }
        prepararBorde(r)
        if !conElDedo {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self, turno] in
                guard let self, self.turno == turno else { return }
                self.soltar()
            }
        }
    }

    /// Lo vuelve a tomar después de haberlo soltado.
    func agarrar(_ p: CGPoint) {
        guard activa else { return }
        enMano = true
        viajando = false
        agarre = p
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        ocultarGotas(animado: true)
        UIView.animate(withDuration: 0.2) {
            self.luz.alpha = 0
            self.brillo.alpha = 0
        }
    }

    func mover(_ p: CGPoint) {
        guard activa, enMano else { return }
        if !viajando {
            guard hypot(p.x - agarre.x, p.y - agarre.y) > 10 else { return }
            viajando = true
        }
        // El punto que se agarró se queda bajo el dedo.
        let k = CapaRecorte.achicado
        let c = CGPoint(x: p.x + (marco.midX - agarre.x) * k, y: p.y + (marco.midY - agarre.y) * k)
        UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.sujeto.center = c
            self.sujeto.transform = CGAffineTransform(scaleX: k, y: k)
        }
    }

    func soltar() {
        guard activa else { return }
        enMano = false
        viajando = false
        let c = CGPoint(x: marco.midX, y: marco.midY - 8)
        let t = CGAffineTransform(scaleX: 1.04, y: 1.04)
        for v in [luz, brillo] {
            v.transform = .identity
            v.center = c
            v.transform = t
        }
        girar(true)
        UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.3, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.sujeto.center = c
            self.sujeto.transform = t
        }
        UIView.animate(withDuration: 0.35, delay: 0.16, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.luz.alpha = 1
            self.brillo.alpha = 0.85
        }
        mostrarGotas()
    }

    func cerrar(animado: Bool = true) {
        guard activa else { return }
        turno += 1
        activa = false
        enMano = false
        ocultarGotas(animado: animado)
        let fin = { [weak self, turno] in
            guard let self, self.turno == turno, !self.activa else { return }
            self.isHidden = true
            self.girar(false)
            self.sujeto.image = nil
            self.recorte = nil
        }
        if animado {
            UIView.animate(withDuration: 0.28, delay: 0, options: [.beginFromCurrentState]) {
                self.velo.alpha = 0
                self.luz.alpha = 0
                self.brillo.alpha = 0
                self.sujeto.center = CGPoint(x: self.marco.midX, y: self.marco.midY)
                self.sujeto.transform = .identity
                self.sujeto.layer.shadowOpacity = 0
            } completion: { _ in fin() }
        } else {
            velo.alpha = 0
            luz.alpha = 0
            brillo.alpha = 0
            fin()
        }
        alCerrar?()
    }

    @objc private func afuera(_ g: UITapGestureRecognizer) {
        guard activa, !enMano else { return }
        let p = g.location(in: self)
        if gotas.contains(where: { !$0.isHidden && $0.frame.insetBy(dx: -6, dy: -6).contains(p) }) { return }
        cerrar()
    }

    // MARK: Borde de luz

    private func prepararBorde(_ r: Recorte) {
        let e = max(traitCollection.displayScale, 2)
        let tam = CGSize(width: max(marco.width * e, 2), height: max(marco.height * e, 2))
        let margen = 34 * e
        let s = turno
        filo.contents = nil
        mascaraBrillo.contents = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let b = Recortador.borde(r.imagen, tam: tam, margen: margen, filo: 2.4 * e, brillo: 9 * e) else { return }
            DispatchQueue.main.async {
                guard let self, self.turno == s else { return }
                let area = self.marco.insetBy(dx: -34, dy: -34)
                let d = hypot(area.width, area.height)
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                for (vista, capa, mascara, im) in [(self.luz, self.colores, self.filo, b.filo), (self.brillo, self.coloresBrillo, self.mascaraBrillo, b.brillo)] {
                    vista.bounds = CGRect(origin: .zero, size: area.size)
                    capa.frame = CGRect(x: (area.width - d) / 2, y: (area.height - d) / 2, width: d, height: d)
                    mascara.frame = vista.bounds
                    mascara.contents = im
                }
                CATransaction.commit()
            }
        }
    }

    private func girar(_ si: Bool) {
        for c in [colores, coloresBrillo] {
            c.removeAnimation(forKey: "giro")
            guard si, !UIAccessibility.isReduceMotionEnabled, !ProcessInfo.processInfo.arguments.contains("-quieto") else { continue }
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = 0
            a.toValue = CGFloat.pi * 2
            a.duration = 4.2
            a.repeatCount = .infinity
            c.add(a, forKey: "giro")
        }
    }

    // MARK: Gotas de vidrio

    private func mostrarGotas() {
        let l = CapaRecorte.lado, hueco: CGFloat = 13
        let ancho = l * CGFloat(gotas.count) + hueco * CGFloat(gotas.count - 1)
        let s = safeAreaInsets
        let arriba = marco.minY - 8 - marco.height * 0.02
        let abajo = marco.maxY - 8 + marco.height * 0.02
        var y = arriba - l / 2 - 16
        var nace = CGPoint(x: marco.midX, y: arriba + 20)
        if y - l / 2 < s.top + 6 {
            y = abajo + l / 2 + 18
            nace = CGPoint(x: marco.midX, y: abajo - 20)
            if y + l / 2 > bounds.height - s.bottom - 6 {
                // No hay sitio ni arriba ni abajo: encima, cerca del borde de abajo.
                y = bounds.height - s.bottom - l / 2 - 26
                nace = CGPoint(x: marco.midX, y: y + 40)
            }
        }
        let x0 = min(max(marco.midX - ancho / 2, 12 + s.left), max(12, bounds.width - ancho - 12 - s.right))
        for (i, g) in gotas.enumerated() {
            g.layer.removeAllAnimations()
            g.isHidden = false
            g.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
            g.center = CGPoint(x: min(max(nace.x, x0 + l / 2), x0 + ancho - l / 2), y: nace.y)
            g.armar(false)
            let fin = CGPoint(x: x0 + l / 2 + CGFloat(i) * (l + hueco), y: y)
            UIView.animate(withDuration: 0.55, delay: 0.1 + Double(i) * 0.025, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.4, options: [.allowUserInteraction]) {
                g.armar(true)
                g.transform = .identity
                g.center = fin
            }
        }
    }

    private func ocultarGotas(animado: Bool) {
        let c = gotas.filter { !$0.isHidden }
        guard !c.isEmpty else { return }
        guard animado else {
            c.forEach { $0.isHidden = true }
            return
        }
        let medio = CGPoint(x: c.map(\.center.x).reduce(0, +) / CGFloat(c.count), y: c[0].center.y)
        UIView.animate(withDuration: 0.24, delay: 0, options: [.beginFromCurrentState]) {
            for g in c {
                g.armar(false)
                g.center = CGPoint(x: (g.center.x + medio.x) / 2, y: g.center.y)
                g.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
            }
        } completion: { [weak self] _ in
            guard let self, !self.activa || self.enMano else { return }
            c.forEach { $0.isHidden = true }
        }
    }
}
