import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    override init() {
        super.init()
        // Las fotos se empiezan a leer antes de que exista la pantalla.
        Arranque.empezar()
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        #if DEBUG
        Recorrido.preparar()
        #endif
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: "Principal", sessionRole: connectingSceneSession.role)
        c.delegateClass = Escena.self
        return c
    }
}

final class Escena: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let s = scene as? UIWindowScene else { return }
        let v = UIWindow(windowScene: s)
        v.tintColor = Tono.acento
        v.overrideUserInterfaceStyle = Ajustes.tema.estilo
        v.rootViewController = Raiz()
        v.makeKeyAndVisible()
        window = v
        abrir(connectionOptions.urlContexts)
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) { abrir(URLContexts) }

    /// Alguien compartió un enlace con la app: se abre su vista previa.
    private func abrir(_ c: Set<UIOpenURLContext>) {
        guard let u = c.first?.url else { return }
        Central.uno.abrir(u)
    }

    func sceneDidBecomeActive(_ scene: UIScene) { Arranque.activa() }

    func sceneDidEnterBackground(_ scene: UIScene) { Arranque.guardarVistazo() }
}

/// Lo que la app recuerda entre una vez y otra.
enum Ajustes {
    enum Tema: Int, CaseIterable {
        case sistema, claro, oscuro
        var nombre: String { ["Como el iPhone", "Claro", "Oscuro"][rawValue] }
        var estilo: UIUserInterfaceStyle { [.unspecified, .light, .dark][rawValue] }
    }

    private static let d = UserDefaults.standard

    static var tema: Tema {
        get { Tema(rawValue: d.integer(forKey: "tema")) ?? .sistema }
        set { d.set(newValue.rawValue, forKey: "tema") }
    }
    /// Los videos empiezan sin sonido hasta que se prenda.
    static var conSonido: Bool {
        get { d.bool(forKey: "conSonido") }
        set { d.set(newValue, forKey: "conSonido") }
    }
    static var tamano: Int {
        get { d.object(forKey: "tamano") as? Int ?? 2 }
        set { d.set(newValue, forKey: "tamano") }
    }
    static var vecesVisor: Int {
        get { d.integer(forKey: "vecesVisor") }
        set { d.set(newValue, forKey: "vecesVisor") }
    }
}

/// La ventana y la pantalla que está encima de todas.
enum Ventana {
    static var clave: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    }

    static var arriba: UIViewController? {
        var v = clave?.rootViewController
        while let p = v?.presentedViewController, !p.isBeingDismissed { v = p }
        return v
    }
}
