import XCTest
@testable import AiMRemoteV2

// SIMULERADE TESTER för direktiv 03H. De provar de fyra rättelserna:
// volymbevisets två kanaler, mediesessionen volymgruppen behöver,
// notisdiagnostikens lägen och att exporten bara tar den aktuella körningen.
//
// Ingen Chromecast, ingen Google Cast-SDK och inget nätverk är inblandat.

@MainActor
private final class VolumeEngine: CastEngine {
    weak var delegate: CastEngineDelegate?
    var readiness: CastReceiverReadiness = .unavailable
    var sdkVersion = "4.8.6-testdubbel"
    var sessionID: String?
    var sessionOrigin: CastSessionOrigin?

    var volumeCalls: [Float] = []
    var statusCalls = 0
    private var nextID = 800
    private var kinds: [Int: String] = [:]

    func initializeIfNeeded() throws {}
    func startDiscovery() {}
    func stopDiscovery() {}
    func connect(deviceID: String) -> Bool { true }
    func disconnect() {}
    func endSession() {}
    func play() { send("play") }
    func pause() { send("pause") }
    func stop() { send("stop") }
    func seek(to position: Double) { send("seek") }
    func load(_ source: CastMediaSource) { send("load \(source.id)") }

    func setVolume(_ volume: Float) {
        volumeCalls.append(volume)
        send("volume")
    }

    func refreshStatus() {
        statusCalls += 1
        send("status")
    }

    @discardableResult
    private func send(_ kind: String) -> Int {
        nextID += 1
        kinds[nextID] = kind
        delegate?.castEngine(self, didUpdateRequest: CastRequestUpdate(
            id: nextID, kind: kind, outcome: .sent, sessionID: sessionID))
        return nextID
    }

    func complete(_ id: Int?) {
        guard let id else { return }
        delegate?.castEngine(self, didUpdateRequest: CastRequestUpdate(
            id: id, kind: kinds[id] ?? "begäran", outcome: .completed, sessionID: sessionID))
    }

    /// Mottagarens egen volymrapport: kanal ett.
    func reportVolume(_ volume: Float, muted: Bool = false) {
        delegate?.castEngine(self, didReceiveFromReceiver: .deviceVolume(volume: volume, muted: muted))
    }

    /// Ny mediestatus: kanal två. Volymen följer med i uppspelningsläget,
    /// som motorn läser ur sessionen.
    func reportMediaStatus(volume: Float, muted: Bool = false,
                           state: CastPlaybackState = .playing, position: Double = 5) {
        delegate?.castEngine(self, didReceiveFromReceiver: .mediaStatus)
        delegate?.castEngine(self, didUpdatePlayback: CastPlayback(
            state: state, position: position, duration: 600, volume: volume, muted: muted))
    }

    func publish(_ playback: CastPlayback) {
        delegate?.castEngine(self, didUpdatePlayback: playback)
    }

    func report(devices: [CastDevice]) {
        delegate?.castEngine(self, didUpdateDevices: devices)
    }

    func usable(device: CastDevice, session: String = "s-1") {
        sessionID = session
        sessionOrigin = .started
        readiness = .ready
        delegate?.castEngine(self, didChangeConnection: .connected, device: device)
        delegate?.castEngine(self, didChangeReadiness: .ready)
    }
}

@MainActor
private final class FlatProbe: CastNetworkProbe {
    var status: CastNetworkStatus = .wifi
    func start() {}
}

@MainActor
private final class FlatRemote: CastRemoteSnapshot {
    var isReady = true
    var statusText = "Ansluten"
    var tvName = "TCL 43P635"
}

/// Klocka som tjansten och testmotorn delar, sa att ordningen mellan
/// loggrader och korningens start blir bestamd och inte beror pa hur fort
/// testet rakar kora.
@MainActor
private final class SharedClock {
    var date = Date(timeIntervalSince1970: 1_700_000_000)
    func advance(_ seconds: Double) { date = date.addingTimeInterval(seconds) }
}

@MainActor
final class CastVolumeEvidenceTests: XCTestCase {

    private let device = CastDevice(id: "u-1", name: "Smart TV",
                                    model: "TCL Google TV", deviceID: "d-1")

    private var build: CastBuildInfo {
        CastBuildInfo(version: "1.0.0", build: "24", commit: "prov", iosVersion: "18.7.8")
    }

