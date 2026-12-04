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
    /// Appens egen spellista, för den som inte har Apple Music.
    let local = LocalPlaylistStore()
    /// Uppspelningen av Apples förhandsvisningar, i den egna spellistan.
    let preview = PreviewPlayback()

    init() {
        recognizer.onStart = { [weak self] in
            guard let self else { return }
            // Lyssningsläget släpper mikrofonen och ljudsessionen innan
            // igenkänningen startar, och tar dem igen när den är klar.
            self.listening.pauseForRecognition()
            // Spelar appen musik pausas den under igenkänningen, så att
            // mikrofonen hör rummet och inte appens egen uppspelning.
            self.playback.pauseForRecognition()
            self.preview.pauseForRecognition()
        }
        recognizer.onMatch = { [weak self] song in
            self?.history.add(song)
        }
        recognizer.onFinish = { [weak self] in
            guard let self else { return }
            // Musiken startar igen om igenkänningen pausade den.
            self.preview.resumeAfterRecognition()
            Task { await self.playback.resumeAfterRecognition() }
            // Lyssningsläget tar över mikrofonen igen, om det är på och
            // ingenting spelar.
            self.listening.resumeAfterRecognition()
            self.soundChanged()
        }
        listening.onMusicHeard = { [weak self] in
            self?.recognizer.start()
        }
        playback.onSound = { [weak self] _ in self?.soundChanged() }
        preview.onSound = { [weak self] _ in self?.soundChanged() }
    }

    /// Musiken går först. Spelar något släpper lyssningsläget mikrofonen och
    /// ljudanalysen, och reglaget står kvar påslaget. Lyssningen startar
    /// igen först när uppspelningen har stannat helt, inte när den pausas.
    private func soundChanged() {
        let sounds = [playback.sound, preview.sound]
        if sounds.contains(.playing) {
            listening.pauseForPlayback()
        } else if sounds.allSatisfy({ $0 == .silent }) {
            listening.resumeAfterPlayback()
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
