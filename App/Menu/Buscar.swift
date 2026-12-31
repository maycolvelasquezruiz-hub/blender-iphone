import Photos
import UIKit

/// Buscador: entiende tipos (videos, capturas), fechas (hoy, diciembre, 2025) y nombres de álbum.
final class BuscarVC: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate, UISearchResultsUpdating {
    private struct Hallazgo {
        let fuente: Fuente
        let cantidad: Int
        let portada: PHAsset?
    }

    private var lista: UICollectionView!
    private var hallazgos: [Hallazgo] = []
    private var sugerencias: [Hallazgo] = []
    private var texto = ""
    private var vuelta = 0
    private let cola = DispatchQueue(label: "galeria.buscar", qos: .userInitiated)
    private let vacio = UILabel()

    /// La lupa que abre el buscador.
    static func lupa(desde vc: UIViewController) -> UIBarButtonItem {
        let b = UIBarButtonItem(image: Icono.de("magnifyingglass", 18), primaryAction: UIAction { [weak vc] _ in
            vc?.navigationController?.pushViewController(BuscarVC(), animated: true)
        })
        b.accessibilityLabel = "Buscar"
        b.accessibilityIdentifier = "buscarFotos"
        b.tag = 7
        return b
    }

    private var recien = true

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard recien else { return }
        recien = false
        navigationItem.searchController?.searchBar.becomeFirstResponder()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Tono.fondo
        navigationItem.title = "Buscar"
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.hidesSearchBarWhenScrolling = false
        let b = UISearchController(searchResultsController: nil)
        b.searchResultsUpdater = self
        b.obscuresBackgroundDuringPresentation = false
        b.searchBar.placeholder = "videos, diciembre, capturas, un álbum…"
        navigationItem.searchController = b
        definesPresentationContext = true

        let d = UICollectionViewCompositionalLayout { _, _ in
            let i = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1.0 / 3.0), heightDimension: .fractionalHeight(1)))
            let g = NSCollectionLayoutGroup.horizontal(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .fractionalWidth(1.0 / 3.0 + 0.105)), repeatingSubitem: i, count: 3)
            g.interItemSpacing = .fixed(10)
            let x = NSCollectionLayoutSection(group: g)
            x.interGroupSpacing = 12
            x.contentInsets = .init(top: 4, leading: 16, bottom: 20, trailing: 16)
            x.boundarySupplementaryItems = [.init(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(38)), elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)]
            return x
        }
        lista = UICollectionView(frame: view.bounds, collectionViewLayout: d)
        lista.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        lista.backgroundColor = .clear
        lista.keyboardDismissMode = .onDrag
        lista.dataSource = self
        lista.delegate = self
        lista.register(Tarjeta.self, forCellWithReuseIdentifier: Tarjeta.id)
        lista.register(TituloSeccion.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: TituloSeccion.id)
        lista.accessibilityIdentifier = "buscar"
        view.addSubview(lista)

        vacio.font = .systemFont(ofSize: 16, weight: .medium)
        vacio.textColor = .secondaryLabel
        vacio.textAlignment = .center
        vacio.numberOfLines = 0
        vacio.isHidden = true
        vacio.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(vacio)
        NSLayoutConstraint.activate([
            vacio.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            vacio.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 90),
            vacio.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -80),
        ])
        buscar()
    }

    func updateSearchResults(for searchController: UISearchController) {
        let t = searchController.searchBar.text ?? ""
        guard t != texto else { return }
        texto = t
        buscar()
    }

    private func buscar() {
        vuelta += 1
        let v = vuelta
        let t = texto
        cola.asyncAfter(deadline: .now() + (t.isEmpty ? 0 : 0.18)) { [weak self] in
            guard self?.vuelta == v else { return }
            let f = t.trimmingCharacters(in: .whitespaces).isEmpty ? Busqueda.sugeridas() : Busqueda.entender(t)
            let h = f.map { x -> Hallazgo in
                let r = x.buscar()
                return Hallazgo(fuente: x, cantidad: r.count, portada: r.firstObject)
            }.filter { $0.cantidad > 0 }
            DispatchQueue.main.async {
                guard let self, self.vuelta == v else { return }
                self.hallazgos = h
                self.vacio.isHidden = !h.isEmpty || t.isEmpty
                self.vacio.text = "No encontré \"\(t)\". Por ahora busco por fecha, tipo y nombre de álbum."
                self.lista.reloadData()
            }
        }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { hallazgos.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let c = collectionView.dequeueReusableCell(withReuseIdentifier: Tarjeta.id, for: indexPath) as! Tarjeta
        let h = hallazgos[indexPath.item]
        c.poner(.debajo, nombre: h.fuente.titulo, detalle: Cuenta.de(h.cantidad), foto: h.portada)
        return c
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let t = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: TituloSeccion.id, for: indexPath) as! TituloSeccion
        t.texto.text = hallazgos.isEmpty ? nil : (texto.isEmpty ? "Sugerencias" : "Encontrado")
        return t
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        navigationController?.pushViewController(Cuadricula(hallazgos[indexPath.item].fuente), animated: true)
    }
}