    private struct Rig {
        let service: CastService
        let engine: VolumeEngine
        let suite: CastSuiteContext
        let plan: CastTestPlan
        let coach: CastBackgroundCoach
    }

    /// Volymläget, med en session uppe och den baslinje testet vill ha.
    /// 0.19 och 0.09 är värdena ur den fysiska rapporten.
    private func rig(_ mode: CastTestMode = .volume, volume: Float = 0.19) -> Rig {
        let engine = VolumeEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        let suite = CastSuiteContext()
        suite.defaults = UserDefaults(suiteName: "se.aim.remote.v2.volume.\(UUID().uuidString)")!
        let coach = CastBackgroundCoach(center: nil)
        let plan = CastTestPlan.plan(mode, CastTestPlan.Inputs(
            service: service,
            suite: suite,
            network: FlatProbe(),
            remote: FlatRemote(),
            coach: coach,
            sources: CastTestView.sources,
            build: build,
            validateReport: { (true, "provad separat") }))

        service.start()
        engine.report(devices: [device])
        engine.usable(device: device)
        service.load(CastTestView.sources[0])
        engine.complete(service.lastSent?.id)
        engine.publish(CastPlayback(state: .playing, position: 5, duration: 600, volume: volume))
        suite.originalVolume = volume
        suite.originalMuted = false
        return Rig(service: service, engine: engine, suite: suite, plan: plan, coach: coach)
    }

    private func check(_ plan: CastTestPlan, _ id: String) -> CastCheck {
        let found = (plan.checks + plan.teardown).first { $0.id == id }
        return found ?? CastCheck(id: id, group: "saknas",
                                  title: "moment \(id) finns inte i sviten",
                                  expected: "-", satisfied: { false })
    }

    // MARK: - Två beviskanaler

    /// Felet ur den fysiska rapporten: återställningen 0.09 → 0.19 kvitteras,
    /// men mottagarens volymrapport uteblir.
    func testTheRestorePassesOnAFreshMediaStatusWhenNoVolumeReportArrives() {
        let r = rig()
        check(r.plan, "33").start?()
        r.engine.complete(r.suite.restoreRequestID)

        // Ingen volymrapport. Förr stannade momentet här till tidsgränsen.
        XCTAssertFalse(check(r.plan, "34").satisfied())

        // En ny mediestatus bär samma uppgift, och kommer också från
        // mottagaren.
        r.engine.reportMediaStatus(volume: 0.19)
        XCTAssertTrue(check(r.plan, "34").satisfied(),
                      "En ny mediestatus från mottagaren är lika färskt bevis.")
        XCTAssertTrue(r.suite.volumeRestored)
    }

    func testTheRestoreStillPassesOnAVolumeReport() {
        let r = rig()
        check(r.plan, "33").start?()
        r.engine.complete(r.suite.restoreRequestID)
        r.engine.reportVolume(0.19)

        XCTAssertTrue(check(r.plan, "34").satisfied(),
                      "Den ursprungliga kanalen ska fortsätta fungera.")
    }

    /// Kravet är inte sänkt: utan NÅGON färsk uppgift från mottagaren är
    /// momentet inte godkänt.
    func testNeitherChannelMeansNoPass() {
        let r = rig()
        check(r.plan, "33").start?()
        r.engine.complete(r.suite.restoreRequestID)
        // Ett lokalt publicerat läge utan ny mediestatus är inget bevis.
        r.engine.publish(CastPlayback(state: .playing, position: 6, duration: 600, volume: 0.19))

        XCTAssertFalse(check(r.plan, "34").satisfied(),
                       "Ett cachat eller lokalt värde duger fortfarande inte.")
    }

    func testAStaleMediaStatusIsStillNotEvidence() {
        let r = rig()
        // En mediestatus FÖRE kommandot skickades.
        r.engine.reportMediaStatus(volume: 0.19)
        check(r.plan, "33").start?()
        r.engine.complete(r.suite.restoreRequestID)

        XCTAssertFalse(check(r.plan, "34").satisfied(),
                       "Beskedet måste ha kommit efter att kommandot gick.")
    }

    func testTheChangeMomentAlsoAcceptsBothChannels() {
        let r = rig()
        check(r.plan, "31").start?()
        XCTAssertEqual(r.engine.volumeCalls.last ?? -1, 0.09, accuracy: 0.001)
        r.engine.complete(r.suite.volumeRequestID)

        XCTAssertFalse(check(r.plan, "32").satisfied())
        r.engine.reportMediaStatus(volume: 0.09)
        XCTAssertTrue(check(r.plan, "32").satisfied(),
                      "Samma två kanaler gäller för ändringen.")
    }

