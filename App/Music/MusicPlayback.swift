import Combine
import Foundation
import MusicKit

// ===========================================================================
// Uppspelningen inne i appen.
//
// Spellistan spelas med Apple Musics egen spelare, ApplicationMusicPlayer.
// Ingen egen ljudkedja och ingen annan tjänst är inblandad: samma spelare
// som Apple Music-appen använder, med användarens eget abonnemang.
//
// Läget läses ur spelaren: vilken låt som spelas kommer ur
// `player.queue.currentEntry` och paus eller spela ur
// `player.state.playbackStatus`. Därför följer markeringen med också när
// Apple Music själv går vidare till nästa låt.
// ===========================================================================

@MainActor
final class MusicPlayback: ObservableObject {

    /// Låten som spelas, eller `nil` när inget spelas. Samma identitet som
    /// `PlaylistTrack.id`.
    @Published private(set) var currentID: String? {
        didSet { tellSounding() }
    }
    /// Sant när låten är pausad men fortfarande vald.
    @Published private(set) var paused = false {
        didSet { tellSounding() }
    }
    /// Låten som spelas, så som spelaren själv beskriver den. Används när
    /// låten inte längre finns i spellistan.
    @Published private(set) var playing: PlaylistTrack?
    /// Kort besked när en uppspelning inte gick. Står kvar till nästa
    /// försök.
    @Published private(set) var trouble: String?

    /// Texten som visas när uppspelningen inte gick av något annat skäl än
    /// behörighet eller prenumeration. De två har egna lägen, 09 och 14.
    static let troubleMessage = "Kunde inte spela låten."

    /// Hur uppspelningen står. Lyssningsläget läser den: musiken går först,
    /// och lyssningen startar igen först när det är tyst.
    var sound: TRPlaybackSound {
        guard currentID != nil else { return .silent }
        return paused ? .held : .playing
    }

    /// Anropas när läget ändras.
    var onSound: ((TRPlaybackSound) -> Void)?

    /// Det senast lämnade beskedet, så att samma sak inte sägs två gånger.
    private var told: TRPlaybackSound = .silent
    /// Pausad av en igenkänning, och ska startas igen när den är klar.
    private var heldForRecognition = false

    /// Låtarna i kön, i spellistans ordning, så att Nästa vet vad som
    /// kommer efter och så att spelarens kö går att översätta tillbaka
    /// till appens egna låtar.
    private var queue: [Track] = []
    /// Platsen i `queue` för låten som spelas.
    private var index: Int?

    private var player: ApplicationMusicPlayer { .shared }

    /// Lyssnar på spelarens läge och på kön.
    private var stateWatch: AnyCancellable?
    private var queueWatch: AnyCancellable?

    /// Låten som spelas, för minispelaren och för raden.
    func current(in tracks: [PlaylistTrack]) -> PlaylistTrack? {
        guard let currentID else { return nil }
        if let found = tracks.first(where: { $0.id == currentID }) { return found }
        // Låten finns inte i spellistan längre: spelarens egen beskrivning
        // får stå kvar, så att minispelaren inte försvinner mitt i låten.
        return playing
    }

    // MARK: - Spela

    /// Spela alla: spellistan från början.
    func playAll(_ items: MusicItemCollection<Track>) async {
        let all = Array(items)
        guard let first = all.first else { return }
        await start(all, at: 0, track: first)
    }

    /// Ett tryck på en rad: spelar låten, eller pausar och startar igen om
    /// det är den som redan spelas.
    func tap(_ id: String, in items: MusicItemCollection<Track>) async {
        if currentID == id {
            await togglePause()
            return
        }
        let all = Array(items)
        guard let at = all.firstIndex(where: { $0.id.rawValue == id }) else { return }
        await start(all, at: at, track: all[at])
    }

    /// Paus eller fortsätt. Vad knappen gör avgörs av spelarens eget läge.
    func togglePause() async {
        guard currentID != nil else { return }
        if player.state.playbackStatus == .playing {
            player.pause()
            paused = true
        } else {
            trouble = nil
            // Musiken går först: pausen släpps innan spelaren startar, så
            // att lyssningsläget har hunnit lämna mikrofonen.
            paused = false
            do {
                try await player.play()
            } catch {
                stop()
                trouble = Self.troubleMessage
            }
        }
    }

