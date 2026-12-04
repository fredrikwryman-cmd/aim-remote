import Foundation
import MusicKit

/// En låt i spellistan, så som spellisteskärmen visar den.
struct PlaylistTrack: Identifiable, Equatable {
    let id: String
    let title: String
    let artist: String
    let artworkURL: URL?
}

/// Spellistan i användarens eget Apple Music-bibliotek, och förslagen ur
/// Apple Musics katalog.
///
/// Saknas tillstånd eller abonnemang gör den här delen ingenting, och
/// resten av appen fungerar som vanligt. Ingen egen server och ingen annan
/// molntjänst än Apples egen är inblandad.
@MainActor
final class MusicPlaylistService: ObservableObject {

    /// Namnet på spellistan appen skapar och fyller på.
    static let playlistName = "Tech Rabbit"

    enum Access: Equatable {
        /// Frågan är inte ställd ännu.
        case notDetermined
        /// Användaren har sagt nej, eller så är Apple Music avstängt.
        case denied
        /// Tillstånd finns men inget abonnemang som får spela katalogen.
        case noSubscription
        case ready
    }

    @Published private(set) var access: Access = .notDetermined
    @Published private(set) var busy = false
    @Published private(set) var message: String?
    /// Låtarna appen har lagt i spellistan, nyast först.
    @Published private(set) var inPlaylist: [String] = []
    /// Förslagen som väntar på ja eller nej.
    @Published private(set) var suggestions: [SongSuggestion] = []
    /// Låtarna som ligger i spellistan nu, i spellistans egen ordning.
    /// Spellisteskärmen visar en rad per låt här.
    @Published private(set) var tracks: [PlaylistTrack] = []
    /// Sant när spellistan har lästs minst en gång. Skiljer "inte läst än"
    /// från "läst, och tom".
    @Published private(set) var tracksLoaded = false

    /// Katalogens låtar bakom förslagen, så att ett godkänt förslag kan
    /// läggas till utan en ny sökning.
    private var catalog: [String: Song] = [:]
    private var playlist: Playlist?
    /// Apple Musics egna låtobjekt bakom `tracks`, i samma ordning. De
    /// behövs för att spela spellistan och går inte att visa.
    private(set) var items: MusicItemCollection<Track> = []
    private let defaults = UserDefaults.standard
    private let addedKey = "tr.music.playlist.added"

    /// Identiteterna som redan ligger i spellistan.
    private var added: Set<String> {
        get { Set(defaults.stringArray(forKey: addedKey) ?? []) }
        set { defaults.set(Array(newValue), forKey: addedKey) }
    }

    /// Sant när låten redan ligger i spellistan. Skärmen visar då
    /// "Finns i spellistan" i stället för "Lägg till i spellista".
    func contains(_ song: RecognizedSong) -> Bool {
        added.contains(song.identity)
    }

    /// Adressen till spellistan, när Apple Music har gett oss en. Används
    /// av knappen Visa spellista, tills spellisteskärmen finns.
    var playlistURL: URL? {
        playlist?.url
    }

    /// Tar bort beskedet. Används när appen sparar i sin egen spellista i
    /// stället: då ska inget stå kvar om Apple Music.
    func clearMessage() {
        message = nil
    }

    /// Läser spellistans låtar ur biblioteket. Skapar ingen spellista: finns
    /// den inte är listan tom, och skärmen visar läge 13.
    func loadTracks() async {
        guard access == .ready else {
            // Utan behörighet eller abonnemang blir det ingen läsning,
            // och då är läsningen över: skärmen slipper vänta på något
            // som inte kommer.
            tracksLoaded = true
            return
        }
        do {
            guard let list = try await existingPlaylist() else {
                items = []
                tracks = []
                tracksLoaded = true
                return
            }
            let full = try await list.with(.tracks)
            let found = full.tracks ?? []
            items = found
            tracks = found.map {
                PlaylistTrack(id: $0.id.rawValue,
                              title: $0.title,
                              artist: $0.artistName,
                              artworkURL: $0.artwork?.url(width: 160, height: 160))
            }
            tracksLoaded = true
        } catch {
            message = "Spellistan kunde inte läsas. Kontrollera att telefonen har internet."
            tracksLoaded = true
        }
    }

    /// Spellistan om den finns. Till skillnad från `playlistInLibrary()`
    /// skapar den ingenting.
    private func existingPlaylist() async throws -> Playlist? {
        if let playlist { return playlist }
        let request = MusicLibraryRequest<Playlist>()
        let response = try await request.response()
        let found = response.items.first { $0.name == Self.playlistName }
        playlist = found
        return found
    }

    // MARK: - Tillstånd

    /// Läser av läget utan att fråga användaren om något.
    func refresh() async {
        switch MusicAuthorization.currentStatus {
        case .authorized:
            access = await subscriptionAccess()
        case .denied, .restricted:
            access = .denied
        default:
            access = .notDetermined
        }
    }

    /// Frågar användaren om Apple Music. Anropas bara när användaren själv
    /// tryckt på knappen.
    func requestAccess() async {
        let status = await MusicAuthorization.request()
        switch status {
        case .authorized:
            access = await subscriptionAccess()
        case .denied, .restricted:
            access = .denied
            message = "Appen får inte använda Apple Music. Slå på det för Tech Rabbit Remote i Inställningar på iPhone."
        default:
            access = .notDetermined
        }
    }

