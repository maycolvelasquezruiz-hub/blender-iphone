import CoreImage.CIFilterBuiltins
import SwiftUI

/// El fondo de las pantallas: tonos fríos y suaves, para que el vidrio tenga algo que mostrar.
struct FondoSuave: View {
    @Environment(\.colorScheme) private var modo

    var body: some View {
        MeshGradient(width: 3, height: 4, points: [
            [0, 0], [0.5, 0], [1, 0],
            [0, 0.26], [0.62, 0.2], [1, 0.36],
            [0, 0.66], [0.36, 0.58], [1, 0.72],
            [0, 1], [0.5, 1], [1, 1],
        ], colors: modo == .dark ? Self.noche : Self.dia)
        .ignoresSafeArea()
    }

    private static func c(_ r: Double, _ v: Double, _ a: Double) -> Color { Color(red: r / 255, green: v / 255, blue: a / 255) }
    private static let noche = [
        c(16, 26, 58), c(36, 44, 104), c(58, 32, 96),
        c(8, 46, 70), c(26, 32, 82), c(44, 22, 74),
        c(6, 24, 42), c(16, 18, 46), c(10, 34, 54),
        c(2, 6, 14), c(8, 8, 22), c(4, 12, 22),
    ]
    private static let dia = [
        c(214, 228, 255), c(226, 220, 255), c(244, 218, 246),
        c(206, 240, 248), c(228, 232, 255), c(236, 222, 252),
        c(232, 246, 252), c(240, 240, 255), c(216, 236, 250),
        c(246, 248, 252), c(244, 244, 252), c(238, 246, 252),
    ]
}

/// Lo mismo que estás viendo, borroso y grande, detrás de todo.
struct FondoDe: View {
    var imagen: UIImage?
    @Environment(\.colorScheme) private var modo

    var body: some View {
        ZStack {
            FondoSuave()
            if let imagen {
                Color.clear
                    .overlay { Image(uiImage: imagen).resizable().interpolation(.high).scaledToFill() }
                    .clipped()
                    .overlay(modo == .dark ? Color.black.opacity(0.42) : Color.white.opacity(0.42))
                    .transition(.opacity)
                    .id(ObjectIdentifier(imagen))
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: imagen.map(ObjectIdentifier.init))
    }
}

extension Imagenes {
    private static let pintor = CIContext(options: [.cacheIntermediates: false])

    /// Una versión chiquita y muy borrosa: al agrandarla queda un degradado con los colores de la foto.
    static func borrosa(_ i: UIImage) -> UIImage? {
        guard let c = i.cgImage else { return nil }
        let escala = 120 / CGFloat(max(c.width, c.height))
        let chica = CIImage(cgImage: c).transformed(by: CGAffineTransform(scaleX: escala, y: escala))
        let difumina = CIFilter.gaussianBlur()
        difumina.inputImage = chica.clampedToExtent()
        difumina.radius = 15
        let color = CIFilter.colorControls()
        color.inputImage = difumina.outputImage
        color.saturation = 1.35
        guard let sale = color.outputImage, let g = pintor.createCGImage(sale, from: chica.extent.integral.insetBy(dx: 1, dy: 1)) else { return nil }
        return UIImage(cgImage: g)
    }

    /// El fondo borroso de una imagen de internet.
    func fondo(_ direccion: String?, cabeceras: [String: String]? = nil) async -> UIImage? {
        guard let i = await traer(direccion, lado: 240, cabeceras: cabeceras) else { return nil }
        return Self.borrosa(i)
    }
}

/// El tamaño más grande que cabe con esa forma (ancho entre alto).
func cabe(_ forma: CGFloat, ancho: CGFloat, alto: CGFloat) -> CGSize {
    let f = forma.isFinite && forma > 0.05 ? forma : 0.75
    let w = min(ancho, alto * f)
    return CGSize(width: w.rounded(), height: (w / f).rounded())
}
