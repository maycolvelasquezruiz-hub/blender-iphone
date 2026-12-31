import Photos
import UIKit
import UniformTypeIdentifiers

/// Prepara los archivos originales y abre la hoja de compartir del iPhone.
enum Compartir {
    static var carpeta: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("compartir", isDirectory: true)
    }

    /// Borra lo que quedó de otras veces. Lo de ahora no se toca: puede estar guardándose.
    static func limpiar() {
        let f = FileManager.default
        for d in [carpeta, f.temporaryDirectory.appending(path: "canciones", directoryHint: .isDirectory)] {
            for u in (try? f.contentsOfDirectory(at: d, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
                guard let c = try? u.resourceValues(forKeys: [.creationDateKey]).creationDate, c < Arranque.inicio else { continue }
                try? f.removeItem(at: u)
            }
        }
    }

    /// Un archivo nuevo dentro de la carpeta temporal.
    static func nuevo(_ nombre: String) -> URL {
        let d = carpeta.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent(nombre)
    }

    static func recurso(_ a: PHAsset) -> PHAssetResource? {
        let r = PHAssetResource.assetResources(for: a)
        let orden: [PHAssetResourceType] = a.mediaType == .video ? [.fullSizeVideo, .video] : [.fullSizePhoto, .photo]
        for t in orden {
            if let x = r.first(where: { $0.type == t }) { return x }
        }
        return r.first
    }

    static func fotos(_ fotos: [PHAsset], desde vc: UIViewController, vista: UIView) {
        guard !fotos.isEmpty else { return }
        Aviso.mostrar(fotos.count == 1 ? "Preparando…" : "Preparando \(fotos.count)…", icono: "square.and.arrow.up", en: vc.view, dura: 0)
        let grupo = DispatchGroup()
        var listos = [URL?](repeating: nil, count: fotos.count)
        for (i, f) in fotos.enumerated() {
            guard let r = recurso(f) else { continue }
            var nombre = PHAssetResource.assetResources(for: f).first { $0.type == .photo || $0.type == .video }?.originalFilename ?? r.originalFilename
            // Una foto editada sale como JPG aunque la original fuera HEIC.
            if r.type == .fullSizePhoto || r.type == .fullSizeVideo, let e = UTType(r.uniformTypeIdentifier)?.preferredFilenameExtension {
                nombre = (nombre as NSString).deletingPathExtension + "." + e
            }
            let u = nuevo(nombre)
            let o = PHAssetResourceRequestOptions()
            o.isNetworkAccessAllowed = true
            grupo.enter()
            PHAssetResourceManager.default().writeData(for: r, toFile: u, options: o) { error in
                DispatchQueue.main.async {
                    if error == nil { listos[i] = u }
                    grupo.leave()
                }
            }
        }
        grupo.notify(queue: .main) { [weak vc] in
            Aviso.quitar()
            guard let vc else { return }
            let u = listos.compactMap { $0 }
            guard !u.isEmpty else {
                Aviso.mostrar("No se pudo preparar", icono: "exclamationmark.triangle.fill", en: vc.view)
                return
            }
            hoja(u, desde: vc, vista: vista)
        }
    }

    static func hoja(_ cosas: [Any], desde vc: UIViewController, vista: UIView) {
        let h = UIActivityViewController(activityItems: cosas, applicationActivities: nil)
        h.popoverPresentationController?.sourceView = vista
        h.popoverPresentationController?.sourceRect = vista.bounds
        vc.present(h, animated: true)
    }
}

/// Preguntas cortas.
enum Pregunta {
    static func nombre(_ titulo: String, texto: String, boton: String, en vc: UIViewController, listo: @escaping (String) -> Void) {
        let a = UIAlertController(title: titulo, message: nil, preferredStyle: .alert)
        a.addTextField { c in
            c.text = texto
            c.placeholder = "Nombre del álbum"
            c.autocapitalizationType = .sentences
            c.clearButtonMode = .whileEditing
            c.tintColor = .label
        }
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        let ok = UIAlertAction(title: boton, style: .default) { [weak a] _ in
            let n = (a?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !n.isEmpty { listo(n) }
        }
        a.addAction(ok)
        a.preferredAction = ok
        a.view.tintColor = Tono.relleno
        vc.present(a, animated: true)
    }
}

/// Hoja para elegir a qué álbum van las fotos.
final class ElegirAlbumVC: UITableViewController {
    var fotos: [PHAsset] = []
    private var albumes: [Album] = []
    private let listo: (String) -> Void

    init(listo: @escaping (String) -> Void) {
        self.listo = listo
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Agregar a un álbum"
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "a")
        tableView.rowHeight = 64
        Album.propios { [weak self] a in
            self?.albumes = a.filter { $0.coleccion.canPerform(.addContent) }
            self?.tableView.reloadData()
        }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 1 : albumes.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "a", for: indexPath)
        var x = c.defaultContentConfiguration()
        x.textProperties.font = .systemFont(ofSize: 17, weight: .medium)
        x.imageProperties.maximumSize = CGSize(width: 46, height: 46)
        x.imageProperties.reservedLayoutSize = CGSize(width: 46, height: 46)
        x.imageProperties.cornerRadius = 9
        if indexPath.section == 0 {
            x.text = "Nuevo álbum"
            x.image = Icono.de("plus", 20, .semibold)
        } else {
            let a = albumes[indexPath.row]
            x.text = a.nombre
            x.secondaryText = Cuenta.de(a.cantidad)
            x.image = UIImage(systemName: "photo")
            if let f = a.portada {
                let o = PHImageRequestOptions()
                o.deliveryMode = .opportunistic
                o.isSynchronous = true
                o.resizeMode = .exact
                Biblioteca.unica.imagenes.requestImage(for: f, targetSize: CGSize(width: 138, height: 138), contentMode: .aspectFill, options: o) { im, _ in
                    if let im { x.image = im }
                }
            }
        }
        c.contentConfiguration = x
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            Pregunta.nombre("Nuevo álbum", texto: "", boton: "Crear", en: self) { [weak self] n in
                guard let self else { return }
                Biblioteca.unica.crearAlbum(n, con: self.fotos) { bien in if bien { self.cerrar(n) } }
            }
            return
        }
        let a = albumes[indexPath.row]
        Biblioteca.unica.agregar(fotos, a: a.coleccion) { [weak self] bien in if bien { self?.cerrar(a.nombre) } }
    }

    private func cerrar(_ nombre: String) {
        dismiss(animated: true) { [listo] in listo(nombre) }
    }
}
