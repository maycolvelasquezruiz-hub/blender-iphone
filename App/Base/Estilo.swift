import UIKit

/// Colores de la app.
enum Tono {
    /// Lo que resalta: blanco de noche, negro de día.
    static let acento = UIColor { $0.userInterfaceStyle == .dark ? .white : .black }
    /// Lo que se escribe encima de `acento`.
    static let sobreAcento = UIColor { $0.userInterfaceStyle == .dark ? .black : .white }
    /// Relleno de los botones de los avisos del iPhone, que siempre escriben en blanco.
    static let relleno = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.34, alpha: 1) : .black }
    static let fondo = UIColor { $0.userInterfaceStyle == .dark ? .black : UIColor(white: 0.955, alpha: 1) }
    static let hueco = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.12, alpha: 1) : UIColor(white: 0.87, alpha: 1) }
}

/// Una pieza de vidrio líquido oficial de Apple.
final class Vidrio: UIVisualEffectView {
    private let claro: Bool
    private let vivo: Bool
    private let tinte: UIColor?

    init(claro: Bool = false, vivo: Bool = true, tinte: UIColor? = nil, radio: CGFloat? = nil, armado: Bool = true) {
        self.claro = claro
        self.vivo = vivo
        self.tinte = tinte
        super.init(effect: nil)
        if armado { effect = nuevoEfecto() }
        if let radio {
            cornerConfiguration = .uniformCorners(radius: .fixed(radio))
        } else {
            cornerConfiguration = .capsule()
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func nuevoEfecto() -> UIVisualEffect {
        let e = UIGlassEffect(style: claro ? .clear : .regular)
        e.isInteractive = vivo
        e.tintColor = tinte
        return e
    }

    /// Materializar o deshacer el vidrio. Se llama dentro de una animación.
    func armar(_ si: Bool) {
        effect = si ? nuevoEfecto() : nil
        contentView.alpha = si ? 1 : 0
    }
}

/// Un grupo de piezas de vidrio que se juntan y se separan como gotas.
final class GrupoVidrio: UIVisualEffectView {
    init(union: CGFloat) {
        let e = UIGlassContainerEffect()
        e.spacing = union
        super.init(effect: e)
    }
    required init?(coder: NSCoder) { fatalError() }

    // Lo que no es una pieza de vidrio deja pasar el dedo.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        return (v === self || v === contentView) ? nil : v
    }
}

/// Deja pasar los toques que no caen en uno de sus hijos.
final class VistaPaso: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        return v === self ? nil : v
    }
}

enum Icono {
    static func de(_ nombre: String, _ tam: CGFloat = 19, _ peso: UIImage.SymbolWeight = .medium) -> UIImage? {
        UIImage(systemName: nombre, withConfiguration: UIImage.SymbolConfiguration(pointSize: tam, weight: peso))
    }