    /// Nästa låt i kön. Efter sista låten börjar spellistan om från första
    /// låten.
    func next() async {
        guard !queue.isEmpty else { return }
        let at = index ?? 0
        guard at + 1 < queue.count else {
            await start(queue, at: 0, track: queue[0])
            return
        }
        let step = at + 1
        do {
            try await player.skipToNextEntry()
            index = step
            playing = Self.describe(queue[step])
            currentID = queue[step].id.rawValue
            paused = false
        } catch {
            // Kön kom i otakt: starta om på låten vi vill till.
            await start(queue, at: step, track: queue[step])
        }
    }

    /// Spelaren tystas och ingen rad är markerad.
    func stop() {
        player.stop()
        clear()
    }

    // MARK: - Starten

    private func start(_ all: [Track], at position: Int, track: Track) async {
        // Appens eget läge sätts först, så att en läsning av spelaren mitt i
        // starten hittar rätt låt i den nya kön.
        trouble = nil
        queue = all
        index = position
        playing = Self.describe(track)
        currentID = track.id.rawValue
        paused = false
        do {
            player.queue = ApplicationMusicPlayer.Queue(for: all, startingAt: track)
            try await player.play()
            watchPlayer()
        } catch {
            // Behörighet och prenumeration har egna lägen, 09 och 14:
            // skärmen frågar MusicPlaylistService om dem innan den spelar.
            // Går det ändå inte säger beskedet det.
            stop()
            trouble = Self.troubleMessage
        }
    }

    /// Låten så som spellistan visar den.
    private static func describe(_ track: Track) -> PlaylistTrack {
        PlaylistTrack(id: track.id.rawValue,
                      title: track.title,
                      artist: track.artistName,
                      artworkURL: track.artwork?.url(width: 160, height: 160))
    }

    // MARK: - Spelarens eget läge

    /// Börjar lyssna på spelaren. Kön byts ut varje gång en ny lista sätts,
    /// så prenumerationen görs om efter varje start.
    private func watchPlayer() {
        stateWatch = player.state.objectWillChange.sink { [weak self] _ in
            // `objectWillChange` kommer före ändringen, så läsningen görs i
            // nästa varv, när spelaren hunnit ändra sig.
            Task { @MainActor in self?.readPlayer() }
        }
        queueWatch = player.queue.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in self?.readPlayer() }
        }
    }

    /// Läser spelarens kö och läge, och ställer markeringen efter dem.
    ///
    /// Köns poster har egna identiteter som inte är låtarnas, och
    /// `currentEntry.item` är ibland tom. Platsen i kön är därför det som
    /// översätts tillbaka till appens egna låtar: kön sätts ur `queue` och
    /// har samma ordning.
    private func readPlayer() {
        let entries = Array(player.queue.entries)
        guard let entry = player.queue.currentEntry,
              let at = entries.firstIndex(of: entry),
              at < queue.count else {
            // Spelaren har ingen låt i kön längre.
            if player.state.playbackStatus == .stopped { clear() }
            return
        }
        index = at
        let id = queue[at].id.rawValue
        if currentID != id {
            playing = Self.describe(queue[at])
            currentID = id
        }
        let standing = player.state.playbackStatus != .playing
        if paused != standing { paused = standing }
    }

    private func clear() {
        guard currentID != nil || paused || !queue.isEmpty else { return }
        queue = []
        index = nil
        playing = nil
        currentID = nil
        paused = false
    }

    /// Säger till när uppspelningen börjar eller slutar låta, men bara när
    /// det ändrats.
    private func tellSounding() {
        let now = sound
        guard now != told else { return }
        told = now
        onSound?(now)
    }

    // MARK: - Igenkänningen

    /// En igenkänning börjar: spelar musiken pausas den, så att mikrofonen
    /// får ljudet. `resumeAfterRecognition` startar den igen.
    func pauseForRecognition() {
        guard currentID != nil, !paused else { return }
        heldForRecognition = true
        paused = true
        player.pause()
    }

    /// Igenkänningen är klar: musiken startar igen om den var igång.
    func resumeAfterRecognition() async {
        guard heldForRecognition else { return }
        heldForRecognition = false
        guard currentID != nil, paused else { return }
        paused = false
        do {
            try await player.play()
        } catch {
            stop()
            trouble = Self.troubleMessage
        }
    }

    /// Beskedet tas bort, till exempel när skärmen visar läge 14 i stället.
    func clearTrouble() {
        trouble = nil
    }
}
