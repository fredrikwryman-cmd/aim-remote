import Foundation
import Combine

/// Tunt lager mellan testvyn och Google Cast. Tjänsten äger UI-tillståndet,
/// den diagnostiska loggen och reglerna för vad som får skickas när; SDK:t
/// ligger bakom `CastEngine` och går att byta mot en testdubbel.
///
/// Tjänsten vet ingenting om TVConnection och det egna fjärrprotokollet. De
/// två kan vara aktiva samtidigt, med egna statusar och egna fel, och ingen
/// koppling sparas mellan en TV och en Cast-enhet.
@MainActor
final class CastService: ObservableObject {
    /// Hur en tidsgräns läggs på kö. Utbytbar så att testerna kan kalla fram
    /// den själva i stället för att vänta i verklig tid. Samma mönster som
    /// ReconnectCoordinator: en stängning på huvudkön, eftersom
    /// MainActor.assumeIsolated finns först i iOS 17 och appen går ned till
    /// 16.4.
    typealias Schedule = (Double, @escaping () -> Void) -> Void

    /// Hur länge en anslutning får vara tyst innan den räknas som fallen.
    static let connectTimeout: Double = 15

    /// Egna felkoder. GCKErrorCode börjar på 0, så de egna är negativa och
    /// går inte att blanda ihop med SDK:ts.
    enum Code {
        static let local = -1
        static let disabled = -2
        static let invalidSource = -3
        static let timeout = -4
    }

    @Published private(set) var devices: [CastDevice] = []
    @Published private(set) var connection: CastConnectionState = .idle
    @Published private(set) var device: CastDevice?
    @Published private(set) var playback = CastPlayback()
    @Published private(set) var failure: CastFailure?
    @Published private(set) var log: [CastLogLine] = []
    @Published private(set) var initialized = false

    /// Av när CAST_TESTVIEW inte är kompilerad in. Då initieras SDK:t aldrig
    /// och inga kommandon skickas.
    let enabled: Bool

    static let logLimit = 200

    private let engine: CastEngine
    private let schedule: Schedule
    private let now: () -> Date

    /// Enheten vi väntar på svar från. Tidsgränsen läser den.
    private var pendingDeviceID: String?
    /// Räknare som gör en gammal köad tidsgräns verkningslös.
    private var generation = 0
    /// Källan som senast laddades, så att en upprepad laddning kan avvisas.
    private var loadedSourceID: String?
    /// Senast skickade transportkommando. Nollställs först när mottagaren
    /// svarar med ett nytt uppspelningsläge, så att samma kommando inte
    /// skickas om medan vi väntar på svaret.
    private var sentCommand: String?

