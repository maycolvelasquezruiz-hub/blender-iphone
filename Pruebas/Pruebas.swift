import XCTest

final class Pruebas: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = true
        app.launchArguments = ["-sin-portapapeles"]
        app.launch()
    }

    func foto(_ n: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = n
        a.lifetime = .keepAlways
        add(a)
        print("PRUEBA foto \(n)")
    }

    func testInicio() {
        XCTAssertTrue(app.textFields["campo"].waitForExistence(timeout: 20))
        sleep(3)
        foto("01-inicio")
    }
}
