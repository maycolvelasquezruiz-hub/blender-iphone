import SwiftUI
import UIKit

/// Un texto, emoji o recorte puesto sobre la foto.
final class VistaAdorno: UIImageView {
    private var ultimo: Adorno?
    private var escalaHecha: CGFloat = 0
    /// Cuánto está girado respecto de la foto.
    private(set) var angulo: CGFloat = 0

    func poner(_ a: Adorno, hoja: CGSize, escala: CGFloat) {
        let t = a.medida(ancho: a.ancho * hoja.width)
        let k = t.width * escala
        // Se vuelve a dibujar solo si cambió lo que dice o si creció tanto que se vería borroso.
        if ultimo?.que != a.que || k > escalaHecha * 1.25 || k < escalaHecha * 0.4 {
            let ancho = min(max(t.width * escala * 1.15, 40), 2600), p = ancho / max(1, t.width)
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            f.opaque = false
            image = UIGraphicsImageRenderer(size: CGSize(width: ancho, height: t.height * p), format: f).image { _ in
                a.pintar(CGRect(x: 0, y: 0, width: ancho, height: t.height * p))
            }
            escalaHecha = k
            isAccessibilityElement = true
            accessibilityIdentifier = "adorno"
        }
        transform = .identity
        bounds = CGRect(origin: .zero, size: t)
        center = CGPoint(x: a.centro.x * hoja.width, y: a.centro.y * hoja.height)
        transform = CGAffineTransform(rotationAngle: a.giro)
        angulo = a.giro
        ultimo = a
    }
}

/// El borde de lo que está elegido, con su tachito.
final class MarcoSeleccion: UIView {
    var alBorrar: (() -> Void)?
    private let borde = CAShapeLayer()
    private let tacho = UIButton(type: .system)

    init() {
        super.init(frame: .zero)
        borde.fillColor = nil
        borde.strokeColor = UIColor.white.cgColor
        borde.lineWidth = 1.5
        borde.lineDashPattern = [6, 4]
        borde.shadowColor = UIColor.black.cgColor
        borde.shadowOpacity = 0.5
        borde.shadowRadius = 2
        borde.shadowOffset = .zero
        layer.addSublayer(borde)
        var c = UIButton.Configuration.glass()
        c.cornerStyle = .capsule
        c.image = Icono.de("xmark", 13, .bold)
        c.baseForegroundColor = .white
        c.contentInsets = .zero
        tacho.configuration = c
        tacho.accessibilityLabel = "Quitar"
        tacho.accessibilityIdentifier = "quitarAdorno"
        tacho.addAction(UIAction { [weak self] _ in self?.alBorrar?() }, for: .touchUpInside)
        addSubview(tacho)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Solo el tachito recibe el dedo: lo demás pasa a la foto.
    override func hitTest(_ p: CGPoint, with e: UIEvent?) -> UIView? {
        !isHidden && tacho.frame.insetBy(dx: -8, dy: -8).contains(p) ? tacho : nil
    }

    func rodear(centro: CGPoint, tam: CGSize, giro: CGFloat) {
        let t = CGSize(width: tam.width + 14, height: tam.height + 14)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        transform = .identity
        bounds = CGRect(origin: .zero, size: t)
        center = centro
        transform = CGAffineTransform(rotationAngle: giro)
        borde.path = UIBezierPath(roundedRect: bounds, cornerRadius: 8).cgPath
        tacho.transform = .identity
        tacho.bounds = CGRect(x: 0, y: 0, width: 34, height: 34)
        tacho.center = .zero
        tacho.transform = CGAffineTransform(rotationAngle: -giro)
        CATransaction.commit()
    }
}

// MARK: - Escribir

/// Donde se escribe un texto: encima de la foto, con sus letras y colores a mano.
final class EscribirVC: UIViewController, UITextViewDelegate {
    private var letrero: Letrero
    private let listo: (Letrero) -> Void
    private let campo = UITextView()
    private let caja = UIView()
    private var barra: UIHostingController<BarraTexto>!
    private let modelo = ModeloTexto()

