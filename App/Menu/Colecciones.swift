import Photos
import UIKit

/// Días con muchas fotos convertidos en historias, un día como hoy de otros años, y los meses.
final class ColeccionesVC: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private struct Cosa {
        let nombre: String
        let detalle: String
        let portada: PHAsset?
        let desde: Date
        let hasta: Date
    }
    private struct Grupo {
        let titulo: String
        let modo: Tarjeta.Modo
        let cosas: [Cosa]
        let historia: Bool
    }

    private var lista: UICollectionView!
    private var grupos: [Grupo] = []
    private let cola = DispatchQueue(label: "galeria.colecciones", qos: .userInitiated)
    private let vacio = UILabel()
    private var pendiente = false
    private let ambiente = Ambiente()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Tono.fondo
        navigationItem.title = "Colecciones"
        navigationItem.largeTitleDisplayMode = .never
        lista = UICollectionView(frame: view.bounds, collectionViewLayout: disposicion())
        lista.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        lista.backgroundColor = .clear
        lista.dataSource = self
        lista.delegate = self
        lista.register(Tarjeta.self, forCellWithReuseIdentifier: Tarjeta.id)
        lista.register(TituloSeccion.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: TituloSeccion.id)
        lista.accessibilityIdentifier = "colecciones"
        view.addSubview(lista)
        ambiente.colocar(en: view, detrasDe: lista)
        setContentScrollView(lista)
        vacio.text = "Cuando tengas más fotos, aquí saldrán tus historias y tus meses."
        vacio.font = .systemFont(ofSize: 17, weight: .medium)
        vacio.textColor = .secondaryLabel
        vacio.numberOfLines = 0
        vacio.textAlignment = .center
        vacio.isHidden = true
        vacio.frame = view.bounds.insetBy(dx: 40, dy: 0)
        vacio.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(vacio)
        cargar()
        NotificationCenter.default.addObserver(self, selector: #selector(cambio), name: Biblioteca.cambio, object: nil)
    }

    private func disposicion() -> UICollectionViewLayout {
        let c = UICollectionViewCompositionalLayoutConfiguration()
        c.interSectionSpacing = 18
        return UICollectionViewCompositionalLayout(sectionProvider: { [weak self] s, _ in
            let encima = self?.grupos[safe: s]?.modo == .encima
            let i = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .fractionalHeight(1)))
            let tam: NSCollectionLayoutSize = encima
                ? .init(widthDimension: .fractionalWidth(0.66), heightDimension: .absolute(224))
                : .init(widthDimension: .fractionalWidth(0.32), heightDimension: .absolute(172))
            let g = NSCollectionLayoutGroup.horizontal(layoutSize: tam, subitems: [i])
            let x = NSCollectionLayoutSection(group: g)
            x.interGroupSpacing = 11
            x.orthogonalScrollingBehavior = .continuousGroupLeadingBoundary
            x.contentInsets = .init(top: 4, leading: 16, bottom: 0, trailing: 16)
            x.boundarySupplementaryItems = [.init(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(36)), elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)]
            return x
        }, configuration: c)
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
            let c = Contenido.separar(Fuente.todo.buscar())
            let cal = Calendar.current
            func cosa(_ t: Tramo, _ n: String, _ d: String, _ u: Calendar.Component) -> Cosa {
                let fin = cal.date(byAdding: u, value: 1, to: t.fecha) ?? t.fecha
                return Cosa(nombre: n, detalle: d, portada: c.fotos.object(at: t.inicio + t.cantidad / 2), desde: t.fecha, hasta: fin)
            }
            func cuantas(_ n: Int) -> String { n == 1 ? "1 foto o video" : "\(Cuenta.de(n)) fotos y videos" }

            var g: [Grupo] = []
            let hoy = cal.dateComponents([.month, .day, .year], from: Date())
            let recuerdos = c.dias.filter {
                let d = cal.dateComponents([.month, .day, .year], from: $0.fecha)
                return $0.fecha != .distantPast && d.month == hoy.month && d.day == hoy.day && d.year != hoy.year
            }.map { t -> Cosa in
                let n = (hoy.year ?? 0) - cal.component(.year, from: t.fecha)
                return cosa(t, n == 1 ? "Hace un año" : "Hace \(n) años", cuantas(t.cantidad), .day)
            }
            if !recuerdos.isEmpty { g.append(Grupo(titulo: "Un día como hoy", modo: .encima, cosas: recuerdos, historia: true)) }

            let grandes = c.dias.filter { $0.cantidad >= 6 && $0.fecha != .distantPast }.sorted { $0.cantidad > $1.cantidad }.prefix(12).sorted { $0.fecha > $1.fecha }
            if !grandes.isEmpty {
                g.append(Grupo(titulo: "Historias", modo: .encima, cosas: grandes.map { cosa($0, Fecha.dia($0.fecha), cuantas($0.cantidad), .day) }, historia: true))
            }
            let meses = c.meses.filter { $0.fecha != .distantPast }.prefix(60)
            if !meses.isEmpty {
                g.append(Grupo(titulo: "Tus meses", modo: .debajo, cosas: meses.map { cosa($0, Fecha.mes($0.fecha), Cuenta.de($0.cantidad), .month) }, historia: false))
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.grupos = g
                self.vacio.isHidden = !g.isEmpty
                self.ambiente.poner(g.first?.cosas.first?.portada)
                self.lista.collectionViewLayout.invalidateLayout()
                self.lista.reloadData()
            }
        }
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { grupos.count }
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { grupos[section].cosas.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let c = collectionView.dequeueReusableCell(withReuseIdentifier: Tarjeta.id, for: indexPath) as! Tarjeta
        let g = grupos[indexPath.section]
        let x = g.cosas[indexPath.item]
        c.poner(g.modo, nombre: x.nombre, detalle: x.detalle, foto: x.portada, icono: g.historia ? "play.fill" : nil)
        return c
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let t = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: TituloSeccion.id, for: indexPath) as! TituloSeccion
        t.texto.text = grupos[safe: indexPath.section]?.titulo
        return t
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let g = grupos[indexPath.section]
        let x = g.cosas[indexPath.item]
        let f = Fuente(x.nombre, .fechas(x.desde, x.hasta))
        if g.historia {
            let p = PresentacionVC(f.buscar(), titulo: x.nombre, detalle: Fecha.dia(x.desde), alReves: true)
            p.modalPresentationStyle = .fullScreen
            p.modalTransitionStyle = .crossDissolve
            p.alVerTodas = { [weak self] in self?.navigationController?.pushViewController(Cuadricula(f), animated: true) }
            present(p, animated: true)
        } else {
            navigationController?.pushViewController(Cuadricula(f), animated: true)
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
