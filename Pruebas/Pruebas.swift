import XCTest

/// Recorre la app como lo haría una persona: da el permiso, mira fotos, recorta, pone lento un video y guarda.
final class Pruebas: XCTestCase {
    private let app = XCUIApplication()
    private let inicio = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() {
        continueAfterFailure = true
    }

    private func foto(_ n: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = n
        a.lifetime = .keepAlways
        add(a)
    }

    private func decir(_ t: String) { print("PRUEBA: " + t) }

    private func punto(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    /// Toca algo solo si existe; si no, lo anota y sigue.
    @discardableResult
    private func tocar(_ e: XCUIElement, _ que: String, espera: TimeInterval = 6) -> Bool {
        guard e.waitForExistence(timeout: espera) else {
            decir("FALTA: \(que)")
            XCTFail("falta: \(que)")
            return false
        }
        if e.isHittable { e.tap() } else { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        return true
    }

    private func revisar(_ bien: Bool, _ que: String) {
        decir((bien ? "BIEN: " : "MAL: ") + que)
        XCTAssertTrue(bien, que)
    }

    private func que(_ v: XCUIElement, _ comienza: String) -> XCUIElementQuery {
        v.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", comienza))
    }

    /// El video largo de muestra (los pedazos que guarda la prueba duran muy poco).
    private func videoLargo(_ v: XCUIElement) -> XCUIElement {
        let e = v.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Video,' AND label ENDSWITH '0:40'")).firstMatch
        for _ in 0..<8 where !(e.exists && e.isHittable) { v.swipeUp(velocity: .slow) }
        return e
    }

    private func volver() {
        let b = app.buttons["volver"]
        if !b.isHittable { punto(0.5, 0.5).tap(); sleep(1) }
        tocar(b, "volver")
        sleep(2)
    }

    private func cerrarBuscar() {
        for n in ["Cancelar", "Cerrar", "cerrar", "Cancel", "Close"] where app.buttons[n].exists && app.buttons[n].isHittable { app.buttons[n].tap(); break }
        sleep(1)
        let atras = app.navigationBars.buttons.element(boundBy: 0)
        if !app.buttons["elegir"].exists, atras.exists, atras.isHittable { atras.tap() }
        sleep(1)
    }

    /// Abre la app y da permiso si lo pide. Devuelve la cuadrícula.
    @discardableResult
    private func abrir(_ mas: [String] = []) -> XCUIElement {
        app.launchArguments = ["-AppleLanguages", "(es)", "-AppleLocale", "es_PE", "-quieto"] + mas
        addUIInterruptionMonitor(withDescription: "preguntas del iPhone") { a in
            let b = a.buttons.allElementsBoundByIndex
            print("PRUEBA: interrupción: \(a.label) \(b.map(\.label))")
            b.last?.tap()
            return true
        }
        app.launch()
        let lista = app.collectionViews["cuadricula"].firstMatch
        if !lista.waitForExistence(timeout: 12) {
            let alerta = inicio.alerts.firstMatch
            if alerta.waitForExistence(timeout: 15) {
                for b in alerta.buttons.allElementsBoundByIndex where ["full", "total", "completo"].contains(where: { b.label.localizedCaseInsensitiveContains($0) }) {
                    b.tap()
                    break
                }
            }
        }
        revisar(lista.waitForExistence(timeout: 30), "abre en las fotos")
        sleep(2)
        return lista
    }

    /// El iPhone pregunta si la app puede cambiar esa foto: se le dice que sí.
    private func contestar() {
        for a in [inicio, app, XCUIApplication(bundleIdentifier: "com.apple.PhotosUIPrivate.PhotosPicker"), XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")] {
            let p = a.alerts.firstMatch
            guard p.exists else { continue }
            let b = p.buttons.allElementsBoundByIndex
            decir("el iPhone pregunta: \(p.label) \(b.map(\.label))")
            b.last?.tap()
            return
        }
    }

    private func esperar(_ s: TimeInterval, _ si: () -> Bool) -> Bool {
        let fin = Date().addingTimeInterval(s)
        while Date() < fin {
            if si() { return true }
            usleep(200_000)
        }
        return si()
    }

    private func pasar(_ de: XCUICoordinate, _ a: XCUICoordinate, _ v: XCUIGestureVelocity = .default) { de.press(forDuration: 0.05, thenDragTo: a, withVelocity: v, thenHoldForDuration: 0.1) }
    private func en(_ e: XCUIElement, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { e.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    /// El lápiz con una foto: todo con los dedos, como lo haría una persona.
    func testEditor() {
        let lista = abrir()
        guard tocar(que(lista, "Foto,").element(boundBy: 1), "una foto") else { return }
        guard tocar(app.buttons["editar"], "Editar") else { return }
        let guardar = app.descendants(matching: .any)["editorGuardar"].firstMatch, regla = app.descendants(matching: .any)["regla"].firstMatch
        revisar(guardar.waitForExistence(timeout: 20), "abre el editor")
        sleep(1)
        foto("e01 abre")
        let deshacer = app.buttons["deshacer"], rehacer = app.buttons["rehacer"]
        revisar(!deshacer.isEnabled && !guardar.isEnabled, "recién abierto no hay nada que guardar")

        // Luz
        pasar(en(regla, 0.5, 0.5), en(regla, 0.78, 0.5), .slow)
        usleep(600_000)
        let v = Int(regla.value as? String ?? "") ?? 0
        revisar(v > 20, "la regla sube el brillo con el dedo (\(v))")
        revisar(deshacer.isEnabled && guardar.isEnabled, "ya se puede deshacer y guardar")
        foto("e02 brillo")
        en(regla, 0.5, 0.5).doubleTap()
        usleep(500_000)
        revisar((regla.value as? String) == "0", "dos toques la vuelven a cero")
        deshacer.tap()
        usleep(400_000)
        revisar(regla.value as? String == "\(v)", "deshacer devuelve el brillo")
        tocar(app.buttons["luz-Contraste"], "Contraste")
        pasar(en(regla, 0.5, 0.5), en(regla, 0.3, 0.5), .slow)
        usleep(400_000)
        revisar((Int(regla.value as? String ?? "") ?? 0) < -10, "el contraste baja")
        tocar(app.buttons["luz-Auto"], "Auto")
        sleep(1)
        foto("e03 auto")
        let comparar = app.descendants(matching: .any)["comparar"].firstMatch
        if comparar.waitForExistence(timeout: 3) { comparar.press(forDuration: 1.0) } else { revisar(false, "está el botón de comparar") }

        // Filtros
        tocar(app.buttons["modo-Filtros"], "Filtros")
        tocar(app.buttons["filtro-2"], "filtro 2")
        sleep(1)
        pasar(en(regla, 0.9, 0.5), en(regla, 0.5, 0.5), .slow)
        usleep(400_000)
        foto("e04 filtro")

        // Girar: manija, inclinar, cuarto de vuelta y pellizco
        tocar(app.buttons["modo-Girar"], "Girar")
        sleep(1)
        let marco = app.descendants(matching: .any)["marcoCorte"].firstMatch
        revisar(marco.waitForExistence(timeout: 4), "sale el marco para recortar")
        let antes = marco.frame
        pasar(en(marco, 1, 1), en(marco, 0.8, 0.75), .slow)
        sleep(2)
        foto("e05 recorte")
        revisar(marco.frame.width > 40 && marco.frame != antes, "el marco cambia al jalar la esquina")
        pasar(en(regla, 0.5, 0.5), en(regla, 0.62, 0.5), .slow)
        usleep(500_000)
        tocar(app.buttons["cuarto"], "cuarto de vuelta")
        sleep(1)
        marco.pinch(withScale: 1.6, velocity: 1)
        sleep(1)
        foto("e06 girado")
        tocar(app.buttons["1:1"], "forma 1:1")
        sleep(1)
        revisar(abs(marco.frame.width - marco.frame.height) < 3, "queda cuadrado")

        // Texto
        tocar(app.buttons["modo-Texto"], "Texto")
        if tocar(app.buttons["agregarTexto"], "Agregar texto") {
            let campo = app.descendants(matching: .any)["campoTexto"].firstMatch
            if campo.waitForExistence(timeout: 5) {
                campo.typeText("Hola Paita")
                sleep(1)
                foto("e07 escribiendo")
                tocar(app.buttons["textoListo"], "Listo")
            } else { revisar(false, "sale para escribir") }
        }
        sleep(1)
        let adorno = app.descendants(matching: .any)["adorno"].firstMatch
        revisar(adorno.waitForExistence(timeout: 4), "el texto queda en la foto")
        if adorno.exists {
            let c0 = adorno.frame
            pasar(en(adorno, 0.5, 0.5), en(adorno, 0.5, 2.2), .slow)
            sleep(1)
            revisar(adorno.frame.midY > c0.midY + 20, "el texto se mueve con el dedo")
            adorno.pinch(withScale: 1.5, velocity: 1)
            sleep(1)
            revisar(adorno.frame.width > c0.width * 1.15, "el texto crece con dos dedos")
            adorno.rotate(0.5, withVelocity: 1)
            sleep(1)
            foto("e08 texto movido")
        }

        // Sticker y dibujo
        tocar(app.buttons["modo-Sticker"], "Sticker")
        tocar(app.buttons.matching(identifier: "emoji").firstMatch, "un emoji")
        sleep(1)
        foto("e09 sticker")
        tocar(app.buttons["modo-Dibujar"], "Dibujar")
        sleep(1)
        pasar(punto(0.3, 0.4), punto(0.7, 0.5), .slow)
        pasar(punto(0.7, 0.5), punto(0.35, 0.55), .slow)
        sleep(1)
        foto("e10 dibujo")

        // Borrar algo
        tocar(app.buttons["modo-Borrar"], "Borrar")
        sleep(1)
        pasar(punto(0.42, 0.45), punto(0.56, 0.47), .slow)
        sleep(1)
        foto("e11 marcado")
        let borrar = app.buttons["borrarMarcado"]
        if tocar(borrar, "Borrar lo marcado") {
            revisar(esperar(60) { !self.app.staticTexts["Borrando…"].exists && self.app.buttons["modo-Luz"].isEnabled }, "termina de borrar")
            sleep(1)
            foto("e12 borrado")
        }
        for _ in 0..<3 { deshacer.tap(); usleep(500_000) }
        for _ in 0..<3 { rehacer.tap(); usleep(500_000) }
        sleep(1)
        foto("e13 deshacer y rehacer")

        // Guardar una copia
        guardar.tap()
        if app.buttons["Guardar una copia"].waitForExistence(timeout: 3) { foto("e14 guardar"); app.buttons["Guardar una copia"].tap() }
        let a = leerAviso(40, ["guardada", "No se pudo"])
        revisar(a.contains("Copia guardada"), "guarda la copia (\(a))")
        sleep(3)
        foto("e15 guardada")
        revisar(app.buttons["volver"].exists, "vuelve a la foto")

        // Reemplazar y volver a la original
        if tocar(app.buttons["editar"], "Editar otra vez"), guardar.waitForExistence(timeout: 20) {
            sleep(1)
            tocar(app.buttons["luz-Auto"], "Auto")
            sleep(1)
            guardar.tap()
            if tocar(app.buttons["Reemplazar la original"], "Reemplazar la original") {
                sleep(6)
                foto("e15b pregunta")
                contestar()
                revisar(esperar(40) { !guardar.exists }, "reemplaza la original")
                sleep(3)
                foto("e16 reemplazada")
                tocar(app.buttons["masVisor"], "Más opciones")
                if tocar(app.buttons["Volver a la original"], "Volver a la original") {
                    sleep(3)
                    foto("e17 pregunta")
                    contestar()
                    sleep(4)
                    tocar(app.buttons["masVisor"], "Más opciones")
                    sleep(1)
                    revisar(!app.buttons["Volver a la original"].exists, "vuelve a la original")
                    foto("e18 original")
                    punto(0.5, 0.6).tap()
                }
            }
        }
        sleep(2)
        volver()
        revisar(app.state == .runningForeground, "sigue abierta al final")
    }

    /// El lápiz con un video.
    func testEditorVideo() {
        let lista = abrir()
        guard tocar(que(lista, "Video,").firstMatch, "un video"), tocar(app.buttons["editar"], "Editar") else { return }
        let guardar = app.descendants(matching: .any)["editorGuardar"].firstMatch
        revisar(guardar.waitForExistence(timeout: 25), "abre el editor de videos")
        sleep(2)
        foto("v01 abre")
        let ini = app.descendants(matching: .any)["manijaInicio"].firstMatch, fin = app.descendants(matching: .any)["manijaFin"].firstMatch
        revisar(ini.waitForExistence(timeout: 5) && fin.exists, "están las manijas para cortar")
        let x0 = ini.frame.midX, x1 = fin.frame.midX
        decir("manijas: \(ini.frame) \(fin.frame)")
        pasar(en(ini, 0.5, 0.5), ini.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 70, dy: 0)), .slow)
        sleep(1)
        pasar(en(fin, 0.5, 0.5), fin.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -110, dy: 0)), .slow)
        sleep(1)
        decir("manijas: \(ini.frame) \(fin.frame)")
        revisar(ini.frame.midX > x0 + 40 && fin.frame.midX < x1 - 60, "las manijas cortan el video")
        foto("v02 cortado")
        tocar(app.buttons["2×"], "velocidad 2×")
        sleep(1)
        tocar(app.buttons["jugarEditor"], "pausa")
        sleep(1)
        tocar(app.buttons["jugarEditor"], "seguir")
        tocar(app.buttons["modo-Sonido"], "Sonido")
        if tocar(app.buttons["elegirMusica"], "elegir música") {
            let c = app.buttons.matching(identifier: "cancionVideo").firstMatch
            if c.waitForExistence(timeout: 5) { sleep(1); foto("v03 canciones"); c.tap(); sleep(3) } else { app.swipeDown(velocity: .fast) }
            foto("v04 sonido")
        }
        tocar(app.buttons["modo-Filtros"], "Filtros")
        tocar(app.buttons["filtro-3"], "filtro 3")
        sleep(1)
        foto("v05 filtro")
        tocar(app.buttons["modo-Cortar"], "Cortar")
        sleep(1)
        guardar.tap()
        if app.buttons["Guardar una copia"].waitForExistence(timeout: 3) { app.buttons["Guardar una copia"].tap() }
        let a = leerAviso(150, ["guardada", "guardado", "No se pudo"])
        revisar(a.contains("Copia guardada"), "guarda la copia del video (\(a))")
        sleep(3)
        foto("v06 guardado")
        volver()
        revisar(app.state == .runningForeground, "sigue abierta al final")
    }

