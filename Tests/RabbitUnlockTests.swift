import XCTest
@testable import AiMRemote

/// Tryckräknaren på kaninskärmen: tre tryck inom 1,5 sekunder låser upp.
final class RabbitUnlockTests: XCTestCase {

    func testThreeTapsWithinTheWindowUnlock() {
        var counter = RabbitUnlockCounter()
        XCTAssertFalse(counter.register(at: 10.0))
        XCTAssertFalse(counter.register(at: 10.4))
        XCTAssertTrue(counter.register(at: 11.2))
    }

    func testTwoTapsDoNotUnlock() {
        var counter = RabbitUnlockCounter()
        XCTAssertFalse(counter.register(at: 10.0))
        XCTAssertFalse(counter.register(at: 10.4))
    }

    func testPauseLongerThanTheWindowStartsOver() {
        var counter = RabbitUnlockCounter()
        XCTAssertFalse(counter.register(at: 10.0))
        XCTAssertFalse(counter.register(at: 10.4))
        // Pausen är längre än 1,5 s räknat från första trycket. Det här
        // trycket blir det första i en ny serie, inte det tredje i den gamla.
        XCTAssertFalse(counter.register(at: 12.0))
        XCTAssertFalse(counter.register(at: 12.3))
        XCTAssertTrue(counter.register(at: 12.6))
    }

    func testTheThirdTapExactlyOnTheWindowStillUnlocks() {
        var counter = RabbitUnlockCounter()
        XCTAssertFalse(counter.register(at: 100.0))
        XCTAssertFalse(counter.register(at: 100.7))
        XCTAssertTrue(counter.register(at: 100.0 + RabbitUnlockCounter.window))
    }

    func testUnlockingResetsTheCount() {
        var counter = RabbitUnlockCounter()
        _ = counter.register(at: 0.0)
        _ = counter.register(at: 0.2)
        XCTAssertTrue(counter.register(at: 0.4))
        // Nästa tryck börjar om från ett: ett enda extra tryck låser inte upp.
        XCTAssertFalse(counter.register(at: 0.5))
        XCTAssertFalse(counter.register(at: 0.6))
        XCTAssertTrue(counter.register(at: 0.7))
    }

    func testResetClearsTheSeries() {
        var counter = RabbitUnlockCounter()
        XCTAssertFalse(counter.register(at: 5.0))
        XCTAssertFalse(counter.register(at: 5.1))
        counter.reset()
        XCTAssertFalse(counter.register(at: 5.2))
        XCTAssertFalse(counter.register(at: 5.3))
        XCTAssertTrue(counter.register(at: 5.4))
    }

    // Kaninskärmen hoppas över när UI-testerna skickar in startargumentet.
    func testLaunchArgumentSuppressesTheScreen() {
        XCTAssertTrue(RabbitLock.isSuppressed(
            arguments: ["AiMRemote", "-tr.remote.onboarded", "YES"]))
        XCTAssertTrue(RabbitLock.isSuppressed(
            arguments: ["AiMRemote", "-tr.remote.onboarded", "NO"]))
        XCTAssertFalse(RabbitLock.isSuppressed(arguments: ["AiMRemote"]))
        XCTAssertFalse(RabbitLock.isSuppressed(
            arguments: ["AiMRemote", "-tr.remote.theme", "dark"]))
    }
}