    init(_ l: Letrero, listo: @escaping (Letrero) -> Void) {
        letrero = l
        self.listo = listo
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = UIColor.black.withAlphaComponent(0.62)
        caja.layer.cornerCurve = .continuous
        view.addSubview(caja)
        campo.backgroundColor = .clear
        campo.delegate = self
        campo.isScrollEnabled = false
        campo.tintColor = .white
        campo.autocorrectionType = .default
        campo.keyboardAppearance = .dark
        campo.accessibilityIdentifier = "campoTexto"
        campo.text = letrero.texto
        view.addSubview(campo)
        let si = UIButton.pastilla("checkmark", "Listo")
        si.accessibilityIdentifier = "textoListo"
        si.addAction(UIAction { [weak self] _ in self?.terminar() }, for: .touchUpInside)
        si.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(si)

        modelo.letrero = letrero
        modelo.alCambiar = { [weak self] l in
            guard let self else { return }
            self.letrero = l
            self.letrero.texto = self.campo.text
            self.vestir()
        }
        barra = UIHostingController(rootView: BarraTexto(m: modelo))
        barra.sizingOptions = .intrinsicContentSize
        barra.safeAreaRegions = []
        barra.view.backgroundColor = .clear
        barra.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(barra)
        view.addSubview(barra.view)
        barra.didMove(toParent: self)
        NSLayoutConstraint.activate([
            si.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            si.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            barra.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            barra.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            barra.view.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -10),
        ])
        let toque = UITapGestureRecognizer(target: self, action: #selector(afuera(_:)))
        view.addGestureRecognizer(toque)
        vestir()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        campo.becomeFirstResponder()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        acomodar()
    }

    private func vestir() {
        var a = letrero.atributos(40)
        a[.shadow] = nil
        campo.typingAttributes = a
        campo.font = letrero.fuente(40)
        campo.textAlignment = letrero.lado
        campo.textColor = a[.foregroundColor] as? UIColor
        caja.backgroundColor = letrero.estilo == .fondo ? letrero.color : letrero.estilo == .claro ? UIColor.black.withAlphaComponent(0.42) : .clear
        campo.layer.shadowColor = letrero.estilo == .borde ? letrero.color.contraste.cgColor : UIColor.black.cgColor
        campo.layer.shadowOpacity = letrero.estilo == .borde ? 1 : letrero.estilo == .solo ? 0.35 : 0
        campo.layer.shadowRadius = letrero.estilo == .borde ? 1.5 : 4
        campo.layer.shadowOffset = .zero
        acomodar()
    }

    private func acomodar() {
        guard barra != nil else { return }
        let ancho = view.bounds.width - 60
        let t = campo.sizeThatFits(CGSize(width: ancho, height: .greatestFiniteMagnitude))
        let techo = view.safeAreaInsets.top + 60, piso = barra.view.frame.minY > 0 ? barra.view.frame.minY : view.bounds.height * 0.55
        let h = min(max(t.height, 60), max(60, piso - techo - 10)), w = min(max(t.width, 90), ancho)
        campo.frame = CGRect(x: (view.bounds.width - w) / 2, y: max(techo, (techo + piso - h) / 2), width: w, height: h)
        campo.isScrollEnabled = t.height > h + 1
        caja.frame = campo.frame.insetBy(dx: -12, dy: -2)
        caja.layer.cornerRadius = min(caja.frame.height / 2, 18)
    }

    func textViewDidChange(_ t: UITextView) {
        letrero.texto = t.text
        modelo.letrero.texto = t.text
        acomodar()
    }

    @objc private func afuera(_ g: UITapGestureRecognizer) {
        let p = g.location(in: view)
        if !campo.frame.insetBy(dx: -20, dy: -20).contains(p), !barra.view.frame.contains(p) { terminar() }
    }

