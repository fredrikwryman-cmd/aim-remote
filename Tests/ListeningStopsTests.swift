import XCTest
@testable import AiMRemote

// Direktiv 66, Fredriks beslut: en lyssning startas med ett tryck, hör till
// skärmen där den startades, och stängs av vid en träff, när användaren
// lämnar den skärmen, och när telefonen låses eller appen lämnas.
//
// Mikrofonen går inte att starta i ett enhetstest. `start()` sätter fasen
// till `.listening` med en gång och frågar om mikrofonen i en Task efteråt,
// så det som provas här är lyssningens tillstånd och vilken skärm den hör
// till. Att ShazamKit faktiskt hittar en låt är inte prövat här, och inget
// av det är prövat på enhet.
@MainActor
final class ListeningStopsTests: XCTestCase {

    // MARK: - Ett tryck startar, ett nytt tryck avbryter

    func testATapStartsTheListening() {
        let center = MusicCenter()
        defer { center.enteredBackground() }

        center.tapListen(on: .remote)

        XCTAssertTrue(center.recognizer.isRunning)
        XCTAssertEqual(center.startedOn, MusicCenter.Surface.remote)
    }

    func testASecondTapCancelsTheListening() {
        let center = MusicCenter()
        center.tapListen(on: .remote)
        XCTAssertTrue(center.recognizer.isRunning)

        center.tapListen(on: .remote)

        XCTAssertFalse(center.recognizer.isRunning)
        XCTAssertNil(center.startedOn)
    }

    /// Ett tryck på den andra skärmen under en pågående lyssning avbryter
    /// den också: det finns bara en lyssning, och ett nytt tryck stänger av.
    func testATapOnTheOtherScreenAlsoCancels() {
        let center = MusicCenter()
        center.tapListen(on: .remote)

        center.tapListen(on: .screen)

        XCTAssertFalse(center.recognizer.isRunning)
        XCTAssertNil(center.startedOn)
    }

    // MARK: - Lyssningen hör till sin skärm

    func testLeavingTheScreenThatStartedItStopsTheListening() {
        let center = MusicCenter()
        center.tapListen(on: .screen)
        XCTAssertTrue(center.recognizer.isRunning)

        center.left(.screen)

        XCTAssertFalse(center.recognizer.isRunning)
        XCTAssertNil(center.startedOn)
    }

    func testLeavingTheRemoteStopsAListeningStartedThere() {
        let center = MusicCenter()
        center.tapListen(on: .remote)

        center.left(.remote)

        XCTAssertFalse(center.recognizer.isRunning)
        XCTAssertNil(center.startedOn)
    }

    /// Lämnas den ANDRA skärmen rörs lyssningen inte.
    func testLeavingTheOtherScreenLeavesTheListeningAlone() {
        let center = MusicCenter()
        defer { center.enteredBackground() }
        center.tapListen(on: .screen)

        center.left(.remote)

        XCTAssertTrue(center.recognizer.isRunning,
                      "en lyssning på Låtigenkänning stängdes av när fjärren lämnades")
        XCTAssertEqual(center.startedOn, MusicCenter.Surface.screen)
    }

    func testLeavingAScreenWithNoListeningChangesNothing() {
        let center = MusicCenter()

        center.left(.remote)
        center.left(.screen)

        XCTAssertFalse(center.recognizer.isRunning)
        XCTAssertNil(center.startedOn)
        XCTAssertEqual(center.recognizer.phase, .idle)
    }

    // MARK: - Låst telefon eller en annan app

    func testBackgroundStopsTheListening() {
        let center = MusicCenter()
        center.tapListen(on: .screen)
        XCTAssertTrue(center.recognizer.isRunning)

        center.enteredBackground()

        XCTAssertFalse(center.recognizer.isRunning,
                       "lyssningen fortsatte med låst skärm")
        XCTAssertNil(center.startedOn)
    }

    func testBackgroundStopsAListeningStartedInTheRemoteToo() {
        let center = MusicCenter()
        center.tapListen(on: .remote)

        center.enteredBackground()

        XCTAssertFalse(center.recognizer.isRunning)
        XCTAssertNil(center.startedOn)
    }

    // MARK: - En träff avslutar alltid lyssningen

    /// `onFinish` är det som nollställer skärmen lyssningen hörde till, och
    /// den ropas av varje väg ut ur en lyssning: en träff, ett avbrott och
    /// tidsgränsen. Här provas den vägen rakt igenom.
    func testAFinishedListeningBelongsToNoScreen() {
        let center = MusicCenter()
        center.tapListen(on: .screen)
        XCTAssertEqual(center.startedOn, MusicCenter.Surface.screen)

        center.recognizer.onFinish?()

        XCTAssertNil(center.startedOn,
                     "lyssningen hörde kvar till en skärm efter att den avslutats")
    }

    /// En träff läggs i historiken, och nästa lyssning kräver ett nytt tryck.
    func testAMatchIsKeptAndTheNextOneNeedsANewTap() {
        let center = MusicCenter()
        center.history.clear()
        defer { center.history.clear() }

        let song = RecognizedSong(title: "Vägen hem", artist: "Kajsa Nord")
        center.recognizer.onMatch?(song)
        center.recognizer.onFinish?()

        XCTAssertEqual(center.history.songs.first?.identity, song.identity)
        XCTAssertNil(center.startedOn)
        XCTAssertFalse(center.recognizer.isRunning)
    }
}
