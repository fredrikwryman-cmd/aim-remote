import XCTest

/// Splashen uppe från start och beviset för att fjärren bakom den ligger
/// helt inom skärmen. Felet i bygge 28 var att overlay-lagret drog ut roten
/// bredare än skärmen, så att fjärren ritades förstorad och knappar hamnade
/// utanför kanterna. Det här testet faller om det händer igen.
///
/// Kaninskärmen som testet vilade på är borta (Fredriks beslut, direktiv 69).
/// Splashen ligger i samma overlay-lager, så layoutspärren står kvar
/// ordagrant och det är bara vägen in i fjärren som är ny.
final class SplashScreenTests: XCTestCase {

    /// Appen startas utan `-tr.remote.onboarded`, så R01 kommer efter splashen.
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-tr.remote.haptics", "NO"]
        app.launch()
        return app
    }

    /// Splashens yta är ett tillgänglighetselement utan egen typ, så den
    /// letas upp på etiketten. Samma mönster som kaninen hade och som
    /// skelettet i ScreenTests.
    private func splash(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "AI Remote"))
            .firstMatch
    }

    /// Väntar tills elementet är borta ur trädet. XCTNSPredicateExpectation i
    /// stället för waitForNonExistence, så att testet bygger på varje SDK.
    @discardableResult
    private func waitUntilGone(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let gone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }

    func testTheSplashPlaysAndTheRemoteFitsTheScreen() {
        let app = launch()
        XCTAssertTrue(splash(app).waitForExistence(timeout: 90),
                      "Splashen kom aldrig upp.")

        // Splashen spelas en gång och anropar sin closure efter 4,65 s, varpå
        // lagret tas bort. Inget tryck behövs och ingen väg tillbaka finns,
        // så det enda som ska hända är att den försvinner av sig själv.
        //
        // Att splashen är spelad mäts på att den försvinner, inte på att
        // fjärren dyker upp: fjärren ligger kvar i trädet bakom lagret hela
        // tiden, så den säger ingenting om att splashen är över. Det var
        // felet som fällde körning 47042739856.
        XCTAssertTrue(waitUntilGone(splash(app), timeout: 30),
                      "Splashen låg kvar i tillgänglighetsträdet efter 30 s.")

        // Har appen aldrig varit igång på simulatorn visas R01 efter splashen,
        // precis som förut. Den skärmen hör inte till det här testet.
        let firstRun = app.buttons["Fortsätt till fjärrkontrollen"]
        if firstRun.waitForExistence(timeout: 5) { firstRun.tap() }

        let remote = app.buttons["Fjärr"]
        XCTAssertTrue(remote.waitForExistence(timeout: 30), "Fjärren kom aldrig fram.")

        let screen = app.frame
        // "Välj TV" byttes mot "Känn igen låten": AI-knappen har tagit
        // kaninens plats uppe till hoger (direktiv 44). Kontrollen ar
        // densamma, att knappen finns och ligger inom skarmen. Listan ar
        // ordagrant den fran bygge 28:s sparr.
        for name in ["Fjärr", "Inställningar", "Slå på eller av TV:n",
                     "Känn igen låten", "Sifferknappar", "Bekräfta",
                     "Spola bakåt"] {
            let button = app.buttons[name]
            XCTAssertTrue(button.exists, "Knappen \(name) finns inte.")
            XCTAssertTrue(
                screen.contains(button.frame),
                "\(name) ligger utanför skärmen: \(button.frame) mot \(screen).")
        }
    }
}