    func testAnUnchangedVolumeStillCannotPassOnEitherChannel() {
        let r = rig()
        check(r.plan, "31").start?()
        r.engine.complete(r.suite.volumeRequestID)
        // Oförändrad volym, men via den nya kanalen.
        r.engine.reportMediaStatus(volume: 0.19)

        XCTAssertFalse(check(r.plan, "32").satisfied(),
                       "Den nya kanalen får inte öppna för en oförändrad volym.")
    }

    func testTheRestoreStillRequiresItsOwnConfirmedRequest() {
        let r = rig()
        check(r.plan, "33").start?()
        // Fel begäran bekräftas.
        r.engine.complete(4242)
        r.engine.reportMediaStatus(volume: 0.19)

        XCTAssertFalse(check(r.plan, "34").satisfied(),
                       "Korrelationen mot egen begäran gäller fortfarande.")
    }

    func testTheRestoreStillChecksTheMuteState() {
        let r = rig()
        check(r.plan, "33").start?()
        r.engine.complete(r.suite.restoreRequestID)
        r.engine.reportMediaStatus(volume: 0.19, muted: true)

        XCTAssertFalse(check(r.plan, "34").satisfied(),
                       "Mute-läget ska fortfarande bevaras.")
    }

    // MARK: - Mediesessionen volymgruppen behöver

    /// Grundorsaken: utan mediesession går det inte att be mottagaren om
    /// status, och då finns bara en enda oombedd kanal.
    func testTheVolumeGroupEnsuresAMediaSessionFirst() {
        let r = rig()
        let ids = r.plan.checks.map(\.id)
        XCTAssertTrue(ids.contains("V0"),
                      "Volymgruppen måste säkra en mediesession innan den mäter.")
        XCTAssertLessThan(ids.firstIndex(of: "V0") ?? .max,
                          ids.firstIndex(of: "30") ?? .max,
                          "V0 ska komma före läsningen av volymen.")
    }

    func testTheMediaSessionMomentIsSkippedWhenSomethingAlreadyPlays() {
        let r = rig()
        // rig() har redan laddat och spelar.
        XCTAssertNotNil(check(r.plan, "V0").skipWhen?())
    }

    func testTheMediaSessionMomentLoadsWhenNothingPlays() {
        let r = rig()
        r.engine.publish(CastPlayback(state: .idle, idleReason: .finished))
        XCTAssertFalse(r.service.mediaLoaded)

        let v0 = check(r.plan, "V0")
        XCTAssertNil(v0.skipWhen?(), "Inget spelar: en källa måste laddas.")
        v0.start?()
        XCTAssertEqual(r.service.lastCommand, "load hls")
    }

    /// Med mediesession går statusförfrågan fram, så sviten kan fråga igen
    /// i stället för att vänta på en callback som kanske aldrig kommer.
    func testWithAMediaSessionTheSuiteCanAskForStatus() {
        let r = rig()
        r.engine.statusCalls = 0
        check(r.plan, "34").poll?()
        XCTAssertEqual(r.engine.statusCalls, 1,
                       "Volymmomenten ska kunna be om status.")
    }

    func testTheVolumeModeNeedsNoMP4Moments() {
        let r = rig(.volume)
        let ids = Set(r.plan.checks.map(\.id))
        XCTAssertFalse(ids.contains("11"), "V0 ersätter MP4-laddningen.")
        XCTAssertTrue(ids.contains("30"))
        XCTAssertTrue(ids.contains("34"))
    }

    // MARK: - Notisdiagnostiken

    func testTheReminderStateSeparatesNotYetFromFailed() {
        let coach = CastBackgroundCoach(center: nil)
        // Ingen behörighet: ingen påminnelse är möjlig.
        XCTAssertEqual(coach.reminder, .unavailable)
        XCTAssertTrue(coach.reminderNote.contains("behörighet saknas"))
        XCTAssertFalse(coach.reminderNote.contains("misslyck"),
                       "Att den inte är möjlig är inte samma sak som ett fel.")
    }

