import Foundation

// MARK: - Modellen

/// En låt appen har känt igen. Allt som sparas om en träff ligger här, och
/// ingenting i den här filen känner till ShazamKit eller MusicKit: historiken
/// ska gå att läsa, spara och testa utan att ramverken finns.
struct RecognizedSong: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var artist: String
    var artworkURL: URL?
    var appleMusicURL: URL?
    var appleMusicID: String?
    var recognizedAt: Date
    var isFavorite: Bool

    init(id: UUID = UUID(),
         title: String,
         artist: String,
         artworkURL: URL? = nil,
         appleMusicURL: URL? = nil,
         appleMusicID: String? = nil,
         recognizedAt: Date = Date(),
         isFavorite: Bool = false) {
        self.id = id
        self.title = title
        self.artist = artist
        self.artworkURL = artworkURL
        self.appleMusicURL = appleMusicURL
        self.appleMusicID = appleMusicID
        self.recognizedAt = recognizedAt
        self.isFavorite = isFavorite
    }

    /// Avgör om två träffar är samma låt. Apple Musics id används när det
    /// finns; annars titel och artist, så att en träff utan id ändå inte
    /// hamnar två gånger i listan.
    var identity: String {
        if let appleMusicID, !appleMusicID.isEmpty {
            return "am:" + appleMusicID.lowercased()
        }
        return "name:" + (title + "|" + artist).lowercased()
    }
}

/// Ett förslag ur Apple Musics katalog. Visas separat och läggs bara till i
/// spellistan om användaren godkänner det.
struct SongSuggestion: Identifiable, Equatable {
    /// Apple Musics id för låten.
    var id: String
    var title: String
    var artist: String
    var artworkURL: URL?
    /// Varför låten föreslås, på svenska. Visas under titeln.
    var reason: String
}

// MARK: - Historiken

/// Historiken som ren data. Alla regler för hur listan ändras ligger här, så
/// att de går att testa utan filsystem, utan huvudtråd och utan ramverk.
struct SongHistory: Codable, Equatable {
    var songs: [RecognizedSong] = []

    /// Taket för hur många träffar som sparas. Favoriter räknas med men
    /// rensas aldrig bort av taket.
    static let limit = 200

    init(songs: [RecognizedSong] = []) {
        self.songs = songs
    }

    /// Lägger till en träff. Är låten redan känd flyttas den upp och får ny
    /// tid, men behåller sitt id och sin favoritmarkering. Returnerar raden
    /// som faktiskt ligger i listan efteråt.
    @discardableResult
    mutating func add(_ song: RecognizedSong) -> RecognizedSong {
        if let index = songs.firstIndex(where: { $0.identity == song.identity }) {
            var existing = songs.remove(at: index)
            existing.title = song.title
            existing.artist = song.artist
            existing.artworkURL = song.artworkURL ?? existing.artworkURL
            existing.appleMusicURL = song.appleMusicURL ?? existing.appleMusicURL
            existing.appleMusicID = song.appleMusicID ?? existing.appleMusicID
            existing.recognizedAt = song.recognizedAt
            songs.insert(existing, at: 0)
            return existing
        }
        songs.insert(song, at: 0)
        trim()
        return song
    }

    mutating func toggleFavorite(_ id: UUID) {
        guard let index = songs.firstIndex(where: { $0.id == id }) else { return }
        songs[index].isFavorite.toggle()
    }

    mutating func remove(_ id: UUID) {
        songs.removeAll { $0.id == id }
    }

    mutating func clear() {
        songs.removeAll()
    }

    var favorites: [RecognizedSong] {
        songs.filter(\.isFavorite)
    }

    /// Identiteterna i listan, för att hålla förslagen fria från låtar
    /// användaren redan har.
    var identities: Set<String> {
        Set(songs.map(\.identity))
    }

    /// Tar bort de äldsta träffarna över taket. En favorit tas aldrig bort:
    /// finns bara favoriter kvar får listan vara längre än taket.
    private mutating func trim() {
        while songs.count > Self.limit {
            guard let index = songs.lastIndex(where: { !$0.isFavorite }) else { return }
            songs.remove(at: index)
        }
    }
}

/// Historiken på disk. En JSON-fil i appens egen mapp; ingenting skickas
/// någon annanstans. Sökvägen skickas in, så att tester kan använda en
/// tillfällig fil.
struct SongHistoryFile {
    let url: URL

    init(url: URL) {
        self.url = url
    }

    /// Appens egen fil. Ligger under Application Support och ingår inte i
    /// någon delad grupp.
    static func standard() -> SongHistoryFile {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = base.appendingPathComponent("TechRabbitMusic", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return SongHistoryFile(url: folder.appendingPathComponent("historik.json"))
    }

    func load() -> SongHistory {
        guard let data = try? Data(contentsOf: url) else { return SongHistory() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(SongHistory.self, from: data)) ?? SongHistory()
    }

    func save(_ history: SongHistory) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(history) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
