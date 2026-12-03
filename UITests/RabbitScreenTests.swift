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

    func testTheRabbitMeetsTheUserAndTheRemoteFitsTheScreen() {
        let app = launch()
        let head = rabbit(app)
        XCTAssertTrue(head.waitForExistence(timeout: 90),
                      "Kaninskärmen kom aldrig upp.")

        let remote = app.buttons["Fjärr"]
        let firstRun = app.buttons["Fortsätt till fjärrkontrollen"]

        // Tre tryck inom 1,5 s låser upp. Frågor till appen tar tid, så de tre
        // trycken görs i rad utan frågor emellan. Rinner en serie ut på en
        // långsam simulator börjar räkningen om av sig själv, och då är det
        // ofarligt att göra om den.
        head.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        var rounds = 0
        while rounds < 6, !remote.exists, !firstRun.exists {
            head.tap()
            head.tap()
            head.tap()
            rounds += 1
        }

        // Har appen aldrig varit igång på simulatorn visas R01 efter kaninen,
        // precis som förut. Den skärmen hör inte till det här testet.
        if firstRun.waitForExistence(timeout: 5) { firstRun.tap() }
        XCTAssertTrue(remote.waitForExistence(timeout: 30),
                      "Fjärren kom aldrig fram efter \(rounds) omgångar tryck.")

        // Kaninlagret får inte ligga kvar för VoiceOver när fjärren är framme.
        XCTAssertFalse(rabbit(app).exists,
                       "Kaninen ligger kvar i tillgänglighetsträdet.")

        let screen = app.frame
        for name in ["Fjärr", "Inställningar", "Slå på eller av TV:n",
                     "Välj TV", "Sifferknappar", "Bekräfta", "Spola bakåt"] {
            let button = app.buttons[name]
            XCTAssertTrue(button.exists, "Knappen \(name) finns inte.")
            XCTAssertTrue(
                screen.contains(button.frame),
                "\(name) ligger utanför skärmen: \(button.frame) mot \(screen).")
        }
    }
}
