import XCTest
import UIKit

// Skärmbilder av R01 Start, Fjärr, Inställningar, Välj TV och panelerna
// TV och anslutning, 123 (Sifferknappar), Tangentbord och Hjälp, för
// jämförelse mot facit i design/referenser/v2/.
// Körs av .github/workflows/screenshots.yml.
//
// Temat sätts på simulatorn före körningen med
// `xcrun simctl ui <udid> appearance light|dark`. Testlöparen följer samma
// läge, så bilderna namnges efter det den själv ser, och appen startas med
// `-tr.remote.theme` satt till samma läge.
final class DesignShotTests: XCTestCase {

    private var theme: String {
        UITraitCollection.current.userInterfaceStyle == .dark ? "dark" : "light"
    }

    // MARK: - R01 Start

    func testShotR01Start() {
        let app = launch(onboarded: false)
        XCTAssertTrue(app.staticTexts["Tech Rabbit Remote"].waitForExistence(timeout: 60))
        shoot(app, "R01_start_\(theme)")
    }

    // MARK: - Vandringen genom skärmarna

    func testShots() {
        let app = launch(onboarded: true)
        XCTAssertTrue(app.buttons["Fjärr"].waitForExistence(timeout: 60))

        // Fjärr (facit sid 1 ljust, sid 2 mörkt)
        shoot(app, "R02_fjarr_\(theme)")

        // Valj TV nas inte langre fran fjarrens huvud, dar AI-knappen sitter
        // sedan direktiv 44. Bilden tas i installningsavsnittet nedan.
        openPanel(app, tap: app.buttons["Sifferknappar"], title: "Sifferknappar", name: "P05_123_\(theme)")
        openPanel(app, tap: app.buttons["Öppna tangentbord"], title: "Tangentbord", name: "P06_tangentbord_\(theme)")

        // Tangentbordspanelen fokuserar ett falt, sa telefonens tangentbord
        // ligger kvar en stund efter att panelen stangts. Det tacker flikraden
        // langst ner, sa trycket pa Installningar maste vanta ut det.
        XCTAssertTrue(waitUntilGone(app.keyboards.element),
                      "telefonens tangentbord lag kvar over flikraden")

        // Inställningar (facit sid 3 ljust, sid 4 mörkt)
        let settingsTab = app.buttons["Inställningar"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntilHittable(settingsTab), "flikraden gick inte att na")
        settingsTab.tap()
        // Rubriken "Inställningar" finns bara pa inställningsskärmen, men raden
        // Hjälp finns bara dar ocksa och ar ett sakrare bevis pa att fliken
        // verkligen byttes: ett tryck som slukas av en panel pa vag ut ska
        // falla har och inte senare.
        XCTAssertTrue(app.buttons["Hjälp"].waitForExistence(timeout: 15),
                      "fliken Inställningar öppnades inte")
        XCTAssertTrue(app.staticTexts["Inställningar"].waitForExistence(timeout: 10))
        shoot(app, "R03_installningar_\(theme)")

        // P07 och R04 tas i samma pass: Valj TV oppnas inifran TV och
        // anslutning, som ar vagen dit sedan direktiv 44. Bilderna heter
        // och visar samma saker som forut.
        let connection = row(app, beginningWith: "TV och anslutning")
        XCTAssertTrue(connection.waitForExistence(timeout: 15),
                      "hittade inte raden TV och anslutning")
        XCTAssertTrue(waitUntilHittable(connection),
                      "raden TV och anslutning gick inte att trycka pa")
        connection.tap()
        XCTAssertTrue(app.staticTexts["TV och anslutning"].waitForExistence(timeout: 15),
                      "panelen TV och anslutning oppnades inte")
        shoot(app, "P07_tv-och-anslutning_\(theme)")

        // Valj TV visar skelett medan sokningen pagar. Bilden ska visa det
        // tomma laget, sa den tas nar forklaringen kommit fram.
        openPanel(app, tap: row(app, beginningWith: "Välj TV"), title: "Välj TV",
                  name: "R04_valj-tv_\(theme)",
                  settleOn: "Ingen TV hittades. Kontrollera att TV:n är på och på samma wifi.")
        openPanel(app, tap: row(app, beginningWith: "Hjälp"),
                  title: "Hjälp", name: "P08_hjalp_\(theme)")
    }

    private func openPanel(_ app: XCUIApplication, tap opener: XCUIElement,
                           title: String, name: String,
                           settleOn: String? = nil) {
        XCTAssertTrue(opener.waitForExistence(timeout: 15), "hittade inte knappen till \(title)")
        XCTAssertTrue(waitUntilHittable(opener), "knappen till \(title) gick inte att trycka pa")
        opener.tap()
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 15),
                      "panelen \(title) öppnades inte")
        if let settleOn {
            XCTAssertTrue(app.staticTexts[settleOn].waitForExistence(timeout: 30),
                          "panelen \(title) kom aldrig i vila")
        }
        shoot(app, name)
        let close = app.buttons["Stäng"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10),
                      "panelen \(title) hade ingen stangknapp")
        close.tap()
        // Panelen glider ut. Nasta tryck far inte landa i den rorelsen, sa
        // det vantar tills stangknappen ar borta ur hierarkin.
        XCTAssertTrue(waitUntilGone(close), "panelen \(title) stangdes inte")
    }

    /// Vantar tills elementet ar borta. waitForExistence svarar direkt nar
    /// elementet finns och kan darfor inte anvandas at andra hallet.
    private func waitUntilGone(_ element: XCUIElement,
                               timeout: TimeInterval = 15) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !element.exists { return true }
            _ = element.waitForExistence(timeout: 0.2)
        }
        return !element.exists
    }

    /// Ett element kan finnas i hierarkin innan det gar att trycka pa, till
    /// exempel medan en panel fortfarande ligger over det.
    private func waitUntilHittable(_ element: XCUIElement,
                                   timeout: TimeInterval = 15) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.isHittable { return true }
            _ = element.waitForExistence(timeout: 0.2)
        }
        return element.isHittable
    }

    private func row(_ app: XCUIApplication, beginningWith prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func launch(onboarded: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-tr.remote.onboarded", onboarded ? "YES" : "NO",
            "-tr.remote.haptics", "YES",
            // Utseendet valjs numera i appen, och standard ar morkt. Bilderna
            // ska visa samma lage som simulatorn, sa valet satts till det.
            "-tr.remote.theme", theme
        ]
        app.launch()
        return app
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        // Entren och panelernas ordning ar rorelse. Bilderna ska visa laget
        // i vila, sa de tas nar rorelsen hunnit lagga sig.
        Thread.sleep(forTimeInterval: 0.8)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