    private func subscriptionAccess() async -> Access {
        do {
            let subscription = try await MusicSubscription.current
            return subscription.canPlayCatalogContent ? .ready : .noSubscription
        } catch {
            return .noSubscription
        }
    }

    // MARK: - Spellistan

    /// Lägger de igenkända låtarna i spellistan. Låtar som redan ligger där
    /// hoppas över.
    func addToPlaylist(_ songs: [RecognizedSong]) async {
        guard access == .ready, !busy else { return }
        let waiting = songs.filter { !added.contains($0.identity) }
        guard !waiting.isEmpty else {
            message = "Spellistan är redan uppdaterad."
            return
        }
        busy = true
        message = nil
        do {
            let list = try await playlistInLibrary()
            var done = added
            var titles: [String] = []
            for song in waiting {
                guard let match = try await catalogSong(for: song) else { continue }
                _ = try await MusicLibrary.shared.add(match, to: list)
                done.insert(song.identity)
                titles.append("\(song.title) – \(song.artist)")
            }
            added = done
            inPlaylist = titles + inPlaylist
            if titles.isEmpty {
                message = "Ingen av låtarna gick att hitta i Apple Music."
            } else {
                let word = titles.count == 1 ? "låt" : "låtar"
                message = "Lade \(titles.count) \(word) i spellistan \(Self.playlistName)."
            }
        } catch {
            message = "Spellistan kunde inte uppdateras. Kontrollera att telefonen har internet."
        }
        busy = false
    }

    /// Hittar spellistan i biblioteket, eller skapar den.
    private func playlistInLibrary() async throws -> Playlist {
        if let playlist { return playlist }
        let request = MusicLibraryRequest<Playlist>()
        let response = try await request.response()
        if let found = response.items.first(where: { $0.name == Self.playlistName }) {
            playlist = found
            return found
        }
        let created = try await MusicLibrary.shared.createPlaylist(
            name: Self.playlistName,
            description: "Låtar som Tech Rabbit Remote har känt igen."
        )
        playlist = created
        return created
    }

    /// Slår upp en igenkänd låt i Apple Musics katalog.
    private func catalogSong(for song: RecognizedSong) async throws -> Song? {
        let found = try await search("\(song.title) \(song.artist)", limit: 5)
        return found.first
    }

    // MARK: - Förslagen

    /// Bygger förslag ur Apple Musics katalog: fler låtar av samma artist
    /// och låtar i samma genre. Låtar som redan finns i historiken eller i
    /// spellistan utesluts.
    func loadSuggestions(from songs: [RecognizedSong], excluding identities: Set<String>) async {
        guard access == .ready, !busy else { return }
        guard !songs.isEmpty else {
            suggestions = []
            return
        }
        busy = true
        message = nil
        var collected: [SongSuggestion] = []
        var seen = Set<String>()
        do {
            for song in songs.prefix(3) {
                guard let match = try await catalogSong(for: song) else { continue }

                // Artistens låtar.
                let byArtist = try await search(match.artistName, limit: 10)
                append(byArtist,
                       reason: "Mer av \(match.artistName)",
                       excluding: identities,
                       into: &collected,
                       seen: &seen)

                // Genren.
                if let genre = match.genreNames.first {
                    let byGenre = try await search(genre, limit: 10)
                    append(byGenre,
                           reason: "Genre: \(genre)",
                           excluding: identities,
                           into: &collected,
                           seen: &seen)
                }
            }
            suggestions = Array(collected.prefix(15))
            if suggestions.isEmpty {
                message = "Hittade inga förslag just nu."
            }
        } catch {
            message = "Förslagen kunde inte hämtas. Kontrollera att telefonen har internet."
        }
        busy = false
    }

    /// Lägger ett godkänt förslag i spellistan.
    func accept(_ suggestion: SongSuggestion) async {
        guard access == .ready, !busy else { return }
        guard let song = catalog[suggestion.id] else { return }
        busy = true
        message = nil
        do {
            let list = try await playlistInLibrary()
            _ = try await MusicLibrary.shared.add(song, to: list)
            var done = added
            done.insert("am:" + suggestion.id.lowercased())
            added = done
            inPlaylist.insert("\(suggestion.title) – \(suggestion.artist)", at: 0)
            suggestions.removeAll { $0.id == suggestion.id }
            catalog[suggestion.id] = nil
            message = "\(suggestion.title) lades i spellistan."
        } catch {
            message = "Låten kunde inte läggas i spellistan."
        }
        busy = false
    }

    func dismiss(_ suggestion: SongSuggestion) {
        suggestions.removeAll { $0.id == suggestion.id }
        catalog[suggestion.id] = nil
    }

    // MARK: - Katalogen

    private func search(_ term: String, limit: Int) async throws -> MusicItemCollection<Song> {
        var request = MusicCatalogSearchRequest(term: term, types: [Song.self])
        request.limit = limit
        let response = try await request.response()
        return response.songs
    }

    private func append(_ found: MusicItemCollection<Song>,
                        reason: String,
                        excluding identities: Set<String>,
                        into collected: inout [SongSuggestion],
                        seen: inout Set<String>) {
        for song in found {
            let id = song.id.rawValue
            let identity = "am:" + id.lowercased()
            guard !seen.contains(id),
                  !identities.contains(identity),
                  !added.contains(identity)
            else { continue }
            seen.insert(id)
            catalog[id] = song
            collected.append(SongSuggestion(
                id: id,
                title: song.title,
                artist: song.artistName,
                artworkURL: song.artwork?.url(width: 120, height: 120),
                reason: reason
            ))
        }
    }
}
