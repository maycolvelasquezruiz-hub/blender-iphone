import Photos
import UIKit

/// Un álbum con su portada y cuántas fotos tiene.
struct Album {
    let coleccion: PHAssetCollection
    let nombre: String
    let cantidad: Int
    let portada: PHAsset?

    private static let cola = DispatchQueue(label: "galeria.albumes", qos: .userInitiated)

    init(_ c: PHAssetCollection, nombre: String? = nil) {
        coleccion = c
        self.nombre = nombre ?? c.localizedTitle ?? "Álbum"
        let r = Fuente("", .album(c)).buscar()
        cantidad = r.count
        portada = r.firstObject
    }

    /// Los álbumes que él creó o que crearon sus apps.
    static func propios(_ listo: @escaping ([Album]) -> Void) {
        cola.async {
            var a: [Album] = []
            PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil).enumerateObjects { c, _, _ in a.append(Album(c)) }
            DispatchQueue.main.async { listo(a) }
        }
    }

    static let tipos: [(PHAssetCollectionSubtype, String, String)] = [
        (.smartAlbumVideos, "Videos", "video"),
        (.smartAlbumSelfPortraits, "Selfies", "person.crop.square"),
        (.smartAlbumScreenshots, "Capturas", "camera.viewfinder"),
        (.smartAlbumDepthEffect, "Retratos", "cube"),
        (.smartAlbumLivePhotos, "Live Photos", "livephoto"),
        (.smartAlbumPanoramas, "Panorámicas", "pano"),
        (.smartAlbumSlomoVideos, "Cámara lenta", "slowmo"),
        (.smartAlbumTimelapses, "Cámara rápida", "timelapse"),
        (.smartAlbumBursts, "Ráfagas", "square.stack.3d.down.right"),
        (.smartAlbumAnimated, "Animadas", "square.stack.3d.forward.dottedline"),
        (.smartAlbumLongExposures, "Larga exposición", "plusminus.circle"),
        (.smartAlbumCinematic, "Modo Cine", "movieclapper"),
        (.smartAlbumRAW, "RAW", "r.square"),
        (.smartAlbumRecentlyAdded, "Agregadas", "square.and.arrow.down"),
    ]

    /// Los grupos que arma el iPhone solo: videos, selfies, capturas…
    static func automaticos(_ listo: @escaping ([(Album, String)]) -> Void) {
        cola.async {
            var r: [(Album, String)] = []
            for (s, nombre, icono) in tipos {
                if let c = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: s, options: nil).firstObject {
                    let a = Album(c, nombre: nombre)
                    if a.cantidad > 0 { r.append((a, icono)) }
                }
            }
            DispatchQueue.main.async { listo(r) }
        }
    }
}

/// Tarjeta con foto. Puede llevar el nombre debajo o encima en vidrio.
final class Tarjeta: UICollectionViewCell {
    static let id = "tarjeta"
    enum Modo { case debajo, vidrio, encima }

    private let foto = UIImageView()
    private let nombre = UILabel()
    private let detalle = UILabel()
    private let pastilla = Vidrio(claro: false, vivo: false)
    private let pastillaNombre = UILabel()
    private let pastillaDetalle = UILabel()
    private let gota = Vidrio(claro: true, vivo: false)
    private let icono = UIImageView()
    private let sombra = CAGradientLayer()
    private var modo = Modo.debajo
    private var cual: String?
    private var pedido = PHInvalidImageRequestID

