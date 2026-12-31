import AVFoundation
import Photos
import PhotosUI
import SwiftUI
import UIKit

/// Lo que se puede crear con las fotos elegidas.
enum Creacion: String, CaseIterable {
    case collage, gif, pelicula
    var nombre: String { ["collage": "Collage", "gif": "GIF", "pelicula": "Película"][rawValue]! }
    var icono: String { ["collage": "rectangle.3.group.fill", "gif": "film.stack.fill", "pelicula": "movieclapper.fill"][rawValue]! }
}

/// Tres burbujas de vidrio que salen del botón Crear.
final class Burbujas: UIView {
    private let grupo = GrupoVidrio(union: 26)
    private var gotas: [Vidrio] = []
    private let alElegir: (Creacion) -> Void
    private let origen: CGPoint
    private var destinos: [CGPoint] = []
    private static weak var abierta: Burbujas?

    private init(origen: CGPoint, alElegir: @escaping (Creacion) -> Void) {
        self.origen = origen
        self.alElegir = alElegir
        super.init(frame: .zero)
        addSubview(grupo)
        for c in Creacion.allCases {
            let v = Vidrio()
            let i = UIImageView(image: Icono.de(c.icono, 23, .semibold))
            i.tintColor = .label
            i.contentMode = .center
            i.frame = CGRect(x: 0, y: 14, width: 84, height: 30)
            let t = UILabel(frame: CGRect(x: 2, y: 47, width: 80, height: 18))
            t.text = c.nombre
            t.font = .systemFont(ofSize: 12.5, weight: .semibold)
            t.textColor = .label
            t.textAlignment = .center
            v.contentView.addSubview(i)
            v.contentView.addSubview(t)
            v.addGestureRecognizer(Toque { [weak self] in
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                self?.cerrar { alElegir(c) }
            })
            v.isAccessibilityElement = true
            v.accessibilityLabel = c.nombre
            v.accessibilityTraits = .button
            v.accessibilityIdentifier = "crear-\(c.rawValue)"
            grupo.contentView.addSubview(v)
            gotas.append(v)
        }
        accessibilityViewIsModal = false
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Las abre encima de un botón, o las cierra si ya estaban.
    static func alternar(en vista: UIView, desde boton: UIView, alElegir: @escaping (Creacion) -> Void) {
        if let a = abierta { return a.cerrar() }
        let r = boton.convert(boton.bounds, to: vista)
        let b = Burbujas(origen: CGPoint(x: r.midX, y: r.midY), alElegir: alElegir)
        b.frame = vista.bounds
        b.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        vista.addSubview(b)
        abierta = b
        b.abrir()
    }

    static func quitar() { abierta?.cerrar() }
    static var hayAbiertas: Bool { abierta != nil }

    private func abrir() {
        grupo.frame = bounds
        let lado: CGFloat = 84, paso: CGFloat = 96
        let y = origen.y - 104
        let x0 = min(max(origen.x - paso, 12 + lado / 2), bounds.width - 12 - lado / 2 - paso * 2)
        for (i, g) in gotas.enumerated() {
            destinos.append(CGPoint(x: x0 + paso * CGFloat(i), y: y))
            g.bounds = CGRect(x: 0, y: 0, width: lado, height: lado)
            g.center = CGPoint(x: origen.x, y: origen.y - 20)
            g.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
            g.alpha = 0
        }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        for (i, g) in gotas.enumerated() {
            UIView.animate(withDuration: 0.55, delay: Double(i) * 0.035, usingSpringWithDamping: 0.72, initialSpringVelocity: 0.4, options: [.allowUserInteraction]) {
                g.center = self.destinos[i]
                g.transform = .identity
                g.alpha = 1
            }
        }
    }

    func cerrar(_ despues: (() -> Void)? = nil) {
        guard superview != nil, Burbujas.abierta === self else { return }
        Burbujas.abierta = nil
        isUserInteractionEnabled = false
        UIView.animate(withDuration: 0.26, delay: 0, options: [.curveEaseIn], animations: {
            for g in self.gotas {
                g.center = CGPoint(x: self.origen.x, y: self.origen.y - 16)
                g.transform = CGAffineTransform(scaleX: 0.25, y: 0.25)
                g.alpha = 0
            }
        }, completion: { _ in
            self.removeFromSuperview()
            despues?()
        })
    }

    // Tocar afuera las cierra, pero la barra de abajo sigue funcionando.
    override func hitTest(_ p: CGPoint, with e: UIEvent?) -> UIView? {
        for g in gotas where g.alpha > 0.5 && g.frame.insetBy(dx: -4, dy: -4).contains(p) { return g }
        if p.y > origen.y - 40 { return nil }
        return isUserInteractionEnabled ? self : nil
    }
    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) { cerrar() }
}

