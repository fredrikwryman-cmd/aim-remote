import AVFoundation
import Combine
import Foundation

// ===========================================================================
// Appens egen spellista, för den som inte har Apple Music.
//
// Låtarna sparas på telefonen, i appens egen mapp. Ingen server och ingen
// molntjänst är inblandad. Uppspelningen är Apples egen förhandsvisning på
// 30 sekunder, och varje rad kan öppnas i Spotify med en vanlig söklänk.
// ===========================================================================

/// Hur appens egen uppspelning står. Lyssningsläget läser den: musiken går
/// först, och lyssningen startar igen först när det är tyst.
enum TRPlaybackSound {
    /// Inget är valt.
    case silent
    /// Låten spelas.
    case playing
    /// Låten är pausad men fortfarande vald.
    case held
}

/// En låt i appens egen spellista. `id` är låtens identitet, samma som
/// `RecognizedSong.identity`, så att samma låt inte hamnar två gånger.
struct LocalSong: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var artist: String
    var artworkURL: URL?
    /// Apple Musics id. Behövs för att hämta förhandsvisningen.
    var appleMusicID: String?
    var savedAt: Date

    init(_ song: RecognizedSong) {
        id = song.identity
        title = song.title
        artist = song.artist
        artworkURL = song.artworkURL
        appleMusicID = song.appleMusicID
        savedAt = Date()
    }

    /// Låten så som spellisteskärmen visar den.
    var track: PlaylistTrack {
        PlaylistTrack(id: id, title: title, artist: artist, artworkURL: artworkURL)
    }

    /// Söklänken till Spotify. Ingen inloggning och inget konto behövs.
    var spotifyURL: URL? {
        let term = title + " " + artist
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let escaped = term.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        return URL(string: "https://open.spotify.com/search/" + escaped)
    }
}

/// Filen spellistan ligger i. Samma mönster som historiken.
struct LocalPlaylistFile {
    let url: URL

