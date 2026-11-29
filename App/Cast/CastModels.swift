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

/// Anslutningens läge.
///
/// `connected` betyder bara att sessionslagret rapporterar en session. Det
/// säger ingenting om att mottagaren kan ta emot media: det står i
/// `CastReceiverReadiness`. Direktiv 03D: ansluten status får inte ensam
/// innebära att medieladdning är tillgänglig.
///
/// `suspended` motsvarar GCKSessionManagerListener
/// `sessionManager:didSuspendSession:withReason:`. Läget fanns inte före 03D,
/// vilket var orsaken till att testvyn visade "ansluten" medan sessionen i
/// själva verket vilade.
enum CastConnectionState: String, Equatable {
    case idle
    case discovering
    case connecting
    case connected
    case suspended
    case disconnecting
    case failed
}

/// Varför sessionen vilar. Värdena är GCKConnectionSuspendReason i
/// GCKCommon.h, SDK 4.8.6: Unknown -1, None 0, AppBackgrounded 1,
/// NetworkError 2, NetworkNotReachable 3, AppTerminated 4.
///
/// Skäl 1 är det produktägaren såg i den fysiska testningen.
enum CastSuspendReason: Int, Equatable {
    case unknown = -1
    case none = 0
    case appBackgrounded = 1
    case networkError = 2
    case networkNotReachable = 3
    case appTerminated = 4

    /// Översätter SDK:ts värde. Ett värde Google lägger till senare blir
    /// `unknown` i stället för att tappas bort. Egen metod och inte en
    /// `init(rawValue:)`, eftersom den senare krockar med den Swift
    /// synthesiserar för en RawRepresentable.
    static func from(_ raw: Int) -> CastSuspendReason {
        CastSuspendReason(rawValue: raw) ?? .unknown
    }

    /// Googles egen benämning, så att loggen går att jämföra med deras
    /// dokumentation.
    var name: String {
        switch self {
        case .unknown: return "Unknown"
        case .none: return "None"
        case .appBackgrounded: return "AppBackgrounded"
        case .networkError: return "NetworkError"
        case .networkNotReachable: return "NetworkNotReachable"
        case .appTerminated: return "AppTerminated"
        }
    }

    /// Samma sak på svenska, för testvyn.
    var label: String {
        switch self {
        case .unknown: return "okänt skäl"
        case .none: return "inget skäl angivet"
        case .appBackgrounded: return "appen gick i bakgrunden"
        case .networkError: return "nätverksfel"
        case .networkNotReachable: return "nätverket gick inte att nå"
        case .appTerminated: return "appen avslutades"
        }
    }
}

/// Om mottagaren går att skicka media till.
///
/// Skild från `CastConnectionState` med avsikt: en session kan finnas utan att
/// GCKRemoteMediaClient gör det, och då får ingen load skickas.
enum CastReceiverReadiness: String, Equatable {
    /// Ingen mediekanal. Inga mediekommandon får skickas.
    case unavailable
    /// Sessionen finns men mediekanalen är inte klar.
    case preparing
    /// Mediekanalen finns. Media går att ladda.
    case ready

    var label: String {
        switch self {
        case .unavailable: return "ingen mediekanal"
        case .preparing: return "förbereder"
        case .ready: return "klar"
        }
    }

    var canLoadMedia: Bool { self == .ready }
}

/// Hur den aktuella sessionen kom till. Skiljer en ny mottagarsession från
/// att SDK:t anslöt till en som redan fanns, vilket behövs för att kunna
/// bevisa att en gammal sessionsreferens inte återanvänds.
enum CastSessionOrigin: String, Equatable, Codable {
    /// `sessionManager:didStartSession:` — en ny session startades.
    case started
    /// `sessionManager:didResumeSession:` — SDK:t anslöt till en befintlig.
    case resumed

    var label: String {
        switch self {
        case .started: return "ny session"
        case .resumed: return "återupptagen"
        }
    }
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

/// Varför uppspelningen är i läget idle. Motsvarar GCKMediaIdleReason i
/// SDK 4.8.6: None 0, Finished 1, Cancelled 2, Interrupted 3, Error 4.
///
/// Direktiv 03G: en ström som tagit slut av sig själv måste gå att skilja
/// från en som stoppats av ett kommando. Utan skälet är båda bara "idle".
enum CastIdleReason: Int, Equatable {
    case none = 0
    case finished = 1
    case cancelled = 2
    case interrupted = 3
    case error = 4

