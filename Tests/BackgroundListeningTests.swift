import XCTest
@testable import AiMRemote

// Direktiv 65, Fredriks beslut: Lyssningsläge fortsätter när skärmen låses
// och när användaren går till en annan app. En träff som kommer då meddelas
// med en notis; med appen i förgrunden visas omslagskortet som förut.
//
// Mikrofonen går inte att starta i ett enhetstest, så det som provas här är
// lägets tillstånd och beslutet om var träffen visas — inte att iOS faktiskt
// lämnar mikrofonen öppen med låst skärm. Det senare är inte prövat på enhet.
@MainActor
final class BackgroundListeningTests: XCTestCase {

    // MARK: - Läget stängs inte vid bakgrund

    /// Före direktiv 65 anropade bakgrunden `listening.turnOff()`.
    ///
    /// `standingBy` är det enda av lägets tillstånd som går att sätta utan
    /// mikrofon: `pauseForPlayback()` sätter flaggan och återvänder direkt,
    /// eftersom ingen analys är igång. `turnOff()` nollställer den. Står den
    /// kvar efter `enteredBackground()` har läget alltså inte slagits av.
    func testBackgroundDoesNotTurnTheListeningModeOff() {
        let center = MusicCenter()
        center.listening.pauseForPlayback()
        XCTAssertTrue(center.listening.standingBy)

        center.enteredBackground()

        XCTAssertTrue(center.listening.standingBy,
                      "bakgrunden slog av lyssningsläget")
    }

    func testBackgroundOnlyMovesTheAppOutOfTheForeground() {
        let center = MusicCenter()
        XCTAssertTrue(center.inForeground)
        center.enteredBackground()
        XCTAssertFalse(center.inForeground)
        center.enteredForeground()
        XCTAssertTrue(center.inForeground)
    }

    // MARK: - Kort i förgrunden, notis annars

    func testTheRuleIsCardWhenVisibleAndNotificationWhenNot() {
        XCTAssertEqual(MatchPresentation.forMatch(inForeground: true), .coverCard)
        XCTAssertEqual(MatchPresentation.forMatch(inForeground: false), .notification)
    }

    func testTheCenterFollowsTheRule() {
        let center = MusicCenter()
        XCTAssertEqual(center.presentation(), .coverCard)
        center.enteredBackground()
        XCTAssertEqual(center.presentation(), .notification)
        center.enteredForeground()
        XCTAssertEqual(center.presentation(), .coverCard)
    }

    // MARK: - Ett tryck på notisen öppnar Låt hittad för låten

    func testTappingTheNotificationPutsThatSongBackAsFound() {
        let center = MusicCenter()
        defer { center.history.clear() }
        center.history.clear()

        let song = RecognizedSong(title: "Vägen hem", artist: "Kajsa Nord")
        center.history.add(song)

        XCTAssertTrue(center.openTappedNotification(song.identity))
        XCTAssertEqual(center.recognizer.phase, .found)
        XCTAssertEqual(center.recognizer.song?.identity, song.identity)
        XCTAssertEqual(center.recognizer.song?.title, "Vägen hem")
        XCTAssertEqual(center.recognizer.song?.artist, "Kajsa Nord")
    }

    /// Flera träffar i historiken: trycket ska öppna den låt notisen gällde,
    /// inte den senaste.
    func testTappingOpensTheSongTheNotificationWasAbout() {
        let center = MusicCenter()
        defer { center.history.clear() }
        center.history.clear()

        let first = RecognizedSong(title: "Första", artist: "A")
        let second = RecognizedSong(title: "Andra", artist: "B")
        center.history.add(first)
        center.history.add(second)

        XCTAssertTrue(center.openTappedNotification(first.identity))
        XCTAssertEqual(center.recognizer.song?.title, "Första")
    }

    func testTappingANotificationForAnUnknownSongChangesNothing() {
        let center = MusicCenter()
        defer { center.history.clear() }
        center.history.clear()

        XCTAssertFalse(center.openTappedNotification("name:finns inte|ingen"))
        XCTAssertEqual(center.recognizer.phase, .idle)
        XCTAssertNil(center.recognizer.song)
    }

    /// `show` lägger fram en låt som Låt hittad utan att känna igen något
    /// nytt. Att den HOPPAR ÖVER en pågående igenkänning går inte att prova
    /// här — fasen `.listening` kräver mikrofonen — och är kodgranskat.
    func testShowPutsASongUpAsFound() {
        let recognizer = ShazamRecognizer()
        let song = RecognizedSong(title: "Gammal", artist: "A")
        recognizer.show(song)
        XCTAssertEqual(recognizer.phase, .found)
        XCTAssertEqual(recognizer.song?.title, "Gammal")
    }
}
