import AVFoundation
import ImageIO
import Photos
import UIKit

/// Hoja con los datos de la foto o del video.
final class DetallesVC: UITableViewController {
    private let asset: PHAsset
    private var filas: [(icono: String, titulo: String, dato: String)] = []

    init(_ a: PHAsset) {
        asset = a
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Detalles"
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "d")
        tableView.allowsSelection = false
        tableView.accessibilityIdentifier = "detalles"
        armar()
    }

    private func armar() {
        let a = asset
        if let f = a.creationDate { filas.append(("calendar", "Fecha", Fecha.completa(f))) }
        let r = PHAssetResource.assetResources(for: a)
        if let n = r.first(where: { $0.type == .photo || $0.type == .video })?.originalFilename { filas.append(("doc", "Nombre", n)) }
        let mp = Double(a.pixelWidth * a.pixelHeight) / 1_000_000
        var medida = "\(a.pixelWidth) × \(a.pixelHeight)"
        if a.mediaType == .image { medida += String(format: ", %.1f MP", mp) }
        filas.append(("aspectratio", "Medida", medida))
        if a.mediaType == .video { filas.append(("clock", "Duración", Fecha.duracion(a.duration))) }
        if a.location != nil { filas.append(("mappin.and.ellipse", "Ubicación", "Guardada en el archivo")) }
        tableView.reloadData()

        if a.mediaType == .image {
            let o = PHImageRequestOptions()
            o.isNetworkAccessAllowed = true
            Biblioteca.unica.imagenes.requestImageDataAndOrientation(for: a, options: o) { [weak self] d, _, _, _ in
                guard let self, let d else { return }
                self.agregar("internaldrive", "Peso", ByteCountFormatter.string(fromByteCount: Int64(d.count), countStyle: .file))
                guard let s = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] else { return }
                let t = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any], e = p[kCGImagePropertyExifDictionary] as? [CFString: Any]
                if let m = t?[kCGImagePropertyTIFFModel] as? String { self.agregar("camera", "Cámara", m) }
                var x: [String] = []
                if let f = e?[kCGImagePropertyExifFNumber] as? Double { x.append(String(format: "ƒ/%.1f", f)) }
                if let v = e?[kCGImagePropertyExifExposureTime] as? Double, v > 0 { x.append(v < 1 ? "1/\(Int((1 / v).rounded())) s" : String(format: "%.1f s", v)) }
                if let i = (e?[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first { x.append("ISO \(i)") }
                if let l = e?[kCGImagePropertyExifFocalLenIn35mmFilm] as? Int { x.append("\(l) mm") }
                if !x.isEmpty { self.agregar("camera.aperture", "Ajustes", x.joined(separator: "  ")) }
            }
        } else {
            let o = PHVideoRequestOptions()
            o.isNetworkAccessAllowed = true
            Biblioteca.unica.imagenes.requestAVAsset(forVideo: a, options: o) { [weak self] v, _, _ in
                guard let v else { return }
                Task {
                    let pista = try? await v.loadTracks(withMediaType: .video).first
                    let fps = (try? await pista?.load(.nominalFrameRate)) ?? 0
                    var peso: Int64?
                    if let u = (v as? AVURLAsset)?.url { peso = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init) }
                    let kilos = peso
                    await MainActor.run {
                        if fps > 0 { self?.agregar("speedometer", "Cuadros por segundo", String(format: "%.0f", fps)) }
                        if let kilos { self?.agregar("internaldrive", "Peso", ByteCountFormatter.string(fromByteCount: kilos, countStyle: .file)) }
                    }
                }
            }
        }
    }

    private func agregar(_ i: String, _ t: String, _ d: String) {
        filas.append((i, t, d))
        tableView.insertRows(at: [IndexPath(row: filas.count - 1, section: 0)], with: .fade)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { filas.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "d", for: indexPath)
        var x = c.defaultContentConfiguration()
        let f = filas[indexPath.row]
        x.image = Icono.de(f.icono, 17)
        x.imageProperties.reservedLayoutSize = CGSize(width: 30, height: 30)
        x.text = f.titulo
        x.textProperties.font = .systemFont(ofSize: 13)
        x.textProperties.color = .secondaryLabel
        x.secondaryText = f.dato
        x.secondaryTextProperties.font = .systemFont(ofSize: 16.5, weight: .medium)
        x.secondaryTextProperties.color = .label
        x.textToSecondaryTextVerticalPadding = 2
        c.contentConfiguration = x
        return c
    }
}
