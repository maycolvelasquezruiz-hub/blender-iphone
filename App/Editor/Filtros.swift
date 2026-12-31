import simd
import UIKit

/// Un filtro: qué le hace a cada color. Está escrito a mano, sin imágenes de nadie.
struct Filtro {
    static let lado = 32
    let nombre: String
    let color: (SIMD3<Float>) -> SIMD3<Float>

    func cubo() -> [Float16] {
        let n = Filtro.lado
        var r = [Float16](repeating: 1, count: n * n * n * 4)
        for b in 0..<n {
            for g in 0..<n {
                for a in 0..<n {
                    let c = simd_clamp(color(SIMD3(Float(a), Float(g), Float(b)) / Float(n - 1)), SIMD3(repeating: 0), SIMD3(repeating: 1))
                    let i = ((b * n + g) * n + a) * 4
                    r[i] = Float16(c.x)
                    r[i + 1] = Float16(c.y)
                    r[i + 2] = Float16(c.z)
                }
            }
        }
        return r
    }

    // MARK: Con qué se arman

    private typealias C = SIMD3<Float>
    private static func luz(_ c: C) -> Float { dot(c, C(0.27, 0.62, 0.11)) }
    /// Más o menos contraste, con los extremos en su sitio.
    private static func curva(_ c: C, _ k: Float) -> C {
        let s = c * c * (C(repeating: 3) - 2 * c)
        return c + (s - c) * k
    }
    private static func saturar(_ c: C, _ k: Float) -> C { C(repeating: luz(c)) + (c - C(repeating: luz(c))) * k }
    /// Sube lo negro y baja lo blanco, como una foto en papel.
    private static func papel(_ c: C, _ negro: Float, _ blanco: Float) -> C { C(repeating: negro) + c * (blanco - negro) }
    /// Un color para las sombras y otro para las luces.
    private static func dos(_ c: C, _ sombra: C, _ luces: C, _ k: Float) -> C {
        let y = min(max(luz(c), 0), 1), s = (1 - y) * (1 - y), l = y * y
        return c + (sombra * s + luces * l) * k
    }
    private static func canal(_ c: C, _ r: Float, _ g: Float, _ b: Float) -> C { C(pow(max(c.x, 0), r), pow(max(c.y, 0), g), pow(max(c.z, 0), b)) }
    private static func grises(_ c: C, _ r: Float, _ g: Float, _ b: Float) -> C { C(repeating: dot(c, C(r, g, b))) }
    private static let nada = C(repeating: 0)

    static let todos: [Filtro] = [
        Filtro(nombre: "Original") { $0 },
        Filtro(nombre: "Nítido") { dos(saturar(curva($0, 0.38), 1.1), C(-0.01, 0, 0.02), C(0.01, 0.01, 0), 1) },
        Filtro(nombre: "Vivo") { dos(saturar(curva($0, 0.3), 1.34), nada, C(0.03, 0.012, -0.02), 1) },
        Filtro(nombre: "Cálido") { dos(saturar(canal(curva($0, 0.18), 0.92, 1, 1.12), 1.05), C(0.015, 0, -0.01), C(0.035, 0.015, -0.045), 1) },
        Filtro(nombre: "Frío") { dos(saturar(canal(curva($0, 0.2), 1.09, 1, 0.92), 0.98), C(-0.01, 0.005, 0.03), C(-0.02, 0.005, 0.03), 1) },
        Filtro(nombre: "Cine") { dos(saturar(curva($0, 0.42), 0.94), C(-0.055, 0.012, 0.055), C(0.065, 0.02, -0.06), 1) },
        Filtro(nombre: "Dorado") { dos(papel(saturar(curva($0, 0.22), 0.96), 0.03, 1), C(0.03, 0.005, -0.02), C(0.07, 0.035, -0.08), 1) },
        Filtro(nombre: "Suave") { dos(papel(saturar(curva($0, -0.28), 0.86), 0.075, 0.985), C(0.01, 0, 0.02), C(0.015, 0.005, 0.01), 1) },
        Filtro(nombre: "Película") { dos(papel(canal(saturar(curva($0, 0.34), 0.88), 0.97, 1, 1.03), 0.05, 0.965), C(-0.02, 0.018, 0.02), C(0.035, 0.015, -0.03), 1) },
        Filtro(nombre: "Retro") { dos(papel(canal(saturar(curva($0, 0.12), 0.8), 0.9, 1.02, 1.12), 0.095, 0.93), C(0.05, -0.01, 0.045), C(0.02, 0.025, -0.055), 1) },
        Filtro(nombre: "Rosa") { dos(papel(saturar(curva($0, -0.05), 0.95), 0.035, 1), C(0.03, -0.01, 0.03), C(0.055, -0.015, 0.03), 1) },
        Filtro(nombre: "Noche") { dos(saturar(canal(curva($0, 0.35), 1.18, 1.1, 0.96), 0.85), C(-0.02, 0, 0.055), C(0.01, 0.01, 0.015), 1) },
        Filtro(nombre: "Selva") { dos(saturar(canal(curva($0, 0.26), 1.03, 0.95, 1.06), 1.12), C(-0.015, 0.02, -0.005), C(0.02, 0.02, -0.03), 1) },
        Filtro(nombre: "Gris") { curva(grises($0, 0.32, 0.56, 0.12), 0.16) },
        Filtro(nombre: "Plata") { papel(curva(grises($0, 0.42, 0.45, 0.13), 0.1), 0.07, 0.97) },
        Filtro(nombre: "Noir") { curva(curva(grises($0, 0.5, 0.42, 0.08), 0.85), 0.35) },
        Filtro(nombre: "Sepia") { papel(curva(grises($0, 0.34, 0.54, 0.12), 0.18), 0.04, 0.97) * SIMD3(1.05, 0.93, 0.76) },
    ]
}
