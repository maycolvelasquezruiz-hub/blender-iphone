import AVFoundation
import AVKit
import Photos
import UIKit
import UniformTypeIdentifiers

/// Ver una foto o un video a pantalla completa.
/// Mantener presionado: en una foto (o video en pausa) recorta; en un video corriendo lo pone lento.
/// Con el candado puesto, el video se puede pausar y seguir sin salir de lento.
final class VisorVC: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDelegateFlowLayout, UIGestureRecognizerDelegate {
    static let hueco: CGFloat = 20

    private var fotos: PHFetchResult<PHAsset>
    private(set) var indice: Int
    private let album: PHAssetCollection?

    private let flujo = UICollectionViewFlowLayout()
    private lazy var paginas = UICollectionView(frame: .zero, collectionViewLayout: flujo)
    private let capaRecorte = CapaRecorte()
    private let mandos = VistaPaso()

    private let atras = UIButton.redondo("chevron.left", etiqueta: "Volver")
    /// Arriba a la derecha, en una sola cápsula: ver en la tele, girar la pantalla y más opciones.
    private let capsula = Vidrio()
    private let tele = AVRoutePickerView()
    private let girar = UIButton(type: .system)
    private let mas = UIButton(type: .system)
    private let fecha = Vidrio(vivo: false)
    private let fechaDia = UILabel()
    private let fechaHora = UILabel()
    private let barra = BarraAcciones(conNombres: false)
    private let tira = Tira()
    private let mandosVideo = MandosVideo()
    private let pista = UILabel()
    private let pildora = PildoraLento()
    private let candado = Candado()
    private let centro = BotonCentro()
    private let destello = UIView()
    private var guardarLento: UIButton!
    private let live = UIButton.pastilla("livephoto", "Live")
    private let ondas = UIView()

    private var ocultas = false
    private var acomodado = CGSize.zero
    private var salidaAbajo: CGFloat = 260
    private var primera = true
    private var mirador: Any?
    private weak var mirado: AVPlayer?
    private var espera: DispatchWorkItem?
    private let presion = UILongPressGestureRecognizer()
    private let anticipo = UILongPressGestureRecognizer()
    private let doble = UITapGestureRecognizer()
    /// Cómo quedó la pantalla después de tocar girar.
    private var postura: UIInterfaceOrientationMask?
    private var capturando = false
    private var turnoPista = 0
    private static var editorListo = false
    /// Una copia recién guardada, hasta que la lista la tenga.
    private var porVer: String?

    // Cámara lenta
    private var lenta: CamaraLenta?
    private weak var paginaLenta: Pagina?
    /// Con el candado puesto sigue lento aunque se suelte el dedo, se pause o se adelante.
    private var fijo = false
    private var rangoLento: (id: String, video: AVAsset, rango: CMTimeRange)?
    private var guardando: GuardarLento?
    private var acomodando = false

    // Recorte
    private var pidiendo = 0
    private var dedo = CGPoint.zero
    private var sigueElDedo = false
    private var corriaAlMover = false