    static func standard() -> LocalPlaylistFile {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = base.appendingPathComponent("TechRabbitMusic", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return LocalPlaylistFile(url: folder.appendingPathComponent("spellista.json"))
    }

    func load() -> [LocalSong] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([LocalSong].self, from: data)) ?? []
    }

    func save(_ songs: [LocalSong]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(songs) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// Appens egen spellista. Nyast sist, som spellistan i Apple Music.
@MainActor
final class LocalPlaylistStore: ObservableObject {

    @Published private(set) var songs: [LocalSong] = []

    private let file: LocalPlaylistFile

    init(file: LocalPlaylistFile = .standard()) {
        self.file = file
        songs = file.load()
    }

    /// Raderna spellisteskärmen visar.
    var tracks: [PlaylistTrack] { songs.map { $0.track } }

    func contains(_ song: RecognizedSong) -> Bool {
        songs.contains { $0.id == song.identity }
    }

    /// Lägger låten i spellistan. Ligger den redan där händer ingenting.
    func add(_ song: RecognizedSong) {
        guard !contains(song) else { return }
        songs.append(LocalSong(song))
        file.save(songs)
    }

    func song(_ id: String) -> LocalSong? {
        songs.first { $0.id == id }
    }
}

/// Uppspelningen av förhandsvisningarna. Samma knappar och samma beteende
/// som uppspelningen i Apple Music, men det som spelas är Apples 30 sekunder
/// långa förhandsvisning.
@MainActor
final class PreviewPlayback: ObservableObject {

    /// Låten som spelas, eller `nil` när inget spelas.
    @Published private(set) var currentID: String? {
        didSet { tellSound() }
    }
    /// Sant när låten är pausad men fortfarande vald.
    @Published private(set) var paused = false {
        didSet { tellSound() }
    }
    /// Låten som spelas, för minispelaren.
    @Published private(set) var playing: PlaylistTrack?
    /// Kort besked när en uppspelning inte gick.
    @Published private(set) var trouble: String?
    /// Förhandsvisningarna som hittats, per låtens identitet. Saknas låten
    /// här finns ingen förhandsvisning, och raden visar ingen spelknapp.
    @Published private(set) var previews: [String: URL] = [:]

    static let troubleMessage = "Kunde inte spela låten."

    var sound: TRPlaybackSound {
        guard currentID != nil else { return .silent }
        return paused ? .held : .playing
    }

    var onSound: ((TRPlaybackSound) -> Void)?

    private var told: TRPlaybackSound = .silent
    private var player: AVPlayer?
    private var endWatch: AnyCancellable?
    /// Kön, i spellistans ordning. Bara låtar som har en förhandsvisning.
    private var queue: [LocalSong] = []
    private var index: Int?
    /// Pausad av en igenkänning, och ska startas igen när den är klar.
    private var heldForRecognition = false

    // MARK: - Vad som går att spela

    /// Sant när låten har en förhandsvisning att spela.
    func canPlay(_ id: String) -> Bool { previews[id] != nil }

    /// Hämtar Apples förhandsvisningar för låtarna. Uppslaget går till
    /// Apples egen öppna tjänst och kräver varken konto eller behörighet.
    /// Det som skickas är låtarnas Apple Music-id, inget om användaren.
    func resolve(_ songs: [LocalSong]) async {
        let waiting = songs.filter { previews[$0.id] == nil }
        let ids = waiting.compactMap { $0.appleMusicID }.filter { !$0.isEmpty }
        guard !ids.isEmpty else { return }
        var found: [String: URL] = [:]
        for chunk in stride(from: 0, to: ids.count, by: 25).map({
            Array(ids[$0..<min($0 + 25, ids.count)])
        }) {
            guard let url = Self.lookupURL(chunk) else { continue }
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                let answer = try JSONDecoder().decode(Lookup.self, from: data)
                for item in answer.results {
                    guard let trackID = item.trackId, let preview = item.previewUrl else {
                        continue
                    }
                    found[String(trackID)] = preview
                }
            } catch {
                // Utan nät finns ingen förhandsvisning att spela. Raderna
                // visar då ingen spelknapp.
                continue
            }
        }
        guard !found.isEmpty else { return }
        var table = previews
        for song in waiting {
            guard let appleMusicID = song.appleMusicID,
                  let preview = found[appleMusicID] else { continue }
            table[song.id] = preview
        }
        previews = table
    }

    private struct Lookup: Decodable {
        struct Item: Decodable {
            let trackId: Int?
            let previewUrl: URL?
        }
        let results: [Item]
    }

    private static func lookupURL(_ ids: [String]) -> URL? {
        var parts = URLComponents(string: "https://itunes.apple.com/lookup")
        var query = [URLQueryItem(name: "id", value: ids.joined(separator: ",")),
                     URLQueryItem(name: "entity", value: "song")]
        // Förhandsvisningarna skiljer sig mellan butiker, så telefonens egen
        // region används.
        if let region = Locale.current.region?.identifier {
            query.append(URLQueryItem(name: "country", value: region))
        }
        parts?.queryItems = query
        return parts?.url
    }

    // MARK: - Spela

    /// Låten som spelas, för minispelaren och för raden.
    func current(in tracks: [PlaylistTrack]) -> PlaylistTrack? {
        guard let currentID else { return nil }
        if let found = tracks.first(where: { $0.id == currentID }) { return found }
        return playing
    }

    /// Spela alla: spellistan från början. Låtar utan förhandsvisning
    /// hoppas över.
    func playAll(_ songs: [LocalSong]) async {
        let playable = songs.filter { previews[$0.id] != nil }
        guard !playable.isEmpty else {
            trouble = Self.troubleMessage
            return
        }
        await start(playable, at: 0)
    }

    /// Ett tryck på en rad.
    func tap(_ id: String, in songs: [LocalSong]) async {
        if currentID == id {
            await togglePause()
            return
        }
        let playable = songs.filter { previews[$0.id] != nil }
        guard let at = playable.firstIndex(where: { $0.id == id }) else { return }
        await start(playable, at: at)
    }

    func togglePause() async {
        guard currentID != nil, let player else { return }
        if paused {
            trouble = nil
            paused = false
            player.play()
        } else {
            paused = true
            player.pause()
        }
    }

    /// Nästa låt. Efter sista låten börjar spellistan om från början, som
    /// uppspelningen i Apple Music.
    func next() async {
        guard !queue.isEmpty else { return }
        let at = index ?? 0
        let step = at + 1 < queue.count ? at + 1 : 0
        await start(queue, at: step)
    }

    /// Förhandsvisningen tog slut av sig själv: nästa låt, och efter den
    /// sista stannar spelaren. Knappen Nästa varvar om, men en lista som
    /// spelar klart ska inte börja om i all oändlighet.
    private func advanceAtEnd() async {
        let at = index ?? 0
        guard at + 1 < queue.count else {
            stop()
            return
        }
        await start(queue, at: at + 1)
    }

    func stop() {
        player?.pause()
        endWatch = nil
        player = nil
        queue = []
        index = nil
        playing = nil
        currentID = nil
        paused = false
    }

    func clearTrouble() {
        trouble = nil
    }

    // MARK: - Igenkänningen

    /// En igenkänning börjar: spelar något pausas det, så att mikrofonen får
    /// ljudet. `resumeAfterRecognition` startar det igen.
    func pauseForRecognition() {
        guard currentID != nil, !paused else { return }
        heldForRecognition = true
        paused = true
        player?.pause()
    }

    func resumeAfterRecognition() {
        guard heldForRecognition else { return }
        heldForRecognition = false
        guard currentID != nil, paused else { return }
        paused = false
        player?.play()
    }

    // MARK: - Starten

    private func start(_ songs: [LocalSong], at position: Int) async {
        guard position >= 0, position < songs.count else { return }
        let song = songs[position]
        guard let url = previews[song.id] else { return }
        trouble = nil
        queue = songs
        index = position
        playing = song.track
        // Läget sätts innan ljudet startar, så att lyssningsläget har hunnit
        // släppa mikrofonen.
        currentID = song.id
        paused = false

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            // Går ljudet inte att ta över spelar vi ändå: beskedet kommer
            // om själva uppspelningen inte går.
        }

        let item = AVPlayerItem(url: url)
        let fresh = AVPlayer(playerItem: item)
        endWatch = NotificationCenter.default
            .publisher(for: .AVPlayerItemDidPlayToEndTime, object: item)
            .sink { [weak self] _ in
                // Förhandsvisningen är slut: vidare till nästa låt.
                Task { @MainActor in await self?.advanceAtEnd() }
            }
        player = fresh
        fresh.play()
    }

    private func tellSound() {
        let now = sound
        guard now != told else { return }
        told = now
        onSound?(now)
    }
}
