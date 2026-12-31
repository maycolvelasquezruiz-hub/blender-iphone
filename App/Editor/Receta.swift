import PencilKit
import UIKit

/// Cada cosa que se puede mover en Luz.
enum Perilla: Int, CaseIterable {
    case brillo, contraste, sombras, color, calidez, luces, exposicion, negros, tono, nitidez, detalle, suave, vineta, grano

    var nombre: String {
        ["Brillo", "Contraste", "Sombras", "Color", "Calidez", "Luces", "Exposición", "Negros", "Tono", "Nitidez", "Detalle", "Suave", "Bordes", "Grano"][rawValue]
    }
    var icono: String {
        ["sun.max", "circle.lefthalf.filled", "circle.bottomhalf.filled", "drop", "thermometer.medium", "sun.haze", "plusminus.circle", "circle.fill", "paintpalette",
         "triangle", "aqi.medium", "cloud.fog", "circle.dashed.inset.filled", "circle.grid.3x3.fill"][rawValue]
    }
    /// Las que solo suman no tienen lado negativo.
    var minimo: Float { [.nitidez, .suave, .grano].contains(self) ? 0 : -1 }
}

struct Luz: Equatable {
    var v = [Float](repeating: 0, count: Perilla.allCases.count)
    subscript(_ p: Perilla) -> Float {
        get { v[p.rawValue] }
        set { v[p.rawValue] = newValue }
    }
    var quieta: Bool { v.allSatisfy { $0 == 0 } }
}

/// Qué parte de la foto se queda y cuánto está girada. Todo en puntos de la foto original.
struct Corte: Equatable {
    var centro = CGPoint.zero
    var tam = CGSize.zero
    /// Lo que se inclinó con la regla, en radianes.
    var fino: CGFloat = 0
    /// Cuántos cuartos de vuelta.
    var cuartos = 0
    /// Ancho entre alto, si está fijo.
    var forma: CGFloat?
    /// El tamaño que la persona quiso. Al inclinar se achica, y al enderezar vuelve a este.
    var amplio = CGSize.zero

    var angulo: CGFloat { fino + CGFloat(cuartos) * .pi / 2 }

    init() {}
    init(entera t: CGSize) {
        centro = CGPoint(x: t.width / 2, y: t.height / 2)
        tam = t
        amplio = t
    }

    mutating func inclinar(_ a: CGFloat, en foto: CGSize) {
        fino = a
        if amplio.width > 0 { tam = amplio }
        acomodar(en: foto)
    }

    /// Cuánto ocupa de ancho y alto, ya girado, dentro de la foto.
    private func medio(_ t: CGSize) -> CGSize {
        let c = abs(cos(angulo)), s = abs(sin(angulo))
        return CGSize(width: (t.width * c + t.height * s) / 2, height: (t.width * s + t.height * c) / 2)
    }

    func cabe(en foto: CGSize) -> Bool {
        let m = medio(tam), e: CGFloat = 0.5
        return centro.x >= m.width - e && centro.y >= m.height - e && centro.x <= foto.width - m.width + e && centro.y <= foto.height - m.height + e
    }

    /// Lo achica o lo corre lo justo para que no asome fuera de la foto.
    mutating func acomodar(en foto: CGSize) {
        guard tam.width > 0, tam.height > 0 else { return }
        let m = medio(tam)
        let k = min(1, foto.width / (2 * m.width), foto.height / (2 * m.height))
        if k < 1 { tam = CGSize(width: tam.width * k, height: tam.height * k) }
        let n = medio(tam)
        centro.x = min(max(centro.x, n.width), max(n.width, foto.width - n.width))
        centro.y = min(max(centro.y, n.height), max(n.height, foto.height - n.height))
    }

    func esEntera(_ foto: CGSize) -> Bool {
        fino == 0 && cuartos == 0 && abs(tam.width - foto.width) < 1 && abs(tam.height - foto.height) < 1
    }
}

/// Un texto encima de la foto.
struct Letrero: Equatable {
    enum Estilo: Int, CaseIterable { case solo, borde, fondo, claro }
    var texto = ""
    var letra = 0
    var color = UIColor.white
    var estilo = Estilo.solo
    var lado = NSTextAlignment.center

    static let letras: [(nombre: String, fuente: (CGFloat) -> UIFont)] = [
        ("Clásica", { .systemFont(ofSize: $0, weight: .bold) }),
        ("Redonda", { t in UIFont(descriptor: UIFont.systemFont(ofSize: t, weight: .heavy).fontDescriptor.withDesign(.rounded) ?? .preferredFontDescriptor(withTextStyle: .body), size: t) }),
        ("Libro", { t in UIFont(descriptor: UIFont.systemFont(ofSize: t, weight: .semibold).fontDescriptor.withDesign(.serif) ?? .preferredFontDescriptor(withTextStyle: .body), size: t) }),
        ("Cartel", { UIFont(name: "HelveticaNeue-CondensedBlack", size: $0) ?? .systemFont(ofSize: $0, weight: .black) }),
        ("Plumón", { UIFont(name: "MarkerFelt-Wide", size: $0) ?? .systemFont(ofSize: $0) }),
        ("Elegante", { UIFont(name: "SnellRoundhand-Black", size: $0) ?? .systemFont(ofSize: $0) }),
        ("Tiza", { UIFont(name: "Chalkduster", size: $0) ?? .systemFont(ofSize: $0) }),
        ("Máquina", { UIFont(name: "AmericanTypewriter-Bold", size: $0) ?? .systemFont(ofSize: $0) }),
    ]
    func fuente(_ t: CGFloat) -> UIFont { Letrero.letras[min(max(letra, 0), Letrero.letras.count - 1)].fuente(t) }

    static func == (a: Letrero, b: Letrero) -> Bool { a.texto == b.texto && a.letra == b.letra && a.color == b.color && a.estilo == b.estilo && a.lado == b.lado }
}

/// Algo puesto encima de la foto: un texto, un emoji o un recorte.
struct Adorno: Equatable, Identifiable {
    enum Que: Equatable {
        case texto(Letrero)
        case emoji(String)
        case recorte(UIImage)
    }
    var id = UUID()
    var que: Que
    /// Dónde va, de 0 a 1 en la foto original.
    var centro: CGPoint
    /// Qué parte del ancho de la foto ocupa.
    var ancho: CGFloat
    var giro: CGFloat = 0
}

/// Todo lo que se le hizo a una foto. Es un valor: deshacer es volver a uno anterior.
struct Receta: Equatable {
    var luz = Luz()
    var filtro = 0
    var fuerza: Float = 1
    var espejo = false
    var corte = Corte()
    var dibujo = PKDrawing()
    var adornos: [Adorno] = []
    /// Cuántas veces se borró algo.
    var borrados = 0
    /// En los videos: corte, velocidad y sonido.
    var tiempo = Tiempo()

    func intacta(_ foto: CGSize) -> Bool {
        luz.quieta && filtro == 0 && !espejo && corte.esEntera(foto) && dibujo.strokes.isEmpty && adornos.isEmpty && borrados == 0 && tiempo.intacto
    }
}
