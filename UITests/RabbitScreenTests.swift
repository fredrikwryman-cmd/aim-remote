import XCTest

/// Kaninskärmen uppe från start, upplåsning, och beviset för att fjärren
/// bakom den ligger helt inom skärmen. Felet i bygge 28 var att kaninlagret
/// drog ut roten bredare än skärmen, så att fjärren ritades förstorad och
/// knappar hamnade utanför kanterna. Det här testet faller om det händer igen.
final class RabbitScreenTests: XCTestCase {

    /// Appen startas utan `-tr.remote.onboarded`, så kaninskärmen är uppe.
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-tr.remote.haptics", "NO"]
        app.launch()
        return app
    }

    /// Tryckytan över kaninens huvud är ett tillgänglighetselement utan egen
    /// typ, så den letas upp på etiketten. Samma mönster som skelettet i
    /// ScreenTests.
    private func rabbit(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Kaninen"))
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

    func testTheRabbitMeetsTheUserAndTheRemoteFitsTheScreen() {
        let app = launch()
        XCTAssertTrue(rabbit(app).waitForExistence(timeout: 90),
                      "Kaninskärmen kom aldrig upp.")

        // Tre tryck inom 1,5 s låser upp. Varje fråga till appen tar tid, så
        // kaninens läge läses EN gång och trycken går sedan på en fast punkt
        // på skärmen. Då hinner de tre trycken in i fönstret även på en
        // långsam simulator. Rinner en serie ut börjar räkningen om av sig
        // själv, och då är det ofarligt att göra om omgången.
        //
        // Upplåsningen mäts på att kaninen försvinner, inte på att fjärren
        // dyker upp: fjärren ligger kvar i trädet bakom kaninlagret hela
        // tiden, så den säger ingenting om att skärmen låstes upp. Det var
        // felet som fällde körning 47042739856.
        var rounds = 0
        while rounds < 8, rabbit(app).exists {
            let box = rabbit(app).frame
            let origin = app.frame.origin
            let point = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: box.midX - origin.x, dy: box.midY - origin.y))
            point.tap()
            point.tap()
            point.tap()
            rounds += 1
            waitUntilGone(rabbit(app), timeout: 3)
        }
        XCTAssertFalse(rabbit(app).exists,
                       "Kaninen låstes aldrig upp efter \(rounds) omgångar tryck, "
                       + "och ligger kvar i tillgänglighetsträdet.")

        // Har appen aldrig varit igång på simulatorn visas R01 efter kaninen,
        // precis som förut. Den skärmen hör inte till det här testet.
        let firstRun = app.buttons["Fortsätt till fjärrkontrollen"]
        if firstRun.waitForExistence(timeout: 5) { firstRun.tap() }

        let remote = app.buttons["Fjärr"]
        XCTAssertTrue(remote.waitForExistence(timeout: 30), "Fjärren kom aldrig fram.")

        let screen = app.frame
        // "Välj TV" byttes mot "Känn igen låten": AI-knappen har tagit
        // kaninens plats uppe till hoger (direktiv 44). Kontrollen ar
        // densamma, att knappen finns och ligger inom skarmen.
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
