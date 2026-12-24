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

    private func volver() {
        let b = app.buttons["volver"]
        if !b.isHittable { punto(0.5, 0.5).tap(); sleep(1) }
        tocar(b, "volver")
        sleep(2)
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
        for b in alerta.buttons.allElementsBoundByIndex where ["full", "total"].contains(where: { b.label.localizedCaseInsensitiveContains($0) }) {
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
        if tocar(videos.firstMatch, "primer video") {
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
        for (i, t) in ["Álbumes", "Colecciones", "Menú"].enumerated() {
            tocar(app.tabBars.buttons[t], t)
            sleep(3)
            foto("\(18 + i) \(t)")
        }
        tocar(app.tabBars.buttons["Álbumes"], "Álbumes")
        sleep(1)
        if tocar(que(app.collectionViews["albumes"], "Viaje,").firstMatch, "álbum nuevo") {
            sleep(2)
            foto("21 dentro del album")
        }
        tocar(app.tabBars.buttons["Buscar"], "Buscar")
        sleep(2)
        foto("22 buscar")
        let caja = app.searchFields.firstMatch
        if tocar(caja, "caja de buscar") {
            caja.typeText("videos\n")
            sleep(2)
            foto("23 buscar videos")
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
            for b in alerta.buttons.allElementsBoundByIndex where ["full", "total"].contains(where: { b.label.localizedCaseInsensitiveContains($0) }) {
                b.tap()
                break
            }
        }
        let lista = app.collectionViews["cuadricula"].firstMatch
        let fotos = que(lista, "Foto,"), videos = que(lista, "Video,")
        revisar(videos.firstMatch.waitForExistence(timeout: 30), "hay videos")
        sleep(2)
        foto("c01 fotos")

        if tocar(videos.firstMatch, "primer video") {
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
