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
    let history = SongHistoryStore()
    let playlist = MusicPlaylistService()
    let playback = MusicPlayback()
    /// Appens egen spellista, för den som inte har Apple Music.
    let local = LocalPlaylistStore()
    /// Uppspelningen av Apples förhandsvisningar, i den egna spellistan.
    let preview = PreviewPlayback()

    /// Var lyssningen startades. Lyssningen hör till sin skärm: lämnar
    /// användaren den stängs den av (Fredriks beslut, direktiv 66).
    enum Surface: Equatable {
        /// AI-knappen med ljudvågorna i fjärren.
        case remote
        /// Den stora knappen på Låtigenkänning.
        case screen
    }

    /// Skärmen den pågående lyssningen hör till, eller nil när ingen
    /// lyssning pågår.
    @Published private(set) var startedOn: Surface?

    init() {
        recognizer.onStart = { [weak self] in
            guard let self else { return }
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
            // Lyssningen är över, vad som än avslutade den: en träff, ett
            // avbrott eller tidsgränsen. Ingen lyssning hör längre till
            // någon skärm, och nästa kräver ett nytt tryck.
            self.startedOn = nil
            // Musiken startar igen om igenkänningen pausade den.
            self.preview.resumeAfterRecognition()
            Task { await self.playback.resumeAfterRecognition() }
        }
    }

    /// Ett tryck på den stora knappen, eller på AI-knappen i fjärren.
    ///
    /// Pågår redan en lyssning avbryts den: ett nytt tryck under lyssning
    /// stänger av, var det än sker.
    func tapListen(on surface: Surface) {
        if recognizer.isRunning {
            recognizer.cancel()
            return
        }
        startedOn = surface
        recognizer.start()
    }

    /// Användaren lämnade en skärm. Hörde lyssningen till den stängs den av;
    /// hörde den till den andra skärmen rörs den inte.
    func left(_ surface: Surface) {
        guard startedOn == surface else { return }
        stopListening()
    }

    /// Telefonen låstes eller användaren gick till en annan app.
    func enteredBackground() {
        stopListening()
    }

    /// Stänger av en pågående lyssning. `onFinish` nollställer `startedOn`,
    /// men den sätts även här: avbryter `cancel()` ingenting (ingen lyssning
    /// pågick) lämnas inget skräp kvar.
    private func stopListening() {
        if recognizer.isRunning { recognizer.cancel() }
        startedOn = nil
    }

    func updatePlaylist() async {
        await playlist.addToPlaylist(history.songs)
    }

    func loadSuggestions() async {
        await playlist.loadSuggestions(from: history.songs,
                                       excluding: history.identities)
    }
}