enum Busqueda {
    private static let meses = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]

    private static func limpiar(_ t: String) -> String {
        t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Fecha.idioma)
    }

    private static func rango(_ c: Calendar.Component, _ atras: Int) -> (Date, Date)? {
        let cal = Calendar.current
        guard let d = cal.date(byAdding: c, value: -atras, to: Date()), let i = cal.dateInterval(of: c, for: d) else { return nil }
        return (i.start, i.end)
    }

    private static func tipo(_ p: String) -> (String, NSPredicate)? {
        func sub(_ s: PHAssetMediaSubtype) -> NSPredicate { NSPredicate(format: "(mediaSubtypes & %d) != 0", s.rawValue) }
        if p.hasPrefix("video") || p == "clip" || p == "clips" { return ("Videos", NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)) }
        if p.hasPrefix("foto") || p.hasPrefix("imagen") { return ("Fotos", NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)) }
        if p.hasPrefix("captura") || p.hasPrefix("pantallazo") { return ("Capturas", sub(.photoScreenshot)) }
        if p.hasPrefix("favorit") { return ("Favoritos", NSPredicate(format: "isFavorite == YES")) }
        if p.hasPrefix("panoram") { return ("Panorámicas", sub(.photoPanorama)) }
        if p.hasPrefix("retrato") { return ("Retratos", sub(.photoDepthEffect)) }
        if p.hasPrefix("lent") || p == "slow" { return ("Cámara lenta", sub(.videoHighFrameRate)) }
        if p == "live" { return ("Live Photos", sub(.photoLive)) }
        return nil
    }

    static func sugeridas() -> [Fuente] {
        var r: [Fuente] = []
        if let h = rango(.day, 0) { r.append(Fuente("Hoy", .fechas(h.0, h.1))) }
        if let a = rango(.day, 1) { r.append(Fuente("Ayer", .fechas(a.0, a.1))) }
        if let s = rango(.weekOfYear, 0) { r.append(Fuente("Esta semana", .fechas(s.0, s.1))) }
        r.append(Fuente("Videos", .tipo(.video)))
        r.append(Fuente("Capturas", .subtipo(.photoScreenshot)))
        r.append(Fuente("Favoritos", .favoritos))
        if let m = rango(.month, 1) { r.append(Fuente(Fecha.mes(m.0), .fechas(m.0, m.1))) }
        if let a = rango(.year, 0) { r.append(Fuente("Este año", .fechas(a.0, a.1))) }
        if let a = rango(.year, 1) { r.append(Fuente("El año pasado", .fechas(a.0, a.1))) }
        return r
    }

    static func entender(_ texto: String) -> [Fuente] {
        let t = limpiar(texto).trimmingCharacters(in: .whitespacesAndNewlines)
        let palabras = t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let cal = Calendar.current
        var cond: [(String, NSPredicate)] = []
        var fechas: [(String, Date, Date)] = []

        let ano = palabras.compactMap { p -> Int? in
            guard p.count == 4, let n = Int(p), n > 1970, n < 2100 else { return nil }
            return n
        }.first
        for p in palabras { if let x = tipo(p), !cond.contains(where: { $0.0 == x.0 }) { cond.append(x) } }

        for p in palabras where p.count >= 3 {
            for (i, m) in meses.enumerated() where m.hasPrefix(p == "setiembre" ? "septiembre" : p) {
                let anos = ano.map { [$0] } ?? Array((cal.component(.year, from: Date()) - 6)...cal.component(.year, from: Date())).reversed()
                for a in anos {
                    if let d = cal.date(from: DateComponents(year: a, month: i + 1, day: 1)), let x = cal.dateInterval(of: .month, for: d) {
                        fechas.append((Fecha.mes(x.start), x.start, x.end))
                    }
                }
            }
        }
        func agregar(_ n: String, _ r: (Date, Date)?) { if let r { fechas.append((n, r.0, r.1)) } }
        if palabras.contains("hoy") { agregar("Hoy", rango(.day, 0)) }
        if palabras.contains("ayer") { agregar("Ayer", rango(.day, 1)) }
        if t.contains("semana") { agregar(t.contains("pasada") ? "La semana pasada" : "Esta semana", rango(.weekOfYear, t.contains("pasada") ? 1 : 0)) }
        if t.contains("mes") && !t.contains("diciembre") && palabras.contains("mes") { agregar(t.contains("pasado") ? "El mes pasado" : "Este mes", rango(.month, t.contains("pasado") ? 1 : 0)) }
        if palabras.contains("ano") { agregar(t.contains("pasado") ? "El año pasado" : "Este año", rango(.year, t.contains("pasado") ? 1 : 0)) }
        if fechas.isEmpty, let ano, let d = cal.date(from: DateComponents(year: ano)), let x = cal.dateInterval(of: .year, for: d) {
            fechas.append(("\(ano)", x.start, x.end))
        }

        var r: [Fuente] = []
        let y = cond.isEmpty ? nil : NSCompoundPredicate(andPredicateWithSubpredicates: cond.map(\.1))
        let nombre = cond.map(\.0).joined(separator: " y ")
        if fechas.isEmpty {
            if let y { r.append(Fuente(nombre, .todo, filtro: y)) }
        } else {
            for f in fechas { r.append(Fuente(cond.isEmpty ? f.0 : nombre + ", " + f.0.lowercased(), .fechas(f.1, f.2), filtro: y)) }
        }
        // Álbumes por nombre.
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil).enumerateObjects { c, _, _ in
            let n = c.localizedTitle ?? ""
            if limpiar(n).contains(t) { r.append(Fuente(n, .album(c))) }
        }
        for (s, n, _) in Album.tipos where limpiar(n).hasPrefix(t) && !r.contains(where: { $0.titulo == n }) {
            if let c = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: s, options: nil).firstObject { r.append(Fuente(n, .album(c))) }
        }
        return Array(r.prefix(30))
    }
}
