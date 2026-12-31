import Photos
import SwiftUI
import UIKit

/// Las pestañas de abajo, con la barra de vidrio oficial del iPhone. Siempre abre en Fotos.
/// Bajar va aparte, en su propio botón redondo: está a la mano aunque la barra se encoja.
final class Pestanas: UITabBarController, UITabBarControllerDelegate {
    enum Cual: String { case fotos, albumes, musica, menu, bajar }
    private(set) static weak var actual: Pestanas?
    private var mini: UIView?
    private var descargas = 0
    private var hayCopiado = false

    override func viewDidLoad() {
        super.viewDidLoad()
        Pestanas.actual = self
        delegate = self
        view.backgroundColor = Tono.fondo
        // Cada pantalla se arma recién cuando se toca su pestaña.
        tabs = [
            hacer("Fotos", "photo.on.rectangle", .fotos) { UINavigationController(rootViewController: Cuadricula(.todo, raiz: true)) },
            hacer("Álbumes", "rectangle.stack", .albumes) { UINavigationController(rootViewController: AlbumesVC()) },
            hacer("Música", "music.note", .musica) { Alojada(PantallaMusica()) },
            hacer("Menú", "line.3.horizontal", .menu) { UINavigationController(rootViewController: MenuVC()) },
            hacer("Bajar", "arrow.down", .bajar) { Alojada(Inicio()) },
        ]
        if #available(iOS 27.0, *) { prominentTabIdentifier = Cual.bajar.rawValue }
        tabBarMinimizeBehavior = .onScrollDown
        view.tintColor = Tono.acento
        tabBar.tintColor = Tono.acento
        let n = NotificationCenter.default
        n.addObserver(self, selector: #selector(cambioMusica), name: Musica.cambio, object: nil)
        n.addObserver(self, selector: #selector(cambioDescargas(_:)), name: Gestor.cambio, object: nil)
    }

    private func hacer(_ t: String, _ icono: String, _ id: Cual, _ vc: @escaping () -> UIViewController) -> UITab {
        UITab(title: t, image: UIImage(systemName: icono), identifier: id.rawValue) { _ in vc() }
    }

    func ir(_ c: Cual) {
        guard let t = tab(forIdentifier: c.rawValue), selectedTab !== t else { return }
        selectedTab = t
        cambioDePestana()
    }

    /// Se están mirando las fotos y nadie está tocando la pantalla.
    var tranquila: Bool {
        guard donde == .fotos, presentedViewController == nil, UIApplication.shared.applicationState == .active, let l = Cuadricula.principal?.lista else { return false }
        return !l.isTracking && !l.isDragging && !l.isDecelerating
    }

    /// Deja una pantalla armada sin mostrarla.
    func calentar(_ c: Cual) {
        guard let v = tab(forIdentifier: c.rawValue)?.viewController, v.viewIfLoaded?.window == nil else { return }
        v.view.frame = view.bounds
        (v as? Alojada).map { _ = $0.sizeThatFits(in: view.bounds.size) }
        v.view.layoutIfNeeded()
    }

    var donde: Cual { selectedTab.flatMap { Cual(rawValue: $0.identifier) } ?? .fotos }

    func tabBarController(_ tabBarController: UITabBarController, didSelectTab selectedTab: UITab, previousTab: UITab?) { cambioDePestana() }

    private func cambioDePestana() {
        setNeedsUpdateOfSupportedInterfaceOrientations()
        if donde == .bajar { Central.uno.entroABajar() }
    }

    // Bajar y Música se usan con el iPhone derecho.
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        [.bajar, .musica].contains(donde) ? .portrait : .allButUpsideDown
    }

    // MARK: Avisos en la barra

    /// Lo que suena queda encima de las pestañas, en su cápsula de vidrio.
    @objc private func cambioMusica() {
        guard Musica.hayAlgo != (mini != nil) else { return }
        if Musica.hayAlgo {
            let v = UIHostingConfiguration { MiniReproductor().entorno() }.margins(.all, 0).makeContentView()
            v.backgroundColor = .clear
            mini = v
            setBottomAccessory(UITabAccessory(contentView: v), animated: true)
        } else {
            mini = nil
            setBottomAccessory(nil, animated: true)
        }
    }

    @objc private func cambioDescargas(_ n: Notification) {
        descargas = n.object as? Int ?? 0
        pintarAviso()
    }

    func avisarCopiado(_ si: Bool) {
        guard si != hayCopiado else { return }
        hayCopiado = si
        pintarAviso()
    }

    private func pintarAviso() {
        tab(forIdentifier: Cual.bajar.rawValue)?.badgeValue = descargas > 0 ? "\(descargas)" : hayCopiado ? "1" : nil
    }
}

/// Una pantalla de SwiftUI dentro de la app.
final class Alojada: UIHostingController<AnyView> {
    init<V: View>(_ v: V) {
        super.init(rootView: AnyView(v.entorno()))
        view.backgroundColor = Tono.fondo
    }
    required init?(coder: NSCoder) { fatalError() }
}

extension View {
    /// Lo que comparten las pantallas de Bajar y Música.
    func entorno() -> some View {
        environment(Central.uno).environment(Gestor.uno).environment(Musica.uno).environment(Navegador.uno).tint(.acento)
    }
}
