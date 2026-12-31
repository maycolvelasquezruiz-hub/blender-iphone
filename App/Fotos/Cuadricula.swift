import Photos
import PhotosUI
import UIKit

/// La cuadrícula de fotos. Sirve para todas las fotos, para un álbum o para cualquier grupo.
final class Cuadricula: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDataSourcePrefetching, UIGestureRecognizerDelegate {
    /// La de todas las fotos, la primera pantalla de la app.
    private(set) static weak var principal: Cuadricula?

    private var fuente: Fuente
    private let esRaiz: Bool
    private var contenido = Contenido.vacio
    private var tramos: [Tramo] = []

    private static let niveles: [(columnas: Int, meses: Bool)] = [(2, false), (3, false), (4, false), (6, true), (9, true)]
    private var nivel = min(max(Ajustes.tamano, 0), 4)

    private let disposicion = Disposicion()
    private(set) lazy var lista = UICollectionView(frame: .zero, collectionViewLayout: disposicion)
    private let deslizador = Deslizador()
    private let vacio = UILabel()
    private let cola = DispatchQueue(label: "galeria.leer", qos: .userInitiated)
    private var vuelta = 0
    private var cargado = false
    /// Cómo quedó la galería la última vez: se ve hasta que llegan las fotos.
    private var vistazo: UIImageView?

    private let titulo: TituloGrande
    private weak var visor: VisorVC?

    // Elegir varias
    private var eligiendo = false
    private var elegidas: [String] = []
    private var lugar: [String: Int] = [:]
    private let barra = BarraAcciones()
    private var barraAbajo: NSLayoutConstraint!
    private var previas: [String] = []
    private var desde: Int?
    private var agregando = true
    private var ultimoHasta: Int?
    private var arrastre: CADisplayLink?
    private var dedo = CGPoint.zero