    init(engine: CastEngine,
         enabled: Bool = CastFeature.testViewCompiledIn,
         now: @escaping () -> Date = Date.init,
         schedule: Schedule? = nil) {
        self.engine = engine
        self.enabled = enabled
        self.now = now
        self.schedule = schedule ?? { delay, work in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
        engine.delegate = self
        if !enabled {
            record("Cast är avstängd: CAST_TESTVIEW är inte kompilerad in.", code: Code.disabled)
        }
    }

    // MARK: - Livscykel

    /// Initierar Cast-kontexten. Google dokumenterar att kontexten ska
    /// initieras tidigt i appens livscykel, så den anropas från appdelegaten
    /// när flaggan är på, inte när testvyn öppnas.
    func start() {
        guard enabled else {
            record("start ignorerad: Cast är avstängd.", code: Code.disabled)
            return
        }
        guard !initialized else {
            record("start ignorerad: redan initierad.")
            return
        }
        do {
            try engine.initializeIfNeeded()
            initialized = true
            record("Cast-kontexten initierad.")
        } catch let error as CastEngineError {
            fail(error.failure)
        } catch {
            fail(CastFailure(code: Code.local, message: error.localizedDescription))
        }
    }

    func startDiscovery() {
        guard ready(for: "startDiscovery") else { return }
        guard connection != .discovering else {
            record("startDiscovery ignorerad: letar redan.")
            return
        }
        if connection == .idle || connection == .failed {
            connection = .discovering
        }
        engine.startDiscovery()
        record("Letar efter mottagare.")
    }

    func stopDiscovery() {
        guard ready(for: "stopDiscovery") else { return }
        engine.stopDiscovery()
        if connection == .discovering { connection = .idle }
        record("Slutade leta.")
    }

    // MARK: - Anslutning

    func connect(to selected: CastDevice) {
        guard ready(for: "connect") else { return }
        if connection == .connecting {
            record("connect ignorerad: en anslutning pågår redan.")
            return
        }
        if connection == .connected, device?.id == selected.id {
            record("connect ignorerad: redan ansluten till \(selected.name).")
            return
        }
        guard devices.contains(where: { $0.id == selected.id }) else {
            fail(CastFailure(code: Code.local,
                             message: "Enheten \(selected.name) finns inte bland de upptäckta."))
            return
        }
        failure = nil
        device = selected
        pendingDeviceID = selected.id
        connection = .connecting
        record("Ansluter till \(selected.name) · \(selected.id).")
        guard engine.connect(deviceID: selected.id) else {
            pendingDeviceID = nil
            connection = .failed
            fail(CastFailure(code: Code.local,
                             message: "SDK:t tog inte emot anslutningen till \(selected.name)."))
            return
        }
        armTimeout(for: selected)
    }

    func disconnect() {
        guard ready(for: "disconnect") else { return }
        guard connection == .connected || connection == .connecting else {
            record("disconnect ignorerad: ingen anslutning.")
            return
        }
        pendingDeviceID = nil
        generation += 1
        connection = .disconnecting
        record("Kopplar från.")
        engine.disconnect()
    }

    /// Avslutar sessionen på mottagaren, inte bara den egna anslutningen.
    func endSession() {
        guard ready(for: "endSession") else { return }
        guard connection == .connected else {
            record("endSession ignorerad: ingen session.")
            return
        }
        pendingDeviceID = nil
        generation += 1
        connection = .disconnecting
        record("Avslutar sessionen.")
        engine.endSession()
    }

    private func armTimeout(for selected: CastDevice) {
        generation += 1
        let token = generation
        let id = selected.id
        schedule(Self.connectTimeout) { [weak self] in
            guard let self, self.generation == token else { return }
            guard self.pendingDeviceID == id, self.connection == .connecting else { return }
            self.pendingDeviceID = nil
            self.connection = .failed
            self.engine.disconnect()
            self.fail(CastFailure(code: Code.timeout,
                                  message: "Tidsgränsen gick ut för \(selected.name)."))
        }
    }

    // MARK: - Media

    func load(_ source: CastMediaSource) {
        guard ready(for: "load") else { return }
        guard connection == .connected else {
            fail(CastFailure(code: Code.local, message: "Ingen session: ingenting laddas."))
            return
        }
        guard source.isPlayable else {
            fail(CastFailure(code: Code.invalidSource,
                             message: "Ogiltig mediekälla: \(source.url.absoluteString)"))
            return
        }
        if loadedSourceID == source.id, playback.state == .loading {
            record("load ignorerad: \(source.title) laddas redan.")
            return
        }
        failure = nil
        loadedSourceID = source.id
        playback.state = .loading
        record("Laddar \(source.title) · \(source.contentType)\(source.isLive ? " · direkt" : "").")
        engine.load(source)
    }

    func play() {
        guard command("play", allowed: [.paused, .idle, .buffering, .unknown]) else { return }
        engine.play()
    }

    func pause() {
        guard command("pause", allowed: [.playing, .buffering]) else { return }
        engine.pause()
    }

    func stop() {
        guard command("stop", allowed: [.playing, .paused, .buffering, .loading]) else { return }
        loadedSourceID = nil
        engine.stop()
    }

    func seek(to position: Double) {
        guard ready(for: "seek") else { return }
        guard connection == .connected else {
            record("seek ignorerad: ingen session.")
            return
        }
        guard position >= 0 else {
            fail(CastFailure(code: Code.invalidSource, message: "Sökning till negativ position."))
            return
        }
        record(String(format: "Söker till %.1f s.", position))
        engine.seek(to: position)
    }

    func setVolume(_ volume: Float) {
        guard ready(for: "setVolume") else { return }
        guard connection == .connected else {
            record("setVolume ignorerad: ingen session.")
            return
        }
        let clamped = min(max(volume, 0), 1)
        record(String(format: "Volym %.2f.", clamped))
        engine.setVolume(clamped)
    }

    func refreshStatus() {
        guard ready(for: "refreshStatus") else { return }
        guard connection == .connected else { return }
        engine.refreshStatus()
    }

    // MARK: - Logg

    func clearLog() {
        log = []
    }

    /// Loggen som text, äldst först, avsedd att läsas och klistras in.
    var logText: String {
        guard !log.isEmpty else { return "Loggen är tom." }
        return log.map(\.line).joined(separator: "\n")
    }

    // MARK: - Internt

    /// Sant när ett kommando får gå vidare. Avstängd flagga stoppar allt, och
    /// allt som stoppas skrivs i loggen.
    private func ready(for action: String) -> Bool {
        guard enabled else {
            record("\(action) ignorerad: Cast är avstängd.", code: Code.disabled)
            return false
        }
        guard initialized else {
            record("\(action) ignorerad: Cast-kontexten är inte initierad.", code: Code.local)
            return false
        }
        return true
    }

    /// Gemensam kontroll för play, pause och stop: ansluten, och i ett läge
    /// där kommandot betyder något. Ett upprepat kommando skrivs i loggen och
    /// skickas inte vidare.
    private func command(_ action: String, allowed: Set<CastPlaybackState>) -> Bool {
        guard ready(for: action) else { return false }
        guard connection == .connected else {
            record("\(action) ignorerad: ingen session.")
            return false
        }
        guard allowed.contains(playback.state) else {
            record("\(action) ignorerad: läget är redan \(playback.state.rawValue).")
            return false
        }
        // Mottagaren svarar med ett nytt läge när kommandot gått fram. Innan
        // dess står `playback.state` kvar på det gamla, och utan den här
        // vakten hade ett andra tryck skickat samma kommando igen.
        guard sentCommand != action else {
            record("\(action) ignorerad: redan skickad, väntar på mottagarens svar.")
            return false
        }
        sentCommand = action
        record("\(action).")
        return true
    }

    private func fail(_ value: CastFailure) {
        failure = value
        record(value.message, code: value.code)
    }

    private func record(_ text: String, code: Int? = nil) {
        log.append(CastLogLine(date: now(), text: text, code: code))
        if log.count > Self.logLimit {
            log.removeFirst(log.count - Self.logLimit)
        }
    }
}

// MARK: - Svar från SDK:t

extension CastService: CastEngineDelegate {
    func castEngine(_ engine: CastEngine, didUpdateDevices devices: [CastDevice]) {
        self.devices = devices
        record("Mottagarlista: \(devices.count) enhet\(devices.count == 1 ? "" : "er").")
    }

