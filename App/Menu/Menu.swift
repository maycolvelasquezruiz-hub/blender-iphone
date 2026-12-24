import Photos
import UIKit

/// Atajos grandes con foto: videos, favoritos, recientes, tipos y ajustes.
final class MenuVC: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private struct Atajo {
        let nombre: String
        let detalle: String
        let icono: String
        let portada: PHAsset?
        let abrir: (MenuVC) -> Void
    }

    private let titulo = TituloGrande("Menú")
    private var lista: UICollectionView!
    private var atajos: [Atajo] = []
    private let cola = DispatchQueue(label: "galeria.menu", qos: .userInitiated)
    private var pendiente = false
    private let ambiente = Ambiente()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Tono.fondo
        titulo.colocar(en: navigationItem)
        let a = UIBarButtonItem(image: Icono.de("gearshape", 18), menu: ajustes())
        a.accessibilityLabel = "Ajustes"
        a.accessibilityIdentifier = "ajustes"
        navigationItem.rightBarButtonItem = a

        let d = UICollectionViewCompositionalLayout { _, _ in
            let i = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(0.5), heightDimension: .fractionalHeight(1)))
            let g = NSCollectionLayoutGroup.horizontal(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(150)), repeatingSubitem: i, count: 2)
            g.interItemSpacing = .fixed(10)
            let x = NSCollectionLayoutSection(group: g)
            x.interGroupSpacing = 10
            x.contentInsets = .init(top: 8, leading: 16, bottom: 16, trailing: 16)
            return x
        }
        lista = UICollectionView(frame: view.bounds, collectionViewLayout: d)
        lista.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        lista.backgroundColor = .clear
        lista.dataSource = self
        lista.delegate = self
        lista.register(Tarjeta.self, forCellWithReuseIdentifier: Tarjeta.id)
        lista.accessibilityIdentifier = "menu"
        view.addSubview(lista)
        ambiente.colocar(en: view, detrasDe: lista)
        setContentScrollView(lista)
        cargar()
        NotificationCenter.default.addObserver(self, selector: #selector(cambio), name: Biblioteca.cambio, object: nil)
    }

    @objc private func cambio() {
        guard !pendiente else { return }
        pendiente = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.pendiente = false
            self?.cargar()
        }
    }

    private func cargar() {
        cola.async { [weak self] in
            var r: [Atajo] = []
            func ir(_ f: Fuente) -> (MenuVC) -> Void { { $0.navigationController?.pushViewController(Cuadricula(f), animated: true) } }
            let v = Fuente("Videos", .tipo(.video))
            let fv = v.buscar()
            r.append(Atajo(nombre: "Videos", detalle: Cuenta.de(fv.count), icono: "video.fill", portada: fv.firstObject, abrir: ir(v)))
            let fa = Fuente("Favoritos", .favoritos)
            let ff = fa.buscar()
            r.append(Atajo(nombre: "Favoritos", detalle: Cuenta.de(ff.count), icono: "heart.fill", portada: ff.firstObject, abrir: ir(fa)))
            let mes = Fuente("Últimos 30 días", .fechas(Date(timeIntervalSinceNow: -30 * 86400), Date(timeIntervalSinceNow: 86400)))
            let fm = mes.buscar()
            if fm.count > 0 { r.append(Atajo(nombre: "Recientes", detalle: "Últimos 30 días", icono: "clock.fill", portada: fm.firstObject, abrir: ir(mes))) }
            let cap = Fuente("Capturas", .subtipo(.photoScreenshot))
            let fc = cap.buscar()
            if fc.count > 0 { r.append(Atajo(nombre: "Capturas", detalle: Cuenta.de(fc.count), icono: "camera.viewfinder", portada: fc.firstObject, abrir: ir(cap))) }
            for (s, n, i) in [(PHAssetCollectionSubtype.smartAlbumSelfPortraits, "Selfies", "person.crop.square.fill"),
                              (.smartAlbumSlomoVideos, "Cámara lenta", "slowmo"),
                              (.smartAlbumDepthEffect, "Retratos", "cube.fill"),
                              (.smartAlbumPanoramas, "Panorámicas", "pano.fill"),
                              (.smartAlbumAnimated, "Animadas", "square.stack.3d.forward.dottedline.fill")] {
                guard let c = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: s, options: nil).firstObject else { continue }
                let a = Album(c, nombre: n)
                if a.cantidad > 0 { r.append(Atajo(nombre: n, detalle: Cuenta.de(a.cantidad), icono: i, portada: a.portada, abrir: ir(Fuente(n, .album(c))))) }
            }
            r.append(Atajo(nombre: "Eliminado", detalle: "Dónde está lo borrado", icono: "trash.fill", portada: nil, abrir: { $0.explicarEliminado() }))
            DispatchQueue.main.async {
                self?.atajos = r
                self?.ambiente.poner(r.first { $0.portada != nil }?.portada)
                self?.lista.reloadData()
            }
        }
    }

    private func explicarEliminado() {
        let a = UIAlertController(title: "Lo borrado no se pierde al toque",
                                  message: "Queda 30 días en la app Fotos del iPhone, en \"Eliminado\". El iPhone no deja que otra app abra esa parte, por eso se recupera desde ahí.",
                                  preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Entendido", style: .cancel))
        if let u = URL(string: "photos-redirect://") {
            let abrir = UIAlertAction(title: "Abrir Fotos", style: .default) { _ in UIApplication.shared.open(u) }
            a.addAction(abrir)
            a.preferredAction = abrir
        }
        a.view.tintColor = Tono.relleno
        present(a, animated: true)
    }

    private func ajustes() -> UIMenu {
        UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] listo in
            let temas = Ajustes.Tema.allCases.map { t in
                UIAction(title: t.nombre, state: Ajustes.tema == t ? .on : .off) { _ in
                    Ajustes.tema = t
                    UIView.animate(withDuration: 0.3) { self?.view.window?.overrideUserInterfaceStyle = t.estilo }
                }
            }
            let sonido = UIAction(title: "Videos con sonido", image: UIImage(systemName: "speaker.wave.2"), state: Ajustes.conSonido ? .on : .off) { _ in Ajustes.conSonido.toggle() }
            let permiso = UIAction(title: "Permiso de fotos", image: UIImage(systemName: "hand.raised")) { _ in
                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            }
            let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
            listo([
                UIMenu(title: "Apariencia", image: UIImage(systemName: "circle.lefthalf.filled"), children: temas),
                sonido,
                permiso,
                UIMenu(options: .displayInline, children: [UIAction(title: "Galería \(v), prueba", attributes: .disabled) { _ in }]),
            ])
        }])
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { atajos.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let c = collectionView.dequeueReusableCell(withReuseIdentifier: Tarjeta.id, for: indexPath) as! Tarjeta
        let a = atajos[indexPath.item]
        c.poner(.encima, nombre: a.nombre, detalle: a.detalle, foto: a.portada, icono: a.icono)
        return c
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        atajos[indexPath.item].abrir(self)
    }
}
