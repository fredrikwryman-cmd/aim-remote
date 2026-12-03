#if CAST_TESTVIEW
import Foundation
import Network
import UIKit

// Det testmotorn behöver veta om omvärlden, bakom små protokoll så att
// enhetstesterna kan mata in påhittade värden i stället för att behöva en
// telefon, ett nätverk och en TV.

// MARK: - Nätverk

/// Vad telefonen är ansluten till. Cast kräver att telefonen och mottagaren
/// ligger på samma lokala nät, så mobildata räcker inte.
enum CastNetworkStatus: String, Equatable, Codable {
    case unknown
    case offline
    case cellular
    case wifi
    case wired
    case other

    var label: String {
        switch self {
        case .unknown: return "okänt"
        case .offline: return "inget nätverk"
        case .cellular: return "mobildata"
        case .wifi: return "wifi"
        case .wired: return "trådbundet"
        case .other: return "annat gränssnitt"
        }
    }

    /// Cast-mottagaren hittas över det lokala nätet. Mobildata duger inte.
    var suitableForCast: Bool { self == .wifi || self == .wired }
}

@MainActor
protocol CastNetworkProbe: AnyObject {
    var status: CastNetworkStatus { get }
    func start()
}

/// Riktig mätning med NWPathMonitor. Läser bara: ingen ny rättighet behövs,
/// och ingenting skickas någonstans.
@MainActor
final class CastPathProbe: CastNetworkProbe {
    private(set) var status: CastNetworkStatus = .unknown
    private let monitor = NWPathMonitor()
    private var started = false
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void = {}) {
        self.onChange = onChange
    }

    func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            let value = Self.describe(path)
            DispatchQueue.main.async {
                guard let self else { return }
                self.status = value
                self.onChange()
            }
        }
        monitor.start(queue: DispatchQueue(label: "se.aim.remote.v2.path"))
    }

    /// `nonisolated`: NWPathMonitor lämnar sitt svar på sin egen kö, inte på
    /// huvudtråden. Funktionen läser bara NWPath och rör ingenting delat, så
    /// den hör inte till huvudtråden. Värdet flyttas dit efteråt.
    nonisolated private static func describe(_ path: NWPath) -> CastNetworkStatus {
        guard path.status == .satisfied else { return .offline }
        if path.usesInterfaceType(.wifi) { return .wifi }
        if path.usesInterfaceType(.wiredEthernet) { return .wired }
        if path.usesInterfaceType(.cellular) { return .cellular }
        return .other
    }
}

// MARK: - Fjärranslutningen, bara läst

/// En läsande vy av fjärranslutningen. Testmotorn får aldrig ändra
/// TVConnection, och med det här protokollet kan den inte heller göra det:
/// det finns ingenting att anropa.
@MainActor
protocol CastRemoteSnapshot: AnyObject {
    var isReady: Bool { get }
    var statusText: String { get }
    var tvName: String { get }
}

/// Adaptern mot den riktiga TVConnection. Läser fyra publicerade värden och
/// anropar ingenting. Finns bara i V2-målet.
@MainActor
final class TVConnectionSnapshot: CastRemoteSnapshot {
    private let connection: TVConnection

    init(connection: TVConnection) {
        self.connection = connection
    }

    var isReady: Bool { connection.ready }
    var statusText: String { connection.status }
    var tvName: String { connection.tvName }
}

// MARK: - Appens uppgifter

/// Appens version, build och inbakade commit. Egen typ så att rapporten går
/// att prova utan ett riktigt bundle.
struct CastBuildInfo: Equatable, Codable {
    var version: String
    var build: String
    var commit: String
    var iosVersion: String

    init(version: String, build: String, commit: String, iosVersion: String) {
        self.version = version
        self.build = build
        self.commit = commit
        self.iosVersion = iosVersion
    }

    /// Läst ur det riktiga bundlet. `TR_COMMIT` bakas in av CI; vid ett
    /// lokalt bygge är den tom och redovisas som okänd i stället för att
    /// gissas.
    static func current(bundle: Bundle = .main,
                        systemVersion: String = UIDevice.current.systemVersion) -> CastBuildInfo {
        func string(_ key: String) -> String {
            let value = bundle.object(forInfoDictionaryKey: key) as? String ?? ""
            return value.isEmpty ? "okänd" : value
        }
        return CastBuildInfo(version: string("CFBundleShortVersionString"),
                             build: string("CFBundleVersion"),
                             commit: string("TR_COMMIT"),
                             iosVersion: systemVersion)
    }

    var versionLine: String { "\(version) (\(build))" }
}

// MARK: - Sviten minne mellan momenten