    init(_ fotos: PHFetchResult<PHAsset>, indice: Int, album: PHAssetCollection?) {
        self.fotos = fotos
        self.indice = indice
        self.album = album
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Arma uno sin usarlo: así la primera foto abre tan rápido como las demás.
    static func calentar() { VisorVC(PHAsset.fetchAssets(withLocalIdentifiers: [], options: nil), indice: 0, album: nil).loadViewIfNeeded() }

    var actual: PHAsset? { indice >= 0 && indice < fotos.count ? fotos.object(at: indice) : nil }
    private var pagina: Pagina? { paginas.cellForItem(at: IndexPath(item: indice, section: 0)) as? Pagina }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersStatusBarHidden: Bool { ocultas }
    override var prefersHomeIndicatorAutoHidden: Bool { ocultas }

    /// Para el gesto de bajar y cerrar: no debe estorbar al recorte, a la cámara lenta ni al zoom.
    var puedeCerrar: Bool { postura != .landscapeRight && (lenta == nil || fijo) && !capaRecorte.activa && !sigueElDedo && !(pagina?.acercada ?? false) && !tira.adelantando }
    var marcoActual: CGRect? { isViewLoaded ? pagina?.marco(en: view) : nil }

    // MARK: Armado

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = .black
        view.accessibilityIdentifier = "visor"

        flujo.scrollDirection = .horizontal
        flujo.minimumLineSpacing = 0
        flujo.minimumInteritemSpacing = 0
        paginas.backgroundColor = .clear
        paginas.isPagingEnabled = true
        paginas.showsHorizontalScrollIndicator = false
        paginas.contentInsetAdjustmentBehavior = .never
        paginas.dataSource = self
        paginas.delegate = self
        paginas.isPrefetchingEnabled = true
        paginas.register(Pagina.self, forCellWithReuseIdentifier: Pagina.id)
        paginas.accessibilityIdentifier = "paginas"
        view.addSubview(paginas)

        ondas.isUserInteractionEnabled = false
        ondas.isHidden = true
        ondas.backgroundColor = UIColor.white.withAlphaComponent(0.16)
        ondas.layer.borderColor = UIColor.white.withAlphaComponent(0.85).cgColor
        ondas.layer.borderWidth = 2
        ondas.bounds = CGRect(x: 0, y: 0, width: 70, height: 70)
        ondas.layer.cornerRadius = 35

        view.addSubview(mandos)
        capaRecorte.frame = view.bounds
        view.addSubview(capaRecorte)
        view.addSubview(ondas)

        atras.accessibilityIdentifier = "volver"
        atras.addAction(UIAction { [weak self] _ in self?.cerrar() }, for: .touchUpInside)
        tele.prioritizesVideoDevices = true
        tele.tintColor = .label
        tele.activeTintColor = .label
        tele.accessibilityIdentifier = "tele"
        girar.setImage(Icono.girar, for: .normal)
        girar.accessibilityLabel = "Girar la pantalla"
        girar.accessibilityIdentifier = "girar"
        girar.addAction(UIAction { [weak self] _ in self?.girarPantalla() }, for: .touchUpInside)
        mas.setImage(Icono.de("ellipsis", 19, .semibold), for: .normal)
        mas.accessibilityLabel = "Más opciones"
        for v in [tele, girar, mas] as [UIView] {
            v.tintColor = .label
            capsula.contentView.addSubview(v)
        }
        mas.accessibilityIdentifier = "masVisor"
        mas.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] listo in listo(self?.opciones() ?? []) }])
        mas.showsMenuAsPrimaryAction = true

        fechaDia.font = .systemFont(ofSize: 15.5, weight: .semibold)
        fechaHora.font = .systemFont(ofSize: 12.5, weight: .medium)
        for l in [fechaDia, fechaHora] {
            l.textColor = .label
            l.textAlignment = .center
            fecha.contentView.addSubview(l)
        }
        fechaDia.accessibilityIdentifier = "fechaVisor"

        pista.font = .systemFont(ofSize: 15, weight: .medium)
        pista.textColor = .white
        pista.textAlignment = .center
        pista.layer.shadowColor = UIColor.black.cgColor
        pista.layer.shadowOpacity = 0.7
        pista.layer.shadowRadius = 5
        pista.layer.shadowOffset = .zero
        pista.alpha = 0

        pildora.addAction(UIAction { [weak self] _ in self?.terminarLento() }, for: .touchUpInside)
        destello.backgroundColor = .white
        destello.alpha = 0
        destello.isUserInteractionEnabled = false

        guardarLento = UIButton.pastilla("square.and.arrow.down", "Guardar pedazo lento")
        guardarLento.accessibilityIdentifier = "guardarLento"
        guardarLento.isHidden = true
        guardarLento.addAction(UIAction { [weak self] _ in self?.guardarPedazo() }, for: .touchUpInside)

        live.accessibilityLabel = "Ver la Live Photo en movimiento"
        live.isHidden = true
        live.addAction(UIAction { [weak self] _ in self?.pagina?.verLive() }, for: .touchUpInside)

        view.insertSubview(destello, belowSubview: mandos)
        let piezas: [UIView] = [atras, capsula, fecha, live, pista, tira, mandosVideo, barra, guardarLento]
        piezas.forEach { mandos.addSubview($0) }
        for v in [centro, pildora, candado] as [UIView] { view.insertSubview(v, belowSubview: capaRecorte) }

        tira.alElegir = { [weak self] n in self?.saltar(n) }
        tira.alTocar = { [weak self] tocando in if !tocando { self?.asentar() } }

        mandosVideo.alJugar = { [weak self] in self?.alternar() }
        mandosVideo.alSonido = { [weak self] in
            Ajustes.conSonido.toggle()
            if let j = self?.pagina?.jugador { Sonido.aplicar(j) }
            self?.pintarVideo()
        }
        mandosVideo.alCapturar = { [weak self] in self?.capturar() }
        tira.video.alMover = { [weak self] parte, estado in self?.adelantar(parte, estado) }

        capaRecorte.alElegir = { [weak self] o, r, v in self?.usar(o, r, v) }
        capaRecorte.alCerrar = { [weak self] in
            guard let self else { return }
            self.quieto(false)
            self.mostrarMandos(!self.ocultas)
            if self.fijo, self.pagina?.corriendo != true { self.centro.mostrar("play.fill", seQueda: true) }
        }

        doble.addTarget(self, action: #selector(dobleToque(_:)))
        doble.numberOfTapsRequired = 2
        let uno = UITapGestureRecognizer(target: self, action: #selector(toque(_:)))
        uno.require(toFail: doble)
        presion.addTarget(self, action: #selector(mantener(_:)))
        presion.minimumPressDuration = 0.36
        presion.allowableMovement = 14
        anticipo.addTarget(self, action: #selector(adelantarRecorte(_:)))
        anticipo.minimumPressDuration = 0.09
        anticipo.allowableMovement = 8
        anticipo.cancelsTouchesInView = false
        for g in [doble, uno, presion, anticipo] as [UIGestureRecognizer] {
            g.delegate = self
            view.addGestureRecognizer(g)
        }
        ponerAcciones()
        NotificationCenter.default.addObserver(self, selector: #selector(cambio(_:)), name: Biblioteca.cambio, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(seFue), name: UIApplication.willResignActiveNotification, object: nil)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds
        mandos.frame = b
        capaRecorte.frame = b
        let marco = CGRect(x: -VisorVC.hueco / 2, y: 0, width: b.width + VisorVC.hueco, height: b.height)
        if paginas.frame != marco || acomodado != b.size {
            // Al girar, primero se corre a su nuevo sitio y después se acomoda: así no suelta lo que se está viendo.
            let prendida = pagina?.activa == true, sitio = CGPoint(x: CGFloat(indice) * marco.width, y: 0)
            acomodado = b.size
            acomodando = true
            flujo.itemSize = marco.size
            flujo.invalidateLayout()
            paginas.frame = marco
            paginas.contentOffset = sitio
            paginas.layoutIfNeeded()
            paginas.contentOffset = sitio
            acomodando = false
            if prendida, pagina?.activa != true { revivir() }
        }
        let s = view.safeAreaInsets
        let arriba = max(s.top, 12) + 4
        // Con centro y tamaño (no con el marco): así no se descuadran si están escondidos.
        func ubicar(_ v: UIView, _ r: CGRect) {
            v.bounds = CGRect(origin: .zero, size: r.size)
            v.center = CGPoint(x: r.midX, y: r.midY)
        }
        destello.frame = b
        ubicar(atras, CGRect(x: 12 + s.left, y: arriba, width: 46, height: 46))
        let esVideo = actual?.mediaType == .video
        let botones: [UIView] = esVideo ? [tele, girar, mas] : [girar, mas]
        tele.isHidden = !esVideo
        let wc = CGFloat(botones.count) * 43 + 4
        ubicar(capsula, CGRect(x: b.width - 12 - s.right - wc, y: arriba, width: wc, height: 46))
        for (i, v) in botones.enumerated() { v.frame = CGRect(x: 2 + CGFloat(i) * 43, y: 0, width: 43, height: 46) }
        // En un video no va la fecha: ahí manda la cápsula de la derecha. Está en Detalles.
        fecha.isHidden = esVideo
        let w = min(max(fechaDia.intrinsicContentSize.width, fechaHora.intrinsicContentSize.width) + 44, b.width - 2 * (wc + 24))
        ubicar(fecha, CGRect(x: (b.width - w) / 2, y: arriba, width: w, height: 46))
        fechaDia.frame = CGRect(x: 8, y: 5, width: w - 16, height: 20)
        fechaHora.frame = CGRect(x: 8, y: 24, width: w - 16, height: 16)
        ubicar(live, CGRect(x: 12 + s.left, y: arriba + 58, width: live.intrinsicContentSize.width, height: 42))
        pildora.center = CGPoint(x: b.midX, y: arriba + 90)

        // De abajo hacia arriba: la barra, la tira y los botones del video.
        let piso = b.height - max(s.bottom - 10, 14)
        let yBarra = piso - BarraAcciones.altoChico
        let yTira = yBarra - 3 - Tira.alto
        let yMandos = yTira - 2 - MandosVideo.alto
        let anchoBarra = min(b.width - 32, 272)
        ubicar(barra, CGRect(x: (b.width - anchoBarra) / 2, y: yBarra, width: anchoBarra, height: BarraAcciones.altoChico))
        ubicar(tira, CGRect(x: 0, y: yTira, width: b.width, height: Tira.alto))
        ubicar(mandosVideo, CGRect(x: 12 + s.left, y: yMandos, width: b.width - 24 - s.left - s.right, height: MandosVideo.alto))
        ubicar(pista, CGRect(x: 20, y: (esVideo ? yMandos : yTira) - 35, width: b.width - 40, height: 24))
        let gw = guardarLento.intrinsicContentSize.width
        if b.width > b.height {
            // Con la pantalla girada hay menos alto: guardar va al lado del tiempo, y la pausa entre la cápsula y la ayuda.
            ubicar(guardarLento, CGRect(x: b.midX + 118, y: yMandos - 1, width: gw, height: 46))
            centro.center = CGPoint(x: b.midX, y: (arriba + 114 + yMandos - 35) / 2)
        } else {
            ubicar(guardarLento, CGRect(x: (b.width - gw) / 2, y: yMandos - 60, width: gw, height: 46))
            centro.center = CGPoint(x: b.midX, y: b.midY - 23)
        }
        salidaAbajo = b.height - yMandos + 90
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if primera {
            primera = false
            view.layoutIfNeeded()
            tira.poner(fotos, en: indice)
            pintar()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        asentar()
        Ajustes.vecesVisor += 1
        if Ajustes.vecesVisor <= 12 { mostrarPista() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        terminarLento(ofrecer: false)
        dejarDeMirar()
        for case let p as Pagina in paginas.visibleCells { p.desactivar() }
        Sonido.soltar()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        capaRecorte.cerrar(animado: false)
    }

    @objc private func seFue() {
        guard let p = pagina else { return }
        if lenta != nil, !fijo { terminarLento() }
        let corria = p.corriendo
        p.pausar()
        if corria, let l = lenta {
            l.saltar()
            centro.mostrar("play.fill", seQueda: true)
        }
        pintarVideo()
    }

    // MARK: Girar y cerrar

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { postura ?? .allButUpsideDown }

    /// Gira aunque el iPhone tenga bloqueada la rotación.
    private func girarPantalla() {
        guard let e = view.window?.windowScene else { return }
        let acostada = e.effectiveGeometry.interfaceOrientation.isLandscape
        ponerPostura(acostada ? .portrait : .landscapeRight, en: e)
        guard acostada else { return }
        // Ya derecha otra vez, vuelve a seguir al iPhone.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.postura == .portrait else { return }
            self.postura = nil
            self.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }

    private func ponerPostura(_ m: UIInterfaceOrientationMask, en e: UIWindowScene) {
        postura = m
        setNeedsUpdateOfSupportedInterfaceOrientations()
        e.requestGeometryUpdate(.iOS(interfaceOrientations: m)) { _ in }
    }

    private func cerrar() {
        guard postura == .landscapeRight, let e = view.window?.windowScene else {
            dismiss(animated: true)
            return
        }
        // Primero se endereza y después se cierra, para que la foto vuelva a su sitio.
        ponerPostura(.portrait, en: e)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in self?.dismiss(animated: true) }
    }

    // MARK: Páginas

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { fotos.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let c = collectionView.dequeueReusableCell(withReuseIdentifier: Pagina.id, for: indexPath) as! Pagina
        c.alCambiarVideo = { [weak self, weak c] in
            guard let self, let c, c === self.pagina else { return }
            self.mirarVideo()
            self.pintarVideo()
        }
        c.alTenerFoto = { [weak self, weak c] _ in
            guard let self, let c, c === self.pagina else { return }
            self.mirarAntes()
        }
        c.alAcercar = { [weak self] si in
            guard let self, si, !self.ocultas else { return }
            self.ocultar(true)
        }
        c.poner(fotos.object(at: indexPath.item))
        return c
    }

    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        (cell as? Pagina)?.desactivar()
    }

    /// Cuando entra o sale otra foto, el carrusel no suelta la que se está viendo (si es un video, sigue corriendo).
    func collectionView(_ collectionView: UICollectionView, targetContentOffsetForProposedContentOffset proposedContentOffset: CGPoint) -> CGPoint {
        acomodando && collectionView === paginas ? CGPoint(x: CGFloat(indice) * paginas.bounds.width, y: 0) : proposedContentOffset
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === paginas, paginas.bounds.width > 0, !primera else { return }
        guard paginas.isDragging || paginas.isDecelerating else { return }
        let p = paginas.contentOffset.x / paginas.bounds.width
        tira.ir(min(max(p, 0), CGFloat(max(0, fotos.count - 1))))
        let i = Int(p.rounded())
        if i != indice, i >= 0, i < fotos.count {
            indice = i
            pintar()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { if scrollView === paginas { asentar() } }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if scrollView === paginas, !decelerate { asentar() }
    }

    private func saltar(_ i: Int) {
        guard i != indice, i >= 0, i < fotos.count else { return }
        terminarLento(ofrecer: false)
        let viejo = pagina
        indice = i
        viejo?.desactivar()
        paginas.setContentOffset(CGPoint(x: CGFloat(i) * paginas.bounds.width, y: 0), animated: false)
        paginas.layoutIfNeeded()
        pintar()
        if !tira.mandando { asentar() }
    }

    /// La página ya está quieta en el centro.
    private func asentar() {
        for case let p as Pagina in paginas.visibleCells where p !== pagina { p.desactivar() }
        pagina?.activar()
        mirarVideo()
        pintarVideo()
        mirarAntes()
    }

    /// Por si el carrusel igual cambió la página: se vuelve a prender, para que un video no se quede en una foto quieta.
    private func revivir() {
        terminarLento(ofrecer: false)
        dejarDeMirar()
        paginas.layoutIfNeeded()
        asentar()
    }

    /// Analiza la foto de antemano para que el recorte salga al instante.
    private func mirarAntes() {
        espera?.cancel()
        guard let p = pagina, !p.esVideo, p.completa, let a = p.asset, a.playbackStyle != .imageAnimated else { return }
        let w = DispatchWorkItem { [weak self, weak p] in
            guard let self, let p, p === self.pagina, p.asset?.localIdentifier == a.localIdentifier, let c = p.imagen.image?.derecha() else { return }
            Recortador.unico.preparar(a.localIdentifier, c)
        }
        espera = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
        // El editor queda listo para abrir al toque.
        if !VisorVC.editorListo {
            VisorVC.editorListo = true
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) { _ = Cocina.unica }
        }
    }

    // MARK: Lo que dicen los botones

    private func ponerAcciones() {
        barra.poner([
            Accion(id: "favorito", titulo: "Favorito", icono: "heart") { [weak self] in self?.favorito() },
            Accion(id: "editar", titulo: "Editar", icono: "pencil") { [weak self] in self?.editar() },
            Accion(id: "crear", titulo: "Crear", icono: "sparkles") { [weak self] in self?.crear() },
            Accion(id: "compartir", titulo: "Compartir", icono: "square.and.arrow.up") { [weak self] in
                guard let self, let a = self.actual else { return }
                Compartir.fotos([a], desde: self, vista: self.barra.vista("compartir") ?? self.view)
            },
            Accion(id: "borrar", titulo: "Borrar", icono: "trash") { [weak self] in self?.borrar() },
        ])
    }

    private func pintar() {
        guard let a = actual else { return }
        if lenta != nil, paginaLenta?.asset?.localIdentifier != a.localIdentifier { terminarLento(ofrecer: false) }
        let f = a.creationDate ?? .distantPast
        fechaDia.text = Fecha.dia(f)
        fechaHora.text = f == .distantPast ? "" : Fecha.hora(f)
        barra.vestir("favorito", "Favorito", a.isFavorite ? "heart.fill" : "heart")
        let v = a.mediaType == .video
        live.isHidden = !a.mediaSubtypes.contains(.photoLive)
        mandosVideo.isHidden = !v
        tira.video.vaciar()
        mandosVideo.vaciar()
        corriaAlMover = false
        presion.minimumPressDuration = v ? 0.24 : 0.36
        esconderGuardar()
        view.setNeedsLayout()
    }

    private func pintarVideo() {
        guard let p = pagina, p.esVideo else { return }
        mandosVideo.poner(corriendo: p.corriendo, conSonido: Ajustes.conSonido)
        if let it = p.item, it.status == .readyToPlay, it.duration.isNumeric { tira.video.preparar(it.asset, segundos: it.duration.seconds) }
        // Llegó al final con el candado puesto: se queda en lento, listo para repetir.
        if fijo, p.termino, let l = lenta, !l.pausada {
            l.pausar()
            centro.mostrar("play.fill", seQueda: true)
            recordarPedazo(l.rango)
        }
    }

    private func mirarVideo() {
        guard let j = pagina?.jugador else { return dejarDeMirar() }
        guard mirado !== j else { return }
        dejarDeMirar()
        mirado = j
        mirador = j.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            guard let self, let it = self.pagina?.item, it.duration.isNumeric else { return }
            self.tira.video.avanzar(t.seconds, de: it.duration.seconds)
            if !self.tira.adelantando { self.mandosVideo.avanzar(t.seconds, de: it.duration.seconds) }
        }
    }

    private func dejarDeMirar() {
        if let mirador, let mirado { mirado.removeTimeObserver(mirador) }
        mirador = nil
        mirado = nil
    }

    private func adelantar(_ parte: Double, _ estado: UIGestureRecognizer.State) {
        guard let p = pagina, let it = p.item, it.duration.isNumeric else { return }
        if estado == .began {
            // Si lo vuelve a agarrar antes de que siga solo, se acuerda de que estaba corriendo.
            corriaAlMover = corriaAlMover || p.corriendo
            if lenta != nil { fijar() }
            p.pausar()
            lenta?.saltar()
            centro.quitar()
            esconderGuardar()
        }
        let s = parte * it.duration.seconds
        mandosVideo.avanzar(s, de: it.duration.seconds)
        guard estado == .ended || estado == .cancelled || estado == .failed else { return p.buscar(s, exacto: estado == .began) }
        p.buscar(s, exacto: true) { [weak self, weak p] in
            guard let self, let p, p === self.pagina, !self.tira.adelantando else { return }
            if let l = self.lenta {
                // El pedazo lento empieza otra vez desde aquí.
                l.empezarPedazo(en: p.item?.currentTime() ?? .zero)
                self.tira.video.marcarLento(parte)
            }
            if self.corriaAlMover {
                p.jugar()
                self.lenta?.seguir()
            } else if self.lenta != nil {
                self.centro.mostrar("play.fill", seQueda: true)
            }
            self.corriaAlMover = false
            self.pintarVideo()
        }
    }

    /// Pausa o sigue. Si el video va lento, sigue lento.
    private func alternar() {
        guard let p = pagina, p.jugador != nil else { return }
        corriaAlMover = false
        if p.corriendo {
            if lenta != nil { fijar() }
            p.pausar()
            if let l = lenta {
                l.pausar()
                centro.mostrar("play.fill", seQueda: true)
                recordarPedazo(l.rango)
            }
        } else {
            esconderGuardar()
            let otraVez = p.alFinal
            if otraVez { lenta?.saltar() }
            p.jugar()
            if let l = lenta {
                if otraVez {
                    l.empezarPedazo(en: .zero)
                    tira.video.marcarLento(0)
                }
                l.seguir()
                centro.mostrar("pause.fill", seQueda: false)
            }
        }
        pintarVideo()
    }

    /// Una foto del cuadro que se está viendo, en la resolución real del video.
    private func capturar() {
        guard let p = pagina, let a = p.asset, let it = p.item, !capturando else { return }
        capturando = true
        let t = lenta?.visto ?? it.currentTime()
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        decirPista(nil)
        // El aviso no tapa el botón de guardar el pedazo lento; con la pantalla girada va arriba al centro.
        let b = view.bounds, s = view.safeAreaInsets
        let alto: CGFloat = b.width > b.height ? b.height - s.bottom - max(s.top, 12) - 50 : (guardarLento.isHidden ? 156 : 214)
        destello.alpha = 0.85
        UIView.animate(withDuration: 0.45, delay: 0.03, options: [.allowUserInteraction, .curveEaseOut]) { self.destello.alpha = 0 }
        let decir: (String, String) -> Void = { [weak self] texto, icono in
            guard let self else { return }
            self.capturando = false
            Aviso.mostrar(texto, icono: icono, en: self.view, abajo: alto, dura: 2.2)
        }
        // Si el original está en iCloud, primero hay que traerlo.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.capturando else { return }
            Aviso.mostrar("Trayendo el video original…", icono: "icloud.and.arrow.down", en: self.view, abajo: alto, dura: 0)
        }
        Captura.hacer(a, en: t) { f in
            guard let f else { return decir("No se pudo capturar", "exclamationmark.triangle.fill") }
            Biblioteca.unica.guardarImagen(f.datos, nombre: f.nombre) { bien in
                if bien { decir("Captura guardada · \(f.ancho) × \(f.alto)", "checkmark.circle.fill") } else { decir("No se pudo guardar", "exclamationmark.triangle.fill") }
            }
        }
    }

    // MARK: Esconder y mostrar

    private func ocultar(_ si: Bool) {
        ocultas = si
        Burbujas.quitar()
        mostrarMandos(!si)
    }

    private func mostrarMandos(_ si: Bool) {
        let b = view.bounds.height
        let subir = CGAffineTransform(translationX: 0, y: -(b * 0.25))
        let bajar = CGAffineTransform(translationX: 0, y: salidaAbajo)
        UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.92, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            for v in [self.atras, self.fecha, self.capsula, self.live] as [UIView] { v.transform = si ? .identity : subir }
            for v in [self.tira, self.mandosVideo, self.barra, self.guardarLento!] as [UIView] { v.transform = si ? .identity : bajar }
            if !si { self.pista.alpha = 0 }
            self.setNeedsStatusBarAppearanceUpdate()
            self.setNeedsUpdateOfHomeIndicatorAutoHidden()
        }
    }

    private func mostrarPista() {
        guard let a = actual, lenta == nil else { return }
        decirPista(a.mediaType == .video ? "Mantén presionado el video para verlo lento" : "Mantén presionado algo para recortarlo", espera: 0.5, dura: 3)
    }

    /// Una ayuda corta encima de los botones. Sin `dura`, se queda hasta que cambie.
    private func decirPista(_ t: String?, espera: Double = 0, dura: Double? = nil) {
        turnoPista += 1
        let n = turnoPista
        guard let t else {
            UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.pista.alpha = 0 }
            return
        }
        pista.text = t
        UIView.animate(withDuration: 0.35, delay: espera, options: [.beginFromCurrentState, .allowUserInteraction]) { self.pista.alpha = 1 }
        guard let dura else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + espera + 0.35 + dura) { [weak self] in
            guard let self, self.turnoPista == n else { return }
            self.decirPista(nil)
        }
    }

    // MARK: Gestos

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let p = touch.location(in: view)
        if capaRecorte.activa { return g === presion && capaRecorte.toca(p) }
        // Los botones mandan sobre los gestos.
        if pildora.fija, pildora.frame.insetBy(dx: -8, dy: -8).contains(p) { return false }
        if !mandosVideo.isHidden, mandosVideo.transform.isIdentity, mandosVideo.toca(view.convert(p, to: mandosVideo)) { return false }
        for v in [atras, capsula, fecha, live, tira, barra, guardarLento] as [UIView] where !v.isHidden && v.transform.isIdentity {
            if v.convert(v.bounds, to: view).insetBy(dx: -4, dy: -4).contains(p) { return false }
        }
        return true
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otra: UIGestureRecognizer) -> Bool {
        if g === anticipo || otra === anticipo { return true }
        return g === presion && !(otra is UILongPressGestureRecognizer) && !(otra is UITapGestureRecognizer)
    }

    @objc private func toque(_ g: UITapGestureRecognizer) {
        guard !capaRecorte.activa else { return }
        // Con el candado puesto, tocar el video lo pausa y lo sigue, siempre lento.
        if fijo, !ocultas { return alternar() }
        ocultar(!ocultas)
    }

    @objc private func dobleToque(_ g: UITapGestureRecognizer) {
        guard !capaRecorte.activa else { return }
        pagina?.dobleToque(g)
        if pagina?.acercada == false, !ocultas { ocultar(true) }
    }

    @objc private func mantener(_ g: UILongPressGestureRecognizer) {
        dedo = g.location(in: view)
        switch g.state {
        case .began:
            sigueElDedo = true
            quieto(true)
            if capaRecorte.activa {
                capaRecorte.agarrar(dedo)
            } else if let p = pagina, p.esVideo, p.corriendo {
                if lenta == nil { empezarLento(p) }
            } else {
                empezarRecorte()
            }
        case .changed:
            capaRecorte.mover(dedo)
            ondas.center = dedo
            mirarCandado()
        default:
            sigueElDedo = false
            esconderOndas()
            if lenta != nil, !fijo {
                terminarLento()
                quieto(false)
            } else if capaRecorte.activa {
                capaRecorte.soltar()
            } else {
                quieto(false)
            }
        }
    }

    /// Mientras se recorta o va lento, la foto no se mueve ni cambia de página.
    private func quieto(_ si: Bool) {
        paginas.isScrollEnabled = !si
        pagina?.zoom.isScrollEnabled = !si
        pagina?.zoom.pinchGestureRecognizer?.isEnabled = !si
    }

    private func mostrarOndas() {
        ondas.layer.removeAllAnimations()
        ondas.isHidden = false
        ondas.center = dedo
        ondas.alpha = 0
        ondas.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
        UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction]) {
            self.ondas.alpha = 1
            self.ondas.transform = .identity
        }
    }

    private func esconderOndas() {
        guard !ondas.isHidden else { return }
        UIView.animate(withDuration: 0.2, animations: {
            self.ondas.alpha = 0
            self.ondas.transform = CGAffineTransform(scaleX: 1.35, y: 1.35)
        }, completion: { _ in if !self.sigueElDedo { self.ondas.isHidden = true } })
    }

    // MARK: Recortar

    @objc private func adelantarRecorte(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, !capaRecorte.activa, let p = pagina, !p.esVideo, p.completa, let a = p.asset, let im = p.imagen.image?.derecha() else { return }
        let t = p.contenido.bounds.size, l = g.location(in: p.contenido)
        guard t.width > 0, p.contenido.bounds.contains(l) else { return }
        Recortador.unico.adelantar(a.localIdentifier, im, en: CGPoint(x: l.x / t.width, y: l.y / t.height))
    }

    private func empezarRecorte() {
        guard let p = pagina, let a = p.asset else { return quieto(false) }
        pidiendo += 1
        let n = pidiendo
        let lugar = view.convert(dedo, to: p.contenido)
        let t = p.contenido.bounds.size
        guard t.width > 0, t.height > 0, p.contenido.bounds.contains(lugar) else { return quieto(false) }
        let punto = CGPoint(x: lugar.x / t.width, y: lugar.y / t.height)
        let inicio = dedo
        mostrarOndas()
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()

        let seguir: (String, CGImage) -> Void = { [weak self, weak p] id, im in
            Recortador.unico.recortar(id, im, en: punto) { r in
                guard let self, let p, self.pidiendo == n, p === self.pagina else { return }
                guard let r else {
                    self.esconderOndas()
                    if !self.sigueElDedo { self.quieto(false) }
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                    Aviso.mostrar(Recortador.unico.falla.map { "El iPhone no pudo analizar esta foto (\($0))" } ?? "Ahí no encuentro nada para recortar", icono: "viewfinder", en: self.view, dura: 2.6)
                    return
                }
                let c = p.contenido.bounds.size
                let m = CGRect(x: r.caja.minX * c.width, y: r.caja.minY * c.height, width: r.caja.width * c.width, height: r.caja.height * c.height)
                self.mostrarMandos(false)
                self.esconderOndas()
                self.capaRecorte.levantar(r, marco: p.contenido.convert(m, to: self.view), dedo: inicio, conElDedo: self.sigueElDedo)
                self.quieto(true)
                if self.sigueElDedo { self.capaRecorte.mover(self.dedo) }
            }
        }
        if p.esVideo {
            p.pausar()
            centro.quitar()
            let momento = lenta?.visto ?? p.item?.currentTime()
            p.cuadroActual(en: momento) { [weak self] im in
                guard let im else {
                    self?.esconderOndas()
                    self?.quieto(false)
                    return
                }
                seguir(a.localIdentifier + "@" + String(momento?.seconds ?? 0), im)
            }
        } else if let im = p.imagen.image?.derecha() {
            seguir(a.localIdentifier, im)
        } else {
            esconderOndas()
            quieto(false)
        }
    }

    private func usar(_ o: CapaRecorte.Opcion, _ r: Recorte, _ v: UIView) {
        let aviso: (String, String) -> Void = { [weak self] t, i in
            guard let self else { return }
            Aviso.mostrar(t, icono: i, en: self.view, abajo: 60)
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let im = o == .sticker ? Recortador.sticker(r.imagen) : r.imagen
            guard let im, let d = Recortador.png(im) else {
                DispatchQueue.main.async { aviso("No se pudo", "exclamationmark.triangle.fill") }
                return
            }
            DispatchQueue.main.async {
                guard let self else { return }
                switch o {
                case .copiar:
                    UIPasteboard.general.setItems([[UTType.png.identifier: d]])
                    aviso("Copiado. Ya lo puedes pegar", "checkmark.circle.fill")
                case .sticker:
                    UIPasteboard.general.setItems([[UTType.png.identifier: d]])
                    aviso("Sticker copiado. Pégalo en tu chat", "face.smiling.inverse")
                case .guardar:
                    Biblioteca.unica.guardarImagen(d, nombre: "Recorte.png") { bien in
                        aviso(bien ? "Guardado en tus fotos" : "No se pudo guardar", bien ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    }
                case .compartir:
                    let u = Compartir.nuevo("Recorte.png")
                    try? d.write(to: u)
                    Compartir.hoja([u], desde: self, vista: v)
                }
            }
        }
    }

    // MARK: Cámara lenta

    private func empezarLento(_ p: Pagina) {
        guard let j = p.jugador, let s = p.salida, let it = p.item else { return quieto(false) }
        esconderGuardar()
        decirPista(nil)
        let l = CamaraLenta(jugador: j, salida: s, capa: p.video.lenta, cuadrosPorSegundo: p.cuadrosPorSegundo)
        lenta = l
        paginaLenta = p
        fijo = false
        l.empezar()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        mostrarOndas()
        if it.duration.isNumeric { tira.video.marcarLento(l.inicio.seconds / max(0.01, it.duration.seconds)) }
        pildora.mostrar(true)
        pintarVideo()
        // Si el dedo se queda un momento, sale el candado cerca.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self, weak l] in
            guard let self, let l, self.lenta === l, !self.fijo, self.sigueElDedo else { return }
            self.ponerCandado()
        }
    }

    /// El candado sale cerca del dedo, hacia el lado donde no tape ningún botón.
    private func ponerCandado() {
        let zona = view.bounds.inset(by: view.safeAreaInsets).insetBy(dx: 8, dy: 8)
        var estorbos = [pildora.frame.insetBy(dx: -6, dy: -6)]
        if !ocultas {
            for v in [atras, capsula, live, tira, barra] as [UIView] where !v.isHidden { estorbos.append(v.frame) }
            estorbos += mandosVideo.marcos(en: view)
        }
        let medio: CGFloat = 34
        func lugar(_ l: Candado.Lado) -> CGPoint {
            var p = CGPoint(x: dedo.x + l.rumbo.dx * Candado.distancia, y: dedo.y + l.rumbo.dy * Candado.distancia)
            // Cerca de un borde se corre un poco para verse entero.
            if l.rumbo.dx == 0 { p.x = min(max(p.x, zona.minX + medio), zona.maxX - medio) } else { p.y = min(max(p.y, zona.minY + medio), zona.maxY - medio) }
            return p
        }
        let adentro: Candado.Lado = dedo.x < zona.midX ? .derecha : .izquierda
        func libre(_ l: Candado.Lado) -> Bool {
            let p = lugar(l), c = CGRect(x: p.x - medio, y: p.y - medio, width: medio * 2, height: medio * 2)
            return zona.contains(c) && !estorbos.contains { $0.intersects(c) }
        }
        let orden: [Candado.Lado] = [.arriba, adentro, .abajo]
        let lado = orden.first(where: libre) ?? adentro
        candado.center = lugar(lado)
        candado.aparecer(hacia: lado)
        decirPista(lado.frase)
    }

    /// El dedo se acerca al candado: si llega o lo pasa, queda puesto.
    private func mirarCandado() {
        guard lenta != nil, !fijo, candado.visible else { return }
        let x = candado.center.x - dedo.x, y = candado.center.y - dedo.y, r = candado.hacia.rumbo
        let lejos = hypot(x, y), falta = x * r.dx + y * r.dy, desvio = abs(x * r.dy) + abs(y * r.dx)
        candado.acercar(1 - min(max((lejos - 36) / (Candado.distancia - 36), 0), 1))
        if lejos < 36 || (falta < 10 && desvio < 74) { fijar() }
    }

    /// El video se queda en lento aunque se suelte el dedo, se pause o se adelante.
    private func fijar() {
        guard lenta != nil, !fijo else { return }
        fijo = true
        doble.isEnabled = false
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        esconderOndas()
        candado.cerrar(hacia: pildora.center)
        pildora.fijar()
        if ocultas { ocultar(false) }
        centro.mostrar(pagina?.corriendo == true ? "pause.fill" : "play.fill", seQueda: pagina?.corriendo != true)
        decirPista("Toca el video para pausar y seguir", dura: 3)
    }

    private func terminarLento(ofrecer: Bool = true) {
        guard let l = lenta else { return }
        let p = paginaLenta
        lenta = nil
        paginaLenta = nil
        fijo = false
        doble.isEnabled = true
        guardarLento.accessibilityValue = l.creando ? String(format: "%.0f cuadros por segundo, %d adelantados", l.ritmo, l.adelantados) : "directo"
        let r = l.terminar(velocidad: p?.corriendo == true ? 1 : 0)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        tira.video.marcarLento(nil)
        pildora.mostrar(false)
        candado.quitar()
        centro.quitar()
        decirPista(nil)
        pintarVideo()
        if ofrecer { recordarPedazo(r) }
    }

    /// Guarda en memoria cuál fue el pedazo lento y ofrece guardarlo.
    private func recordarPedazo(_ r: CMTimeRange) {
        guard let p = pagina, let a = p.asset, let v = p.item?.asset, r.duration.seconds > 0.12 else { return }
        rangoLento = (a.localIdentifier, v, r)
        ofrecerGuardar()
    }

    private func ofrecerGuardar() {
        decirPista(nil)
        guardarLento.isHidden = false
        guardarLento.alpha = 0
        if ocultas { ocultar(false) }
        guardarLento.transform = CGAffineTransform(translationX: 0, y: 16).scaledBy(x: 0.9, y: 0.9)
        UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0, options: [.allowUserInteraction]) {
            self.guardarLento.alpha = 1
            self.guardarLento.transform = .identity
        }
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(esconderGuardar), object: nil)
        // En pausa se queda a la vista; con el video corriendo se va solo.
        guard pagina?.corriendo == true || pagina?.termino == true else { return }
        perform(#selector(esconderGuardar), with: nil, afterDelay: 7)
    }

    @objc private func esconderGuardar() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(esconderGuardar), object: nil)
        guard guardando == nil, let b = guardarLento, !b.isHidden else { return }
        UIView.animate(withDuration: 0.25, animations: { b.alpha = 0 }, completion: { _ in b.isHidden = true })
    }

    private func guardarPedazo() {
        guard guardando == nil, let r = rangoLento else { return }
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(esconderGuardar), object: nil)
        pagina?.pausar()
        lenta?.pausar()
        pintarVideo()
        let g = GuardarLento(video: r.video, rango: r.rango)
        guardando = g
        guardarLento.isUserInteractionEnabled = false
        let decir: (String) -> Void = { [weak self] t in
            guard let self, var c = self.guardarLento.configuration else { return }
            c.attributedTitle = AttributedString(t, attributes: AttributeContainer([.font: UIFont.monospacedDigitSystemFont(ofSize: 16, weight: .semibold)]))
            self.guardarLento.configuration = c
            self.view.setNeedsLayout()
        }
        decir("Guardando 0 %")
        g.avance = { p in decir("Guardando \(Int(p * 100)) %") }
        g.hacer { [weak self] u in
            // Aunque ya se haya cerrado el video, el pedazo se guarda igual y el aviso sale donde esté.
            let cerrar: (Bool) -> Void = { bien in
                if let self {
                    self.guardando = nil
                    self.guardarLento.isUserInteractionEnabled = true
                    self.esconderGuardar()
                    decir("Guardar pedazo lento")
                }
                let aqui: UIView? = self?.viewIfLoaded?.window == nil ? Aviso.ventana : self?.view
                guard let aqui else { return }
                Aviso.mostrar(bien ? "Guardado en tus fotos" : "No se pudo guardar", icono: bien ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", en: aqui)
            }
            guard let u else { return cerrar(false) }
            Biblioteca.unica.guardarVideo(u, nombre: "Lento.mov", fin: cerrar)
        }
    }

    // MARK: Acciones

    private func editar() {
        guard let a = actual, presentedViewController == nil else { return }
        terminarLento(ofrecer: false)
        pagina?.pausar()
        let e = EditorVC(a, previa: pagina?.imagen.image)
        e.alTerminar = { [weak self] id in self?.editada(id, album: self?.album) }
        present(e, animated: true)
    }

    private func crear() {
        guard let a = actual, let b = barra.vista("crear") else { return }
        terminarLento(ofrecer: false)
        pagina?.pausar()
        Burbujas.alternar(en: view, desde: b) { [weak self] c in
            guard let self else { return }
            Crear.empezar(c, con: [a], desde: self) { [weak self] id in
                guard let self else { return }
                self.porVer = id
                Aviso.mostrar("\(c.nombre) en tus fotos", icono: "checkmark.circle.fill", en: self.view)
                self.irAPorVer()
            }
        }
    }

    /// Se guardó lo editado: si es una copia, se pasa a verla.
    private func editada(_ id: String?, album: PHAssetCollection?) {
        guard let id else {
            Aviso.mostrar("Guardada. Puedes volver a la original cuando quieras", icono: "checkmark.circle.fill", en: view, dura: 2.6)
            return
        }
        porVer = id
        if let album, album.canPerform(.addContent), let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject { Biblioteca.unica.agregar([a], a: album) }
        Aviso.mostrar("Copia guardada", icono: "checkmark.circle.fill", en: view)
        irAPorVer()
    }

    /// La copia nueva puede tardar un instante en aparecer en la lista.
    private func irAPorVer() {
        guard let id = porVer, let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return }
        let i = fotos.index(of: a)
        guard i != NSNotFound else { return }
        porVer = nil
        saltar(i)
        tira.poner(fotos, en: i)
    }

    private func volverALaOriginal(_ a: PHAsset) {
        Biblioteca.unica.volverAlOriginal(a) { [weak self] bien in
            guard let self else { return }
            Aviso.mostrar(bien ? "Volvió a ser la original" : "No se pudo", icono: bien ? "arrow.uturn.backward.circle.fill" : "exclamationmark.triangle.fill", en: self.view)
        }
    }

    private func favorito() {
        guard let a = actual else { return }
        let si = !a.isFavorite
        barra.vestir("favorito", "Favorito", si ? "heart.fill" : "heart")
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Biblioteca.unica.favorito([a], si)
    }

    private func borrar() {
        guard let a = actual else { return }
        pagina?.pausar()
        Biblioteca.unica.borrar([a]) { [weak self] bien in
            guard let self, bien else { return }
            Aviso.mostrar("Borrado. Queda 30 días en Eliminado", icono: "trash.fill", en: self.view)
        }
    }

    private func detalles() {
        guard let a = actual else { return }
        let d = DetallesVC(a)
        let n = UINavigationController(rootViewController: d)
        n.sheetPresentationController?.detents = [.medium(), .large()]
        n.sheetPresentationController?.prefersGrabberVisible = true
        present(n, animated: true)
    }

    private func opciones() -> [UIMenuElement] {
        guard let a = actual else { return [] }
        var r: [UIMenuElement] = []
        r.append(UIAction(title: "Detalles", image: UIImage(systemName: "info.circle")) { [weak self] _ in self?.detalles() })
        r.append(UIAction(title: "Agregar a un álbum", image: UIImage(systemName: "rectangle.stack.badge.plus")) { [weak self] _ in self?.aAlbum(a) })
        if a.mediaType == .image {
            r.append(UIAction(title: "Copiar foto", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
                guard let self, let im = self.pagina?.imagen.image else { return }
                UIPasteboard.general.image = im
                Aviso.mostrar("Copiada", en: self.view)
            })
        }
        if a.hasAdjustments, a.canPerform(.content) {
            r.append(UIAction(title: "Volver a la original", image: UIImage(systemName: "arrow.uturn.backward")) { [weak self] _ in self?.volverALaOriginal(a) })
        }
        r.append(UIAction(title: "Presentación", image: UIImage(systemName: "play.rectangle")) { [weak self] _ in
            guard let self else { return }
            self.pagina?.pausar()
            let p = PresentacionVC(self.fotos)
            p.modalPresentationStyle = .fullScreen
            p.modalTransitionStyle = .crossDissolve
            self.present(p, animated: true)
        })
        if let album, album.canPerform(.removeContent), album.assetCollectionType == .album {
            r.append(UIAction(title: "Quitar de este álbum", image: UIImage(systemName: "rectangle.stack.badge.minus"), attributes: .destructive) { _ in
                Biblioteca.unica.quitar([a], de: album)
            })
        }
        return r
    }

    private func aAlbum(_ a: PHAsset) {
        let e = ElegirAlbumVC { [weak self] nombre in
            guard let self else { return }
            Aviso.mostrar("Agregado a \(nombre)", icono: "rectangle.stack.badge.plus", en: self.view)
        }
        e.fotos = [a]
        let n = UINavigationController(rootViewController: e)
        n.sheetPresentationController?.detents = [.medium(), .large()]
        n.sheetPresentationController?.prefersGrabberVisible = true
        present(n, animated: true)
    }

    // MARK: Cambios en la biblioteca

    @objc private func cambio(_ n: Notification) {
        guard let c = n.object as? PHChange, let d = c.changeDetails(for: fotos) else { return }
        let antes = actual, prendida = pagina?.activa == true
        fotos = d.fetchResultAfterChanges
        let quitadas = d.removedIndexes ?? IndexSet(), puestas = d.insertedIndexes ?? IndexSet()
        guard !d.hasIncrementalChanges || !quitadas.isEmpty || !puestas.isEmpty || d.hasMoves else {
            if let p = pagina, let a = actual {
                if c.changeDetails(for: antes ?? a)?.assetContentChanged == true { p.refrescar(a) } else { p.poner(a) }
            }
            pintarFavorito()
            return
        }
        defer { DispatchQueue.main.async { [weak self] in self?.irAPorVer() } }
        guard fotos.count > 0 else {
            dismiss(animated: true)
            return
        }
        var sigue = false
        if let antes, case let i = fotos.index(of: antes), i != NSNotFound {
            indice = i
            sigue = true
        } else {
            indice = min(indice, fotos.count - 1)
        }
        let irAlSitio = {
            self.paginas.layoutIfNeeded()
            self.paginas.contentOffset = CGPoint(x: CGFloat(self.indice) * self.paginas.bounds.width, y: 0)
            self.paginas.layoutIfNeeded()
        }
        if sigue, d.hasIncrementalChanges, !d.hasMoves {
            // Entró o salió otra foto: lo que se está viendo ni se entera.
            acomodando = true
            UIView.performWithoutAnimation {
                paginas.performBatchUpdates {
                    paginas.deleteItems(at: quitadas.map { IndexPath(item: $0, section: 0) })
                    paginas.insertItems(at: puestas.map { IndexPath(item: $0, section: 0) })
                }
                irAlSitio()
            }
            acomodando = false
            tira.poner(fotos, en: indice)
            if prendida, pagina?.activa != true { revivir() }
            return
        }
        capaRecorte.cerrar(animado: false)
        terminarLento(ofrecer: false)
        dejarDeMirar()
        UIView.transition(with: paginas, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.paginas.reloadData()
            irAlSitio()
        }
        tira.poner(fotos, en: indice)
        pintar()
        asentar()
    }

    private func pintarFavorito() {
        guard let a = actual else { return }
        barra.vestir("favorito", "Favorito", a.isFavorite ? "heart.fill" : "heart")
    }
}