/// Un toque con su acción.
final class Toque: UITapGestureRecognizer {
    private let hacer: () -> Void
    init(_ hacer: @escaping () -> Void) {
        self.hacer = hacer
        super.init(target: nil, action: nil)
        addTarget(self, action: #selector(tocado))
    }
    @objc private func tocado() { hacer() }
}

/// Abre lo que se va a crear, con las fotos que ya se eligieron o pidiendo las que faltan.
@MainActor
enum Crear {
    /// Avisa con lo nuevo que se guardó.
    static func empezar(_ c: Creacion, con fotos: [PHAsset], desde vc: UIViewController, listo: ((String) -> Void)? = nil) {
        let videos = fotos.filter { $0.mediaType == .video }
        switch c {
        case .gif:
            if let v = videos.first, fotos.count == 1 { return abrir(TallerGif(video: v), desde: vc, listo) }
            let f = fotos.filter { $0.mediaType == .image }
            guard f.count > 1 else { return pedir(c, ya: fotos, tope: 60, solo: .images, desde: vc, listo) }
            abrir(TallerGif(fotos: Array(f.prefix(60))), desde: vc, listo)
        case .collage:
            let f = fotos.filter { $0.mediaType == .image }
            guard f.count > 1 else { return pedir(c, ya: f, tope: 9, solo: .images, desde: vc, listo) }
            if f.count > 9 { Aviso.mostrar("El collage lleva hasta 9 fotos: puse las primeras", icono: "rectangle.3.group.fill", en: vc.view, abajo: 110) }
            abrir(TallerCollage(Array(f.prefix(9))), desde: vc, listo)
        case .pelicula:
            guard fotos.count > 1 || !videos.isEmpty else { return pedir(c, ya: fotos, tope: 80, solo: nil, desde: vc, listo) }
            abrir(TallerPelicula(Array(fotos.prefix(80))), desde: vc, listo)
        }
    }

    static func noSePudo() {
        guard let v = Ventana.arriba?.view else { return }
        Aviso.mostrar("No se pudo guardar. Prueba otra vez", icono: "exclamationmark.triangle.fill", en: v, dura: 2.6)
    }

    private static func abrir(_ v: some View, desde vc: UIViewController, _ listo: ((String) -> Void)?) {
        let h = Creador(rootView: AnyView(v.environment(Musica.uno).tint(.white)))
        h.overrideUserInterfaceStyle = .dark
        h.view.backgroundColor = .black
        h.modalPresentationStyle = .fullScreen
        h.modalTransitionStyle = .crossDissolve
        Creador.listo = { [weak h] id in
            h?.dismiss(animated: true)
            listo?(id)
        }
        Creador.cerrar = { [weak h] in h?.dismiss(animated: true) }
        #if DEBUG
        Recorrido.creador = h
        #endif
        vc.present(h, animated: true)
    }

    private static func pedir(_ c: Creacion, ya: [PHAsset], tope: Int, solo: PHPickerFilter?, desde vc: UIViewController, _ listo: ((String) -> Void)?) {
        var k = PHPickerConfiguration(photoLibrary: .shared())
        k.selectionLimit = tope
        k.filter = solo
        k.selection = .ordered
        k.preselectedAssetIdentifiers = ya.map(\.localIdentifier)
        let p = PHPickerViewController(configuration: k)
        let d = Elegidor { [weak vc] ids in
            guard let vc, !ids.isEmpty else { return }
            let r = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
            var m: [String: PHAsset] = [:]
            r.enumerateObjects { a, _, _ in m[a.localIdentifier] = a }
            let f = ids.compactMap { m[$0] }
            if f.count < 2, c != .gif || f.first?.mediaType == .image { return Aviso.mostrar("Elige al menos dos", icono: "photo.on.rectangle", en: vc.view, abajo: 110) }
            empezar(c, con: f, desde: vc, listo: listo)
        }
        p.delegate = d
        objc_setAssociatedObject(p, &Elegidor.llave, d, .OBJC_ASSOCIATION_RETAIN)
        vc.present(p, animated: true)
    }
}

private final class Elegidor: NSObject, PHPickerViewControllerDelegate {
    static var llave = 0
    private let hacer: ([String]) -> Void
    init(_ hacer: @escaping ([String]) -> Void) { self.hacer = hacer }
    func picker(_ p: PHPickerViewController, didFinishPicking r: [PHPickerResult]) {
        p.dismiss(animated: true) { [hacer] in hacer(r.compactMap(\.assetIdentifier)) }
    }
}

/// La pantalla donde se arma algo nuevo.
final class Creador: UIHostingController<AnyView> {
    static var listo: ((String) -> Void)?
    static var cerrar: (() -> Void)?
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
}

/// La barra de arriba de cada creación.
struct BarraCrear: View {
    var titulo: String
    var guardando: Bool
    var avance: Double?
    var puede = true
    var guardar: () -> Void

