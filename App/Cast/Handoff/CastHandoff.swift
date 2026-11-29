#if CAST_TESTVIEW
import Combine
import Foundation

/// Lämnar över uppspelningen mellan telefonen och TV:n, och säger vad som
/// spelas var.
///
/// Etapp 12 och 13. Överlämningen är inte Apples Handoff: en Google
/// TV-mottagare talar inte det. Den fungerar i stället som en riktig
/// castande app gör — telefonen talar om för mottagaren vilken adress den
/// ska hämta och var den ska börja, och tar tillbaka positionen när det går
/// åt andra hållet. Det är TV:n som hämtar strömmen, inte telefonen som
/// skickar den.
///
/// Ligger i App/Cast, så den finns bara i V2: den stabila appen länkar inte
/// Google Cast.
@MainActor
final class CastHandoff: ObservableObject {

    /// Hur nära den överlämnade positionen mottagaren måste hamna för att
    /// överlämningen ska räknas som lyckad.
    static let positionTolerance: TimeInterval = 8

    enum Direction: String, Equatable {
        case toReceiver
        case toPhone

        var label: String {
            switch self {
            case .toReceiver: return "till TV:n"
            case .toPhone: return "till telefonen"
            }
        }
    }

    enum Outcome: Equatable {
        case idle
        case handingOver(Direction)
        case done(Direction, at: TimeInterval)
        case failed(Direction, String)

        var label: String {
            switch self {
            case .idle:
                return "ingen överlämning"
            case let .handingOver(direction):
                return "lämnar över \(direction.label)"
            case let .done(direction, at):
                return String(format: "överlämnad %@ vid %.0f s", direction.label, at)
            case let .failed(direction, reason):
                return "överlämningen \(direction.label) gick inte: \(reason)"
            }
        }
    }

    @Published private(set) var outcome: Outcome = .idle

    private let player: LocalPlayer
    private let cast: CastService

    init(player: LocalPlayer, cast: CastService) {
        self.player = player
        self.cast = cast
    }

    // MARK: - Etapp 12: vad spelas var

    /// Vad telefonen spelar.
    var onPhone: NowPlaying { player.nowPlaying }

    /// Vad mottagaren spelar. Mediet är det sviten eller överlämningen
    /// senast laddade; mottagaren lämnar inte ut någon titel av sig själv.
    var onReceiver: NowPlaying {
        NowPlaying(media: lastSentToReceiver,
                   location: .receiver,
                   state: Self.translate(cast.playback.state),
                   position: cast.playback.position,
                   duration: cast.playback.duration)
    }

    /// Den som faktiskt spelar något, när någon gör det. Spelar båda är det
    /// TV:n som räknas: det är den produktägaren tittar på.
    var active: NowPlaying? {
        if onReceiver.isActive { return onReceiver }
        if onPhone.isActive { return onPhone }
        return nil
    }

    /// En rad som går att läsa och att logga, oavsett var något spelar.
    var summary: String {
        guard let active else { return "Inget spelar, varken på telefonen eller på TV:n." }
        return active.summary
    }

    private var lastSentToReceiver: PlayerMedia?

    private static func translate(_ state: CastPlaybackState) -> PlayerState {
        switch state {
        case .playing: return .playing
        case .paused: return .paused
        case .buffering, .loading: return .loading
        case .idle, .unknown: return .idle
        }
    }

    // MARK: - Etapp 13: lämna över

    /// Sant när det finns något på telefonen som går att lämna över, och
    /// mottagaren kan ta emot det.
    var canHandOffToReceiver: Bool {
        obstacleToReceiver == nil
    }

    /// Varför överlämningen till TV:n inte går just nu.
    var obstacleToReceiver: String? {
        guard let media = player.media else { return "Inget spelar på telefonen." }
        if let obstacle = media.handOffObstacle { return obstacle }
        guard cast.canLoadMedia else {
            return "TV:n är inte redo. Anslut till mottagaren först."
        }
        return nil
    }

    /// Flyttar det telefonen spelar till TV:n, från samma position.
    func handOffToReceiver() {
        guard let media = player.media else {
            outcome = .failed(.toReceiver, "Inget spelar på telefonen.")
            return
        }
        if let obstacle = obstacleToReceiver {
            outcome = .failed(.toReceiver, obstacle)
            return
        }
        let at = player.position
        outcome = .handingOver(.toReceiver)
        lastSentToReceiver = media
        // Telefonen slutar spela först: två spelare på samma ljud är inte
        // vad någon vill ha.
        player.pause()
        cast.load(Self.source(from: media, startingAt: at))
        outcome = .done(.toReceiver, at: at)
    }

    /// Varför överlämningen tillbaka till telefonen inte går just nu.
    var obstacleToPhone: String? {
        guard lastSentToReceiver != nil else {
            return "Appen har inte lämnat över något till TV:n i den här sessionen."
        }
        guard onReceiver.state.isActive else { return "Inget spelar på TV:n." }
        return nil
    }

    var canHandOffToPhone: Bool { obstacleToPhone == nil }

    /// Tar tillbaka det TV:n spelar till telefonen, från samma position.
    func handOffToPhone() {
        guard let media = lastSentToReceiver else {
            outcome = .failed(.toPhone, "Appen har inte lämnat över något till TV:n.")
            return
        }
        if let obstacle = obstacleToPhone {
            outcome = .failed(.toPhone, obstacle)
            return
        }
        let at = cast.playback.position
        outcome = .handingOver(.toPhone)
        // Mottagaren stoppas, annars spelar båda.
        cast.stop()
        player.play(media, from: at)
        outcome = .done(.toPhone, at: at)
    }

    /// Sant när mottagaren hamnade nära den överlämnade positionen. Det är
    /// beviset för att överlämningen bar med sig positionen och inte bara
    /// började om.
    func landedNearHandOff() -> Bool {
        guard case let .done(direction, at) = outcome else { return false }
        let observed = direction == .toReceiver ? cast.playback.position : player.position
        guard at > 0 else { return observed >= 0 }
        return abs(observed - at) <= Self.positionTolerance
    }

    private static func source(from media: PlayerMedia,
                               startingAt start: TimeInterval) -> CastMediaSource {
        CastMediaSource(id: media.id,
                        title: media.title,
                        url: media.url,
                        contentType: media.contentType,
                        isLive: media.isLive,
                        // HLS-segmentformatet går inte att läsa ur adressen.
                        // Lämnas odefinierat, som för vilken annan källa som
                        // helst som inte uttryckligen säger något.
                        hlsSegment: .notHLS,
                        startTime: start)
    }
}
#endif