    /// Las estrellas: collage, GIF y película con fotos elegidas a dedo.
    func testCrear() {
        let lista = abrir()
        let fotos = que(lista, "Foto,")
        for (n, c) in ["collage", "gif", "pelicula"].enumerated() {
            guard tocar(app.buttons["elegir"], "Elegir varias") else { return }
            sleep(1)
            for i in [0, 1, 3, 4].prefix(n == 0 ? 3 : 4) { tocar(fotos.element(boundBy: i), "foto \(i)") }
            tocar(app.buttons["crearElegidas"], "Crear")
            let b = app.descendants(matching: .any)["crear-\(c)"].firstMatch
            revisar(b.waitForExistence(timeout: 4), "salen las burbujas")
            sleep(1)
            foto("k\(n)1 burbujas")
            b.tap()
            let guardar = app.buttons["crearGuardar"]
            revisar(guardar.waitForExistence(timeout: 10), "abre \(c)")
            sleep(4)
            foto("k\(n)2 \(c)")
            if c == "collage" {
                let l = app.descendants(matching: .any)["lienzoCollage"].firstMatch
                l.pinch(withScale: 1.5, velocity: 1)
                sleep(1)
                en(l, 0.5, 0.25).press(forDuration: 0.8, thenDragTo: en(l, 0.25, 0.8), withVelocity: .slow, thenHoldForDuration: 0.4)
                sleep(1)
                foto("k\(n)3 cambiadas")
                tocar(app.buttons.matching(identifier: "plantilla").element(boundBy: 2), "otra plantilla")
                sleep(1)
                for m in ["Bordes", "Fondo"] where app.buttons[m].exists { app.buttons[m].tap(); sleep(1); foto("k\(n)4 \(m)") }
            }
            if c == "pelicula" {
                for m in ["Pasos", "Tiempo", "Forma", "Música"] { tocar(app.buttons["pelicula-\(m)"], m); sleep(1); foto("k\(n)4 \(m)") }
                if tocar(app.buttons["musicaPelicula"], "canción de la película") {
                    let s = app.buttons.matching(identifier: "cancionVideo").firstMatch
                    if s.waitForExistence(timeout: 5) { s.tap(); sleep(2) } else { app.swipeDown(velocity: .fast) }
                }
            }
            guardar.tap()
            revisar(esperar(180) { !guardar.exists }, "guarda \(c)")
            sleep(4)
            foto("k\(n)5 guardado")
            if app.buttons["volver"].exists { volver() }
            if app.buttons["cancelar"].exists { app.buttons["cancelar"].tap() }
            sleep(2)
        }
        revisar(app.state == .runningForeground, "sigue abierta al final")
    }