    func castEngine(_ engine: CastEngine,
                    didChangeConnection state: CastConnectionState,
                    device: CastDevice?) {
        connection = state
        if let device { self.device = device }
        switch state {
        case .connected:
            pendingDeviceID = nil
            generation += 1
            failure = nil
            record("Ansluten till \(self.device?.name ?? "okänd mottagare").")
        case .idle:
            pendingDeviceID = nil
            generation += 1
            self.device = nil
            loadedSourceID = nil
            sentCommand = nil
            playback = CastPlayback()
            record("Frånkopplad.")
        case .failed:
            pendingDeviceID = nil
            generation += 1
            record("Anslutningen föll.")
        case .connecting, .discovering, .disconnecting:
            record("Läge: \(state.rawValue).")
        }
    }

    func castEngine(_ engine: CastEngine, didUpdatePlayback playback: CastPlayback) {
        // Nytt läge betyder att mottagaren svarat: nästa kommando får gå.
        if playback.state != self.playback.state { sentCommand = nil }
        self.playback = playback
        record(String(format: "Uppspelning: %@ · %.1f/%.1f s · volym %.2f%@",
                      playback.state.rawValue,
                      playback.position,
                      playback.duration,
                      playback.volume,
                      playback.muted ? " · tystad" : ""))
    }

    func castEngine(_ engine: CastEngine, didFail failure: CastFailure) {
        fail(failure)
    }

    func castEngine(_ engine: CastEngine, didLog text: String, code: Int?) {
        record(text, code: code)
    }
}
