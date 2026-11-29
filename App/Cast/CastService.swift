import Foundation
import Combine

/// Tunt lager mellan testvyn och Google Cast. Tjänsten äger UI-tillståndet,
/// den diagnostiska loggen och reglerna för vad som får skickas när; SDK:t
/// ligger bakom `CastEngine` och går att byta mot en testdubbel.
///
/// Tjänsten vet ingenting om TVConnection och det egna fjärrprotokollet. De
/// två kan vara aktiva samtidigt, med egna statusar och egna fel, och ingen
/// koppling sparas mellan en TV och en Cast-enhet.
///
/// Direktiv 03D: tre lägen hålls åtskilda. `devices` är upptäckta mottagare,
/// `connection` är anslutningens läge och `readiness` är om mottagaren kan ta
/// emot media. Ett mediekommando kräver båda de två senare, och beredskapen
/// läses dessutom direkt ur SDK:t innan kommandot går.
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

    /// Hur länge en begäran till mottagaren får vara obesvarad innan den
    /// redovisas som obesvarad. Begäran avbryts inte: SDK:t äger den, och en
    /// sen bekräftelse ska fortfarande kunna loggas.
    static let requestTimeout: Double = 20

    /// Hur många anslutningsförsök i rad som får göras mot samma mottagare
    /// utan att någon lyckas. Skyddar mot en oändlig återanslutningsslinga:
    /// efter taket måste användaren leta efter mottagare igen.
    static let connectAttemptLimit = 3

    /// Egna felkoder. GCKErrorCode börjar på 0, så de egna är negativa och
    /// går inte att blanda ihop med SDK:ts.
    enum Code {
        static let local = -1
        static let disabled = -2
        static let invalidSource = -3
        static let timeout = -4
        static let notReady = -5
        static let staleSession = -6
        static let attemptLimit = -7
    }

    @Published private(set) var devices: [CastDevice] = []
    @Published private(set) var connection: CastConnectionState = .idle
    @Published private(set) var readiness: CastReceiverReadiness = .unavailable
    @Published private(set) var device: CastDevice?
    @Published private(set) var playback = CastPlayback()
    @Published private(set) var failure: CastFailure?
    @Published private(set) var log: [CastLogLine] = []
    @Published private(set) var initialized = false

    /// Varför sessionen vilar, när den gör det.
    @Published private(set) var suspendReason: CastSuspendReason?
    /// Senaste kommandot som skickades till mottagaren.
    @Published private(set) var lastCommand: String?
    /// Senaste svaret mottagaren faktiskt bekräftade eller avvisade.
    @Published private(set) var lastResult: CastRequestUpdate?
    /// Den begäran som senast SKICKADES. Sätts synkront när kommandot går
    /// iväg, så ett testmoment kan plocka upp exakt sitt eget begäran-id och
    /// sedan vänta på just det svaret. Utan den kunde ett moment godkännas
    /// på ett tidigare kommandos resultat.
    @Published private(set) var lastSent: CastRequestUpdate?
    /// Hur många färska mediestatusrapporter mottagaren har skickat. Ett
    /// moment som kräver ny status väntar på att räknaren går upp.
    @Published private(set) var mediaStatusReports = 0
    /// Hur många färska volymrapporter mottagaren har skickat, och det
    /// senaste värdet den rapporterade. Det lokala `playback.volume` kan
    /// vara cachat; det här kommer från mottagaren.
    @Published private(set) var volumeReports = 0
    @Published private(set) var reportedVolume: Float?
    @Published private(set) var reportedMuted: Bool?
    /// Sant när mottagaren har en mediesession, alltså när något är laddat.
    /// En statusförfrågan utan mediesession svarar GCKErrorCodeInvalidRequest
    /// (4) — det var felkoden som skräpade ned diagnostiken i den fysiska
    /// körningen, skickad efter att strömmen hade stoppats.
    @Published private(set) var mediaLoaded = false
    /// Sant när den gamla sessionen inte går att återansluta till och en ny
    /// måste startas för hand. Sätts av felkod 106 och dess släktingar.
    @Published private(set) var needsNewSession = false
    /// Den aktuella sessionens id och hur den kom till. Läses ur motorn när
    /// anslutningen etableras, så att en ny session går att skilja från en
    /// återupptagen.
    @Published private(set) var sessionID: String?
    @Published private(set) var sessionOrigin: CastSessionOrigin?
    /// Bara sessionsövergångarna, utan uppspelningsbrus. Rapporten vill ha
    /// dem för sig.
    @Published private(set) var transitions: [CastLogLine] = []
    /// Vilka testkällor som har laddats under den här sessionen.
    @Published private(set) var testedSources: Set<String> = []
    /// Om minst ett transportkommando har bekräftats.
    @Published private(set) var transportTested = false

    /// Av när CAST_TESTVIEW inte är kompilerad in. Då initieras SDK:t aldrig
    /// och inga kommandon skickas.
    let enabled: Bool

    static let logLimit = 400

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
    /// Misslyckade anslutningsförsök i rad mot samma mottagare.
    private var connectAttempts = 0
    private var lastAttemptedDeviceID: String?
    /// Begäranden som ännu inte besvarats, för tidsgränsen.
    private var openRequests: Set<Int> = []
    /// Utfallet per begäran-id, så ett moment kan fråga om sitt eget.
    private var outcomes: [Int: CastRequestUpdate] = [:]
    /// Sant mellan en skickad statusförfrågan och dess svar. Hindrar att
    /// förfrågningar avbryter varandra, vilket de gjorde under den manuella
    /// väntan i den fysiska körningen.
    private var statusOutstanding = false
    /// Den som vill veta när tillståndet ändrats. Testmotorn använder det i
    /// stället för att vänta en bestämd tid.
    private var observers: [UUID: () -> Void] = [:]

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

    // MARK: - Observation

    /// Anmäler intresse för tillståndsändringar. Testmotorn driver sina
    /// verifieringar på det här i stället för på väntetider.
    @discardableResult
    func addObserver(_ block: @escaping () -> Void) -> UUID {
        let id = UUID()
        observers[id] = block
        return id
    }

    func removeObserver(_ id: UUID) {
        observers[id] = nil
    }

    private func notifyObservers() {
        for block in observers.values { block() }
    }

    /// SDK:ts versionssträng, för rapporten.
    var sdkVersion: String { engine.sdkVersion }

    /// Misslyckade anslutningsförsök i rad. Rapporten redovisar dem.
    var reconnectAttempts: Int { connectAttempts }

    // MARK: - Korrelation per begäran

    /// Utfallet för en bestämd begäran, eller nil när id:t är okänt.
    func request(_ id: Int?) -> CastRequestUpdate? {
        guard let id else { return nil }
        return outcomes[id]
    }

    /// Sant bara när just den begäran bekräftades av mottagaren OCH den
    /// skickades i den session som fortfarande gäller. Ett sent svar från en
    /// tidigare session bevisar ingenting om den nuvarande.
    func requestConfirmed(_ id: Int?) -> Bool {
        guard let update = request(id) else { return false }
        guard update.outcome == .completed else { return false }
        return update.sessionID == sessionID
    }

    /// Sant när begäran föll eller avbröts. Ett avbrutet kommando är inte
    /// "ännu inte klart": det blev aldrig av.
    func requestFailed(_ id: Int?) -> Bool {
        guard let update = request(id) else { return false }
        switch update.outcome {
        case .failed, .aborted: return true
        case .sent, .completed: return false
        }
    }

    /// Sant när begäran har fått något svar alls.
    func requestSettled(_ id: Int?) -> Bool {
        requestConfirmed(id) || requestFailed(id)
    }

    /// Mottagarens volym, men bara om beskedet kommit in EFTER de angivna
    /// räknarvärdena.
    ///
    /// Två oberoende kanaler, båda från mottagaren:
    /// 1. `didReceiveDeviceVolume`, mottagarens egen volymrapport.
    /// 2. En ny mediestatus, vars volym läses ur sessionens
    ///    `currentDeviceVolume`.
    ///
    /// Direktiv 03H: moment 34 hade bara den första kanalen, och i den
    /// fullständiga sekvensen körs volymgruppen utan mediesession — då går
    /// det inte att be om status, och uteblir den enda callbacken finns
    /// ingenting att falla tillbaka på. Ingen av kanalerna är ett lokalt
    /// antagande, så att godta båda sänker inte kravet.
    func freshVolume(sinceVolumeReports: Int,
                     sinceMediaReports: Int) -> (volume: Float, muted: Bool)? {
        if volumeReports > sinceVolumeReports, let reportedVolume {
            return (reportedVolume, reportedMuted ?? playback.muted)
        }
        if mediaStatusReports > sinceMediaReports {
            return (playback.volume, playback.muted)
        }
        return nil
    }

    /// Felkoden för just den begäran, eller nil när den inte föll. Momenten
    /// redovisar den i stället för tjänstens globala `failure`, som kan bära
    /// ett fel från ett helt annat kommando.
    func requestFailureCode(_ id: Int?) -> Int? {
        request(id)?.failure?.code
    }

    /// Hur begäran gick, i klartext för rapporten.
    func requestSummary(_ id: Int?) -> String {
        guard let update = request(id) else {
            return id.map { "begäran \($0) är okänd" } ?? "ingen begäran skickad"
        }
        if update.sessionID != sessionID {
            return "\(update.summary) · från en annan session, räknas inte"
        }
        return update.summary
    }

    // MARK: - Beredskap

    /// Sant bara när en session finns och mottagaren kan ta emot media.
    /// Anslutning räcker inte: det var felet produktägaren såg, när testvyn
    /// visade ansluten medan sessionen vilade.
    var canLoadMedia: Bool {
        connection == .connected && readiness.canLoadMedia && !needsNewSession
    }

    /// Nästa steg i det sekventiella testflödet, räknat ur verkligt tillstånd.
    var step: CastTestStep {
        if !initialized { return .initialize }
        if needsNewSession { return .reconnect }
        switch connection {
        case .idle, .failed:
            return devices.isEmpty ? .discover : .connect
        case .discovering:
            return devices.isEmpty ? .discover : .connect
        case .connecting:
            return .connecting
        case .suspended:
            return .suspendedWaiting
        case .disconnecting:
            return .ending
        case .connected:
            guard readiness.canLoadMedia else { return .confirmSession }
            if !testedSources.contains("mp4") { return .loadMP4 }
            if !testedSources.contains("hls") { return .loadHLS }
            if !transportTested { return .transport }
            return .endSession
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

    /// Appen gick i bakgrunden. Loggas eftersom det är själva orsaken till
    /// suspensionsskäl 1: SDK:t vilar sessionen när appen bakgrundas, och
    /// försöker sedan ansluta till mottagarappen igen när appen kommer fram.
    func applicationDidEnterBackground() {
        record("Appen gick i bakgrunden. SDK:t vilar sessionen (skäl 1).")
    }

    func applicationWillEnterForeground() {
        record("Appen kom fram igen. SDK:t försöker återuppta sessionen själv.")
    }

    func applicationWillTerminate() {
        record("Appen avslutas.")
    }

    // MARK: - Upptäckt

    func startDiscovery() {
        guard ready(for: "startDiscovery") else { return }
        guard connection != .discovering else {
            record("startDiscovery ignorerad: letar redan.")
            return
        }
        // Ett nytt letande är användarens uttryckliga omstart: räknaren för
        // anslutningsförsök nollställs här och bara här.
        connectAttempts = 0
        lastAttemptedDeviceID = nil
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
        if connection == .connected, device?.id == selected.id, !needsNewSession {
            record("connect ignorerad: redan ansluten till \(selected.name).")
            return
        }
        guard devices.contains(where: { $0.id == selected.id }) else {
            fail(CastFailure(code: Code.local,
                             message: "Enheten \(selected.name) finns inte bland de upptäckta."))
            return
        }
        if lastAttemptedDeviceID != selected.id {
            connectAttempts = 0
            lastAttemptedDeviceID = selected.id
        }
        guard connectAttempts < Self.connectAttemptLimit else {
            fail(CastFailure(code: Code.attemptLimit,
                             message: "\(Self.connectAttemptLimit) anslutningsförsök i rad mot "
                                 + "\(selected.name) har fallit. Leta efter mottagare igen innan nästa försök."))
            return
        }
        connectAttempts += 1
        failure = nil
        // En ny session begärd av användaren: den döda sessionen släpps.
        needsNewSession = false
        suspendReason = nil
        testedSources = []
        transportTested = false
        device = selected
        pendingDeviceID = selected.id
        connection = .connecting
        readiness = .unavailable
        record("Ansluter till \(selected.name) · \(selected.id). "
            + "Försök \(connectAttempts) av \(Self.connectAttemptLimit).")
        guard engine.connect(deviceID: selected.id) else {
            pendingDeviceID = nil
            connection = .failed
            fail(CastFailure(code: Code.local,
                             message: "SDK:t tog inte emot anslutningen till \(selected.name)."))
            return
        }
        armTimeout(for: selected)
    }

    /// Startar om mot samma mottagare efter en session som inte går att
    /// återansluta till. Användarens uttryckliga begäran, aldrig automatisk.
    func reconnect() {
        guard ready(for: "reconnect") else { return }
        guard let selected = device else {
            record("reconnect ignorerad: ingen mottagare är vald.")
            return
        }
        guard devices.contains(where: { $0.id == selected.id }) else {
            fail(CastFailure(code: Code.local,
                             message: "\(selected.name) syns inte längre. Leta efter mottagare igen."))
            return
        }
        record("Ny mottagarsession begärd för \(selected.name).")
        connect(to: selected)
    }

    func disconnect() {
        guard ready(for: "disconnect") else { return }
        guard connection == .connected || connection == .connecting || connection == .suspended else {
            record("disconnect ignorerad: ingen anslutning.")
            return
        }
        pendingDeviceID = nil
        generation += 1
        connection = .disconnecting
        readiness = .unavailable
        record("Kopplar från. Mottagaren stoppar uppspelningen när bara en sändare är ansluten.")
        engine.disconnect()
    }

    /// Avslutar sessionen på mottagaren, inte bara den egna anslutningen.
    func endSession() {
        guard ready(for: "endSession") else { return }
        guard connection == .connected || connection == .suspended else {
            record("endSession ignorerad: ingen session.")
            return
        }
        pendingDeviceID = nil
        generation += 1
        connection = .disconnecting
        readiness = .unavailable
        record("Avslutar sessionen och stoppar mottagarappen.")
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
            self.readiness = .unavailable
            self.engine.disconnect()
            self.fail(CastFailure(code: Code.timeout,
                                  message: "Tidsgränsen gick ut för \(selected.name)."))
        }
    }

    // MARK: - Media

    func load(_ source: CastMediaSource) {
        guard ready(for: "load") else { return }
        guard mediaAllowed("load") else { return }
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
        testedSources.insert(source.id)
        // Grinden för statusförfrågningar, inte en verifiering: en förfrågan
        // får ställas så snart en laddning är på väg.
        mediaLoaded = true
        playback.state = .loading
        lastCommand = "load \(source.id)"
        record("Laddar \(source.title) · \(source.contentType)"
            + "\(source.isLive ? " · direkt" : "")"
            + "\(source.hlsSegment == .notHLS ? "" : " · HLS-segment \(source.hlsSegment.rawValue)").")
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
        guard mediaAllowed("seek") else { return }
        guard position >= 0 else {
            fail(CastFailure(code: Code.invalidSource, message: "Sökning till negativ position."))
            return
        }
        lastCommand = "seek"
        record(String(format: "Söker till %.1f s.", position))
        engine.seek(to: position)
    }

    func setVolume(_ volume: Float) {
        guard ready(for: "setVolume") else { return }
        guard mediaAllowed("setVolume") else { return }
        let clamped = min(max(volume, 0), 1)
        lastCommand = "volume"
        record(String(format: "Volym %.2f.", clamped))
        engine.setVolume(clamped)
    }

    /// Ber mottagaren om färsk status. Högst en förfrågan i luften åt gången:
    /// i den fysiska körningen skickades en per sekund och de avbröt
    /// varandra, vilket både slösade och förstörde diagnostiken.
    func refreshStatus() {
        guard ready(for: "refreshStatus") else { return }
        guard connection == .connected, readiness.canLoadMedia else {
            record("refreshStatus ignorerad: ingen användbar session.")
            return
        }
        guard !statusOutstanding else { return }
        // Utan mediesession är en statusförfrågan ogiltig och svarar med
        // felkod 4. Den frågan ställs inte längre.
        guard mediaLoaded else { return }
        engine.refreshStatus()
    }

    /// Sant när en statusförfrågan väntar på svar. Testmotorn läser den för
    /// att inte lägga en ny ovanpå.
    var awaitingStatus: Bool { statusOutstanding }

    // MARK: - Logg

    func clearLog() {
        log = []
    }

    /// Lägger en rad i loggen utifrån. Används när något utanför tjänsten
    /// behöver synas i diagnostiken, till exempel att rapportfilerna inte
    /// gick att skriva.
    func note(_ text: String, code: Int? = nil) {
        record(text, code: code)
    }

    /// Loggrader från en viss tidpunkt och framåt. Rapporten tar bara med
    /// den aktuella körningens rader: loggen rymmer 400 och kan därför bära
    /// flera körningar, vilket gjorde en exporterad rapport svår att läsa och
    /// lätt att missförstå.
    ///
    /// Filtrerar på tid och inte på index, eftersom loggen trimmas framifrån
    /// när den blir full och index då flyttar sig.
    func log(since start: Date?) -> [CastLogLine] {
        guard let start else { return log }
        return log.filter { $0.date >= start }
    }

    func transitions(since start: Date?) -> [CastLogLine] {
        guard let start else { return transitions }
        return transitions.filter { $0.date >= start }
    }

    /// Loggen som text, äldst först, avsedd att läsas, kopieras och klistras
    /// in. Innehåller bara det tjänsten själv skrivit: inga nycklar, tokens
    /// eller autentiseringsuppgifter passerar någonsin loggen.
    var logText: String {
        guard !log.isEmpty else { return "Loggen är tom." }
        return log.map(\.line).joined(separator: "\n")
    }

    /// Loggen med ett huvud som säger vad som testades. Det här är vad
    /// knappen "Kopiera allt" lägger på urklipp.
    var report: String {
        var lines: [String] = []
        lines.append("TechRabbit Remote V2 · Cast-testlogg")
        lines.append("variant: v2 · testvy: \(CastFeature.testViewCompiledIn ? "inbyggd" : "saknas")")
        lines.append("initierad: \(initialized ? "ja" : "nej")")
        lines.append("anslutning: \(connection.rawValue)")
        lines.append("mottagarberedskap: \(readiness.rawValue) (\(readiness.label))")
        lines.append("mottagare: \(device.map { "\($0.name) · \($0.model ?? "okänd modell")" } ?? "-")")
        if let suspendReason {
            lines.append("vilande, skäl: \(suspendReason.rawValue) \(suspendReason.name) · \(suspendReason.label)")
        }
        lines.append("uppspelning: \(playback.state.rawValue)")
        if let lastCommand { lines.append("senaste kommando: \(lastCommand)") }
        if let lastResult { lines.append("senaste resultat: \(lastResult.summary)") }
        if let failure { lines.append("senaste fel: [\(failure.code)] \(failure.message)") }
        lines.append("testade källor: \(testedSources.sorted().joined(separator: ", "))")
        lines.append("")
        lines.append(logText)
        return lines.joined(separator: "\n")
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

    /// Grinden före varje mediekommando. Kräver session, mottagarberedskap och
    /// att den gamla sessionen inte är död. Beredskapen läses dessutom direkt
    /// ur SDK:t, inte ur det publicerade värdet, så att ett kommando inte kan
    /// gå på ett föråldrat tillstånd.
    private func mediaAllowed(_ action: String) -> Bool {
        guard !needsNewSession else {
            fail(CastFailure(code: Code.staleSession,
                             message: "\(action) avvisad: den gamla sessionen går inte att "
                                 + "återansluta till. Starta en ny session."))
            return false
        }
        guard connection == .connected else {
            fail(CastFailure(code: Code.local,
                             message: "\(action) avvisad: ingen session (läget är \(connection.rawValue))."))
            return false
        }
        let live = engine.readiness
        if live != readiness {
            record("Mottagarberedskapen ändrades: \(readiness.rawValue) → \(live.rawValue).")
            readiness = live
        }
        guard live.canLoadMedia else {
            fail(CastFailure(code: Code.notReady,
                             message: "\(action) avvisad: mottagaren är inte redo (\(live.label))."))
            return false
        }
        return true
    }

    /// Gemensam kontroll för play, pause och stop: användbar session, och ett
    /// läge där kommandot betyder något. Ett upprepat kommando skrivs i
    /// loggen och skickas inte vidare.
    private func command(_ action: String, allowed: Set<CastPlaybackState>) -> Bool {
        guard ready(for: action) else { return false }
        guard mediaAllowed(action) else { return false }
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
        lastCommand = action
        record("\(action).")
        return true
    }

    /// Släpper allt som hörde till den gamla sessionen. Ett begäran-id från
    /// en död session får inte kunna användas som bevis i en ny, och id:n
    /// börjar om från SDK:t vid en ny session.
    private func forgetRequests() {
        outcomes = [:]
        openRequests = []
        lastSent = nil
        lastResult = nil
        statusOutstanding = false
        reportedVolume = nil
        reportedMuted = nil
        mediaLoaded = false
    }

    private func fail(_ value: CastFailure) {
        failure = value
        record(value.message, code: value.code)
        // Dokumenterad SDK-semantik: de här koderna betyder att mottagarappen
        // inte körs och inte går att ansluta till igen. Sessionen är död och
        // får inte återanvändas. 106 är koden från den fysiska testningen.
        if CastErrorCode.cannotRejoin.contains(value.code) {
            needsNewSession = true
            readiness = .unavailable
            if let meaning = CastErrorCode.meaning(value.code) {
                record("Kod \(value.code): \(meaning)", code: value.code)
            }
            record("Sessionen är inte längre användbar. Ingen automatisk återanslutning görs: "
                + "tryck Anslut igen när du vill starta en ny mottagarsession.")
        }
    }

    private func record(_ text: String, code: Int? = nil) {
        log.append(CastLogLine(date: now(), text: text, code: code))
        if log.count > Self.logLimit {
            log.removeFirst(log.count - Self.logLimit)
        }
        notifyObservers()
    }

    /// En sessionsövergång. Hamnar både i loggen och i den egna listan, som
    /// rapporten redovisar utan uppspelningsbruset.
    private func transition(_ text: String, code: Int? = nil) {
        transitions.append(CastLogLine(date: now(), text: text, code: code))
        if transitions.count > Self.logLimit {
            transitions.removeFirst(transitions.count - Self.logLimit)
        }
        record(text, code: code)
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
            connectAttempts = 0
            needsNewSession = false
            suspendReason = nil
            failure = nil
            sessionID = engine.sessionID
            sessionOrigin = engine.sessionOrigin
            transition("Ansluten till \(self.device?.name ?? "okänd mottagare") · "
                + "session \(sessionID ?? "utan id") · "
                + "\(sessionOrigin?.label ?? "okänt ursprung"). "
                + "Mottagarberedskap avgör om media går att ladda.")
        case .suspended:
            // Sessionen lever men får inte användas. Ingen nollställning av
            // mottagaren: SDK:t försöker återupprätta samma session.
            readiness = .unavailable
            sentCommand = nil
            transition("Sessionen vilar. Inga mediekommandon skickas förrän den återupptas.")
        case .idle:
            pendingDeviceID = nil
            generation += 1
            self.device = nil
            loadedSourceID = nil
            sentCommand = nil
            readiness = .unavailable
            suspendReason = nil
            testedSources = []
            transportTested = false
            playback = CastPlayback()
            transition("Frånkopplad. Tidigare session \(sessionID ?? "utan id") släppt.")
            sessionID = nil
            sessionOrigin = nil
            forgetRequests()
        case .failed:
            pendingDeviceID = nil
            generation += 1
            readiness = .unavailable
            sessionID = nil
            sessionOrigin = nil
            forgetRequests()
            transition("Anslutningen föll.")
        case .connecting, .discovering, .disconnecting:
            record("Läge: \(state.rawValue).")
        }
    }

    func castEngine(_ engine: CastEngine, didChangeReadiness readiness: CastReceiverReadiness) {
        guard readiness != self.readiness else { return }
        record("Mottagarberedskap: \(readiness.rawValue) (\(readiness.label)).")
        self.readiness = readiness
    }

    func castEngine(_ engine: CastEngine, didSuspend reason: CastSuspendReason) {
        suspendReason = reason
        record("Sessionen vilar, skäl \(reason.rawValue) \(reason.name): \(reason.label).")
    }

    func castEngine(_ engine: CastEngine, didUpdateRequest update: CastRequestUpdate) {
        record(update.line, code: update.failure?.code)
        outcomes[update.id] = update
        switch update.outcome {
        case .sent:
            openRequests.insert(update.id)
            lastSent = update
            if update.kind == "status" { statusOutstanding = true }
            armRequestTimeout(update)
        case .completed:
            openRequests.remove(update.id)
            lastResult = update
            if update.kind == "status" { statusOutstanding = false }
            if update.kind == "play" || update.kind == "pause" || update.kind == "stop" {
                transportTested = true
            }
        case .failed, .aborted:
            openRequests.remove(update.id)
            lastResult = update
            if update.kind == "status" { statusOutstanding = false }
            // Ett obesvarat transportkommando ska inte blockera nästa försök.
            sentCommand = nil
        }
    }

    func castEngine(_ engine: CastEngine, didReceiveFromReceiver update: CastReceiverUpdate) {
        switch update {
        case .mediaStatus:
            mediaStatusReports += 1
        case let .deviceVolume(volume, muted):
            volumeReports += 1
            reportedVolume = volume
            reportedMuted = muted
            record(String(format: "Mottagaren rapporterar volym %.2f%@.",
                          volume, muted ? " · tystad" : ""))
        }
        notifyObservers()
    }

    /// Tidsgräns för en begäran. Begäran avbryts inte: SDK:t äger den och en
    /// sen bekräftelse ska fortfarande kunna loggas. Raden finns för att en
    /// load som varken bekräftas eller faller annars inte syns alls.
    private func armRequestTimeout(_ update: CastRequestUpdate) {
        let id = update.id
        let kind = update.kind
        schedule(Self.requestTimeout) { [weak self] in
            guard let self, self.openRequests.contains(id) else { return }
            self.openRequests.remove(id)
            self.record("\(kind): begäran \(id) obesvarad efter "
                + "\(Int(Self.requestTimeout)) s. Mottagaren har inte svarat.",
                code: Code.timeout)
            self.sentCommand = nil
        }
    }

    func castEngine(_ engine: CastEngine, didUpdatePlayback playback: CastPlayback) {
        // Nytt läge betyder att mottagaren svarat: nästa kommando får gå.
        if playback.state != self.playback.state { sentCommand = nil }
        // Bara meningsfulla ändringar loggas. En statusuppdatering som bara
        // flyttar positionen några tiondelar skrev förr en rad var gång och
        // tryckte ut sessionshändelserna ur den begränsade loggen.
        let interesting = playback.state != self.playback.state
            || playback.volume != self.playback.volume
            || playback.muted != self.playback.muted
            || playback.duration != self.playback.duration
        // Mediesessionen är borta när mottagaren rapporterar idle. Då får
        // inga fler statusförfrågningar ställas: de blir ogiltiga.
        if playback.state == .idle { mediaLoaded = false }
        let newReason = playback.state == .idle && playback.idleReason != self.playback.idleReason
        self.playback = playback
        if newReason, playback.idleReason != .none {
            record("Uppspelningen är idle: \(playback.idleReason.label) "
                + "(GCKMediaIdleReason \(playback.idleReason.rawValue)).")
        }
        guard interesting else {
            // Positionen rör sig utan att något loggas. Testmotorn måste
            // ändå få veta: moment 14, 20 och 27 bevisar just att positionen
            // ökar, och de ska inte behöva vänta på nästa loggrad.
            notifyObservers()
            return
        }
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