    /// Dibujo propio en una cuadrícula de 24, que toma el color del botón.
    private static func trazo(_ lado: CGFloat, _ dibujo: @escaping () -> Void) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: lado, height: lado)).image { c in
            c.cgContext.scaleBy(x: lado / 24, y: lado / 24)
            UIColor.black.setStroke()
            UIColor.black.setFill()
            dibujo()
        }.withRenderingMode(.alwaysTemplate)
    }

    private static func linea(_ p: UIBezierPath, _ grueso: CGFloat) {
        p.lineWidth = grueso
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        p.stroke()
    }

    /// Girar la pantalla: un teléfono inclinado entre dos flechas.
    static let girar = trazo(27) {
        let t = UIBezierPath(roundedRect: CGRect(x: -3.1, y: -5, width: 6.2, height: 10), cornerRadius: 1.7)
        t.apply(CGAffineTransform(translationX: 12, y: 12).rotated(by: .pi / 4))
        linea(t, 1.8)
        for vuelta in [CGFloat(0), .pi] {
            let mover = CGAffineTransform(translationX: 12, y: 12).rotated(by: vuelta)
            let a = UIBezierPath(arcCenter: .zero, radius: 9.2, startAngle: -75 * .pi / 180, endAngle: 25 * .pi / 180, clockwise: true)
            a.apply(mover)
            linea(a, 1.8)
            let f = UIBezierPath()
            f.move(to: CGPoint(x: 7, y: 6.6))
            f.addLine(to: CGPoint(x: 10, y: 4.6))
            f.addLine(to: CGPoint(x: 6.5, y: 3.1))
            f.close()
            f.apply(mover)
            f.fill()
            linea(f, 1)
        }
    }

    /// Capturar el cuadro: una foto dentro de un visor.
    static let captura = trazo(25) {
        for vuelta in 0..<4 {
            let e = UIBezierPath()
            e.move(to: CGPoint(x: -9, y: -4))
            e.addLine(to: CGPoint(x: -9, y: -6))
            e.addArc(withCenter: CGPoint(x: -6, y: -6), radius: 3, startAngle: .pi, endAngle: -.pi / 2, clockwise: true)
            e.addLine(to: CGPoint(x: -4, y: -9))
            e.apply(CGAffineTransform(translationX: 12, y: 12).rotated(by: CGFloat(vuelta) * .pi / 2))
            linea(e, 2.1)
        }
        let f = UIBezierPath(roundedRect: CGRect(x: 6.7, y: 7.4, width: 10.6, height: 9.2), cornerRadius: 1.9)
        let m = UIBezierPath()
        m.move(to: CGPoint(x: 8.1, y: 14.7))
        m.addLine(to: CGPoint(x: 15.9, y: 14.7))
        m.addLine(to: CGPoint(x: 13.2, y: 11.3))
        m.addLine(to: CGPoint(x: 11.3, y: 13.5))
        m.addLine(to: CGPoint(x: 10.2, y: 12.4))
        m.close()
        f.append(m)
        f.usesEvenOddFillRule = true
        f.fill()
    }
}

extension UIButton {
    /// Botón redondo de vidrio con un ícono.
    static func redondo(_ icono: String, etiqueta: String, tam: CGFloat = 19) -> UIButton {
        var c = UIButton.Configuration.glass()
        c.cornerStyle = .capsule
        c.image = Icono.de(icono, tam, .semibold)
        c.baseForegroundColor = .label
        let b = UIButton(configuration: c)
        b.accessibilityLabel = etiqueta
        return b
    }

    /// Botón de vidrio con ícono y texto.
    static func pastilla(_ icono: String?, _ texto: String, color: UIColor = .label) -> UIButton {
        var c = UIButton.Configuration.glass()
        c.cornerStyle = .capsule
        if let icono { c.image = Icono.de(icono, 16, .semibold) }
        c.imagePadding = 8
        c.attributedTitle = AttributedString(texto, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 16, weight: .semibold)]))
        c.baseForegroundColor = color
        c.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 18, bottom: 12, trailing: 18)
        let b = UIButton(configuration: c)
        b.accessibilityLabel = texto
        return b
    }
}

/// Fechas en palabras de todos los días.
enum Fecha {
    static let idioma = Locale(identifier: "es_PE")

    private static func formato(_ f: String) -> DateFormatter {
        let d = DateFormatter()
        d.locale = idioma
        d.dateFormat = f
        return d
    }
    private static let semana = formato("EEEE d MMM")
    private static let conAno = formato("d MMM yyyy")
    private static let soloMes = formato("LLLL")
    private static let mesAno = formato("LLLL yyyy")
    private static let reloj = formato("h:mm a")
    private static let larga = formato("EEEE d 'de' MMMM 'de' yyyy")