    init(_ fuente: Fuente, raiz: Bool = false) {
        self.fuente = fuente
        esRaiz = raiz
        titulo = TituloGrande(fuente.titulo)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Armado

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Tono.fondo
        aplicarNivel()
        disposicion.ocultarPrimero = esRaiz
        lista.backgroundColor = .clear
        lista.dataSource = self
        lista.delegate = self
        lista.prefetchDataSource = self
        lista.alwaysBounceVertical = true
        lista.showsVerticalScrollIndicator = false
        lista.register(Celda.self, forCellWithReuseIdentifier: Celda.id)
        lista.register(TituloDia.self, forSupplementaryViewOfKind: Disposicion.titulo, withReuseIdentifier: TituloDia.id)
        lista.accessibilityIdentifier = "cuadricula"
        lista.frame = view.bounds
        lista.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(lista)
        setContentScrollView(lista)

        vacio.text = "Aquí todavía no hay fotos ni videos."
        vacio.font = .systemFont(ofSize: 17, weight: .medium)
        vacio.textColor = .secondaryLabel
        vacio.textAlignment = .center
        vacio.numberOfLines = 0
        vacio.isHidden = true
        vacio.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(vacio)

        deslizador.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(deslizador)
        deslizador.alMover = { [weak self] p in self?.saltar(a: p) ?? "" }
        deslizador.alEmpezar = { [weak self] in
            guard let l = self?.lista else { return }
            l.setContentOffset(l.contentOffset, animated: false)
        }

        barra.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(barra)
        barraAbajo = barra.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: 120)
        NSLayoutConstraint.activate([
            vacio.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            vacio.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            vacio.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -80),
            deslizador.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            deslizador.widthAnchor.constraint(equalToConstant: 320),
            deslizador.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            deslizador.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            barra.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            barra.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            barra.heightAnchor.constraint(equalToConstant: BarraAcciones.alto),
            barraAbajo,
        ])
        barra.isHidden = true

        let p = UIPinchGestureRecognizer(target: self, action: #selector(pellizco(_:)))
        lista.addGestureRecognizer(p)
        let m = UILongPressGestureRecognizer(target: self, action: #selector(mantener(_:)))
        m.minimumPressDuration = 0.32
        lista.addGestureRecognizer(m)

        if esRaiz {
            titulo.colocar(en: navigationItem)
        } else {
            navigationItem.title = fuente.titulo
            navigationItem.largeTitleDisplayMode = .never
        }
        ponerBotones()
        NotificationCenter.default.addObserver(self, selector: #selector(cambio(_:)), name: Biblioteca.cambio, object: nil)
        guard esRaiz else { return cargar() }
        Cuadricula.principal = self
        ponerVistazo()
        Arranque.tomar { [weak self] c in
            guard let self else { return }
            guard let c else { return self.cargar() }
            self.cargado = true
            self.aplicar(c)
            self.quitarVistazo()
            Arranque.marcar("cuadrícula lista")
            if c.videos == nil { self.completar(c.fotos) }
        }
    }

    private func ponerVistazo() {
        let oscuro = (Ajustes.tema == .sistema ? UITraitCollection.current.userInterfaceStyle : Ajustes.tema.estilo) == .dark
        guard let im = Arranque.vistazo(oscuro: oscuro, ancho: view.bounds.width) else { return }
        let v = UIImageView(image: im)
        v.frame = view.bounds
        v.layer.zPosition = 10
        lista.addSubview(v)
        vistazo = v
        Arranque.marcar("vistazo puesto")
    }

    /// Se va apenas las fotos de verdad están en su sitio.
    private func quitarVistazo(_ intento: Int = 0) {
        guard let v = vistazo else { return }
        let faltan = lista.visibleCells.contains { ($0 as? Celda)?.imagen.image == nil }
        guard !faltan || intento > 36 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { [weak self] in self?.quitarVistazo(intento + 1) }
            return
        }
        vistazo = nil
        Arranque.marcar("fotos en pantalla")
        UIView.animate(withDuration: 0.14, delay: 0, options: [.allowUserInteraction], animations: { v.alpha = 0 }, completion: { _ in v.removeFromSuperview() })
    }

    /// Las fotos que se ven al abrir y dónde va cada una. Nada, si todavía no hay lista o está filtrada.
    func paraVistazo() -> [(PHAsset, CGRect)]? {
        guard cargado, fuente.filtro == nil, view.bounds.width < view.bounds.height else { return nil }
        return (disposicion.layoutAttributesForElements(in: view.bounds.offsetBy(dx: -view.bounds.minX, dy: -view.bounds.minY)) ?? [])
            .filter { $0.representedElementCategory == .cell }
            .compactMap { x in foto(x.indexPath).map { ($0, x.frame) } }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        visor = nil
    }

    private func aplicarNivel() {
        let n = Cuadricula.niveles[nivel]
        disposicion.columnas = n.columnas
        disposicion.separacion = n.columnas >= 6 ? 2 : (n.columnas == 2 ? 6 : 4)
        disposicion.margen = n.columnas >= 6 ? 3 : 6
    }

    // MARK: Datos

    /// Ya se ven las primeras; aquí se ordena el resto.
    private func completar(_ r: PHFetchResult<PHAsset>) {
        vuelta += 1
        let v = vuelta
        cola.async { [weak self] in
            let k = Contenido.separar(r)
            DispatchQueue.main.async {
                guard let self, self.vuelta == v else { return }
                self.aplicar(k)
                Arranque.marcar("todas ordenadas (\(r.count))")
            }
        }
    }

    private func cargar() {
        vuelta += 1
        let v = vuelta
        let f = fuente
        cola.async { [weak self] in
            let r = f.buscar()
            let poner: (Contenido) -> Void = { c in
                DispatchQueue.main.async {
                    guard let self, self.vuelta == v else { return }
                    self.cargado = true
                    self.aplicar(c)
                }
            }
            // Si hay muchas, primero lo más nuevo para que se vea al instante; luego todo.
            if r.count > 400 { poner(Contenido.separar(r, tope: 200)) }
            poner(Contenido.separar(r))
        }
    }

    @objc private func cambio(_ n: Notification) {
        guard let c = n.object as? PHChange else { return }
        if let a = fuente.album, let d = c.changeDetails(for: a) {
            if d.objectWasDeleted {
                navigationController?.popViewController(animated: true)
                return
            }
            if let nuevo = d.objectAfterChanges, let t = nuevo.localizedTitle {
                fuente.clase = .album(nuevo)
                fuente.titulo = t
                if !esRaiz, !eligiendo { navigationItem.title = t }
            }
        }
        guard cargado, let d = c.changeDetails(for: contenido.fotos) else { return }
        vuelta += 1
        let v = vuelta
        let r = d.fetchResultAfterChanges
        // Cambió un detalle (por ejemplo, un favorito) y no hace falta rearmar la lista.
        let soloDetalle = d.hasIncrementalChanges && !d.hasMoves && d.removedIndexes?.isEmpty != false && d.insertedIndexes?.isEmpty != false
        cola.async { [weak self] in
            let k = Contenido.separar(r)
            DispatchQueue.main.async {
                guard let self, self.vuelta == v else { return }
                let t = Cuadricula.niveles[self.nivel].meses ? k.meses : k.dias
                if soloDetalle, t.count == self.tramos.count, zip(t, self.tramos).allSatisfy({ $0.cantidad == $1.cantidad }) {
                    self.contenido = k
                    self.tramos = t
                    self.repintarVisibles()
                } else {
                    UIView.transition(with: self.lista, duration: 0.28, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                        self.aplicar(k)
                    }
                }
            }
        }
    }

    private func repintarVisibles() {
        for camino in lista.indexPathsForVisibleItems {
            guard let c = lista.cellForItem(at: camino) as? Celda, let a = foto(camino) else { continue }
            c.poner(a)
        }
    }

    private func aplicar(_ c: Contenido) {
        // Si está mirando más abajo, que lo que ve no se mueva de su sitio.
        var guia: (id: String, altura: CGFloat)?
        let arriba = -lista.adjustedContentInset.top
        if lista.contentOffset.y > arriba + 60, let medio = caminoDelCentro(), let a = foto(medio), let at = disposicion.layoutAttributesForItem(at: medio) {
            guia = (a.localIdentifier, at.frame.midY - lista.contentOffset.y)
        }
        contenido = c
        tramos = Cuadricula.niveles[nivel].meses ? c.meses : c.dias
        if !elegidas.isEmpty { depurar() }
        lista.reloadData()
        if let guia {
            let r = PHAsset.fetchAssets(withLocalIdentifiers: [guia.id], options: nil)
            if let a = r.firstObject, case let i = c.fotos.index(of: a), i != NSNotFound {
                disposicion.ancla = (camino(i), guia.altura)
                lista.layoutIfNeeded()
                lista.contentOffset = disposicion.targetContentOffset(forProposedContentOffset: lista.contentOffset)
                disposicion.ancla = nil
            }
        }
        revisarVacio()
        lista.layoutIfNeeded()
        actualizarTitulo()
    }

    private func revisarVacio() {
        vacio.isHidden = contenido.fotos.count > 0
        navigationItem.rightBarButtonItems?.forEach { $0.isEnabled = eligiendo || contenido.fotos.count > 0 || $0.tag == 7 }
    }

    private func depurar() {
        let r = PHAsset.fetchAssets(withLocalIdentifiers: elegidas, options: nil)
        var hay = Set<String>()
        r.enumerateObjects { a, _, _ in hay.insert(a.localIdentifier) }
        elegidas = elegidas.filter { hay.contains($0) }
        renumerar()
    }

    private func indice(_ c: IndexPath) -> Int { tramos[c.section].inicio + c.item }

    private func foto(_ c: IndexPath) -> PHAsset? {
        guard c.section < tramos.count else { return nil }
        let i = indice(c)
        return i < contenido.fotos.count ? contenido.fotos.object(at: i) : nil
    }

    /// Lugar en la pantalla de la foto número i.
    private func camino(_ i: Int) -> IndexPath {
        var a = 0, b = max(0, tramos.count - 1)
        while a < b {
            let m = (a + b + 1) / 2
            if tramos[m].inicio <= i { a = m } else { b = m - 1 }
        }
        return IndexPath(item: i - (tramos.isEmpty ? 0 : tramos[a].inicio), section: a)
    }

    private func caminoDelCentro() -> IndexPath? {
        let c = CGPoint(x: lista.bounds.midX, y: lista.bounds.midY)
        if let p = lista.indexPathForItem(at: c) { return p }
        return lista.indexPathsForVisibleItems.min { x, y in
            let a = disposicion.layoutAttributesForItem(at: x)?.frame ?? .zero
            let b = disposicion.layoutAttributesForItem(at: y)?.frame ?? .zero
            return abs(a.midY - c.y) < abs(b.midY - c.y)
        }
    }

    // MARK: Lista

    func numberOfSections(in collectionView: UICollectionView) -> Int { tramos.count }
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { tramos[section].cantidad }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let c = collectionView.dequeueReusableCell(withReuseIdentifier: Celda.id, for: indexPath) as! Celda
        if let a = foto(indexPath) {
            c.poner(a)
            c.eligiendo = eligiendo
            c.orden = lugar[a.localIdentifier]
        }
        return c
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let t = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: TituloDia.id, for: indexPath) as! TituloDia
        guard indexPath.section < tramos.count else { return t }
        let x = tramos[indexPath.section]
        t.texto.text = Cuadricula.niveles[nivel].meses ? Fecha.mes(x.fecha) : Fecha.dia(x.fecha)
        t.todo.isHidden = !eligiendo
        t.alTocar = { [weak self] in self?.elegirTramo(x) }
        t.setNeedsLayout()
        return t
    }

    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        Biblioteca.unica.imagenes.startCachingImages(for: indexPaths.compactMap { foto($0) }, targetSize: tamMiniatura, contentMode: .aspectFill, options: Celda.opcionesCache)
    }

    func collectionView(_ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        Biblioteca.unica.imagenes.stopCachingImages(for: indexPaths.compactMap { foto($0) }, targetSize: tamMiniatura, contentMode: .aspectFill, options: Celda.opcionesCache)
    }

    private var tamMiniatura: CGSize {
        let l = disposicion.lado * max(traitCollection.displayScale, 1)
        return CGSize(width: l, height: l)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let a = foto(indexPath) else { return }
        if eligiendo {
            alternar(a.localIdentifier)
            UISelectionFeedbackGenerator().selectionChanged()
        } else {
            abrir(indice(indexPath))
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        actualizarTitulo()
        let alto = lista.contentSize.height - lista.bounds.height + lista.adjustedContentInset.bottom + lista.adjustedContentInset.top
        guard alto > lista.bounds.height * 3 else { return }
        let p = (lista.contentOffset.y + lista.adjustedContentInset.top) / alto
        deslizador.seguir(p, visible: scrollView.isDragging || scrollView.isDecelerating)
    }

    private func saltar(a p: CGFloat) -> String {
        let arriba = lista.adjustedContentInset.top
        let alto = lista.contentSize.height - lista.bounds.height + lista.adjustedContentInset.bottom + arriba
        lista.contentOffset = CGPoint(x: 0, y: p * alto - arriba)
        guard let s = disposicion.seccion(en: lista.contentOffset.y + arriba + 4), s < tramos.count else { return "" }
        return Fecha.mes(tramos[s].fecha)
    }

    private func actualizarTitulo() {
        guard !eligiendo else { return }
        if !esRaiz {
            navigationItem.subtitle = contenido.videos.map { Cuenta.frase(fotos: contenido.fotos.count - $0, videos: $0) }
            return
        }
        guard let s = disposicion.seccion(en: lista.contentOffset.y + lista.adjustedContentInset.top + 8), s < tramos.count else {
            titulo.detallar(nil)
            return
        }
        titulo.detallar(Cuadricula.niveles[nivel].meses ? Fecha.mes(tramos[s].fecha) : Fecha.dia(tramos[s].fecha))
    }

    // MARK: Agrandar y achicar con dos dedos

    @objc private func pellizco(_ g: UIPinchGestureRecognizer) {
        guard g.state == .changed else { return }
        if g.scale > 1.32, nivel > 0 {
            cambiarNivel(nivel - 1, en: g.location(in: lista))
            g.scale = 1
        } else if g.scale < 0.76, nivel < Cuadricula.niveles.count - 1 {
            cambiarNivel(nivel + 1, en: g.location(in: lista))
            g.scale = 1
        }
    }

    private func cambiarNivel(_ n: Int, en punto: CGPoint?) {
        guard n != nivel, n >= 0, n < Cuadricula.niveles.count else { return }
        let antes = Cuadricula.niveles[nivel].meses
        let ahora = Cuadricula.niveles[n].meses
        let cual = punto.flatMap { lista.indexPathForItem(at: $0) } ?? caminoDelCentro()
        var i: Int?, altura: CGFloat = lista.bounds.height / 2
        if let cual, let at = disposicion.layoutAttributesForItem(at: cual) {
            i = indice(cual)
            altura = at.frame.midY - lista.contentOffset.y
        }
        nivel = n
        Ajustes.tamano = n
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if antes == ahora {
            aplicarNivel()
            if let cual { disposicion.ancla = (cual, altura) }
            UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.lista.performBatchUpdates({ self.disposicion.invalidateLayout() }, completion: { _ in self.disposicion.ancla = nil })
            }
        } else {
            UIView.transition(with: lista, duration: 0.3, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.aplicarNivel()
                self.tramos = ahora ? self.contenido.meses : self.contenido.dias
                self.lista.reloadData()
                self.lista.layoutIfNeeded()
                if let i {
                    self.disposicion.ancla = (self.camino(i), altura)
                    self.lista.contentOffset = self.disposicion.targetContentOffset(forProposedContentOffset: self.lista.contentOffset)
                    self.disposicion.ancla = nil
                }
            }
        }
        actualizarTitulo()
    }

    // MARK: Abrir una foto

    private func abrir(_ i: Int) {
        guard presentedViewController == nil else { return }
        let v = VisorVC(contenido.fotos, indice: i, album: fuente.album)
        v.modalPresentationStyle = .fullScreen
        let o = UIViewController.Transition.ZoomOptions()
        o.dimmingColor = .black
        o.interactiveDismissShouldBegin = { [weak v] _ in v?.puedeCerrar ?? true }
        o.alignmentRectProvider = { [weak v] _ in v?.marcoActual }
        v.preferredTransition = .zoom(options: o) { [weak self, weak v] _ in
            guard let self, let a = v?.actual else { return nil }
            return self.celda(de: a)
        }
        visor = v
        present(v, animated: true)
    }

    private func celda(de a: PHAsset) -> UIView? {
        let i = contenido.fotos.index(of: a)
        guard i != NSNotFound else { return nil }
        let c = camino(i)
        guard c.section < tramos.count, c.item < tramos[c.section].cantidad else { return nil }
        lista.layoutIfNeeded()
        if let at = disposicion.layoutAttributesForItem(at: c) {
            let libre = lista.bounds.inset(by: lista.adjustedContentInset)
            if !libre.contains(CGRect(x: libre.minX, y: at.frame.minY, width: 1, height: at.frame.height)) {
                lista.scrollToItem(at: c, at: .centeredVertically, animated: false)
                lista.layoutIfNeeded()
            }
        }
        return lista.cellForItem(at: c)
    }

    // MARK: Botones de arriba

    private func ponerBotones() {
        if eligiendo {
            let cancelar = UIBarButtonItem(title: "Cancelar", primaryAction: UIAction { [weak self] _ in self?.elegir(false) })
            cancelar.accessibilityIdentifier = "cancelar"
            let todas = UIBarButtonItem(title: "Todas", primaryAction: UIAction { [weak self] _ in self?.elegirTodas() })
            todas.accessibilityIdentifier = "todas"
            navigationItem.setRightBarButtonItems([cancelar, .fixedSpace(8), todas], animated: true)
            return
        }
        let marcar = UIBarButtonItem(image: Icono.de("checkmark.circle", 18), primaryAction: UIAction { [weak self] _ in self?.elegir(true) })
        marcar.accessibilityLabel = "Elegir varias"
        marcar.accessibilityIdentifier = "elegir"
        let mas = UIBarButtonItem(image: Icono.de("ellipsis", 18), menu: menu())
        mas.accessibilityLabel = "Más opciones"
        mas.accessibilityIdentifier = "mas"
        mas.tag = 7
        guard esRaiz else { return navigationItem.setRightBarButtonItems([mas, marcar], animated: true) }
        navigationItem.setRightBarButtonItems([mas, marcar, BuscarVC.lupa(desde: self)], animated: cargado)
    }

    private func menu() -> UIMenu {
        UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] listo in listo(self?.opciones() ?? []) }])
    }

    private func opciones() -> [UIMenuElement] {
        var r: [UIMenuElement] = []
        r.append(UIAction(title: "Elegir varias", image: UIImage(systemName: "checkmark.circle")) { [weak self] _ in self?.elegir(true) })
        r.append(UIAction(title: "Presentación", image: UIImage(systemName: "play.rectangle"), attributes: contenido.fotos.count == 0 ? .disabled : []) { [weak self] _ in self?.presentacion() })
        let tamanos = ["Muy grandes", "Grandes", "Medianas", "Chicas, por mes", "Muy chicas, por mes"]
        r.append(UIMenu(title: "Tamaño", image: UIImage(systemName: "square.grid.3x3"), children: tamanos.enumerated().map { i, t in
            UIAction(title: t, state: i == nivel ? .on : .off) { [weak self] _ in self?.cambiarNivel(i, en: nil) }
        }))
        let hay = fuente.filtro != nil
        r.append(UIMenu(title: "Mostrar", image: UIImage(systemName: "line.3.horizontal.decrease"), children: [
            UIAction(title: "Todo", state: hay ? .off : .on) { [weak self] _ in self?.filtrar(nil) },
            UIAction(title: "Solo fotos", state: fuente.filtro == Cuadricula.soloFotos ? .on : .off) { [weak self] _ in self?.filtrar(Cuadricula.soloFotos) },
            UIAction(title: "Solo videos", state: fuente.filtro == Cuadricula.soloVideos ? .on : .off) { [weak self] _ in self?.filtrar(Cuadricula.soloVideos) },
        ]))
        if let a = fuente.album, a.assetCollectionType == .album {
            var hijos: [UIMenuElement] = []
            if a.canPerform(.rename) {
                hijos.append(UIAction(title: "Cambiar nombre", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.renombrar(a) })
            }
            if a.canPerform(.delete) {
                hijos.append(UIAction(title: "Eliminar álbum", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in Biblioteca.unica.eliminar(a) })
            }
            if !hijos.isEmpty { r.append(UIMenu(options: .displayInline, children: hijos)) }
        }
        if Biblioteca.permiso == .limited {
            r.append(UIMenu(options: .displayInline, children: [
                UIAction(title: "Dejar ver más fotos", image: UIImage(systemName: "photo.badge.plus")) { [weak self] _ in
                    guard let self else { return }
                    PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: self)
                },
                UIAction(title: "Dar acceso total", image: UIImage(systemName: "gear")) { _ in
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                },
            ]))
        }
        return r
    }

    private static let soloFotos = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
    private static let soloVideos = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)

    private func filtrar(_ p: NSPredicate?) {
        fuente.filtro = p
        cargado = false
        contenido = .vacio
        tramos = []
        lista.reloadData()
        lista.setContentOffset(CGPoint(x: 0, y: -lista.adjustedContentInset.top), animated: false)
        cargar()
    }

    private func presentacion() {
        guard contenido.fotos.count > 0 else { return }
        let p = PresentacionVC(contenido.fotos)
        p.modalPresentationStyle = .fullScreen
        p.modalTransitionStyle = .crossDissolve
        present(p, animated: true)
    }

    private func renombrar(_ a: PHAssetCollection) {
        Pregunta.nombre("Cambiar nombre", texto: a.localizedTitle ?? "", boton: "Guardar", en: self) { n in
            Biblioteca.unica.renombrar(a, n)
        }
    }

    // MARK: Elegir varias

    private func elegir(_ si: Bool) {
        guard si != eligiendo else { return }
        eligiendo = si
        if !si {
            elegidas = []
            lugar = [:]
            desde = nil
        }
        ponerBotones()
        if si { barra.poner(accionesElegidas()) }
        contar()
        tabBarController?.setTabBarHidden(si, animated: true)
        if si { barra.isHidden = false }
        view.layoutIfNeeded()
        barraAbajo.constant = si ? -max(view.window?.safeAreaInsets.bottom ?? 0, 16) + 6 : 120
        UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0) {
            self.view.layoutIfNeeded()
        } completion: { _ in
            if !self.eligiendo { self.barra.isHidden = true }
        }
        for case let c as Celda in lista.visibleCells {
            c.eligiendo = si
            if !si { c.orden = nil }
        }
        for case let t as TituloDia in lista.visibleSupplementaryViews(ofKind: Disposicion.titulo) {
            t.todo.isHidden = !si
            t.setNeedsLayout()
        }
        lista.contentInset.bottom = si ? 90 : 0
        isModalInPresentation = si
    }

    private func accionesElegidas() -> [Accion] {
        [
            Accion(id: "compartirElegidas", titulo: "Compartir", icono: "square.and.arrow.up") { [weak self] in self?.compartirElegidas() },
            Accion(id: "crearElegidas", titulo: "Crear", icono: "sparkles") { [weak self] in self?.crearElegidas() },
            Accion(id: "albumElegidas", titulo: "Álbum", icono: "rectangle.stack.badge.plus") { [weak self] in self?.albumElegidas() },
            Accion(id: "favoritoElegidas", titulo: "Favorito", icono: "heart") { [weak self] in self?.favoritoElegidas() },
            Accion(id: "borrarElegidas", titulo: "Borrar", icono: "trash") { [weak self] in self?.borrarElegidas() },
        ]
    }

    private func contar() {
        let n = elegidas.count
        let t = !eligiendo ? fuente.titulo : (n == 0 ? "Elige fotos" : (n == 1 ? "1 elegida" : "\(Cuenta.de(n)) elegidas"))
        if esRaiz {
            titulo.titulo.text = t
            titulo.detallar(eligiendo ? "Arrastra para elegir varias" : nil)
        } else {
            navigationItem.title = t
            navigationItem.subtitle = nil
        }
        if !eligiendo { actualizarTitulo() }
        for id in ["compartirElegidas", "crearElegidas", "favoritoElegidas", "albumElegidas", "borrarElegidas"] { barra.activar(id, n > 0) }
        if n == 0 { Burbujas.quitar() }
    }

    private func renumerar() {
        lugar.removeAll(keepingCapacity: true)
        for (i, id) in elegidas.enumerated() { lugar[id] = i + 1 }
        for case let c as Celda in lista.visibleCells {
            let n = c.asset.flatMap { lugar[$0.localIdentifier] }
            if c.orden != n { c.orden = n }
        }
        contar()
    }

    private func alternar(_ id: String) {
        if lugar[id] != nil { elegidas.removeAll { $0 == id } } else { elegidas.append(id) }
        renumerar()
    }

    private func ids(_ rango: ClosedRange<Int>) -> [String] {
        let s = IndexSet(integersIn: rango)
        return contenido.fotos.objects(at: s).map(\.localIdentifier)
    }

    private func elegirTramo(_ t: Tramo) {
        guard t.cantidad > 0 else { return }
        let x = ids(t.inicio...(t.inicio + t.cantidad - 1))
        if x.allSatisfy({ lugar[$0] != nil }) {
            let q = Set(x)
            elegidas.removeAll { q.contains($0) }
        } else {
            elegidas += x.filter { lugar[$0] == nil }
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        renumerar()
    }

    private func elegirTodas() {
        guard contenido.fotos.count > 0 else { return }
        if elegidas.count == contenido.fotos.count { elegidas = [] } else { elegidas = ids(0...(contenido.fotos.count - 1)) }
        renumerar()
    }

    @objc private func mantener(_ g: UILongPressGestureRecognizer) {
        dedo = g.location(in: view)
        switch g.state {
        case .began:
            guard let c = lista.indexPathForItem(at: g.location(in: lista)), let a = foto(c) else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            let antes = lugar[a.localIdentifier] != nil
            if !eligiendo { elegir(true) }
            previas = elegidas
            agregando = !antes
            desde = indice(c)
            ultimoHasta = nil
            extender(indice(c))
            let l = CADisplayLink(target: self, selector: #selector(orilla))
            l.add(to: .main, forMode: .common)
            arrastre = l
        case .changed:
            seguirDedo()
        default:
            arrastre?.invalidate()
            arrastre = nil
            desde = nil
        }
    }

    private func seguirDedo() {
        guard desde != nil else { return }
        let p = view.convert(dedo, to: lista)
        let x = CGPoint(x: min(max(p.x, 8), lista.bounds.width - 8), y: p.y)
        if let c = lista.indexPathForItem(at: x) { extender(indice(c)) }
    }

    private func extender(_ hasta: Int) {
        guard let desde, hasta != ultimoHasta else { return }
        if ultimoHasta != nil { UISelectionFeedbackGenerator().selectionChanged() }
        ultimoHasta = hasta
        var x = ids(min(desde, hasta)...max(desde, hasta))
        if hasta < desde { x.reverse() }
        if agregando {
            let p = Set(previas)
            elegidas = previas + x.filter { !p.contains($0) }
        } else {
            let q = Set(x)
            elegidas = previas.filter { !q.contains($0) }
        }
        renumerar()
    }

    /// Si el dedo llega arriba o abajo, la lista sigue sola.
    @objc private func orilla(_ l: CADisplayLink) {
        let arriba = view.safeAreaInsets.top + 60
        let abajo = view.bounds.height - 150
        var v: CGFloat = 0
        if dedo.y < arriba { v = -(arriba - dedo.y) / 60 }
        if dedo.y > abajo { v = (dedo.y - abajo) / 60 }
        guard v != 0 else { return }
        let paso = min(max(v, -1.6), 1.6) * 900 * CGFloat(l.targetTimestamp - l.timestamp)
        let min0 = -lista.adjustedContentInset.top
        let max0 = max(min0, lista.contentSize.height + lista.adjustedContentInset.bottom - lista.bounds.height)
        lista.contentOffset.y = min(max(lista.contentOffset.y + paso, min0), max0)
        seguirDedo()
    }

    private func fotosElegidas() -> [PHAsset] {
        let r = PHAsset.fetchAssets(withLocalIdentifiers: elegidas, options: nil)
        var d: [String: PHAsset] = [:]
        r.enumerateObjects { a, _, _ in d[a.localIdentifier] = a }
        return elegidas.compactMap { d[$0] }
    }

    private func compartirElegidas() {
        Compartir.fotos(fotosElegidas(), desde: self, vista: barra.vista("compartirElegidas") ?? view)
    }

    private func crearElegidas() {
        guard let b = barra.vista("crearElegidas") else { return }
        Burbujas.alternar(en: view, desde: b) { [weak self] c in
            guard let self else { return }
            Crear.empezar(c, con: self.fotosElegidas(), desde: self) { [weak self] id in
                self?.elegir(false)
                self?.mostrarNueva(id)
            }
        }
    }

    /// Lo recién creado se abre apenas aparece en la lista.
    private func mostrarNueva(_ id: String, _ intento: Int = 0) {
        guard let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return }
        let i = contenido.fotos.index(of: a)
        guard i != NSNotFound, presentedViewController == nil else {
            if intento < 25 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.mostrarNueva(id, intento + 1) } }
            return
        }
        lista.setContentOffset(CGPoint(x: 0, y: -lista.adjustedContentInset.top), animated: false)
        lista.layoutIfNeeded()
        abrir(i)
    }

    private func favoritoElegidas() {
        let f = fotosElegidas()
        let si = f.contains { !$0.isFavorite }
        Biblioteca.unica.favorito(f, si) { [weak self] bien in
            guard let self, bien else { return }
            Aviso.mostrar(si ? "Agregado a Favoritos" : "Quitado de Favoritos", icono: si ? "heart.fill" : "heart.slash.fill", en: self.view, abajo: 110)
            self.elegir(false)
        }
    }

    private func albumElegidas() {
        let f = fotosElegidas()
        let e = ElegirAlbumVC { [weak self] nombre in
            guard let self else { return }
            Aviso.mostrar("Agregado a \(nombre)", icono: "rectangle.stack.badge.plus", en: self.view, abajo: 110)
            self.elegir(false)
        }
        e.fotos = f
        let n = UINavigationController(rootViewController: e)
        n.sheetPresentationController?.detents = [.medium(), .large()]
        n.sheetPresentationController?.prefersGrabberVisible = true
        present(n, animated: true)
    }

    private func borrarElegidas() {
        let f = fotosElegidas()
        Biblioteca.unica.borrar(f) { [weak self] bien in
            guard let self, bien else { return }
            self.elegir(false)
            Aviso.mostrar(f.count == 1 ? "Borrado. Queda 30 días en Eliminado" : "\(f.count) borrados. Quedan 30 días en Eliminado", icono: "trash.fill", en: self.view, abajo: 110)
        }
    }
}
