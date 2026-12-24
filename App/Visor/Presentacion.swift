import Photos
import UIKit

/// Presentación: las fotos pasan solas, con un acercamiento lento.
final class PresentacionVC: UIViewController {
    var alVerTodas: (() -> Void)?
    private let fotos: PHFetchResult<PHAsset>
    private let alReves: Bool
    private var i = 0
    private var vistas: [UIImageView] = []
    private var arriba = 0
    private var reloj: Timer?
    private var corre = true
    private let controles = VistaPaso()
    private let titulo = UILabel()
    private let detalle = UILabel()
    private let pausa = UIButton.redondo("pause.fill", etiqueta: "Pausar")

    init(_ fotos: PHFetchResult<PHAsset>, titulo t: String? = nil, detalle d: String? = nil, alReves: Bool = false) {
        self.fotos = fotos
        self.alReves = alReves
        super.init(nibName: nil, bundle: nil)
        titulo.text = t
        detalle.text = d
    }
    required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = .black
        view.clipsToBounds = true
        for _ in 0..<2 {
            let v = UIImageView(frame: view.bounds)
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            v.contentMode = .scaleAspectFit
            v.alpha = 0
            view.addSubview(v)
            vistas.append(v)
        }
        controles.frame = view.bounds
        controles.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(controles)

        let cerrar = UIButton.redondo("xmark", etiqueta: "Cerrar")
        cerrar.accessibilityIdentifier = "cerrarPresentacion"
        cerrar.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        pausa.addAction(UIAction { [weak self] _ in self?.alternar() }, for: .touchUpInside)
        titulo.font = .systemFont(ofSize: 34, weight: .bold)
        titulo.textColor = .white
        detalle.font = .systemFont(ofSize: 17, weight: .medium)
        detalle.textColor = UIColor.white.withAlphaComponent(0.85)
        for l in [titulo, detalle] {
            l.layer.shadowColor = UIColor.black.cgColor
            l.layer.shadowOpacity = 0.6
            l.layer.shadowRadius = 8
            l.layer.shadowOffset = .zero
        }
        var piezas: [UIView] = [cerrar, pausa, titulo, detalle]
        let g = view.safeAreaLayoutGuide
        var reglas = [
            cerrar.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 16),
            cerrar.topAnchor.constraint(equalTo: g.topAnchor, constant: 8),
            cerrar.widthAnchor.constraint(equalToConstant: 48), cerrar.heightAnchor.constraint(equalToConstant: 48),
            pausa.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -16),
            pausa.topAnchor.constraint(equalTo: g.topAnchor, constant: 8),
            pausa.widthAnchor.constraint(equalToConstant: 48), pausa.heightAnchor.constraint(equalToConstant: 48),
            titulo.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 22),
            titulo.trailingAnchor.constraint(lessThanOrEqualTo: g.trailingAnchor, constant: -22),
            detalle.leadingAnchor.constraint(equalTo: titulo.leadingAnchor),
            detalle.topAnchor.constraint(equalTo: titulo.bottomAnchor, constant: 2),
        ]
        if alVerTodas != nil {
            let todas = UIButton.pastilla("square.grid.2x2", "Ver todas")
            todas.addAction(UIAction { [weak self] _ in
                let a = self?.alVerTodas
                self?.dismiss(animated: true) { a?() }
            }, for: .touchUpInside)
            piezas.append(todas)
            reglas += [
                todas.centerXAnchor.constraint(equalTo: g.centerXAnchor),
                todas.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -10),
                detalle.bottomAnchor.constraint(equalTo: todas.topAnchor, constant: -22),
            ]
        } else {
            reglas.append(detalle.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -20))
        }
        for p in piezas {
            p.translatesAutoresizingMaskIntoConstraints = false
            controles.addSubview(p)
        }
        NSLayoutConstraint.activate(reglas)

        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tocar)))
        let baja = UISwipeGestureRecognizer(target: self, action: #selector(cerrarGesto))
        baja.direction = .down
        view.addGestureRecognizer(baja)
        for (d, paso) in [(UISwipeGestureRecognizer.Direction.left, 1), (.right, -1)] {
            let s = UISwipeGestureRecognizer(target: self, action: paso > 0 ? #selector(adelante) : #selector(atras))
            s.direction = d
            view.addGestureRecognizer(s)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
        mostrar()
        programar()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        reloj?.invalidate()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func programar() {
        reloj?.invalidate()
        guard corre, fotos.count > 1 else { return }
        reloj = Timer.scheduledTimer(withTimeInterval: 3.4, repeats: true) { [weak self] _ in self?.pasar(1) }
    }

    private func pasar(_ n: Int) {
        guard fotos.count > 0 else { return }
        i = (i + n + fotos.count) % fotos.count
        mostrar()
    }

    private func mostrar() {
        guard fotos.count > 0 else { return }
        let k = alReves ? fotos.count - 1 - i : i
        let a = fotos.object(at: k)
        let o = PHImageRequestOptions()
        o.deliveryMode = .highQualityFormat
        o.isNetworkAccessAllowed = true
        let e = max(traitCollection.displayScale, 2)
        let turno = i
        Biblioteca.unica.imagenes.requestImage(for: a, targetSize: CGSize(width: view.bounds.width * e, height: view.bounds.height * e), contentMode: .aspectFit, options: o) { [weak self] im, _ in
            guard let self, let im, self.i == turno else { return }
            self.arriba = 1 - self.arriba
            let nueva = self.vistas[self.arriba], vieja = self.vistas[1 - self.arriba]
            nueva.layer.removeAllAnimations()
            nueva.transform = .identity
            nueva.image = im
            UIView.animate(withDuration: 0.8) {
                nueva.alpha = 1
                vieja.alpha = 0
            }
            if !UIAccessibility.isReduceMotionEnabled {
                UIView.animate(withDuration: 5, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { nueva.transform = CGAffineTransform(scaleX: 1.07, y: 1.07) }
            }
        }
    }

    private func alternar() {
        corre.toggle()
        var c = pausa.configuration
        c?.image = Icono.de(corre ? "pause.fill" : "play.fill", 19, .semibold)
        pausa.configuration = c
        pausa.accessibilityLabel = corre ? "Pausar" : "Seguir"
        programar()
    }

    @objc private func tocar() {
        let oculto = controles.alpha < 0.5
        UIView.animate(withDuration: 0.25) { self.controles.alpha = oculto ? 1 : 0 }
    }
    @objc private func cerrarGesto() { dismiss(animated: true) }
    @objc private func adelante() { pasar(1); programar() }
    @objc private func atras() { pasar(-1); programar() }
}