    /// Bajar algo desde su botón, y que aparezca en las fotos.
    func testBajar() {
        let lista = abrir()
        foto("b01 abre en fotos")
        let cuantas = que(lista, "Foto,").count + que(lista, "Video,").count
        tocar(app.tabBars.buttons["Bajar"], "Bajar")
        let campo = app.descendants(matching: .any)["campo"].firstMatch
        guard tocar(campo, "dónde pegar el enlace") else { return }
        campo.typeText("https://www.instagram.com/p/DYhqaremniv/\n")
        let bajar = app.buttons["bajar"]
        revisar(bajar.waitForExistence(timeout: 60), "muestra lo que se va a bajar")
        sleep(2)
        foto("b02 vista previa")
        if bajar.exists {
            bajar.tap()
            revisar(app.descendants(matching: .any)["listo"].firstMatch.waitForExistence(timeout: 90), "termina de bajar")
            sleep(1)
            foto("b03 guardado")
            tocar(app.buttons["cerrar"].firstMatch, "cerrar")
        }
        sleep(1)
        tocar(app.buttons["navegador"], "Navegador")
        sleep(2)
        foto("b04 navegador")
        tocar(app.buttons["cerrar-navegador"], "cerrar el navegador")
        sleep(1)
        tocar(app.tabBars.buttons["Fotos"], "Fotos")
        sleep(2)
        foto("b05 en fotos")
        revisar(que(lista, "Foto,").count + que(lista, "Video,").count >= cuantas, "la foto nueva está en la galería")
        tocar(app.tabBars.buttons["Música"], "Música")
        if tocar(app.descendants(matching: .any).matching(identifier: "cancion").firstMatch, "una canción") {
            sleep(3)
            foto("b06 musica")
            tocar(app.descendants(matching: .any)["mini"].firstMatch, "lo que suena")
            sleep(2)
            foto("b07 sonando")
            app.swipeDown(velocity: .fast)
            sleep(2)
        }
        // Al volver a abrir, siempre empieza en las fotos.
        app.terminate()
        abrir()
        revisar(app.buttons["elegir"].exists && app.collectionViews["cuadricula"].firstMatch.isHittable, "al volver a abrir empieza en las fotos")
        foto("b08 abre otra vez en fotos")
    }