    private static func limpio(_ t: String) -> String {
        let s = t.replacingOccurrences(of: ".", with: "")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    static func dia(_ f: Date) -> String {
        let c = Calendar.current
        if f == .distantPast { return "Sin fecha" }
        if c.isDateInToday(f) { return "Hoy" }
        if c.isDateInYesterday(f) { return "Ayer" }
        if c.isDate(f, equalTo: Date(), toGranularity: .year) { return limpio(semana.string(from: f)) }
        return limpio(conAno.string(from: f))
    }

    static func mes(_ f: Date) -> String {
        if f == .distantPast { return "Sin fecha" }
        if Calendar.current.isDate(f, equalTo: Date(), toGranularity: .year) { return limpio(soloMes.string(from: f)) }
        return limpio(mesAno.string(from: f))
    }

    static func hora(_ f: Date) -> String {
        reloj.string(from: f).lowercased()
    }

    static func completa(_ f: Date) -> String {
        limpio(larga.string(from: f)) + ", " + hora(f)
    }

    static func duracion(_ s: TimeInterval) -> String {
        guard s.isFinite, s >= 0 else { return "0:00" }
        let n = Int(s.rounded(.down))
        if n >= 3600 { return String(format: "%d:%02d:%02d", n / 3600, (n / 60) % 60, n % 60) }
        return String(format: "%d:%02d", n / 60, n % 60)
    }
}

enum Cuenta {
    private static let f: NumberFormatter = {
        let n = NumberFormatter()
        n.numberStyle = .decimal
        n.groupingSeparator = "\u{2009}"
        n.usesGroupingSeparator = true
        return n
    }()
    static func de(_ n: Int) -> String { f.string(from: NSNumber(value: n)) ?? "\(n)" }

    static func frase(fotos: Int, videos: Int) -> String {
        func p(_ n: Int, _ uno: String, _ varios: String) -> String { "\(de(n)) \(n == 1 ? uno : varios)" }
        if videos == 0 { return p(fotos, "foto", "fotos") }
        if fotos == 0 { return p(videos, "video", "videos") }
        return p(fotos, "foto", "fotos") + " y " + p(videos, "video", "videos")
    }
}

/// Aviso corto de vidrio que aparece y se va solo.
final class Aviso {
    private static weak var actual: UIView?

    /// Para avisar cuando la pantalla que lo pidió ya se cerró.
    static var ventana: UIView? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    }

    static func mostrar(_ texto: String, icono: String = "checkmark.circle.fill", en vista: UIView, abajo: CGFloat = 190, dura: TimeInterval = 1.9) {
        quitar()
        let v = Vidrio(vivo: false, armado: false)
        let i = UIImageView(image: Icono.de(icono, 17, .semibold))
        i.tintColor = .label
        let t = UILabel()
        t.text = texto
        t.font = .systemFont(ofSize: 15.5, weight: .semibold)
        t.textColor = .label
        t.numberOfLines = 2
        t.textAlignment = .center
        let fila = UIStackView(arrangedSubviews: [i, t])
        fila.spacing = 9
        fila.alignment = .center
        fila.translatesAutoresizingMaskIntoConstraints = false
        i.setContentHuggingPriority(.required, for: .horizontal)
        i.setContentCompressionResistancePriority(.required, for: .horizontal)
        v.contentView.addSubview(fila)
        v.translatesAutoresizingMaskIntoConstraints = false
        v.accessibilityIdentifier = "aviso"
        t.accessibilityIdentifier = "avisoTexto"
        vista.addSubview(v)
        NSLayoutConstraint.activate([
            fila.leadingAnchor.constraint(equalTo: v.contentView.leadingAnchor, constant: 18),
            fila.trailingAnchor.constraint(equalTo: v.contentView.trailingAnchor, constant: -20),
            fila.topAnchor.constraint(equalTo: v.contentView.topAnchor, constant: 13),
            fila.bottomAnchor.constraint(equalTo: v.contentView.bottomAnchor, constant: -13),
            v.centerXAnchor.constraint(equalTo: vista.centerXAnchor),
            v.widthAnchor.constraint(lessThanOrEqualTo: vista.widthAnchor, constant: -48),
            v.bottomAnchor.constraint(equalTo: vista.safeAreaLayoutGuide.bottomAnchor, constant: -abajo),
        ])
        vista.layoutIfNeeded()
        v.contentView.alpha = 0
        v.transform = CGAffineTransform(translationX: 0, y: 14).scaledBy(x: 0.9, y: 0.9)
        actual = v
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0) {
            v.armar(true)
            v.transform = .identity
        }
        UIAccessibility.post(notification: .announcement, argument: texto)
        if dura > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + dura) { [weak v] in
                guard let v, v === actual else { return }
                quitar()
            }
        }
    }

    static func quitar() {
        guard let v = actual as? Vidrio else { return }
        actual = nil
        UIView.animate(withDuration: 0.25, animations: {
            v.armar(false)
            v.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        }, completion: { _ in v.removeFromSuperview() })
    }
}
