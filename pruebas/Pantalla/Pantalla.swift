import XCTest

/// Maneja la app como una persona en un iPhone simulado y saca fotos.
final class Pantalla: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.moemod.citrus3")
    let fondo = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let inicio = Date()
    var modo = 0   // de qué forma se le dicen a Xcode los puntos de la pantalla acostada: se queda con la primera que sirva

    override func setUp() { continueAfterFailure = true }

    func di(_ t: String) { print(String(format: "PRUEBA %5.1f s: %@", Date().timeIntervalSince(inicio), t)) }

    func foto(_ n: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = n
        a.lifetime = .keepAlways
        add(a)
        di("foto \(n)")
    }

    /// La pantalla en 64 x 64 grises, para saber si algo cambió.
    func huella() -> [UInt8] {
        var px = [UInt8](repeating: 0, count: 64 * 64)
        guard let im = XCUIScreen.main.screenshot().image.cgImage,
              let c = CGContext(data: &px, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return px }
        c.draw(im, in: CGRect(x: 0, y: 0, width: 64, height: 64))
        return px
    }

    func cambio(_ a: [UInt8], _ b: [UInt8]) -> Int { zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) } / a.count }

    /// Un punto de la pantalla acostada; x e y van de 0 a 1.
    func punto(_ x: Double, _ y: Double) -> XCUICoordinate {
        switch modo {
        case 0: return app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        case 1: return fondo.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        case 2: return fondo.coordinate(withNormalizedOffset: CGVector(dx: 1 - y, dy: x))
        default: return fondo.coordinate(withNormalizedOffset: CGVector(dx: y, dy: 1 - x))
        }
    }

    @discardableResult
    func toca(_ x: Double, _ y: Double, _ que: String, dura: Double = 0.15, espera: UInt32 = 3) -> Bool {
        let antes = huella()
        punto(x, y).press(forDuration: dura)
        sleep(espera)
        let c = cambio(antes, huella())
        di("toqué \(que): la pantalla cambió \(c)")
        return c > 2
    }

    func arrastra(_ x: Double, _ y: Double, a x2: Double, _ y2: Double, _ que: String) {
        let antes = huella()
        punto(x, y).press(forDuration: 0.1, thenDragTo: punto(x2, y2))
        sleep(1)
        di("arrastré \(que): la pantalla cambió \(cambio(antes, huella()))")
    }

    /// Abre la app y cierra el aviso en chino que sale primero.
    func abrir(_ n: String, _ s: UInt32) {
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()
        sleep(s)
        foto("\(n)-00-abre")
        toca(0.270, 0.254, "cerrar el aviso")
        foto("\(n)-01-sin-aviso")
    }

    func test1Menu() {
        abrir("menu", 25)
        for (i, p) in [(0.10, 0.45), (0.10, 0.52), (0.10, 0.59), (0.10, 0.66), (0.10, 0.73), (0.10, 0.80), (0.10, 0.87)].enumerated() {
            toca(p.0, p.1, "menú \(p)")
            foto("menu-\(i + 2)")
        }
        app.terminate()
    }

    func test2Partida() {
        abrir("juego", 30)
        for i in 0..<14 {
            sleep(20)
            foto(String(format: "juego-%02d", i + 2))
            if i % 3 == 2 { toca(0.27, 0.254, "por si sigue el aviso") }
        }
        toca(0.9, 0.7, "disparar", dura: 1)
        arrastra(0.6, 0.5, a: 0.75, 0.5, "la mirada")
        arrastra(0.15, 0.75, a: 0.15, 0.55, "los pasos")
        foto("juego-20")
        di("sigue abierta: \(app.state == .runningForeground)")
    }
}
