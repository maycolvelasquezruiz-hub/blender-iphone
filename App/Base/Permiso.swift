import Photos
import PhotosUI
import UIKit

/// Decide qué se ve al abrir: la pantalla del permiso o la galería.
final class Raiz: UIViewController {
    private var actual: UIViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Tono.fondo
        decidir()
        NotificationCenter.default.addObserver(self, selector: #selector(volvio), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override var childForStatusBarStyle: UIViewController? { actual }
    override var childForStatusBarHidden: UIViewController? { actual }
    override var childForHomeIndicatorAutoHidden: UIViewController? { actual }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { actual?.supportedInterfaceOrientations ?? .allButUpsideDown }

    @objc private func volvio() {
        // Puede haber cambiado el permiso en Ajustes.
        if actual is PermisoVC { decidir() }
    }

    func decidir() {
        switch Biblioteca.permiso {
        case .authorized, .limited:
            if !(actual is Pestanas) {
                Biblioteca.unica.vigilar()
                poner(Pestanas())
            }
        default:
            if let p = actual as? PermisoVC { p.actualizar() } else { poner(PermisoVC { [weak self] in self?.decidir() }) }
        }
    }

    private func poner(_ nuevo: UIViewController) {
        let viejo = actual
        actual = nuevo
        addChild(nuevo)
        nuevo.view.frame = view.bounds
        nuevo.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(nuevo.view)
        nuevo.didMove(toParent: self)
        setNeedsStatusBarAppearanceUpdate()
        guard let viejo else { return }
        viejo.willMove(toParent: nil)
        nuevo.view.alpha = 0
        UIView.animate(withDuration: 0.45, animations: { nuevo.view.alpha = 1 }, completion: { _ in
            viejo.view.removeFromSuperview()
            viejo.removeFromParent()
        })
    }
}

/// Primera pantalla: explica y pide el permiso para ver álbumes, fotos y videos.
final class PermisoVC: UIViewController {
    private let listo: () -> Void
    private let texto = UILabel()
    private let boton = UIButton.pastilla(nil, "Dar permiso", color: .white)
    private var pedido = false
    private let luz = CAGradientLayer()

    init(listo: @escaping () -> Void) {
        self.listo = listo
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = UIColor(red: 0.04, green: 0.05, blue: 0.09, alpha: 1)
        luz.type = .radial
        luz.colors = [UIColor(red: 0.42, green: 0.40, blue: 0.95, alpha: 0.70).cgColor, UIColor(red: 0.12, green: 0.30, blue: 0.66, alpha: 0.50).cgColor, UIColor.clear.cgColor]
        luz.locations = [0, 0.42, 1]
        luz.startPoint = CGPoint(x: 0.5, y: 0.3)
        luz.endPoint = CGPoint(x: 1.35, y: 0.78)
        view.layer.addSublayer(luz)

        let logo = UIImageView(image: UIImage(named: "Logo"))
        logo.contentMode = .scaleAspectFit
        logo.layer.cornerRadius = 30
        logo.layer.cornerCurve = .continuous
        logo.clipsToBounds = true

        let titulo = UILabel()
        titulo.text = "Galería"
        titulo.font = .systemFont(ofSize: 40, weight: .bold)
        titulo.textColor = .white

        texto.font = .systemFont(ofSize: 17)
        texto.textColor = UIColor.white.withAlphaComponent(0.86)
        texto.numberOfLines = 0
        texto.textAlignment = .center

        let filas = UIStackView(arrangedSubviews: [
            fila("photo.on.rectangle.angled", "Tus fotos y videos, por día"),
            fila("rectangle.stack", "Tus álbumes"),
            fila("square.and.arrow.down", "Guardar lo que bajes, recortes o edites"),
        ])
        filas.axis = .vertical
        filas.spacing = 14

        let pila = UIStackView(arrangedSubviews: [logo, titulo, texto, filas])
        pila.axis = .vertical
        pila.alignment = .center
        pila.spacing = 18
        pila.setCustomSpacing(26, after: texto)
        pila.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pila)

        boton.translatesAutoresizingMaskIntoConstraints = false
        boton.accessibilityIdentifier = "darPermiso"
        boton.addAction(UIAction { [weak self] _ in self?.tocar() }, for: .touchUpInside)
        view.addSubview(boton)

        let nota = UILabel()
        nota.text = "Tus fotos no salen de tu iPhone. Internet solo se usa para bajar lo que tú pidas."
        nota.font = .systemFont(ofSize: 13)
        nota.textColor = UIColor.white.withAlphaComponent(0.6)
        nota.textAlignment = .center
        nota.numberOfLines = 0
        nota.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(nota)

        NSLayoutConstraint.activate([
            logo.widthAnchor.constraint(equalToConstant: 132),
            logo.heightAnchor.constraint(equalToConstant: 132),
            pila.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pila.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -60),
            pila.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -64),
            boton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            boton.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -64),
            boton.heightAnchor.constraint(equalToConstant: 54),
            boton.bottomAnchor.constraint(equalTo: nota.topAnchor, constant: -16),
            nota.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            nota.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -64),
            nota.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -18),
        ])
        actualizar()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        luz.frame = view.bounds
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // La primera vez, la pregunta del iPhone sale sola.
        if Biblioteca.permiso == .notDetermined, !pedido {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.pedir() }
        }
    }

    private func fila(_ icono: String, _ t: String) -> UIView {
        let i = UIImageView(image: Icono.de(icono, 18, .semibold))
        i.tintColor = .white
        i.contentMode = .center
        i.widthAnchor.constraint(equalToConstant: 34).isActive = true
        let l = UILabel()
        l.text = t
        l.font = .systemFont(ofSize: 16, weight: .medium)
        l.textColor = .white
        l.numberOfLines = 0
        let f = UIStackView(arrangedSubviews: [i, l])
        f.spacing = 10
        f.alignment = .center
        return f
    }

    func actualizar() {
        let negado = Biblioteca.permiso == .denied || Biblioteca.permiso == .restricted
        texto.text = negado
            ? "El permiso está apagado. Ábrelo en Ajustes: toca Fotos y elige \"Acceso total\"."
            : "Para mostrarte tus álbumes, fotos y videos necesito tu permiso. Elige \"Permitir acceso total\"."
        var c = boton.configuration
        c?.attributedTitle = AttributedString(negado ? "Abrir Ajustes" : "Dar permiso", attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 18, weight: .semibold)]))
        boton.configuration = c
    }

    private func tocar() {
        if Biblioteca.permiso == .notDetermined {
            pedir()
        } else if let u = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(u)
        }
    }

    private func pedir() {
        guard !pedido || Biblioteca.permiso == .notDetermined else { return }
        pedido = true
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] _ in
            DispatchQueue.main.async {
                self?.actualizar()
                self?.listo()
            }
        }
    }
}
