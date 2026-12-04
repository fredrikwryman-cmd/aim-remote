import Foundation
import MusicKit

// ===========================================================================
// Uppspelningen inne i appen.
//
// Spellistan spelas med Apple Musics egen spelare, ApplicationMusicPlayer.
// Ingen egen ljudkedja och ingen annan tjänst är inblandad: samma spelare
// som Apple Music-appen använder, med användarens eget abonnemang.
//
// Läget hålls här, som i facit (`S.playing` och `S.paused`): spellistan och
// minispelaren läser det för att veta vilken rad som är igång.
// ===========================================================================

@MainActor
final class MusicPlayback: ObservableObject {

    /// Låten som spelas, eller `nil` när inget spelas. Samma identitet som
    /// `PlaylistTrack.id`.
    @Published private(set) var currentID: String?
    /// Sant när låten är pausad men fortfarande vald.
    @Published private(set) var paused = false

    /// Låtarna i kön, i spellistans ordning, så att Nästa vet vad som
    /// kommer efter.
    private var queue: [Track] = []
    /// Platsen i `queue` för låten som spelas.
    private var index: Int?

    private var player: ApplicationMusicPlayer { .shared }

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

    /// Paus eller fortsätt.
    func togglePause() async {
        guard currentID != nil else { return }
        if paused {
            do {
                try await player.play()
                paused = false
            } catch {
                stop()
            }
        } else {
            player.pause()
            paused = true
        }
    }

    /// Nästa låt i kön. Sista låten är sista: då händer ingenting.
    func next() async {
        guard let index, index + 1 < queue.count else { return }
        let step = index + 1
        do {
            try await player.skipToNextEntry()
            self.index = step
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
        queue = []
        index = nil
        currentID = nil
        paused = false
    }

    // MARK: - Starten

    private func start(_ all: [Track], at position: Int, track: Track) async {
        do {
            player.queue = ApplicationMusicPlayer.Queue(for: all, startingAt: track)
            try await player.play()
            queue = all
            index = position
            currentID = track.id.rawValue
            paused = false
        } catch {
            // Vanligaste skälet är att abonnemanget inte får spela
            // katalogen. Skärmen frågar MusicPlaylistService om det och
            // visar läge 14.
            stop()
        }
    }
}
