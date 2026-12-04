import Foundation

/// Historiken som appen använder. Reglerna ligger i `SongHistory`; den här
/// klassen gör bara om dem till något SwiftUI kan lyssna på, och sparar
/// listan på telefonen efter varje ändring.
@MainActor
final class SongHistoryStore: ObservableObject {
    @Published private(set) var history: SongHistory

    private let file: SongHistoryFile

    init(file: SongHistoryFile = .standard()) {
        self.file = file
        history = file.load()
    }

    var songs: [RecognizedSong] { history.songs }
    var favorites: [RecognizedSong] { history.favorites }
    var identities: Set<String> { history.identities }

    func add(_ song: RecognizedSong) {
        history.add(song)
        file.save(history)
    }

    func toggleFavorite(_ id: UUID) {
        history.toggleFavorite(id)
        file.save(history)
    }

    func remove(_ id: UUID) {
        history.remove(id)
        file.save(history)
    }

    func clear() {
        history.clear()
        file.save(history)
    }
}

/// Knyter ihop musikfunktionens delar. Ingen annan del av appen känner till
/// den här klassen: fjärrkontrollen, anslutningen och protokollet går vidare
/// precis som förut om något här inte fungerar.
@MainActor
final class MusicCenter: ObservableObject {
    let recognizer = ShazamRecognizer()
    let listening = ListeningMode()
    let history = SongHistoryStore()
    let playlist = MusicPlaylistService()
    let playback = MusicPlayback()

    init() {
        recognizer.onStart = { [weak self] in
            // Lyssningsläget släpper mikrofonen och ljudsessionen innan
            // igenkänningen startar, och tar dem igen när den är klar.
            self?.listening.pauseForRecognition()
        }
        recognizer.onMatch = { [weak self] song in
            self?.history.add(song)
        }
        recognizer.onFinish = { [weak self] in
            // Lyssningsläget tar över mikrofonen igen, om det är på.
            self?.listening.resumeAfterRecognition()
        }
        listening.onMusicHeard = { [weak self] in
            self?.recognizer.start()
        }
        playback.onSounding = { [weak self] sounding in
            guard let self else { return }
            if sounding {
                // Musiken går först: lyssningsläget släpper mikrofonen och
                // ljudanalysen. Reglaget står kvar påslaget.
                self.listening.pauseForPlayback()
            } else {
                self.listening.resumeAfterPlayback()
            }
        }
    }

    /// Appen lämnar skärmen: mikrofonen stängs och lyssningsläget slås av.
    func leftForeground() {
        recognizer.cancel()
        listening.turnOff()
    }

    func updatePlaylist() async {
        await playlist.addToPlaylist(history.songs)
    }

    func loadSuggestions() async {
        await playlist.loadSuggestions(from: history.songs,
                                       excluding: history.identities)
    }
}
