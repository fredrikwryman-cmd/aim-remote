import Foundation

// Vad appen kan spela, och var. Typerna känner varken AVFoundation eller
// Google Cast: de är det gemensamma språket mellan den lokala spelaren,
// identifieringen och överlämningen till TV:n.
//
// Ligger i App/Player så att båda byggmålen får dem. Allt som kräver Cast
// ligger i App/Cast och är därmed bara med i V2.

/// En sak som går att spela. Adressen hämtas över nätet av den som spelar,
/// vare sig det är telefonen eller mottagaren.
struct PlayerMedia: Identifiable, Equatable, Hashable {
    var id: String
    var title: String
    var url: URL
    /// MIME-typen. Mottagaren behöver den; AVPlayer klarar sig oftast utan.
    var contentType: String
    /// Direktström utan slut.
    var isLive: Bool

    init(id: String,
         title: String,
         url: URL,
         contentType: String,
         isLive: Bool = false) {
        self.id = id
        self.title = title
        self.url = url
        self.contentType = contentType
        self.isLive = isLive
    }

    /// Bara http och https går att lämna över till en mottagare, eftersom
    /// det är TV:n som hämtar strömmen. En lokal fil på telefonen går att
    /// spela i appen men inte att skicka vidare.
    var canHandOff: Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        guard scheme == "http" || scheme == "https" else { return false }
        guard let host = url.host, !host.isEmpty else { return false }
        return !contentType.isEmpty
    }

    /// Varför den inte går att lämna över, när den inte gör det.
    var handOffObstacle: String? {
        guard !canHandOff else { return nil }
        guard let scheme = url.scheme?.lowercased() else {
            return "Adressen saknar protokoll."
        }
        if scheme != "http" && scheme != "https" {
            return "TV:n hämtar själv strömmen över nätet, så en \(scheme)-adress "
                + "går inte att lämna över."
        }
        if url.host?.isEmpty ?? true { return "Adressen saknar värdnamn." }
        return "Mediet saknar MIME-typ, som mottagaren behöver."
    }
}

/// Var något spelas. Behövs för identifieringen: appen och TV:n kan spela
/// samtidigt, och det är inte samma sak.
enum PlayerLocation: String, Equatable {
    case phone
    case receiver

    var label: String {
        switch self {
        case .phone: return "på telefonen"
        case .receiver: return "på TV:n"
        }
    }
}

/// Uppspelningens läge, oberoende av vem som spelar. Speglar både
/// AVPlayer.timeControlStatus och mottagarens rapporterade läge, så att
/// identifieringen kan tala om båda med samma ord.
enum PlayerState: String, Equatable {
    case idle
    case loading
    case playing
    case paused

    var label: String {
        switch self {
        case .idle: return "inget spelar"
        case .loading: return "laddar"
        case .playing: return "spelar"
        case .paused: return "pausad"
        }
    }

    var isActive: Bool { self == .playing || self == .paused || self == .loading }
}

/// Vad som spelas, var, och hur långt det har kommit. Det identifieringen
/// lämnar ut och det överlämningen behöver.
struct NowPlaying: Equatable {
    var media: PlayerMedia?
    var location: PlayerLocation
    var state: PlayerState
    var position: TimeInterval
    var duration: TimeInterval

    init(media: PlayerMedia? = nil,
         location: PlayerLocation,
         state: PlayerState = .idle,
         position: TimeInterval = 0,
         duration: TimeInterval = 0) {
        self.media = media
        self.location = location
        self.state = state
        self.position = position
        self.duration = duration
    }

    var isActive: Bool { media != nil && state.isActive }

    /// Hur mycket som återstår, eller nil för en direktström.
    var remaining: TimeInterval? {
        guard duration > 0 else { return nil }
        return max(duration - position, 0)
    }

    /// En rad som går att visa och att läsa i en logg.
    var summary: String {
        guard let media else { return "Inget spelar \(location.label)." }
        if duration > 0 {
            return String(format: "%@ · %@ %@ · %.0f/%.0f s",
                          media.title, state.label, location.label, position, duration)
        }
        return "\(media.title) · \(state.label) \(location.label)"
    }
}