    /// Desde otra app: Compartir › Bajar abre la vista previa.
    func testCompartir() {
        abrir()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.launch()
        sleep(3)
        safari.open(URL(string: "https://example.com/?v=https://www.pinterest.com/pin/664281013778109217/")!)
        sleep(7)
        foto("s01 safari")
        func apretar(_ nombres: [String]) -> Bool {
            for n in nombres where safari.buttons[n].firstMatch.exists {
                safari.buttons[n].firstMatch.tap()
                sleep(2)
                return true
            }
            return false
        }
        // Recién abierta la página, Safari anuncia cosas en su barra («Traducción disponible») y no hace caso al primer toque.
        for vez in 0..<4 where !apretar(["ShareButton", "Compartir", "Share"]) {
            _ = apretar(["MoreMenuButton", "More", "Más", "PageFormatMenuButton", "Page Menu"])
            foto("s02 menu \(vez)")
            if apretar(["ShareButton", "Compartir", "Share", "Compartir…", "Share…"]) { break }
            decir("Safari: \(safari.buttons.allElementsBoundByIndex.prefix(40).map { "\($0.identifier)|\($0.label)" })")
            sleep(4)
        }
        sleep(3)
        foto("s03 compartir")
        let b = safari.descendants(matching: .any).matching(NSPredicate(format: "label IN {'Bajar', 'Galería'}")).firstMatch
        if tocar(b, "Bajar, en el menú de compartir", espera: 10) {
            revisar(app.wait(for: .runningForeground, timeout: 20), "compartir abre la app")
            revisar(app.buttons["bajar"].firstMatch.waitForExistence(timeout: 60) || app.buttons["cerrar"].firstMatch.exists, "sale la vista previa del enlace")
            foto("s04 vista previa")
        }
    }