    static func from(_ raw: Int) -> CastIdleReason {
        CastIdleReason(rawValue: raw) ?? .none
    }

    var label: String {
        switch self {
        case .none: return "inget skäl angivet"
        case .finished: return "strömmen tog slut"
        case .cancelled: return "stoppad av ett kommando"
        case .interrupted: return "avbruten av en ny laddning"
        case .error: return "fel hos mottagaren"
        }
    }

    /// Sant när uppspelningen tog slut av sig själv och inget kommando
    /// behövde skickas.
    var endedOnItsOwn: Bool { self == .finished }
}

/// Det som visas om uppspelningen. Position och duration är sekunder;
/// duration är 0 för en direktström, eftersom SDK:t inte ger någon längd då.
struct CastPlayback: Equatable {
    var state: CastPlaybackState = .unknown
    var position: TimeInterval = 0
    var duration: TimeInterval = 0
    var volume: Float = 0
    var muted: Bool = false
    /// Bara meningsfullt när `state` är `idle`.
    var idleReason: CastIdleReason = .none

    init(state: CastPlaybackState = .unknown,
         position: TimeInterval = 0,
         duration: TimeInterval = 0,
         volume: Float = 0,
         muted: Bool = false,
         idleReason: CastIdleReason = .none) {
        self.state = state
        self.position = position
        self.duration = duration
        self.volume = volume
        self.muted = muted
        self.idleReason = idleReason
    }

    /// Sant när strömmen tog slut av sig själv. Då finns ingenting att
    /// stoppa, och ett stoppkommando skulle bli en begäran utan mening.
    var endedOnItsOwn: Bool { state == .idle && idleReason.endedOnItsOwn }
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

    /// Felkoden med en begriplig beskrivning, för testvyn.
    var explained: String {
        guard let meaning = CastErrorCode.meaning(code) else {
            return "[\(code)] \(message)"
        }
        return "[\(code)] \(message)\n\(meaning)"
    }
}

/// GCKErrorCode-värden ur GCKError.h i SDK 4.8.6. Bara de koder den här
/// koden faktiskt resonerar om står här; de är avlästa ur Googles
/// referenssida för 4.8.6 och inte gissade. Numreringen har ändrats mellan
/// SDK-versioner, så värden från en annan version får inte användas.
enum CastErrorCode {
    static let networkError = 1
    static let timeout = 2
    static let cancelled = 5
    static let replaced = 6
    static let applicationNotFound = 20
    static let applicationNotRunning = 21
    static let sessionIsNotActive = 29
    static let mediaLoadFailed = 30
    static let invalidMediaPlayerState = 31
    static let noMediaSession = 32
    static let appDidEnterBackground = 91
    static let disconnected = 92
    static let applicationNotRunningWithNamespaceMismatched = 104
    static let applicationNotRunningWhenResumed = 105
    static let applicationNotRunningForJoin = 106
    static let applicationNotRunningForJoinWhenReconnecting = 107
    /// Hittad genom att läsa GCKError.h i den installerade 4.8.6, inte i
    /// dokumentationen: Googles referenssida listar den inte.
    static let applicationNotRunningWithApplicationIDMismatch = 108

    /// Koder som betyder att mottagarappen inte längre går att ansluta till
    /// igen. Den gamla sessionen är då död och får inte återanvändas: en ny
    /// mottagarsession måste startas, och bara när användaren ber om det.
    ///
    /// 106 är koden produktägaren fick i den fysiska testningen.
    static let cannotRejoin: Set<Int> = [
        applicationNotFound,
        applicationNotRunning,
        sessionIsNotActive,
        applicationNotRunningWithNamespaceMismatched,
        applicationNotRunningWhenResumed,
        applicationNotRunningForJoin,
        applicationNotRunningForJoinWhenReconnecting,
        applicationNotRunningWithApplicationIDMismatch
    ]

