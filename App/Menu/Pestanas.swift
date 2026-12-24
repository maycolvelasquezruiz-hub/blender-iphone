import Photos
import UIKit

/// Las pestañas de abajo, con la barra de vidrio oficial del iPhone.
final class Pestanas: UITabBarController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Tono.fondo
        tabs = [
            hacer("Fotos", "photo.on.rectangle", "fotos") { Cuadricula(.todo, raiz: true) },
            hacer("Álbumes", "rectangle.stack", "albumes") { AlbumesVC() },
            hacer("Colecciones", "square.stack.3d.up", "colecciones") { ColeccionesVC() },
            hacer("Menú", "line.3.horizontal", "menu") { MenuVC() },
            UISearchTab { _ in UINavigationController(rootViewController: BuscarVC()) },
        ]
        tabBarMinimizeBehavior = .onScrollDown
        view.tintColor = Tono.acento
        tabBar.tintColor = Tono.acento
    }

    private func hacer(_ t: String, _ icono: String, _ id: String, _ vc: @escaping () -> UIViewController) -> UITab {
        UITab(title: t, image: UIImage(systemName: icono), identifier: id) { _ in
            UINavigationController(rootViewController: vc())
        }
    }
}
