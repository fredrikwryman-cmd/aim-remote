import XCTest
@testable import AiMRemote

// Direktiv 65, Fredriks beslut: notisen om en hittad låt bär bara låtens
// titel och artist, ingen annan text. Identiteten följer med så att ett
// tryck kan öppna Låt hittad för just den låten.
final class SongNotificationTests: XCTestCase {

    private let song = RecognizedSong(title: "Vägen hem",
                                      artist: "Kajsa Nord",
                                      artworkURL: URL(string: "https://example.com/omslag.jpg"),
                                      appleMusicID: "1234")

    func testTheNotificationIsTheTitleAndTheArtist() {
        let note = SongNotification(song: song)
        XCTAssertEqual(note.title, "Vägen hem")
        XCTAssertEqual(note.body, "Kajsa Nord")
    }

    /// Ingen påhittad text när artisten saknas. Raden blir tom i stället.
    func testAMissingArtistGivesAnEmptyLine() {
        let note = SongNotification(song: RecognizedSong(title: "Titel", artist: ""))
        XCTAssertEqual(note.title, "Titel")
        XCTAssertEqual(note.body, "")
    }

    func testTheArtworkFollowsAlongWhenTheMatchHasOne() {
        XCTAssertEqual(SongNotification(song: song).artworkURL,
                       URL(string: "https://example.com/omslag.jpg"))
    }

    func testAMatchWithoutArtworkGivesNoPicture() {
        let bare = RecognizedSong(title: "Titel", artist: "Artist")
        XCTAssertNil(SongNotification(song: bare).artworkURL)
    }

    /// Exakt en nyckel, så att inget annat om låten följer med ut ur appen.
    func testUserInfoCarriesTheIdentityAndNothingMore() {
        let note = SongNotification(song: song)
        XCTAssertEqual(note.userInfo.count, 1)
        XCTAssertEqual(note.userInfo[SongNotification.identityKey], song.identity)
    }

    func testTheIdentityIsReadBackFromATap() {
        let note = SongNotification(song: song)
        let userInfo = note.userInfo as [AnyHashable: Any]
        XCTAssertEqual(SongNotification.identity(from: userInfo), song.identity)
    }

    /// Identiteten, inte id:t, är det som bär. En låt som känns igen en
    /// andra gång behåller den gamla radens id i historiken, men identiteten
    /// är densamma.
    func testTheIdentitySurvivesASecondRecognitionOfTheSameSong() {
        var history = SongHistory()
        history.add(song)
        let again = RecognizedSong(title: "Vägen hem",
                                   artist: "Kajsa Nord",
                                   appleMusicID: "1234")
        let stored = history.add(again)
        XCTAssertNotEqual(stored.id, again.id, "id:t byts vid en andra träff")
        XCTAssertEqual(SongNotification(song: again).identity, stored.identity)
    }

    func testANotificationThatIsNotOursIsIgnored() {
        let foreign: [AnyHashable: Any] = ["nagot-annat": "värde"]
        XCTAssertNil(SongNotification.identity(from: foreign))
        XCTAssertNil(SongNotification.identity(from: [AnyHashable: Any]()))
    }

    func testAnEmptyOrWronglyTypedIdentityIsIgnored() {
        let empty: [AnyHashable: Any] = [SongNotification.identityKey: ""]
        XCTAssertNil(SongNotification.identity(from: empty))
        let number: [AnyHashable: Any] = [SongNotification.identityKey: 7]
        XCTAssertNil(SongNotification.identity(from: number))
    }
}