    /// Googles dokumenterade betydelse, kortfattat på svenska.
    static func meaning(_ code: Int) -> String? {
        switch code {
        case networkError: return "Nätverksfel mot mottagaren."
        case timeout: return "Begäran hann inte bli klar."
        case cancelled: return "Begäran avbröts, troligen av en annan åtgärd."
        case replaced: return "Begäran ersattes av en nyare av samma slag."
        case applicationNotFound: return "Mottagarappen hittades inte."
        case applicationNotRunning: return "Mottagarappen körs inte."
        case sessionIsNotActive: return "Sessionen är inte aktiv."
        case mediaLoadFailed: return "Mottagaren kunde inte ladda mediet."
        case invalidMediaPlayerState: return "Kommandot passar inte uppspelningsläget."
        case noMediaSession: return "Ingen mediesession finns."
        case appDidEnterBackground: return "Appen gick i bakgrunden."
        case disconnected: return "Anslutningen bröts."
        case applicationNotRunningWithNamespaceMismatched:
            return "Mottagarappen körs inte: namnrymderna stämmer inte."
        case applicationNotRunningWhenResumed:
            return "Mottagarappen körde inte när sessionen skulle återupptas."
        case applicationNotRunningForJoin:
            return "Mottagarappen körs inte och går inte att ansluta till. "
                + "Starta en ny session i stället för att återansluta."
        case applicationNotRunningForJoinWhenReconnecting:
            return "Mottagarappen gick inte att ansluta till vid återanslutning."
        case applicationNotRunningWithApplicationIDMismatch:
            return "Mottagarappen körs, men med ett annat app-id än det vi begärde."
        default: return nil
        }
    }
}

/// En begäran skickad till mottagaren och vad den ledde till. Motsvarar
/// GCKRequest och dess GCKRequestDelegate-svar. Finns för att ett
/// mediekommando annars inte går att följa: före 03D loggades bara fel, så en
/// load som lyckades syntes aldrig.
struct CastRequestUpdate: Equatable {
    enum Outcome: Equatable {
        case sent
        case completed
        case failed(CastFailure)
        case aborted(reason: Int)
    }

    var id: Int
    var kind: String
    var outcome: Outcome
    /// Sessionen begäran skickades i. En bekräftelse som kommer in efter att
    /// sessionen bytts säger ingenting om den nya sessionen, och ett
    /// testmoment får inte godkännas på den.
    var sessionID: String?

    init(id: Int, kind: String, outcome: Outcome, sessionID: String? = nil) {
        self.id = id
        self.kind = kind
        self.outcome = outcome
        self.sessionID = sessionID
    }

    /// Raden som hamnar i loggen.
    var line: String {
        switch outcome {
        case .sent:
            return "\(kind): begäran \(id) skickad."
        case .completed:
            return "\(kind): begäran \(id) bekräftad av mottagaren."
        case let .failed(failure):
            return "\(kind): begäran \(id) misslyckades. \(failure.message)"
        case let .aborted(reason):
            return "\(kind): begäran \(id) avbröts, skäl \(reason)."
        }
    }

    /// Kort text för raden "senaste bekräftade resultat" i testvyn.
    var summary: String {
        switch outcome {
        case .sent: return "\(kind) · skickad, inget svar än"
        case .completed: return "\(kind) · bekräftad"
        case let .failed(failure): return "\(kind) · fel [\(failure.code)]"
        case let .aborted(reason): return "\(kind) · avbruten (skäl \(reason))"
        }
    }

    var failure: CastFailure? {
        if case let .failed(value) = outcome { return value }
        return nil
    }
}

/// Vad mottagaren själv har rapporterat. Skiljer färsk återkoppling från ett
/// cachat eller lokalt satt värde, vilket är hela grunden för att ett
/// testmoment ska kunna bevisa något.
///
/// Direktiv 03F: volymtestet godkändes på en oförändrad volym, och
/// seek-momenten godkändes på en position som ännu inte hade uppdaterats.
/// Båda berodde på att det inte gick att se skillnad på "mottagaren säger
/// det här nu" och "så här stod det sist".
enum CastReceiverUpdate: Equatable {
    /// `GCKRemoteMediaClientListener didUpdateMediaStatus`.
    case mediaStatus
    /// `GCKSessionManagerListener session:didReceiveDeviceVolume:muted:`.
    case deviceVolume(volume: Float, muted: Bool)
}

/// Hur HLS-segmenten är paketerade. Motsvarar GCKHLSVideoSegmentFormat i
/// SDK 4.8.6: Undefined 0, MPEG2_TS 1, FMP4 2. Fältet finns på
/// GCKMediaInformation sedan 4.6.0.
///
/// Behövs eftersom HLS-testkällan har fragmenterade MP4-segment. Google
/// dokumenterar inte vad mottagaren gör när fältet lämnas Undefined, så det
/// sätts uttryckligen.
enum CastHLSSegment: String, Equatable {
    /// Inte HLS. Motsvarar Undefined.
    case notHLS
    case mpeg2TS
    case fragmentedMP4
}

/// En mediekälla som testvyn kan ladda. `contentType` är MIME-typen SDK:t får
/// i GCKMediaInformation.
struct CastMediaSource: Identifiable, Equatable {
    var id: String
    var title: String
    var url: URL
    var contentType: String
    var isLive: Bool
    var hlsSegment: CastHLSSegment
    /// Var mottagaren ska börja spela. Behövs för överlämningen: det som
    /// spelas på telefonen ska fortsätta på samma ställe på TV:n, inte börja
    /// om. 0 betyder från början.
    var startTime: TimeInterval

