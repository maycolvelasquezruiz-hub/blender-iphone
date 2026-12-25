import XCTest

final class Pruebas: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
        app.launchArguments = ["-sin-portapapeles"]
        app.launch()
    }

    func foto(_ n: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = n
        a.lifetime = .keepAlways
        add(a)
    }

    func di(_ t: String) { print("PRUEBA \(t)") }

    func cosa(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func cerrar() {
        let b = app.buttons["cerrar"].firstMatch
        if b.exists { b.tap() }
        _ = b.waitForNonExistence(timeout: 5)
    }

    /// Abre un enlace, mira la vista previa y, si se pide, lo baja. Devuelve si salió bien.
    @discardableResult
    func enlace(_ e: String, _ nombre: String, opcion: String? = nil, bajar: Bool = true, espera: TimeInterval = 60) -> Bool {
        var c = URLComponents(string: "bajador://abrir")!
        c.queryItems = [URLQueryItem(name: "u", value: e)]
        let t = Date()
        app.open(c.url!)
        let boton = app.buttons["bajar"].firstMatch
        let limite = Date().addingTimeInterval(50)
        while Date() < limite, !boton.exists, !cosa("fallo").exists { usleep(200_000) }
        if !boton.exists {
            foto("\(nombre)-fallo")
            di("\(nombre): NO se pudo leer: \(app.staticTexts.allElementsBoundByIndex.prefix(8).map(\.label))")
            cerrar()
            return false
        }
        let leer = Date().timeIntervalSince(t)
        let hayVideo = cosa("video-listo").waitForExistence(timeout: 12)
        sleep(1)
        foto("\(nombre)-1-vista")
        di(String(format: "%@: leído en %.1f s, video en pantalla: %@", nombre, leer, hayVideo ? "sí" : "no"))
        guard bajar else { cerrar(); return true }
        if let opcion {
            let o = app.buttons["opcion-\(opcion)"].firstMatch
            for _ in 0..<4 where !o.isHittable { app.swipeUp() }
            if o.exists { o.tap() } else { di("\(nombre): no está la opción \(opcion)") }
        }
        let b = Date()
        boton.tap()
        usleep(900_000)
        foto("\(nombre)-2-bajando")
        let fin = Date().addingTimeInterval(espera)
        while Date() < fin, !cosa("listo").exists, !cosa("falla-descarga").exists { usleep(200_000) }
        let bien = cosa("listo").exists
        di(String(format: "%@: %@ en %.1f s", nombre, bien ? "GUARDADO" : "NO SE GUARDÓ", Date().timeIntervalSince(b)))
        if !bien { di("   \(app.staticTexts.allElementsBoundByIndex.suffix(8).map(\.label))") }
        foto("\(nombre)-3-listo")
        cerrar()
        return bien
    }

    func pestana(_ n: String) {
        let b = app.tabBars.buttons[n].firstMatch
        if b.waitForExistence(timeout: 5) { b.tap() } else { app.buttons[n].firstMatch.tap() }
        sleep(1)
    }

    func test1Inicio() {
        XCTAssertTrue(app.textFields["campo"].waitForExistence(timeout: 20))
        sleep(5)
        foto("00-inicio")
        app.buttons["ajustes"].firstMatch.tap()
        sleep(4)
        foto("00-ajustes")
        let p = app.buttons["poner-al-dia"].firstMatch
        for _ in 0..<3 where !p.isHittable { app.swipeUp() }
        if p.exists { p.tap() }
        sleep(12)
        foto("00-ajustes-2")
        di("ajustes: \(app.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.contains("yt-dlp") || $0.contains("lo último") || $0.contains("Listo:") })")
        cerrar()
    }

    func test2TikTok() {
        XCTAssertTrue(enlace("https://www.tiktok.com/@ichuyfamilia/video/7722942246592744705", "10-tiktok-video"))
        XCTAssertTrue(enlace("https://www.tiktok.com/@barbrusa_social/photo/7655373207515663639", "11-tiktok-vivas"))
        XCTAssertTrue(enlace("https://www.tiktok.com/@ichuyfamilia/video/7722942246592744705", "12-tiktok-musica", opcion: "musica"))
        pestana("Descargas")
        sleep(1)
        foto("13-descargas")
        let hechas = app.buttons.matching(identifier: "hecha")
        di("en Descargas hay \(hechas.count)")
        for i in 0..<min(3, hechas.count) {
            guard hechas.element(boundBy: i).label.contains("Honestly") || hechas.element(boundBy: i).label.contains("Amamos") else { continue }
            hechas.element(boundBy: i).tap()
            sleep(3)
            di("abierto: viva \(cosa("cosa-viva").exists), video \(cosa("cosa-video").exists), foto \(cosa("cosa-foto").exists)")
            foto("14-visor-\(i)")
            cerrar()
        }
        pestana("Música")
        foto("15-musica")
        let c = app.cells.firstMatch
        if c.exists { c.tap() }
        sleep(2)
        foto("16-musica-suena")
        pestana("Inicio")
        foto("17-inicio-lleno")
    }

    func test3Otras() {
        enlace("https://www.facebook.com/cnn/videos/10155529876156509/", "20-facebook-1080", espera: 120)
        enlace("https://www.facebook.com/joho.press.jp/posts/pfbid02mfFRpVkErLQxQ8cpD2f1hwXEVsFzK8kfNBKdK2Jndnx6AkmMQZuXhovwDgwvoDNil", "21-facebook-fotos")
        enlace("https://www.instagram.com/p/BtOvDOfhvRr/", "22-instagram-carrusel")
        enlace("https://www.instagram.com/p/DYhqaremniv/", "23-instagram-foto")
        enlace("https://twitter.com/captainamerica/status/719944021058060289", "24-x-video")
        enlace("https://twitter.com/i/web/status/1486373748911575046", "25-x-fotos")
        enlace("https://www.pinterest.com/pin/664281013778109217/", "26-pinterest-video")
        enlace("https://www.youtube.com/shorts/BGQWPY4IigY", "27-youtube", espera: 120)
        enlace("https://soundcloud.com/ethmusic/lostin-powers-she-so-heavy", "28-soundcloud", espera: 90)
        pestana("Descargas")
        sleep(1)
        foto("29-descargas")
    }

    func test4Buscar() {
        let c = app.textFields["campo"]
        XCTAssertTrue(c.waitForExistence(timeout: 20))
        c.tap()
        c.typeText("shakira\n")
        sleep(9)
        foto("30-buscar")
    }

    func test5Navegador() {
        XCTAssertTrue(app.buttons["sitio-Pinterest"].firstMatch.waitForExistence(timeout: 20))
        app.buttons["sitio-Pinterest"].firstMatch.tap()
        sleep(12)
        foto("40-navegador")
        app.buttons["bajar-esto"].firstMatch.tap()
        sleep(9)
        foto("41-navegador-bajar")
        cerrar()
        // Una portada sin publicaciones: tiene que dar el consejo, no un error.
        pestana("Inicio")
        app.buttons["sitio-YouTube"].firstMatch.tap()
        sleep(12)
        foto("42-navegador-youtube")
        app.buttons["bajar-esto"].firstMatch.tap()
        sleep(2)
        foto("43-navegador-consejo")
    }

    func test6Compartir() {
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.launch()
        sleep(3)
        safari.open(URL(string: "https://example.com/?v=https://www.pinterest.com/pin/664281013778109217/")!)
        sleep(7)
        foto("50-safari")
        func tocar(_ nombres: [String]) -> Bool {
            for n in nombres where safari.buttons[n].firstMatch.exists {
                safari.buttons[n].firstMatch.tap()
                sleep(2)
                return true
            }
            return false
        }
        if !tocar(["ShareButton", "Compartir", "Share"]) {
            di("Safari: \(safari.buttons.allElementsBoundByIndex.prefix(25).map { "\($0.identifier)|\($0.label)" })")
            _ = tocar(["MoreMenuButton", "More", "Más", "PageFormatMenuButton", "Page Menu"])
            foto("50-safari-menu")
            if !tocar(["ShareButton", "Compartir", "Share", "Compartir…", "Share…"]) {
                di("menú: \(safari.buttons.allElementsBoundByIndex.prefix(40).map { "\($0.identifier)|\($0.label)" })")
            }
        }
        sleep(3)
        foto("51-compartir")
        let b = safari.descendants(matching: .any).matching(NSPredicate(format: "label == 'Bajador'")).firstMatch
        if b.waitForExistence(timeout: 8) {
            b.tap()
            let ok = app.wait(for: .runningForeground, timeout: 15)
            sleep(7)
            di("Compartir abrió la app: \(ok)")
            foto("52-compartido")
        } else { di("Compartir: no encontré Bajador en el menú") }
    }

    /// Copiar un enlace en otra app y abrir Bajador: tiene que salir solo. El enlace se copia desde afuera (recorrer.sh).
    func test8Portapapeles() {
        app.terminate()
        app.launchArguments = []
        app.launch()
        let avisos = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let si = avisos.buttons.matching(NSPredicate(format: "label IN {'Permitir pegar', 'Permitir', 'Allow Paste', 'Allow'}")).firstMatch
        let pregunto = si.waitForExistence(timeout: 12)
        foto("70-al-abrir")
        if pregunto { si.tap() }
        let salio = app.buttons["bajar"].firstMatch.waitForExistence(timeout: 40)
        di("portapapeles: preguntó \(pregunto), abrió solo: \(salio)")
        sleep(3)
        foto("71-copiado")
    }

    func test7Claro() {
        XCUIDevice.shared.appearance = .light
        XCTAssertTrue(app.textFields["campo"].waitForExistence(timeout: 20))
        sleep(4)
        foto("60-inicio-claro")
        enlace("https://www.tiktok.com/@barbrusa_social/photo/7655373207515663639", "61-claro", bajar: false)
        XCUIDevice.shared.appearance = .dark
    }
}
