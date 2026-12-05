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
    /// Notiserna om hittade låtar. Delas med appens start, som kopplar på
    /// delegaten innan starten är klar.
    let notifier = SongNotifier.shared

    /// Sant medan appen syns. Styr bara VAR en träff visas: omslagskortet i
    /// förgrunden, en notis annars. Lyssningen rörs inte av fasen.
    @Published private(set) var inForeground = true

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
            guard let self else { return }
            self.history.add(song)
            // Syns appen visar den omslagskortet som förut, och ingen notis
            // skickas. Ligger appen i bakgrunden eller är skärmen låst
            // kommer träffen fram som en notis i stället.
            guard self.presentation() == .notification else { return }
            Task { await self.notifier.show(song) }
        }
        listening.onTurnedOn = { [weak self] in
            // Notisfrågan ställs första gången Lyssningsläge slås på, och
            // först efter att frågan om mikrofonen är besvarad med ja.
            // Nekas notiser fortsätter lyssningen utan dem.
            Task { await self?.notifier.requestAuthorizationIfNeeded() }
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

    /// Appen lämnar skärmen.
    ///
    /// Fram till direktiv 65 stängdes mikrofonen här: `recognizer.cancel()`
    /// och `listening.turnOff()`. Fredriks beslut är att Lyssningsläge ska
    /// fortsätta med låst skärm och i andra appar, och att en igenkänning
    /// ska få gå klart, så ingetdera görs längre. Bakgrundsläget `audio` i
    /// Info.plist och den aktiva ljudsessionen i `MusicAudioEngine` håller
    /// mikrofonen öppen.
    ///
    /// Det enda som ändras är var nästa träff visas.
    func enteredBackground() {
        inForeground = false
    }

    /// Appen syns igen. Nästa träff blir ett omslagskort som förut.
    ///
    /// Bara `.active` räknas som framme, aldrig `.inactive`: iOS ger
    /// `.inactive` medan en systemruta ligger över appen — bland annat
    /// frågorna om mikrofonen och om notiser — och appen syns fortfarande då.
    func enteredForeground() {
        inForeground = true
    }

    /// Var en träff ska visas just nu.
    func presentation() -> MatchPresentation {
        MatchPresentation.forMatch(inForeground: inForeground)
    }

    /// Ett tryck på en notis: Låt hittad läggs fram för just den låten.
    ///
    /// Låten plockas ur historiken på sin identitet, inte på sitt id — en
    /// låt som känns igen en andra gång behåller den gamla radens id, så
    /// id:t ur träffen finns inte alltid i listan. Hittas den inte rörs
    /// ingenting, och skärmen visar det den redan stod på.
    ///
    /// Identiteten skickas in i stället för att läsas ur `notifier.tapped`:
    /// @Published skickar det nya värdet innan det lagras, så den som lyssnar
    /// kan inte lita på den lagrade egenskapen.
    ///
    /// Returnerar sant när låten fanns och lades fram.
    @discardableResult
    func openTappedNotification(_ identity: String) -> Bool {
        notifier.tapped = nil
        guard let song = history.songs.first(where: { $0.identity == identity })
        else { return false }
        recognizer.show(song)
        return true
    }

    func updatePlaylist() async {
        await playlist.addToPlaylist(history.songs)
    }

    func loadSuggestions() async {
        await playlist.loadSuggestions(from: history.songs,
                                       excluding: history.identities)
    }
}