/// Värden som ett moment sparar och ett senare moment läser: ursprunglig
/// volym, positionsbaslinjer, sessions-id före och efter. Egen klass så att
/// momentens stängningar kan dela dem.
@MainActor
final class CastSuiteContext {
    /// Mottagaren sviten valde, och den som sparas till nästa körning.
    var chosenDevice: CastDevice?

    /// Volymen som den var innan sviten rörde den. Återställningen läser den.
    var originalVolume: Float?
    var originalMuted: Bool?
    var volumeTarget: Float?
    var volumeRestored = false

    // Korrelation: vilket begäran-id ett moment väntar på, och hur många
    // färska mottagarrapporter som fanns när kommandot skickades. Ett moment
    // får bara godkännas på sitt EGET svar och på en rapport som kommit
    // EFTER att kommandot gick.
    var volumeRequestID: Int?
    var volumeReportsAtSend = 0
    var restoreRequestID: Int?
    var restoreReportsAtSend = 0
    /// Mediestatusräknarna när volymkommandona skickades. Den andra
    /// beviskanalen för att mottagaren verkligen ändrade volymen.
    var mediaReportsAtVolume = 0
    var mediaReportsAtRestore = 0

    var seekRequestID: Int?
    var seekFromPosition: Double = 0
    var mediaReportsAtSeek = 0

    var loadRequestID: Int?
    var stopRequestID: Int?
    var mediaReportsAtStop = 0

    /// Produktägaren har läst och bekräftat bakgrundsinstruktionen.
    var backgroundAcknowledged = false

    /// Positionsbaslinjer för momenten som bevisar att positionen rör sig.
    var positionBaseline: Double = 0
    var pausedPosition: Double = 0
    var seekTarget: Double = 0
    var mp4Duration: Double = 0

    /// HLS kan vara en direktström. Då finns ingen duration och ingen seek.
    var hlsIsLive = false

    /// Sessions-id före och efter den kontrollerade omstarten, så att en ny
    /// session går att bevisa vara ny.
    var sessionIDBeforeEnd: String?
    var sessionOriginAfterReconnect: CastSessionOrigin?

    /// Fjärranslutningens läge när sviten läste av det.
    var remoteWasReady = false

    /// Positionen när produktägaren lämnade appen, för bakgrundsmomentet.
    var backgroundPosition: Double = 0
    var backgroundVisited = false

    /// Hur många gånger produktägaren har ombetts välja mottagare.
    var choiceRequested = false

    /// Var den senast valda mottagaren sparas. Egen nyckel i appens egen
    /// UserDefaults: ingenting av det här rör App Group eller nyckelringen.
    static let lastReceiverKey = "tr.cast.lastReceiverID"

    /// Utbytbar så att testerna inte skriver i appens riktiga inställningar.
    var defaults: UserDefaults = .standard

    func rememberReceiver(_ device: CastDevice) {
        chosenDevice = device
        defaults.set(device.id, forKey: Self.lastReceiverKey)
    }

    func rememberedReceiverID() -> String? {
        defaults.string(forKey: Self.lastReceiverKey)
    }

    /// Vilken mottagare sviten ska ansluta till, eller inget när valet måste
    /// göras av produktägaren.
    ///
    /// Direktivet är tydligt: anslut aldrig till en godtycklig mottagare. En
    /// enda upptäckt mottagare är inte godtycklig. Flera utan ett sparat val
    /// är det.
    func receiver(among devices: [CastDevice]) -> CastDevice? {
        if let chosenDevice, devices.contains(where: { $0.id == chosenDevice.id }) {
            return devices.first { $0.id == chosenDevice.id }
        }
        if let remembered = rememberedReceiverID(),
           let match = devices.first(where: { $0.id == remembered }) {
            return match
        }
        if devices.count == 1 { return devices[0] }
        return nil
    }

    func reset() {
        originalVolume = nil
        originalMuted = nil
        volumeTarget = nil
        volumeRestored = false
        volumeRequestID = nil
        volumeReportsAtSend = 0
        restoreRequestID = nil
        restoreReportsAtSend = 0
        mediaReportsAtVolume = 0
        mediaReportsAtRestore = 0
        seekRequestID = nil
        seekFromPosition = 0
        mediaReportsAtSeek = 0
        loadRequestID = nil
        stopRequestID = nil
        mediaReportsAtStop = 0
        backgroundAcknowledged = false
        positionBaseline = 0
        pausedPosition = 0
        seekTarget = 0
        mp4Duration = 0
        hlsIsLive = false
        sessionIDBeforeEnd = nil
        sessionOriginAfterReconnect = nil
        remoteWasReady = false
        backgroundPosition = 0
        backgroundVisited = false
        choiceRequested = false
    }
}
#endif
