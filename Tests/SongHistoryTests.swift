import XCTest
@testable import AiMRemote

// Historiken i direktiv 41, steg 3: spara träffar, favoritmarkera, ta bort
// en träff och rensa allt. Reglerna ligger i SongHistory och går därför att
// testa utan mikrofon, utan nät och utan ramverk.
final class SongHistoryTests: XCTestCase {

    private func song(_ title: String,
                      _ artist: String = "Artist",
                      appleMusicID: String? = nil,
                      at seconds: TimeInterval = 0) -> RecognizedSong {
        RecognizedSong(title: title,
                       artist: artist,
                       appleMusicID: appleMusicID,
                       recognizedAt: Date(timeIntervalSince1970: seconds))
    }

    // MARK: - Lägga till

    func testTheNewestMatchIsFirst() {
        var history = SongHistory()
        history.add(song("Första"))
        history.add(song("Andra"))

        XCTAssertEqual(history.songs.map(\.title), ["Andra", "Första"])
    }

    func testTheSameSongIsNotStoredTwice() {
        var history = SongHistory()
        history.add(song("Dancing", "ABBA", appleMusicID: "123", at: 10))
        history.add(song("Dancing", "ABBA", appleMusicID: "123", at: 90))

        XCTAssertEqual(history.songs.count, 1)
        XCTAssertEqual(history.songs.first?.recognizedAt,
                       Date(timeIntervalSince1970: 90),
                       "Den kända låten ska få den nya tiden.")
    }

    func testTheSameSongWithoutAppleMusicIDIsRecognisedByNameAndArtist() {
        var history = SongHistory()
        history.add(song("Dancing", "ABBA"))
        history.add(song("dancing", "abba"))

        XCTAssertEqual(history.songs.count, 1, "Titel och artist jämförs utan hänsyn till versaler.")
    }

    func testTwoDifferentSongsWithTheSameTitleAreBothKept() {
        var history = SongHistory()
        history.add(song("Hello", "Adele", appleMusicID: "1"))
        history.add(song("Hello", "Lionel Richie", appleMusicID: "2"))

        XCTAssertEqual(history.songs.count, 2)
    }

    func testAKnownSongKeepsItsIdentityAndFavourite() {
        var history = SongHistory()
        history.add(song("Dancing", "ABBA", appleMusicID: "123"))
        let id = history.songs[0].id
        history.toggleFavorite(id)

        history.add(song("Dancing", "ABBA", appleMusicID: "123", at: 500))

        XCTAssertEqual(history.songs.count, 1)
        XCTAssertEqual(history.songs[0].id, id)
        XCTAssertTrue(history.songs[0].isFavorite, "Favoritmarkeringen ska inte tappas.")
    }

    func testAKnownSongKeepsLinksThatTheNewMatchLacks() {
        let link = URL(string: "https://music.apple.com/se/song/1")!
        var history = SongHistory()
        history.add(RecognizedSong(title: "Dancing", artist: "ABBA",
                                   appleMusicURL: link, appleMusicID: "123"))
        history.add(RecognizedSong(title: "Dancing", artist: "ABBA",
                                   appleMusicURL: nil, appleMusicID: "123"))

        XCTAssertEqual(history.songs.first?.appleMusicURL, link)
    }

    // MARK: - Favoriter, ta bort och rensa

    func testFavouriteIsTurnedOnAndOff() {
        var history = SongHistory()
        history.add(song("Dancing"))
        let id = history.songs[0].id

        history.toggleFavorite(id)
        XCTAssertEqual(history.favorites.map(\.title), ["Dancing"])

        history.toggleFavorite(id)
        XCTAssertTrue(history.favorites.isEmpty)
    }

    func testOneMatchCanBeRemoved() {
        var history = SongHistory()
        history.add(song("Första"))
        history.add(song("Andra"))
        let id = history.songs[0].id

        history.remove(id)

        XCTAssertEqual(history.songs.map(\.title), ["Första"])
    }

    func testClearRemovesEverything() {
        var history = SongHistory()
        history.add(song("Första"))
        history.add(song("Andra"))
        history.toggleFavorite(history.songs[0].id)

        history.clear()

        XCTAssertTrue(history.songs.isEmpty, "Rensa allt tar även favoriterna.")
    }

    // MARK: - Taket

    func testTheListStopsAtTheLimit() {
        var history = SongHistory()
        for index in 0..<(SongHistory.limit + 10) {
            history.add(song("Låt \(index)", appleMusicID: "\(index)"))
        }

        XCTAssertEqual(history.songs.count, SongHistory.limit)
        XCTAssertEqual(history.songs.first?.title, "Låt \(SongHistory.limit + 9)")
    }

    func testTheLimitNeverRemovesAFavourite() {
        var history = SongHistory()
        history.add(song("Favorit", appleMusicID: "favorit"))
        history.toggleFavorite(history.songs[0].id)
        for index in 0..<(SongHistory.limit + 5) {
            history.add(song("Låt \(index)", appleMusicID: "\(index)"))
        }

        XCTAssertTrue(history.songs.contains { $0.title == "Favorit" },
                      "En favorit ska aldrig rensas bort av taket.")
    }

    // MARK: - Filen

    func testTheHistorySurvivesBeingWrittenAndReadBack() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("historik-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let file = SongHistoryFile(url: url)

        var history = SongHistory()
        history.add(RecognizedSong(title: "Dancing Queen",
                                   artist: "ABBA",
                                   artworkURL: URL(string: "https://example.com/a.jpg"),
                                   appleMusicURL: URL(string: "https://music.apple.com/se/song/1"),
                                   appleMusicID: "123",
                                   recognizedAt: Date(timeIntervalSince1970: 1_000),
                                   isFavorite: true))
        file.save(history)

        XCTAssertEqual(file.load(), history)
    }

    func testAMissingFileGivesAnEmptyHistory() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("finns-inte-\(UUID().uuidString).json")
        XCTAssertTrue(SongHistoryFile(url: url).load().songs.isEmpty)
    }
}