    init(id: String,
         title: String,
         url: URL,
         contentType: String,
         isLive: Bool,
         hlsSegment: CastHLSSegment = .notHLS,
         startTime: TimeInterval = 0) {
        self.id = id
        self.title = title
        self.url = url
        self.contentType = contentType
        self.isLive = isLive
        self.hlsSegment = hlsSegment
        self.startTime = startTime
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

/// Var i det sekventiella testflödet produktägaren står, räknat ur verkligt
/// tillstånd och inte ur en räknare. Testvyn visar `instruction` så att det
/// inte går att gissa fel om vad som ska göras eller vad som måste stoppas
/// först.
enum CastTestStep: Equatable {
    case initialize
    case discover
    case connect
    case connecting
    case confirmSession
    case loadMP4
    case loadHLS
    case transport
    case endSession
    case reconnect
    case suspendedWaiting
    case ending

    /// Stegets nummer i direktivets sjustegsflöde, när det har ett.
    var number: Int? {
        switch self {
        case .discover: return 1
        case .connect, .connecting: return 2
        case .confirmSession: return 3
        case .loadMP4: return 4
        case .loadHLS: return 5
        case .transport: return 6
        case .endSession: return 7
        case .initialize, .reconnect, .suspendedWaiting, .ending: return nil
        }
    }

    var title: String {
        switch self {
        case .initialize: return "SDK:t är inte initierat"
        case .discover: return "Leta efter TV"
        case .connect: return "Välj och anslut"
        case .connecting: return "Ansluter"
        case .confirmSession: return "Bekräfta användbar session"
        case .loadMP4: return "Testa MP4"
        case .loadHLS: return "Testa HLS"
        case .transport: return "Testa uppspelningskontroller"
        case .endSession: return "Avsluta session"
        case .reconnect: return "Sessionen är död"
        case .suspendedWaiting: return "Sessionen vilar"
        case .ending: return "Avslutar"
        }
    }

    var instruction: String {
        switch self {
        case .initialize:
            return "Starta om appen. Cast-kontexten initieras när appen startar."
        case .discover:
            return "Tryck Leta. Ha TV:n påslagen och på samma wifi som telefonen."
        case .connect:
            return "Tryck på TV:n i listan. Sluta inte leta först: det behövs inte."
        case .connecting:
            return "Vänta. Faller det, visas felet här och du kan försöka igen."
        case .confirmSession:
            return "Sessionen finns men mottagaren är inte redo än. Vänta några "
                + "sekunder. Står det kvar: avsluta sessionen och anslut igen."
        case .loadMP4:
            return "Tryck Spela MP4. Titeln ska dyka upp på TV:n inom några sekunder."
        case .loadHLS:
            return "Tryck Stoppa först, sedan Spela HLS. Två källor kan inte spelas samtidigt."
        case .transport:
            return "Prova Pausa, Spela och Sök. Knapparna är släckta när läget inte tillåter dem."
        case .endSession:
            return "Allt är testat. Tryck Avsluta session, så stoppas mottagarappen."
        case .reconnect:
            return "Mottagarappen går inte att ansluta till igen. Tryck Anslut igen "
                + "för en ny session. Syns inte TV:n: tryck Leta först."
        case .suspendedWaiting:
            return "Appen var i bakgrunden, så sessionen vilar. Vänta medan SDK:t "
                + "återupptar den. Lyckas det inte, anslut igen."
        case .ending:
            return "Vänta medan sessionen avslutas."
        }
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
