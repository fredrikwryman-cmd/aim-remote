import XCTest
@testable import AiMRemote

// Lyssningsläget i direktiv 41, steg 4: appen frågar först när
// klassificeraren är säker, och väntar en stund efter varje fråga.
final class ListeningGateTests: XCTestCase {

    /// Matar in tillräckligt många säkra avsnitt för att spärren ska släppa
    /// igenom, och returnerar om den gjorde det.
    private func pushStreak(_ gate: inout ListeningGate,
                            confidence: Double = 0.95,
                            at now: TimeInterval = 0) -> Bool {
        var asked = false
        for _ in 0..<ListeningGate.needed {
            asked = gate.consider(confidence: confidence, at: now) || asked
        }
        return asked
    }

    func testTheThresholdIsHigh() {
        XCTAssertEqual(ListeningGate.threshold, 0.85)
        XCTAssertEqual(ListeningGate.needed, 3)
        XCTAssertEqual(ListeningGate.cooldown, 90)
    }

    func testOneSureSectionIsNotEnough() {
        var gate = ListeningGate()
        XCTAssertFalse(gate.consider(confidence: 0.99, at: 0))
    }

    func testThreeSureSectionsInARowAsk() {
        var gate = ListeningGate()
        XCTAssertFalse(gate.consider(confidence: 0.99, at: 0))
        XCTAssertFalse(gate.consider(confidence: 0.99, at: 1))
        XCTAssertTrue(gate.consider(confidence: 0.99, at: 2))
    }

    func testJustBelowTheThresholdNeverAsks() {
        var gate = ListeningGate()
        for second in 0..<20 {
            XCTAssertFalse(gate.consider(confidence: 0.84, at: TimeInterval(second)))
        }
    }

    func testExactlyAtTheThresholdCounts() {
        var gate = ListeningGate()
        XCTAssertTrue(pushStreak(&gate, confidence: ListeningGate.threshold))
    }

    func testAnUncertainSectionBreaksTheRow() {
        var gate = ListeningGate()
        XCTAssertFalse(gate.consider(confidence: 0.99, at: 0))
        XCTAssertFalse(gate.consider(confidence: 0.99, at: 1))
        XCTAssertFalse(gate.consider(confidence: 0.10, at: 2), "Raden bryts här.")
        XCTAssertFalse(gate.consider(confidence: 0.99, at: 3))
        XCTAssertFalse(gate.consider(confidence: 0.99, at: 4))
        XCTAssertTrue(gate.consider(confidence: 0.99, at: 5))
    }

    // MARK: - Väntetiden

    func testNoSecondQuestionBeforeTheWaitIsOver() {
        var gate = ListeningGate()
        XCTAssertTrue(pushStreak(&gate, at: 100))

        var askedAgain = false
        for second in 0..<30 {
            let now = 100 + TimeInterval(second) * 2
            if gate.consider(confidence: 0.99, at: now) { askedAgain = true }
        }
        XCTAssertFalse(askedAgain, "Inom väntetiden ska ingen ny fråga ställas.")
    }

    func testTheQuestionComesBackWhenTheWaitIsOver() {
        var gate = ListeningGate()
        XCTAssertTrue(pushStreak(&gate, at: 100))

        let after = 100 + ListeningGate.cooldown
        XCTAssertFalse(gate.consider(confidence: 0.99, at: after))
        XCTAssertFalse(gate.consider(confidence: 0.99, at: after))
        XCTAssertTrue(gate.consider(confidence: 0.99, at: after))
    }

    func testOneSecondBeforeTheWaitIsOverIsStillTooEarly() {
        var gate = ListeningGate()
        XCTAssertTrue(pushStreak(&gate, at: 100))

        let justBefore = 100 + ListeningGate.cooldown - 1
        XCTAssertFalse(pushStreak(&gate, at: justBefore))
    }

    func testResetStreakKeepsTheWait() {
        var gate = ListeningGate()
        XCTAssertTrue(pushStreak(&gate, at: 100))
        gate.resetStreak()

        XCTAssertFalse(pushStreak(&gate, at: 120), "Väntetiden gäller fortfarande.")
    }

    func testResetClearsTheWaitToo() {
        var gate = ListeningGate()
        XCTAssertTrue(pushStreak(&gate, at: 100))
        gate.reset()

        XCTAssertTrue(pushStreak(&gate, at: 101), "Efter reset börjar läget om från början.")
    }
}