    override init(frame: CGRect) {
        super.init(frame: frame)
        foto.contentMode = .scaleAspectFill
        foto.clipsToBounds = true
        foto.backgroundColor = Tono.hueco
        foto.tintColor = .tertiaryLabel
        foto.layer.cornerCurve = .continuous
        contentView.addSubview(foto)
        sombra.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.62).cgColor]
        foto.layer.addSublayer(sombra)
        nombre.font = .systemFont(ofSize: 15.5, weight: .semibold)
        detalle.font = .systemFont(ofSize: 13.5)
        detalle.textColor = .secondaryLabel
        contentView.addSubview(nombre)
        contentView.addSubview(detalle)
        pastillaNombre.font = .systemFont(ofSize: 16, weight: .semibold)
        pastillaDetalle.font = .systemFont(ofSize: 14, weight: .semibold)
        pastillaDetalle.textAlignment = .right
        pastilla.contentView.addSubview(pastillaNombre)
        pastilla.contentView.addSubview(pastillaDetalle)
        contentView.addSubview(pastilla)
        icono.contentMode = .center
        icono.tintColor = .white
        gota.contentView.addSubview(icono)
        contentView.addSubview(gota)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }

    func poner(_ modo: Modo, nombre n: String, detalle d: String, foto a: PHAsset?, icono i: String? = nil) {
        self.modo = modo
        nombre.text = n
        detalle.text = d
        pastillaNombre.text = n
        pastillaDetalle.text = d
        accessibilityLabel = n + ", " + d
        let encima = modo == .encima
        nombre.isHidden = modo == .vidrio
        detalle.isHidden = modo == .vidrio
        nombre.textColor = encima ? .white : .label
        detalle.textColor = encima ? UIColor.white.withAlphaComponent(0.85) : .secondaryLabel
        nombre.font = .systemFont(ofSize: encima ? 18 : 15.5, weight: encima ? .bold : .semibold)
        pastilla.isHidden = modo != .vidrio
        sombra.isHidden = !encima
        gota.isHidden = i == nil
        icono.image = i.flatMap { Icono.de($0, 19, .semibold) }
        setNeedsLayout()
        guard cual != a?.localIdentifier || foto.image == nil else { return }
        cual = a?.localIdentifier
        foto.image = nil
        guard let a else { return }
        let id = a.localIdentifier
        let e = max(traitCollection.displayScale, 2)
        let l = max(bounds.width, 120) * e
        pedido = Biblioteca.unica.imagenes.requestImage(for: a, targetSize: CGSize(width: l, height: l), contentMode: .aspectFill, options: Celda.opcionesCache) { [weak self] im, _ in
            guard let self, self.cual == id, let im else { return }
            self.foto.image = im
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds
        let alto = modo == .debajo ? b.height - 46 : b.height
        foto.frame = CGRect(x: 0, y: 0, width: b.width, height: alto)
        foto.layer.cornerRadius = modo == .debajo ? 20 : 28
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sombra.frame = CGRect(x: 0, y: alto * 0.4, width: b.width, height: alto * 0.6)
        CATransaction.commit()
        if modo == .debajo {
            nombre.frame = CGRect(x: 4, y: alto + 6, width: b.width - 8, height: 20)
            detalle.frame = CGRect(x: 4, y: alto + 25, width: b.width - 8, height: 18)
        } else {
            nombre.frame = CGRect(x: 16, y: b.height - 54, width: b.width - 32, height: 23)
            detalle.frame = CGRect(x: 16, y: b.height - 31, width: b.width - 32, height: 18)
        }
        pastilla.frame = CGRect(x: 9, y: b.height - 55, width: b.width - 18, height: 46)
        let w = pastillaDetalle.sizeThatFits(CGSize(width: 120, height: 40)).width
        pastillaDetalle.frame = CGRect(x: pastilla.bounds.width - w - 16, y: 0, width: w, height: 46)
        pastillaNombre.frame = CGRect(x: 16, y: 0, width: pastilla.bounds.width - w - 40, height: 46)
        gota.frame = CGRect(x: 12, y: 12, width: 46, height: 46)
        icono.frame = gota.bounds
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        if pedido != PHInvalidImageRequestID { Biblioteca.unica.imagenes.cancelImageRequest(pedido) }
        pedido = PHInvalidImageRequestID
        cual = nil
        foto.image = nil
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.22, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.contentView.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.965, y: 0.965) : .identity
            }
        }
    }
}

/// Título de una sección.
final class TituloSeccion: UICollectionReusableView {
    static let id = "tituloSeccion"
    let texto = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        texto.font = .systemFont(ofSize: 20, weight: .bold)
        texto.accessibilityTraits = .header
        addSubview(texto)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        texto.frame = bounds.insetBy(dx: 2, dy: 0)
    }
}

