import Foundation

// Värdetyper för Cast-prototypen. De innehåller bara sådant som Google Cast
// iOS SDK 4.8.6 faktiskt lämnar ut, och de känner inte till SDK:t: samma typer
// används av testdubbeln i testerna.

/// En upptäckt Cast-mottagare. Fälten motsvarar GCKDevice: `id` är
/// `uniqueID`, `deviceID` är `deviceID`, `model` är `modelName` och `address`
/// sätts bara när `networkAddress.ipAddress` finns.
struct CastDevice: Identifiable, Equatable {
    var id: String
    var name: String
    var model: String?
    var deviceID: String
    var address: String?

    init(id: String, name: String, model: String? = nil, deviceID: String, address: String? = nil) {
        self.id = id
        self.name = name
        self.model = model
        self.deviceID = deviceID
        self.address = address
    }
}

/// Anslutningens läge. Speglar GCKConnectionState plus upptäcktsläget och ett
/// felläge, eftersom testvyn behöver skilja "försökte och föll" från "vilar".
enum CastConnectionState: String, Equatable {
    case idle
    case discovering
    case connecting
    case connected
    case disconnecting
    case failed
}

/// Uppspelningsläget. Speglar GCKMediaPlayerState.
enum CastPlaybackState: String, Equatable {
    case unknown
    case idle
    case playing
    case paused
    case buffering
    case loading
}

/// Det som visas om uppspelningen. Position och duration är sekunder;
/// duration är 0 för en direktström, eftersom SDK:t inte ger någon längd då.
struct CastPlayback: Equatable {
    var state: CastPlaybackState = .unknown
    var position: TimeInterval = 0
    var duration: TimeInterval = 0
    var volume: Float = 0
    var muted: Bool = false

    init(state: CastPlaybackState = .unknown,
         position: TimeInterval = 0,
         duration: TimeInterval = 0,
         volume: Float = 0,
         muted: Bool = false) {
        self.state = state
        self.position = position
        self.duration = duration
        self.volume = volume
        self.muted = muted
    }
}

/// Ett fel, med SDK:ts felkod kvar så att den syns i loggen och i rapporten.
/// Koderna är GCKErrorCode; `code` -1 betyder att felet kom från vårt eget
/// lager och inte från SDK:t.
struct CastFailure: Equatable {
    var code: Int
    var message: String

    init(code: Int, message: String) {
        self.code = code
        self.message = message
    }
}

/// En rad i den diagnostiska loggen: tidsstämpel, text och felkod när det
/// finns en.
struct CastLogLine: Identifiable, Equatable {
    var id: UUID
    var date: Date
    var text: String
    var code: Int?

    init(id: UUID = UUID(), date: Date = Date(), text: String, code: Int? = nil) {
        self.id = id
        self.date = date
        self.text = text
        self.code = code
    }

    private static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "sv_SE")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter.string(from: date)
    }

    /// En rad, avsedd att läsas i testvyn och att klistras in.
    var line: String {
        if let code {
            return "\(Self.stamp(date))  \(text)  [kod \(code)]"
        }
        return "\(Self.stamp(date))  \(text)"
    }
}

/// En mediekälla som testvyn kan ladda. `contentType` är MIME-typen SDK:t får
/// i GCKMediaInformation.
struct CastMediaSource: Identifiable, Equatable {
    var id: String
    var title: String
    var url: URL
    var contentType: String
    var isLive: Bool

    init(id: String, title: String, url: URL, contentType: String, isLive: Bool) {
        self.id = id
        self.title = title
        self.url = url
        self.contentType = contentType
        self.isLive = isLive
    }

    /// Cast-mottagaren hämtar själv adressen över nätet, så bara http och
    /// https går att spela. Allt annat avvisas innan SDK:t anropas.
    var isPlayable: Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        guard scheme == "http" || scheme == "https" else { return false }
        guard let host = url.host, !host.isEmpty else { return false }
        return !contentType.isEmpty
    }
}