    /// Cuánto demora en abrir y qué tan parejo se desliza.
    func testRapidez() {
        abrir()
        app.terminate()
        let o = XCTMeasureOptions()
        o.iterationCount = 5
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: o) { app.launch() }
        let lista = app.collectionViews["cuadricula"].firstMatch
        o.iterationCount = 3
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: o) {
            lista.swipeUp(velocity: .fast)
            lista.swipeUp(velocity: .fast)
            lista.swipeDown(velocity: .fast)
        }
    }

    func testRecorrido() {
        app.launchArguments = ["-AppleLanguages", "(es)", "-AppleLocale", "es_PE", "-quieto"]
        app.launch()

        // 1. Permiso
        let alerta = inicio.alerts.firstMatch
        let hubo = alerta.waitForExistence(timeout: 25)
        revisar(hubo, "pide permiso al abrir")
        sleep(1)
        foto("01 permiso")
        for b in alerta.buttons.allElementsBoundByIndex where ["full", "total", "completo"].contains(where: { b.label.localizedCaseInsensitiveContains($0) }) {
            b.tap()
            break
        }

        // 2. Cuadrícula
        let lista = app.collectionViews["cuadricula"]
        revisar(lista.waitForExistence(timeout: 25), "aparece la cuadrícula")
        let fotos = que(lista, "Foto,"), videos = que(lista, "Video,")
        revisar(fotos.firstMatch.waitForExistence(timeout: 20), "hay fotos")
        sleep(2)
        foto("02 fotos")

        // 3. Foto: recortar arrastrando, copiar, guardar, cerrar
        if tocar(fotos.firstMatch, "primera foto") {
            revisar(app.buttons["volver"].waitForExistence(timeout: 10), "abre la foto")
            sleep(3)
            foto("03 foto")
            punto(0.42, 0.55).press(forDuration: 1.2, thenDragTo: punto(0.6, 0.8), withVelocity: .slow, thenHoldForDuration: 1.0)
            let copiar = app.buttons["opcionCopiar"]
            revisar(copiar.waitForExistence(timeout: 8), "salen las opciones del recorte")
            sleep(1)
            foto("04 recorte")
            tocar(copiar, "Copiar")
            let aviso = app.staticTexts["avisoTexto"]
            revisar(aviso.waitForExistence(timeout: 6), "avisa al copiar")
            foto("05 copiado")
            sleep(2)
            tocar(app.buttons["opcionGuardar"], "Guardar")
            sleep(3)
            foto("06 recorte guardado")
            punto(0.5, 0.12).tap()
            sleep(1)
            revisar(!app.buttons["opcionCopiar"].exists || !app.buttons["opcionCopiar"].isHittable, "tocar afuera cierra el recorte")
            foto("07 cerrado")

            // 4. Pasar de foto y zoom
            app.swipeLeft()
            sleep(1)
            foto("08 siguiente")
            punto(0.5, 0.5).doubleTap()
            sleep(1)
            foto("09 zoom")
            punto(0.5, 0.5).doubleTap()
            sleep(1)
            volver()
            foto("10 de vuelta")
        }

        // 5. Video lento y guardar el pedazo
        if tocar(videoLargo(lista), "el video largo") {
            revisar(app.buttons["jugar"].waitForExistence(timeout: 12), "abre el video")
            sleep(3)
            foto("11 video")
            punto(0.5, 0.52).press(forDuration: 1.5, thenDragTo: punto(0.5, 0.36), withVelocity: .slow, thenHoldForDuration: 0.4)
            // En pausa el botón de guardar se queda a la vista.
            punto(0.5, 0.52).tap()
            let guardar = app.buttons["guardarLento"]
            revisar(guardar.waitForExistence(timeout: 8), "ofrece guardar el pedazo lento")
            foto("12 pausa en lento")
            if tocar(guardar, "Guardar pedazo lento") {
                let fin = Date().addingTimeInterval(480)
                var r = ""
                while Date() < fin {
                    let t = app.staticTexts["avisoTexto"]
                    if t.exists { r = t.label; break }
                    usleep(300_000)
                }
                revisar(r.contains("Guardado"), "guarda el pedazo lento (\(r))")
                foto("13 pedazo guardado")
            }
            // Después de guardar sigue en lento, y se puede volver a reproducir.
            sleep(2)
            punto(0.5, 0.52).tap()
            sleep(3)
            let lento = app.descendants(matching: .any)["lento"].firstMatch
            revisar(app.buttons["jugar"].label == "Pausar" && lento.exists && lento.label.contains("fijo"), "después de guardar sigue en lento")
            // 6. Recortar del video en pausa
            if app.buttons["jugar"].label == "Pausar" { app.buttons["jugar"].tap() }
            punto(0.45, 0.5).press(forDuration: 1.3)
            revisar(app.buttons["opcionCopiar"].waitForExistence(timeout: 8), "recorta en el video en pausa")
            sleep(1)
            foto("14 recorte de video")
            punto(0.5, 0.1).tap()
            sleep(1)
            volver()
        }

        // 7. Elegir varias y crear un álbum
        if tocar(app.buttons["elegir"], "Elegir varias") {
            sleep(1)
            for i in [1, 2, 4] { tocar(fotos.element(boundBy: i), "foto \(i)") }
            sleep(1)
            foto("15 elegir")
            tocar(app.buttons["albumElegidas"], "Álbum")
            sleep(1)
            foto("16 agregar a album")
            tocar(app.tables.cells.firstMatch, "Nuevo álbum")
            let campo = app.alerts.textFields.firstMatch
            if campo.waitForExistence(timeout: 5) {
                campo.typeText("Viaje")
                tocar(app.alerts.buttons["Crear"], "Crear")
            }
            sleep(3)
            foto("17 album creado")
        }

        // 8. Las otras pestañas
        for (i, t) in ["Álbumes", "Música", "Menú", "Bajar"].enumerated() {
            tocar(app.tabBars.buttons[t], t)
            sleep(3)
            foto("\(18 + i) \(t)")
        }
        tocar(app.tabBars.buttons["Menú"], "Menú")
        sleep(1)
        if tocar(que(app.collectionViews["menu"], "Colecciones").firstMatch, "Colecciones") {
            revisar(app.collectionViews["colecciones"].waitForExistence(timeout: 6), "abre las colecciones")
            sleep(2)
            foto("22 colecciones")
        }
        tocar(app.tabBars.buttons["Álbumes"], "Álbumes")
        sleep(1)
        if tocar(que(app.collectionViews["albumes"], "Viaje,").firstMatch, "álbum nuevo") {
            sleep(2)
            foto("21 dentro del album")
        }
        tocar(app.tabBars.buttons["Fotos"], "Fotos")
        if tocar(app.buttons["buscarFotos"], "Buscar") {
            sleep(2)
            foto("22 buscar")
            let caja = app.searchFields.firstMatch
            if tocar(caja, "caja de buscar") {
                caja.typeText("videos\n")
                sleep(2)
                foto("23 buscar videos")
                revisar(app.collectionViews["buscar"].cells.count > 0, "encuentra los videos")
            }
            cerrarBuscar()
        }

        // 9. Tamaño de la cuadrícula y recorrido largo
        tocar(app.tabBars.buttons["Fotos"], "Fotos")
        sleep(1)
        lista.cells.element(boundBy: 0).pinch(withScale: 0.4, velocity: -2)
        sleep(1)
        foto("24 por mes")
        lista.cells.element(boundBy: 0).pinch(withScale: 2.4, velocity: 2)
        sleep(1)
        foto("25 mas grandes")
        lista.swipeUp(velocity: .fast)
        foto("26 bajando")
        sleep(1)
        revisar(app.state == .runningForeground, "sigue abierta al final")
    }

    /// Segundo por el que va el video, según el botón del centro.
    private func segundo() -> Int {
        let v = app.buttons["jugar"].value as? String ?? ""
        let p = v.prefix { $0 != " " }.split(separator: ":").compactMap { Int($0) }
        return p.reduce(0) { $0 * 60 + $1 }
    }

    /// Espera el aviso que diga alguna de esas palabras.
    private func leerAviso(_ espera: TimeInterval, _ palabras: [String]) -> String {
        let t = app.staticTexts.matching(identifier: "avisoTexto").firstMatch, fin = Date().addingTimeInterval(espera)
        var ultimo = ""
        while Date() < fin {
            if t.exists {
                ultimo = t.label
                if palabras.contains(where: { ultimo.contains($0) }) { return ultimo }
            }
            usleep(150_000)
        }
        return ultimo
    }

    /// Lo que cambió desde la última vez: los botones del video en su lugar, la captura, el candado del video lento, girar y los colores.
    func testCorto() {
        app.launchArguments = ["-AppleLanguages", "(es)", "-AppleLocale", "es_PE", "-quieto"]
        app.launch()
        let alerta = inicio.alerts.firstMatch
        if alerta.waitForExistence(timeout: 25) {
            for b in alerta.buttons.allElementsBoundByIndex where ["full", "total", "completo"].contains(where: { b.label.localizedCaseInsensitiveContains($0) }) {
                b.tap()
                break
            }
        }
        let lista = app.collectionViews["cuadricula"].firstMatch
        let fotos = que(lista, "Foto,"), videos = que(lista, "Video,")
        revisar(videos.firstMatch.waitForExistence(timeout: 30), "hay videos")
        sleep(2)
        foto("c01 fotos")

        if tocar(videoLargo(lista), "el video largo") {
            // 1. Cada botón en su lugar
            let jugar = app.buttons["jugar"], capturar = app.buttons["capturar"], sonido = app.buttons["sonido"]
            revisar(jugar.waitForExistence(timeout: 12), "abre el video")
            sleep(1)
            foto("c02 video")
            let w = app.frame.width, h = app.frame.height
            for (e, n) in [(app.buttons["girar"], "girar"), (app.buttons["masVisor"], "más opciones"), (capturar, "captura"), (sonido, "sonido")] { revisar(e.exists && e.isHittable, "está el botón de \(n)") }
            revisar(app.descendants(matching: .any)["tele"].firstMatch.exists, "está el botón de la tele")
            revisar(capturar.frame.midX < w * 0.2 && sonido.frame.midX > w * 0.8 && abs(jugar.frame.midX - w / 2) < 3, "captura a la izquierda, tiempo al centro, sonido a la derecha")
            revisar(abs(capturar.frame.midY - sonido.frame.midY) < 2 && capturar.frame.midY > h * 0.75, "los tres en la misma línea, abajo")
            revisar(app.buttons["girar"].frame.midX > w * 0.7 && app.buttons["girar"].frame.midY < h * 0.15, "la cápsula va arriba a la derecha")

            // 2. Lento con candado: mantener, subir el dedo y soltar
            punto(0.5, 0.52).press(forDuration: 1.5, thenDragTo: punto(0.5, 0.36), withVelocity: .slow, thenHoldForDuration: 0.4)
            usleep(700_000)
            let lento = app.descendants(matching: .any)["lento"].firstMatch
            revisar(lento.exists && lento.label.contains("fijo"), "el candado deja el video en lento")
            foto("c03 candado puesto")

            // 3. Pausar y seguir sin salir de lento
            punto(0.5, 0.52).tap()
            sleep(1)
            revisar(jugar.label == "Reproducir", "tocar el video lo pausa (iba por el segundo \(segundo()))")
            revisar(lento.exists && lento.label.contains("fijo"), "en pausa sigue en lento")
            let a = segundo()
            foto("c04 pausa en lento")
            sleep(2)
            revisar(segundo() == a, "en pausa no avanza")

            // 4. Captura en pausa
            tocar(capturar, "Captura")
            let aviso = leerAviso(15, ["guardada", "No se pudo"])
            revisar(aviso.contains("Captura guardada") && aviso.contains("720 × 1280"), "guarda la captura completa (\(aviso))")
            foto("c05 captura")
            sleep(3)

            punto(0.5, 0.4).tap()
            sleep(6)
            let b = segundo()
            revisar(jugar.label == "Pausar", "tocar otra vez lo sigue")
            revisar(b - a >= 1 && b - a <= 3, "sigue en lento: en 6 s avanzó \(b - a) s")
            revisar(lento.exists && lento.label.contains("fijo"), "todavía en lento")
            foto("c06 siguio en lento")

            // 5. Adelantar en lento
            let cinta = app.descendants(matching: .any)["tiraVideo"].firstMatch
            if cinta.waitForExistence(timeout: 3) {
                cinta.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).press(forDuration: 0.4, thenDragTo: cinta.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.3)
                sleep(1)
                foto("c07 adelantado")
                revisar(lento.exists && lento.label.contains("fijo"), "al adelantar sigue en lento")
            } else {
                revisar(false, "está la tira del video")
            }

            // 6. Salir de lento
            lento.tap()
            sleep(1)
            revisar(!lento.exists || !lento.isHittable, "tocar la cápsula blanca sale de lento")
            let g = app.buttons["guardarLento"]
            revisar(g.waitForExistence(timeout: 3), "ofrece guardar el pedazo lento")
            if g.exists { decir("lento: \(g.value as? String ?? "sin dato")") }
            foto("c08 normal otra vez")

            // 7. Girar y volver
            if jugar.label == "Pausar" { jugar.tap() }
            tocar(app.buttons["girar"], "Girar")
            sleep(2)
            revisar(app.frame.width > app.frame.height, "gira la pantalla")
            foto("c09 girado")
            // En lento con la pantalla girada: el candado sale a un lado
            cinta.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).press(forDuration: 0.2)
            jugar.tap()
            punto(0.5, 0.45).press(forDuration: 1.5, thenDragTo: punto(0.34, 0.45), withVelocity: .slow, thenHoldForDuration: 0.4)
            usleep(500_000)
            revisar(lento.exists && lento.label.contains("fijo"), "el candado también funciona con la pantalla girada")
            punto(0.5, 0.45).tap()
            sleep(1)
            revisar(g.waitForExistence(timeout: 5), "en pausa ofrece guardar, girado")
            foto("c09b girado en lento")
            revisar(!g.frame.intersects(jugar.frame) && !g.frame.intersects(sonido.frame), "girado, los botones no se enciman")
            tocar(capturar, "Captura girado")
            revisar(leerAviso(15, ["guardada", "No se pudo"]).contains("720 × 1280"), "captura con la pantalla girada")
            foto("c09c captura girado")
            lento.tap()
            sleep(1)
            tocar(app.buttons["girar"], "Girar otra vez")
            sleep(2)
            revisar(app.frame.width < app.frame.height, "vuelve a estar derecha")
            foto("c10 derecho")

            // 8. Más opciones
            tocar(app.buttons["masVisor"], "Más opciones")
            revisar(app.buttons["Detalles"].waitForExistence(timeout: 4), "Detalles está en más opciones")
            sleep(1)
            foto("c11 opciones")
            punto(0.5, 0.6).tap()
            sleep(1)
            volver()
        }

        // 9. Los colores: elegir varias y el aviso para crear un álbum, de noche y de día
        for n in ["noche", "dia"] {
            XCUIDevice.shared.appearance = n == "dia" ? .light : .dark
            sleep(1)
            guard tocar(app.buttons["elegir"], "Elegir varias") else { continue }
            sleep(1)
            for i in [1, 2, 4] { tocar(fotos.element(boundBy: i), "foto \(i)") }
            sleep(1)
            foto("c12 elegir \(n)")
            if tocar(app.buttons["albumElegidas"], "Álbum") {
                tocar(app.tables.cells.firstMatch, "Nuevo álbum")
                sleep(1)
                foto("c13 aviso \(n)")
                let no = app.alerts.buttons["Cancelar"]
                if no.waitForExistence(timeout: 4) { no.tap() }
                sleep(1)
                app.swipeDown(velocity: .fast)
                sleep(1)
            }
            if app.buttons["cancelar"].exists { app.buttons["cancelar"].tap() }
            sleep(1)
            foto("c14 fotos \(n)")
        }
        XCUIDevice.shared.appearance = .dark
        revisar(app.state == .runningForeground, "sigue abierta al final")
    }
}
