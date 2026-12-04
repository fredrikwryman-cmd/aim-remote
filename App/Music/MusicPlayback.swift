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
    @Published private(set) var currentID: String?
    /// Sant när låten är pausad men fortfarande vald.
    @Published private(set) var paused = false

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

    /// Låten som spelas, för minispelaren.
    func current(in tracks: [PlaylistTrack]) -> PlaylistTrack? {
        guard let currentID else { return nil }
        return tracks.first { $0.id == currentID }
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
            do {
                try await player.play()
                paused = false
            } catch {
                stop()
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
        queue = all
        index = position
        currentID = track.id.rawValue
        paused = false
        do {
            player.queue = ApplicationMusicPlayer.Queue(for: all, startingAt: track)
            try await player.play()
            watchPlayer()
        } catch {
            // Vanligaste skälet är att abonnemanget inte får spela
            // katalogen. Skärmen frågar MusicPlaylistService om det och
            // visar läge 14.
            stop()
        }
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
        if currentID != id { currentID = id }
        let standing = player.state.playbackStatus != .playing
        if paused != standing { paused = standing }
    }

    private func clear() {
        guard currentID != nil || paused || !queue.isEmpty else { return }
        queue = []
        index = nil
        currentID = nil
        paused = false
    }
}