/// Pestaña de álbumes.
final class AlbumesVC: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private let titulo = TituloGrande("Álbumes")
    private var lista: UICollectionView!
    private var propios: [Album] = []
    private var automaticos: [(Album, String)] = []
    private var todas: (Int, PHAsset?) = (0, nil)
    private var favoritas: (Int, PHAsset?) = (0, nil)
    private var pendiente = false
    private let ambiente = Ambiente()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Tono.fondo
        titulo.colocar(en: navigationItem)
        let mas = UIBarButtonItem(image: Icono.de("plus", 18), primaryAction: UIAction { [weak self] _ in self?.crear() })
        mas.accessibilityLabel = "Nuevo álbum"
        mas.accessibilityIdentifier = "nuevoAlbum"
        navigationItem.rightBarButtonItem = mas

        lista = UICollectionView(frame: view.bounds, collectionViewLayout: AlbumesVC.disposicion())
        lista.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        lista.backgroundColor = .clear
        lista.dataSource = self
        lista.delegate = self
        lista.register(Tarjeta.self, forCellWithReuseIdentifier: Tarjeta.id)
        lista.register(TituloSeccion.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: TituloSeccion.id)
        lista.accessibilityIdentifier = "albumes"
        view.addSubview(lista)
        ambiente.colocar(en: view, detrasDe: lista)
        setContentScrollView(lista)
        cargar()
        NotificationCenter.default.addObserver(self, selector: #selector(cambio), name: Biblioteca.cambio, object: nil)
    }

    private static func disposicion() -> UICollectionViewLayout {
        let c = UICollectionViewCompositionalLayoutConfiguration()
        c.interSectionSpacing = 14
        return UICollectionViewCompositionalLayout(sectionProvider: { s, _ in
            let col = s == 0 ? 2 : 3
            let alto: NSCollectionLayoutDimension = s == 0 ? .fractionalWidth(0.42) : .fractionalWidth(1.0 / 3.0 + 0.105)
            let i = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1.0 / CGFloat(col)), heightDimension: .fractionalHeight(1)))
            let g = NSCollectionLayoutGroup.horizontal(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: alto), repeatingSubitem: i, count: col)
            g.interItemSpacing = .fixed(10)
            let x = NSCollectionLayoutSection(group: g)
            x.interGroupSpacing = 12
            x.contentInsets = .init(top: s == 0 ? 8 : 4, leading: 16, bottom: 6, trailing: 16)
            if s > 0 {
                x.boundarySupplementaryItems = [.init(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(34)), elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)]
            }
            return x
        }, configuration: c)
    }

    @objc private func cambio() {
        guard !pendiente else { return }
        pendiente = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.pendiente = false
            self?.cargar()
        }
    }

    private func cargar() {
        let t = Fuente.todo.buscar(), f = Fuente("", .favoritos).buscar()
        todas = (t.count, t.firstObject)
        favoritas = (f.count, f.firstObject)
        ambiente.poner(todas.1)
        Album.propios { [weak self] a in
            self?.propios = a
            Album.automaticos { b in
                self?.automaticos = b
                self?.lista.reloadData()
            }
        }
    }

    private func crear() {
        Pregunta.nombre("Nuevo álbum", texto: "", boton: "Crear", en: self) { [weak self] n in
            Biblioteca.unica.crearAlbum(n) { bien in
                guard bien, let self else { return }
                Aviso.mostrar("Álbum creado", icono: "rectangle.stack.badge.plus", en: self.view, abajo: 90)
            }
        }
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { 3 }
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        [2, propios.count, automaticos.count][section]
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let c = collectionView.dequeueReusableCell(withReuseIdentifier: Tarjeta.id, for: indexPath) as! Tarjeta
        switch indexPath.section {
        case 0:
            let x = indexPath.item == 0 ? ("Recientes", todas) : ("Favoritos", favoritas)
            c.poner(.vidrio, nombre: x.0, detalle: Cuenta.de(x.1.0), foto: x.1.1)
        case 1:
            let a = propios[indexPath.item]
            c.poner(.debajo, nombre: a.nombre, detalle: Cuenta.de(a.cantidad), foto: a.portada)
        default:
            let a = automaticos[indexPath.item].0
            c.poner(.debajo, nombre: a.nombre, detalle: Cuenta.de(a.cantidad), foto: a.portada)
        }
        return c
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let t = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: TituloSeccion.id, for: indexPath) as! TituloSeccion
        t.texto.text = indexPath.section == 1 ? (propios.isEmpty ? "Crea un álbum con el botón +" : "Mis álbumes") : "Por tipo"
        t.texto.textColor = indexPath.section == 1 && propios.isEmpty ? .secondaryLabel : .label
        t.texto.font = .systemFont(ofSize: indexPath.section == 1 && propios.isEmpty ? 15 : 20, weight: indexPath.section == 1 && propios.isEmpty ? .medium : .bold)
        return t
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let f: Fuente
        switch indexPath.section {
        case 0: f = indexPath.item == 0 ? Fuente("Recientes", .todo) : Fuente("Favoritos", .favoritos)
        case 1: f = Fuente(propios[indexPath.item].nombre, .album(propios[indexPath.item].coleccion))
        default: f = Fuente(automaticos[indexPath.item].0.nombre, .album(automaticos[indexPath.item].0.coleccion))
        }
        navigationController?.pushViewController(Cuadricula(f), animated: true)
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard let p = indexPaths.first, p.section == 1, p.item < propios.count else { return nil }
        let a = propios[p.item]
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Cambiar nombre", image: UIImage(systemName: "pencil"), attributes: a.coleccion.canPerform(.rename) ? [] : .disabled) { _ in
                    guard let self else { return }
                    Pregunta.nombre("Cambiar nombre", texto: a.nombre, boton: "Guardar", en: self) { Biblioteca.unica.renombrar(a.coleccion, $0) }
                },
                UIAction(title: "Eliminar álbum", image: UIImage(systemName: "trash"), attributes: a.coleccion.canPerform(.delete) ? .destructive : .disabled) { _ in
                    Biblioteca.unica.eliminar(a.coleccion)
                },
            ])
        })
    }
}