    private func terminar() {
        campo.resignFirstResponder()
        letrero.texto = campo.text.trimmingCharacters(in: .whitespacesAndNewlines)
        dismiss(animated: true) { [listo, letrero] in listo(letrero) }
    }
}

@Observable
final class ModeloTexto {
    var letrero = Letrero()
    @ObservationIgnored var alCambiar: ((Letrero) -> Void)?
    func cambiar(_ f: (inout Letrero) -> Void) {
        f(&letrero)
        alCambiar?(letrero)
    }
}

/// Letras, estilo, lado y color.
struct BarraTexto: View {
    var m: ModeloTexto
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    m.cambiar { $0.estilo = Letrero.Estilo(rawValue: ($0.estilo.rawValue + 1) % 4) ?? .solo }
                } label: {
                    Text("A").font(.system(size: 19, weight: .heavy)).foregroundStyle(m.letrero.estilo == .fondo ? .black : .white)
                        .frame(width: 27, height: 27)
                        .background { if m.letrero.estilo == .fondo { RoundedRectangle(cornerRadius: 7).fill(.white) } else if m.letrero.estilo == .claro { RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.3)) } }
                        .overlay { if m.letrero.estilo == .borde { RoundedRectangle(cornerRadius: 7).strokeBorder(.white, lineWidth: 2) } }
                        .frame(width: 46, height: 46).contentShape(.circle)
                }
                .glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Estilo del texto")
                Button {
                    m.cambiar { $0.lado = $0.lado == .center ? .left : $0.lado == .left ? .right : .center }
                } label: {
                    Image(systemName: m.letrero.lado == .center ? "text.aligncenter" : m.letrero.lado == .left ? "text.alignleft" : "text.alignright")
                        .font(.body.weight(.semibold)).frame(width: 46, height: 46).contentShape(.circle)
                }
                .glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Lado del texto")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Letrero.letras.indices, id: \.self) { i in
                            let si = m.letrero.letra == i
                            Button { m.cambiar { $0.letra = i } } label: {
                                Text(Letrero.letras[i].nombre).font(Font(Letrero.letras[i].fuente(16))).foregroundStyle(si ? .black : .white)
                                    .padding(.horizontal, 15).frame(height: 42)
                                    .background { if si { Capsule().fill(.white) } }.contentShape(.capsule)
                            }
                            .glassEffect(.regular.interactive(), in: .capsule)
                        }
                    }
                    .padding(.trailing, 16)
                }
                .scrollClipDisabled()
            }
            .padding(.leading, 16)
            Colores(elegido: m.letrero.color) { c in m.cambiar { $0.color = c } }
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }
}

/// Una fila de colores, y al final el selector completo del iPhone.
struct Colores: View {
    static let todos: [UIColor] = [
        .white, .black, UIColor(red: 1, green: 0.23, blue: 0.19, alpha: 1), UIColor(red: 1, green: 0.58, blue: 0, alpha: 1), UIColor(red: 1, green: 0.84, blue: 0.04, alpha: 1),
        UIColor(red: 0.2, green: 0.78, blue: 0.35, alpha: 1), UIColor(red: 0.35, green: 0.84, blue: 0.95, alpha: 1), UIColor(red: 0.04, green: 0.52, blue: 1, alpha: 1),
        UIColor(red: 0.37, green: 0.36, blue: 0.9, alpha: 1), UIColor(red: 0.75, green: 0.35, blue: 0.95, alpha: 1), UIColor(red: 1, green: 0.22, blue: 0.55, alpha: 1),
        UIColor(red: 0.64, green: 0.45, blue: 0.29, alpha: 1), UIColor(white: 0.55, alpha: 1),
    ]
    var elegido: UIColor
    var elegir: (UIColor) -> Void
    @State private var propio = Color.pink

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 13) {
                ForEach(Colores.todos.indices, id: \.self) { i in
                    let c = Colores.todos[i], si = c == elegido
                    Button { elegir(c) } label: {
                        Circle().fill(Color(uiColor: c)).frame(width: 28, height: 28)
                            .overlay(Circle().strokeBorder(.white.opacity(0.75), lineWidth: 1.5))
                            .padding(4).overlay(Circle().strokeBorder(.white, lineWidth: si ? 2.5 : 0))
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Color \(i + 1)")
                }
                ColorPicker("Otro color", selection: $propio, supportsOpacity: false).labelsHidden().frame(width: 34, height: 34)
                    .onChange(of: propio) { _, n in elegir(UIColor(n)) }
            }
            .padding(.horizontal, 18)
            .frame(height: 42)
        }
    }
}