    func testTheReminderIsNotCalledFailedBeforeItCouldBeScheduled() {
        let coach = CastBackgroundCoach(center: nil)
        coach.reset()
        // Före bakgrundsövergången finns ingenting att lägga på kö. Det får
        // inte redovisas som att något gick fel.
        XCTAssertNotEqual(coach.reminder, .failed)
        XCTAssertFalse(coach.notificationScheduled)
    }

    func testTheReminderNoteAndTheAuthorizationNoteNeverContradict() {
        let coach = CastBackgroundCoach(center: nil)
        // Utan behörighet ska båda säga samma sak: ingen påminnelse kommer.
        XCTAssertTrue(coach.authorizationNote.contains("inte efterfrågad")
                        || coach.authorizationNote.contains("klockan"))
        XCTAssertEqual(coach.reminder, .unavailable)
    }

    func testTheReportCarriesTheReminderStateInWords() {
        let coach = CastBackgroundCoach(center: nil)
        let (service, _) = connected()
        let plan = CastTestPlan(name: "prov",
                                checks: [CastCheck(id: "01", group: "Prov",
                                                   title: "moment", expected: "-")],
                                teardown: [])
        let runner = CastTestRunner(plan: plan, schedule: { _, _ in })
        runner.run()

        let data = CastTestReport.data(runner: runner, service: service, build: build,
                                       network: FlatProbe(), remote: FlatRemote(),
                                       coach: coach)
        XCTAssertFalse(data.reminderState.isEmpty)
        XCTAssertTrue(CastTestReport.markdown(data).contains("| Påminnelse |"))
        XCTAssertTrue(CastTestReport.jsonRoundTrips(data))
    }

    // MARK: - Exporten tar bara den aktuella körningen

    func testTheExportOnlyCoversTheCurrentRun() {
        let clock = SharedClock()
        let engine = VolumeEngine()
        let service = CastService(engine: engine, enabled: true,
                                  now: { clock.date }, schedule: { _, _ in })
        service.start()
        engine.report(devices: [device])
        engine.usable(device: device)
        service.note("rad från en tidigare körning")

        // En minut senare startar den nya körningen.
        clock.advance(60)

        let plan = CastTestPlan(name: "prov",
                                checks: [CastCheck(id: "01", group: "Prov",
                                                   title: "moment", expected: "-")],
                                teardown: [])
        let runner = CastTestRunner(plan: plan, now: { clock.date }, schedule: { _, _ in })
        runner.run()
        service.note("rad från den här körningen")

        let data = CastTestReport.data(runner: runner, service: service, build: build,
                                       network: FlatProbe(), remote: FlatRemote(),
                                       coach: CastBackgroundCoach(center: nil))

        let joined = data.diagnostics.joined(separator: "\n")
        XCTAssertFalse(joined.contains("tidigare körning"),
                       "En tidigare körnings rader hör inte i den här rapporten.")
        XCTAssertTrue(joined.contains("den här körningen"))
    }

    func testTheTransitionsAreScopedToTheRunToo() {
        let clock = SharedClock()
        let engine = VolumeEngine()
        let service = CastService(engine: engine, enabled: true,
                                  now: { clock.date }, schedule: { _, _ in })
        service.start()
        engine.report(devices: [device])
        engine.usable(device: device)
        // En övergång före körningen.
        service.endSession()

        clock.advance(60)

        let plan = CastTestPlan(name: "prov",
                                checks: [CastCheck(id: "01", group: "Prov",
                                                   title: "moment", expected: "-")],
                                teardown: [])
        let runner = CastTestRunner(plan: plan, now: { clock.date }, schedule: { _, _ in })
        runner.run()

        let data = CastTestReport.data(runner: runner, service: service, build: build,
                                       network: FlatProbe(), remote: FlatRemote(),
                                       coach: CastBackgroundCoach(center: nil))
        XCTAssertTrue(data.transitions.isEmpty,
                      "Övergångarna före körningen hör inte hit.")
    }

    func testTheWholeLogIsStillAvailableWithoutAStartDate() {
        let (service, _) = connected()
        service.note("en rad")
        XCTAssertFalse(service.log(since: nil).isEmpty,
                       "Utan starttid ska hela loggen lämnas ut.")
    }

    // MARK: - Riggning

    private func connected() -> (CastService, VolumeEngine) {
        let engine = VolumeEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        service.start()
        engine.report(devices: [device])
        engine.usable(device: device)
        return (service, engine)
    }
}