    var body: some View {
        ZStack {
            Text(titulo).font(.system(size: 17, weight: .bold))
            HStack {
                Button { Creador.cerrar?() } label: { Text("Cancelar").font(.system(size: 16, weight: .semibold)).padding(.horizontal, 17).frame(height: 44).contentShape(.capsule) }
                    .glassEffect(.regular.interactive(), in: .capsule).accessibilityIdentifier("crearCancelar")
                Spacer()
                Button(action: guardar) {
                    ZStack {
                        Text("Guardar").opacity(guardando ? 0 : 1)
                        if guardando { if let avance { Text("\(Int(avance * 100)) %").monospacedDigit() } else { ProgressView().tint(.black) } }
                    }
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 17).frame(height: 44)
                    .background(.white.opacity(puede ? 1 : 0.45), in: .capsule).contentShape(.capsule)
                }
                .glassEffect(.clear.interactive(), in: .capsule).disabled(guardando || !puede).accessibilityIdentifier("crearGuardar")
                #if DEBUG
                .onReceive(NotificationCenter.default.publisher(for: .init("recorrido-guardar"))) { _ in guardar() }
                #endif
            }
        }
        .buttonStyle(.plain).foregroundStyle(.white).padding(.horizontal, 14).padding(.top, 4)
    }
}

/// Una fila de opciones de vidrio.
struct FilaOpciones<T: Hashable>: View {
    var opciones: [(String, T)]
    var elegida: T
    var elegir: (T) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(opciones, id: \.1) { o in
                    let si = o.1 == elegida
                    Button { withAnimation(.snappy(duration: 0.25)) { elegir(o.1) } } label: {
                        Text(o.0).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(si ? .black : .white).padding(.horizontal, 15).frame(height: 38)
                            .background { if si { Capsule().fill(.white) } }.contentShape(.capsule)
                    }
                    .glassEffect(.regular.interactive(), in: .capsule).accessibilityAddTraits(si ? .isSelected : [])
                }
            }
            .buttonStyle(.plain).padding(.horizontal, 14)
        }
        .scrollClipDisabled()
        .sensoryFeedback(.selection, trigger: elegida)
    }
}

/// Un deslizador en su cápsula, con su nombre.
struct Deslizante: View {
    var texto: String
    var icono: String
    @Binding var valor: Double
    var rango: ClosedRange<Double> = 0...1
    var dice: (Double) -> String = { "\(Int(($0 * 100).rounded()))" }
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icono).font(.system(size: 15, weight: .semibold)).frame(width: 22)
            Text(texto).font(.system(size: 14, weight: .semibold)).fixedSize()
            Slider(value: $valor, in: rango).tint(.white)
            Text(dice(valor)).font(.system(size: 13, weight: .semibold)).monospacedDigit().frame(minWidth: 34, alignment: .trailing)
        }
        .padding(.horizontal, 18).frame(height: 48).glassEffect(.regular, in: .capsule).padding(.horizontal, 14)
    }
}

/// Trae las imágenes de las fotos elegidas a un tamaño.
enum Traer {
    static func foto(_ a: PHAsset, lado: CGFloat) async -> UIImage? {
        let o = PHImageRequestOptions()
        o.deliveryMode = .highQualityFormat
        o.isNetworkAccessAllowed = true
        o.resizeMode = .exact
        o.version = .current
        let k = min(1, lado / CGFloat(max(a.pixelWidth, a.pixelHeight, 1)))
        let t = CGSize(width: max(1, CGFloat(a.pixelWidth) * k), height: max(1, CGFloat(a.pixelHeight) * k))
        return await withCheckedContinuation { c in
            var ya = false
            PHImageManager.default().requestImage(for: a, targetSize: t, contentMode: .aspectFit, options: o) { im, info in
                if ya || (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                ya = true
                c.resume(returning: im)
            }
        }
    }

    static func video(_ a: PHAsset) async -> AVAsset? {
        let o = PHVideoRequestOptions()
        o.isNetworkAccessAllowed = true
        o.deliveryMode = .highQualityFormat
        return await withCheckedContinuation { c in PHImageManager.default().requestAVAsset(forVideo: a, options: o) { v, _, _ in c.resume(returning: v) } }
    }
}
