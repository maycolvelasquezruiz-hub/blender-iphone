import XCTest

/// Maneja la app como una persona en un iPhone simulado y saca fotos.
/// Los datos del juego son los de datos_prueba.py: no llevan nada de Valve.
final class Pantalla: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "su.xash.engine")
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

    func jugar(_ juego: String, _ nombre: String) {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        sleep(4)
        foto("\(nombre)-00-lista")
        let celda = app.cells.containing(.button, identifier: juego).firstMatch
        XCTAssertTrue(celda.exists, "no está \(juego): \(app.buttons.allElementsBoundByIndex.map(\.label))")
        guard celda.exists else { return }
        celda.buttons["play"].firstMatch.tap()
        sleep(20)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(4)
        foto("\(nombre)-01-menu")
        di("medidas: app \(app.frame), fondo \(fondo.frame)")
        modo = 0
        while !toca(0.151, 0.697, "Play CS (modo \(modo))"), modo < 3 { modo += 1 }
        foto("\(nombre)-02-jugar")
        toca(0.148, 0.384, "Play On LAN")
        foto("\(nombre)-03-lan")
        toca(0.148, 0.384, "Create", espera: 4)
        foto("\(nombre)-04-crear")
        toca(0.37, 0.381, "el mapa de la lista")
        foto("\(nombre)-05-mapa")
        toca(0.105, 0.384, "OK", espera: 25)
        foto("\(nombre)-06-partida")
        sleep(12)
        foto("\(nombre)-07-equipo")
        toca(0.346, 0.319, "equipo", espera: 5)
        foto("\(nombre)-08-personaje")
        toca(0.346, 0.319, "personaje", espera: 15)
        foto("\(nombre)-09-dentro")
        toca(0.8405, 0.523, "disparar", dura: 1.5)
        foto("\(nombre)-10-disparo")
        arrastra(0.7, 0.45, a: 0.6, 0.45, "la mirada")
        arrastra(0.2, 0.6, a: 0.2, 0.4, "los pasos")
        foto("\(nombre)-11-movido")
        toca(0.31, 0.208, "menú de bots")
        foto("\(nombre)-12-bots")
        toca(0.1, 0.744, "Open YaPB menu")
        foto("\(nombre)-13-numeros")
        sleep(30)
        foto("\(nombre)-14-despues")
        di("sigue abierta: \(app.state == .runningForeground)")
        XCTAssertEqual(app.state, .runningForeground)
        app.terminate()
    }

    func test1CounterStrike() { jugar("Counter-Strike", "cs") }
    func test2ConditionZero() { jugar("Condition Zero", "cz") }
}
