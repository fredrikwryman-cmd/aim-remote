import XCTest
@testable import AiMRemoteV2

// SIMULERADE TESTER för direktiv 03F. De bevisar att de verifieringar som
// gav falska positiva i den fysiska körningen inte kan göra det igen.
//
// Varje test provar ett moments egna villkor direkt. Det är med avsikt: det
// som ska bevisas är exakt vilka tillstånd som får och inte får ge PASS, och
// det går att uttrycka utan att hela sviten körs.
//
// Ingen Chromecast, ingen Google Cast-SDK och inget nätverk är inblandat.
// Fysiskt verifierad uppspelning får aldrig förväxlas med simulerade
// testresultat.

/// Testdubbel som härmar SDK:ts begäran-livscykel: varje kommando föder en
/// begäran med ett id, och testet bestämmer själv om och när den besvaras.
@MainActor
private final class ValidityEngine: CastEngine {
    weak var delegate: CastEngineDelegate?
    var readiness: CastReceiverReadiness = .unavailable
    var sdkVersion = "4.8.6-testdubbel"
    var sessionID: String?
    var sessionOrigin: CastSessionOrigin?

    var loadCalls: [CastMediaSource] = []
    var seekCalls: [Double] = []
    var volumeCalls: [Float] = []
    var stopCalls = 0

    private var nextID = 100
    private var kinds: [Int: String] = [:]

    func initializeIfNeeded() throws {}
    func startDiscovery() {}
    func stopDiscovery() {}
    func connect(deviceID: String) -> Bool { true }
    func disconnect() {}
    func endSession() {}
    func play() { send("play") }
    func pause() { send("pause") }
    func refreshStatus() { send("status") }

    func load(_ source: CastMediaSource) {
        loadCalls.append(source)
        send("load \(source.id)")
    }

    func seek(to position: Double) {
        seekCalls.append(position)
        send("seek")
    }

    func setVolume(_ volume: Float) {
        volumeCalls.append(volume)
        send("volume")
    }

    func stop() {
        stopCalls += 1
        send("stop")
    }

    // MARK: - Begäranden

    @discardableResult
    private func send(_ kind: String) -> Int {
        nextID += 1
        let id = nextID
        kinds[id] = kind
        delegate?.castEngine(self, didUpdateRequest: CastRequestUpdate(
            id: id, kind: kind, outcome: .sent, sessionID: sessionID))
        return id
    }

    /// Mottagaren bekräftar begäran. `session` går att sätta för att härma
    /// ett svar som hör till en annan session än den som gäller nu.
    func complete(_ id: Int?, session: String? = nil) {
        guard let id else { return }
        delegate?.castEngine(self, didUpdateRequest: CastRequestUpdate(
            id: id, kind: kinds[id] ?? "begäran", outcome: .completed,
            sessionID: session ?? sessionID))
    }

    func abort(_ id: Int?, reason: Int = 2) {
        guard let id else { return }
        delegate?.castEngine(self, didUpdateRequest: CastRequestUpdate(
            id: id, kind: kinds[id] ?? "begäran", outcome: .aborted(reason: reason),
            sessionID: sessionID))
    }

    // MARK: - Mottagarens rapporter

    /// Färsk volymrapport FRÅN mottagaren.
    func reportVolume(_ volume: Float, muted: Bool = false) {
        delegate?.castEngine(self, didReceiveFromReceiver: .deviceVolume(volume: volume, muted: muted))
    }

    /// Färsk mediestatus FRÅN mottagaren.
    func reportMediaStatus() {
        delegate?.castEngine(self, didReceiveFromReceiver: .mediaStatus)
    }

    /// Ett publicerat uppspelningsläge. Kan vara optimistiskt eller cachat:
    /// det är just därför det inte duger som bevis.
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
private final class StillProbe: CastNetworkProbe {
    var status: CastNetworkStatus = .wifi
    func start() {}
}

@MainActor
private final class StillRemote: CastRemoteSnapshot {
    var isReady = true
    var statusText = "Ansluten"
    var tvName = "TCL 43P635"
}

@MainActor
final class CastValidityTests: XCTestCase {

    private let device = CastDevice(id: "u-1", name: "Smart TV",
                                    model: "TCL Google TV", deviceID: "d-1")

    private var build: CastBuildInfo {
        CastBuildInfo(version: "1.0.0", build: "22", commit: "prov", iosVersion: "18.7.8")
    }

    private struct Rig {
        let service: CastService
        let engine: ValidityEngine
        let suite: CastSuiteContext
        let plan: CastTestPlan
        let coach: CastBackgroundCoach
    }

    /// En session som är uppe och ett media som spelar, med sviten byggd i
    /// ett valt läge.
    private func rig(_ mode: CastTestMode,
                     volume: Float = 0.20,
                     position: Double = 10,
                     duration: Double = 60) -> Rig {
        let engine = ValidityEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        let suite = CastSuiteContext()
        suite.defaults = UserDefaults(suiteName: "se.aim.remote.v2.validity.\(UUID().uuidString)")!
        let coach = CastBackgroundCoach(center: nil)
        let plan = CastTestPlan.plan(mode, CastTestPlan.Inputs(
            service: service,
            suite: suite,
            network: StillProbe(),
            remote: StillRemote(),
            coach: coach,
            sources: CastTestView.sources,
            build: build,
            validateReport: { (true, "provad separat") }))

        service.start()
        engine.report(devices: [device])
        engine.usable(device: device)
        engine.publish(CastPlayback(state: .playing, position: position,
                                    duration: duration, volume: volume))
        return Rig(service: service, engine: engine, suite: suite, plan: plan, coach: coach)
    }

    private func check(_ plan: CastTestPlan, _ id: String) -> CastCheck {
        let found = (plan.checks + plan.teardown).first { $0.id == id }
        return found ?? CastCheck(id: id, group: "saknas",
                                  title: "moment \(id) finns inte i sviten",
                                  expected: "-", satisfied: { false })
    }

    // MARK: - Volym

    /// Det här är felet. Begärd 0.15, rapporterad 0.20, tolerans 0.06 gav
    /// PASS trots att volymen aldrig ändrades.
    func testAnUnchangedVolumeCannotPass() {
        let r = rig(.volume, volume: 0.20)
        r.suite.originalVolume = 0.20
        r.suite.originalMuted = false

        check(r.plan, "31").start?()
        XCTAssertEqual(r.engine.volumeCalls.last ?? -1, 0.10, accuracy: 0.001)

        r.engine.complete(r.suite.volumeRequestID)
        // Mottagaren rapporterar samma volym som förut.
        r.engine.reportVolume(0.20)

        XCTAssertFalse(check(r.plan, "32").satisfied(),
                       "En oförändrad volym får aldrig godkännas.")
    }

    func testAVolumeChangeTooSmallToDistinguishCannotPass() {
        let r = rig(.volume, volume: 0.20)
        r.suite.originalVolume = 0.20
        r.suite.originalMuted = false

        check(r.plan, "31").start?()
        r.engine.complete(r.suite.volumeRequestID)
        // Rör sig, men mindre än minsta urskiljbara förändring.
        r.engine.reportVolume(0.22)

        XCTAssertFalse(check(r.plan, "32").satisfied(),
                       "En ändring inom mätosäkerheten är inte en verifierad ändring.")
    }

    func testAnOptimisticLocalVolumeCannotPass() {
        let r = rig(.volume, volume: 0.20)
        r.suite.originalVolume = 0.20
        r.suite.originalMuted = false

        check(r.plan, "31").start?()
        r.engine.complete(r.suite.volumeRequestID)
        // Ett publicerat uppspelningsläge med den NYA volymen, men ingen
        // rapport från mottagaren. Det är ett lokalt antagande.
        r.engine.publish(CastPlayback(state: .playing, position: 10, duration: 60, volume: 0.10))

        XCTAssertEqual(r.service.playback.volume, 0.10, accuracy: 0.001)
        XCTAssertNil(r.service.reportedVolume, "Mottagaren har inte rapporterat något.")
        XCTAssertFalse(check(r.plan, "32").satisfied(),
                       "Ett lokalt värde är inget bevis för att mottagaren ändrade volymen.")
    }

    func testAVolumeChangeInTheWrongDirectionCannotPass() {
        let r = rig(.volume, volume: 0.20)
        r.suite.originalVolume = 0.20
        r.suite.originalMuted = false

        check(r.plan, "31").start?()
        r.engine.complete(r.suite.volumeRequestID)
        // Sviten bad om 0.10, alltså lägre. Mottagaren gick uppåt.
        r.engine.reportVolume(0.30)

        XCTAssertFalse(check(r.plan, "32").satisfied(),
                       "En ändring åt fel håll är inte den begärda ändringen.")
    }

    func testAnAbortedVolumeRequestFailsAtOnceInsteadOfWaiting() {
        let r = rig(.volume, volume: 0.20)
        r.suite.originalVolume = 0.20

        check(r.plan, "31").start?()
        r.engine.abort(r.suite.volumeRequestID)

        let reason = check(r.plan, "32").failWhen?()
        XCTAssertNotNil(reason, "En avbruten begäran ska falla direkt, inte vid tidsgränsen.")
        XCTAssertTrue(reason?.contains("avbröts") ?? false)
    }

    /// Återställningen skickades före verifieringen och avbröt då den
    /// volymbegäran den skulle verifiera.
    func testTheVolumeRestoreWaitsForTheVerification() {
        let r = rig(.volume)
        XCTAssertEqual(check(r.plan, "33").dependsOn, ["32"],
                       "Återställningen får inte skickas förrän moment 32 är klart.")
        XCTAssertEqual(check(r.plan, "34").dependsOn, ["33"])
    }

    func testAVerifiedVolumeChangePasses() {
        let r = rig(.volume, volume: 0.20)
        r.suite.originalVolume = 0.20
        r.suite.originalMuted = false

        check(r.plan, "31").start?()
        r.engine.complete(r.suite.volumeRequestID)
        r.engine.reportVolume(0.10)

        XCTAssertTrue(check(r.plan, "32").satisfied(),
                      "En bekräftad, rapporterad och urskiljbar ändring ska godkännas.")
    }

    /// Mottagare kvantiserar volymen i steg. En träff som inte är exakt men
    /// tydligt skild från utgångsvärdet ska godkännas.
    func testAQuantisedVolumeStillPasses() {
        let r = rig(.volume, volume: 0.20)
        r.suite.originalVolume = 0.20
        r.suite.originalMuted = false

        check(r.plan, "31").start?()
        r.engine.complete(r.suite.volumeRequestID)
        // Begärd 0.10, mottagaren landar på närmaste steg.
        r.engine.reportVolume(0.0625 + 0.0625)

        XCTAssertTrue(check(r.plan, "32").satisfied(),
                      "Kvantisering får inte fälla ett i övrigt korrekt resultat.")
    }

    func testTheRestoreVerificationNeedsAFreshReportToo() {
        let r = rig(.volume, volume: 0.20)
        r.suite.originalVolume = 0.20
        r.suite.originalMuted = false

        check(r.plan, "33").start?()
        r.engine.complete(r.suite.restoreRequestID)
        XCTAssertFalse(check(r.plan, "34").satisfied(),
                       "Utan en ny rapport från mottagaren är återställningen inte verifierad.")

        r.engine.reportVolume(0.20)
        XCTAssertTrue(check(r.plan, "34").satisfied())
        XCTAssertTrue(r.suite.volumeRestored)
    }

    func testAChangedMuteStateFailsTheRestore() {
        let r = rig(.volume, volume: 0.20)
        r.suite.originalVolume = 0.20
        r.suite.originalMuted = false

        check(r.plan, "33").start?()
        r.engine.complete(r.suite.restoreRequestID)
        // Rätt volym, men mottagaren är nu tystad.
        r.engine.reportVolume(0.20, muted: true)

        XCTAssertFalse(check(r.plan, "34").satisfied(),
                       "Mute-läget ska bevaras och kontrolleras.")
    }

    // MARK: - Seek

    /// Momentet godkändes på 0,0 sekunder, innan sökningen var bekräftad.
    func testASeekCannotPassWithoutItsConfirmedRequest() {
        let r = rig(.media, position: 10, duration: 60)
        r.suite.mp4Duration = 60

        check(r.plan, "21").start?()
        let target = r.suite.seekTarget
        XCTAssertGreaterThanOrEqual(abs(target - 10), CastTestPlan.seekMinimumMove,
                                    "Målet måste ligga långt nog bort för att flytten ska gå att mäta.")

        // Mottagaren rapporterar att den står vid målet, men begäran är
        // obesvarad.
        r.engine.reportMediaStatus()
        r.engine.publish(CastPlayback(state: .playing, position: target, duration: 60, volume: 0.2))

        XCTAssertFalse(check(r.plan, "22").satisfied(),
                       "Utan bekräftad begäran är sökningen inte verifierad.")
    }

    func testASeekCannotPassOnAStaleMediaStatus() {
        let r = rig(.media, position: 10, duration: 60)
        r.suite.mp4Duration = 60

        check(r.plan, "21").start?()
        let target = r.suite.seekTarget
        r.engine.complete(r.suite.seekRequestID)
        // Positionen stämmer, men ingen NY status har kommit in.
        r.engine.publish(CastPlayback(state: .playing, position: target, duration: 60, volume: 0.2))

        XCTAssertFalse(check(r.plan, "22").satisfied(),
                       "En föråldrad mediestatus duger inte som bevis.")
    }

    /// Positionen låg redan nära målet. Det var så momentet kunde godkännas
    /// utan att sökningen hade gjort något.
    func testASeekCannotPassWhenThePositionNeverMoved() {
        let r = rig(.media, position: 24, duration: 60)
        r.suite.mp4Duration = 60

        check(r.plan, "21").start?()
        r.suite.seekTarget = 26
        r.engine.complete(r.suite.seekRequestID)
        r.engine.reportMediaStatus()
        // Nära målet, men bara 2 sekunder från utgångsläget.
        r.engine.publish(CastPlayback(state: .playing, position: 26, duration: 60, volume: 0.2))

        XCTAssertFalse(check(r.plan, "22").satisfied(),
                       "Positionen måste bevisligen ha flyttat sig, inte bara råka ligga nära.")
    }

    func testASeekCannotPassOnAnotherRequestsResult() {
        let r = rig(.media, position: 10, duration: 60)
        r.suite.mp4Duration = 60

        check(r.plan, "21").start?()
        let target = r.suite.seekTarget
        // Ett annat, tidigare begäran-id bekräftas.
        r.engine.complete(9999)
        r.engine.reportMediaStatus()
        r.engine.publish(CastPlayback(state: .playing, position: target, duration: 60, volume: 0.2))

        XCTAssertFalse(check(r.plan, "22").satisfied(),
                       "Ett annat kommandos resultat är inte det här kommandots bevis.")
    }

    func testASeekCannotPassOnACallbackFromAnotherSession() {
        let r = rig(.media, position: 10, duration: 60)
        r.suite.mp4Duration = 60

        check(r.plan, "21").start?()
        let target = r.suite.seekTarget
        // Svaret kommer, men märkt med en annan session.
        r.engine.complete(r.suite.seekRequestID, session: "s-gammal")
        r.engine.reportMediaStatus()
        r.engine.publish(CastPlayback(state: .playing, position: target, duration: 60, volume: 0.2))

        XCTAssertFalse(check(r.plan, "22").satisfied(),
                       "Ett svar från en tidigare session bevisar ingenting om den nuvarande.")
    }

    func testAnAbortedSeekFailsAtOnce() {
        let r = rig(.media, position: 10, duration: 60)
        r.suite.mp4Duration = 60

        check(r.plan, "21").start?()
        r.engine.abort(r.suite.seekRequestID)

        XCTAssertNotNil(check(r.plan, "22").failWhen?(),
                        "En avbruten sökning ska falla direkt.")
    }

    func testAFullyVerifiedSeekPasses() {
        let r = rig(.media, position: 10, duration: 60)
        r.suite.mp4Duration = 60

        check(r.plan, "21").start?()
        let target = r.suite.seekTarget
        r.engine.complete(r.suite.seekRequestID)
        r.engine.reportMediaStatus()
        r.engine.publish(CastPlayback(state: .playing, position: target, duration: 60, volume: 0.2))

        XCTAssertTrue(check(r.plan, "22").satisfied(),
                      "Bekräftad begäran, ny status, rätt position och bevisad flytt ska godkännas.")
    }

    // MARK: - Stop

    func testUnknownPlaybackStateIsNotProofOfAStoppedStream() {
        let r = rig(.media, position: 10, duration: 60)

        check(r.plan, "23").start?()
        r.engine.complete(r.suite.stopRequestID)
        r.engine.reportMediaStatus()
        r.engine.publish(CastPlayback(state: .unknown, position: 0, duration: 0, volume: 0.2))

        XCTAssertFalse(check(r.plan, "23").satisfied(),
                       "unknown betyder att mottagaren inte sagt något, inte att den stoppat.")
    }

    func testAConfirmedStopWithIdleStatePasses() {
        let r = rig(.media, position: 10, duration: 60)

        check(r.plan, "23").start?()
        r.engine.complete(r.suite.stopRequestID)
        r.engine.reportMediaStatus()
        r.engine.publish(CastPlayback(state: .idle, position: 0, duration: 0, volume: 0.2))

        XCTAssertTrue(check(r.plan, "23").satisfied())
    }

    func testAStopCannotPassWithoutAFreshStatus() {
        let r = rig(.media, position: 10, duration: 60)

        check(r.plan, "23").start?()
        r.engine.complete(r.suite.stopRequestID)
        // Läget är idle, men ingen ny status har kommit in.
        r.engine.publish(CastPlayback(state: .idle, position: 0, duration: 0, volume: 0.2))
        r.suite.mediaReportsAtStop = r.service.mediaStatusReports

        XCTAssertFalse(check(r.plan, "23").satisfied())
    }

    // MARK: - Laddning

    func testALoadCannotPassOnAnotherRequestsConfirmation() {
        let r = rig(.media)

        check(r.plan, "11").start?()
        XCTAssertNotNil(r.suite.loadRequestID)
        r.engine.complete(4242)

        XCTAssertFalse(check(r.plan, "12").satisfied(),
                       "Laddningen måste bekräftas av sin egen begäran.")

        r.engine.complete(r.suite.loadRequestID)
        XCTAssertTrue(check(r.plan, "12").satisfied())
    }

    func testALoadFromAnEndedSessionIsNotCounted() {
        let r = rig(.media)

        check(r.plan, "11").start?()
        let id = r.suite.loadRequestID
        r.engine.complete(id, session: "s-gammal")

        XCTAssertFalse(check(r.plan, "12").satisfied())
        XCTAssertFalse(r.service.requestConfirmed(id))
    }

    // MARK: - Tjänstens korrelation för sig

    func testTheServiceOnlyConfirmsARequestFromTheCurrentSession() {
        let engine = ValidityEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        service.start()
        engine.report(devices: [device])
        engine.usable(device: device, session: "s-1")

        service.load(CastTestView.sources[0])
        let id = service.lastSent?.id
        XCTAssertNotNil(id)

        engine.complete(id)
        XCTAssertTrue(service.requestConfirmed(id))

        // Sessionen byts. Det gamla id:t får inte längre räknas.
        engine.usable(device: device, session: "s-2")
        XCTAssertFalse(service.requestConfirmed(id),
                       "Ett id från den förra sessionen får inte bekräfta något i den nya.")
    }

    func testTheServiceForgetsRequestsWhenTheSessionEnds() {
        let engine = ValidityEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        service.start()
        engine.report(devices: [device])
        engine.usable(device: device)

        service.load(CastTestView.sources[0])
        let id = service.lastSent?.id
        engine.complete(id)
        XCTAssertNotNil(service.request(id))

        engine.delegate?.castEngine(engine, didChangeConnection: .idle, device: nil)
        XCTAssertNil(service.request(id), "Begäranden från en avslutad session släpps.")
        XCTAssertNil(service.lastSent)
    }

    func testAnAbortedRequestIsNotTreatedAsPending() {
        let engine = ValidityEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        service.start()
        engine.report(devices: [device])
        engine.usable(device: device)

        service.load(CastTestView.sources[0])
        let id = service.lastSent?.id
        engine.abort(id)

        XCTAssertTrue(service.requestFailed(id))
        XCTAssertTrue(service.requestSettled(id))
        XCTAssertFalse(service.requestConfirmed(id))
    }

    // MARK: - Statuspollning

    func testOnlyOneStatusRequestIsInFlightAtATime() {
        let engine = ValidityEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        service.start()
        engine.report(devices: [device])
        engine.usable(device: device)

        // En statusförfrågan kräver en mediesession, annars är den ogiltig.
        service.refreshStatus()
        XCTAssertFalse(service.awaitingStatus, "Utan mediesession ställs ingen fråga.")
        service.load(CastTestView.sources[0])

        service.refreshStatus()
        XCTAssertTrue(service.awaitingStatus)
        let first = service.lastSent?.id
        XCTAssertNotNil(first)

        // Fler förfrågningar under väntan ska inte skickas: i den fysiska
        // körningen avbröt de varandra en gång per sekund.
        service.refreshStatus()
        service.refreshStatus()
        XCTAssertEqual(service.lastSent?.id, first)

        engine.complete(first)
        XCTAssertFalse(service.awaitingStatus)

        service.refreshStatus()
        XCTAssertNotEqual(service.lastSent?.id, first)
    }

    func testNoStatusRequestWithoutAMediaSession() {
        let engine = ValidityEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        service.start()
        engine.report(devices: [device])
        engine.usable(device: device)

        // Det här var källan till felkod 4 i den fysiska rapporten: en
        // statusförfrågan efter att strömmen stoppats.
        service.refreshStatus()
        XCTAssertNil(service.lastSent, "Ingen förfrågan utan mediesession.")

        service.load(CastTestView.sources[0])
        engine.publish(CastPlayback(state: .playing, position: 1, duration: 60, volume: 0.2))
        service.refreshStatus()
        XCTAssertNotNil(service.lastSent)

        // Strömmen tar slut: mediesessionen är borta igen.
        engine.publish(CastPlayback(state: .idle, idleReason: .finished))
        let before = service.lastSent?.id
        service.refreshStatus()
        XCTAssertEqual(service.lastSent?.id, before,
                       "Efter att strömmen tagit slut finns ingen mediesession att fråga.")
    }

    func testAFailedStatusRequestReleasesTheGate() {
        let engine = ValidityEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        service.start()
        engine.report(devices: [device])
        engine.usable(device: device)

        service.load(CastTestView.sources[0])
        service.refreshStatus()
        XCTAssertTrue(service.awaitingStatus, "Förfrågan ska vara i luften.")

        engine.abort(service.lastSent?.id)
        XCTAssertFalse(service.awaitingStatus,
                       "En avbruten förfrågan får inte låsa grinden för alltid.")
    }

    func testAManualWaitDoesNotPollAtAll() {
        let r = rig(.background)
        let prompt = check(r.plan, "B2")
        XCTAssertNil(prompt.poll, "Sviten väntar på en människa, inte på mottagaren.")

        let verify = check(r.plan, "B3")
        XCTAssertGreaterThanOrEqual(verify.pollInterval, 5,
                                    "Under en lång manuell väntan ska det pollas sällan.")
    }

    func testThePollIntervalIsNeverSubSecond() {
        let r = rig(.full)
        for item in r.plan.checks + r.plan.teardown where item.poll != nil {
            XCTAssertGreaterThanOrEqual(item.pollInterval, 1,
                                        "\(item.id) pollar för tätt.")
        }
    }

    // MARK: - Uteblivet manuellt moment

    func testAnUnperformedManualMomentIsNeverAFunctionalFault() {
        let r = rig(.background)
        let verify = check(r.plan, "B3")

        XCTAssertNil(r.coach.leftAt)
        XCTAssertEqual(verify.timeoutStatus?(), .manual)

        r.coach.didEnterBackground()
        XCTAssertEqual(verify.timeoutStatus?(), .fail,
                       "Utfördes momentet men sessionen föll, ÄR det ett fel.")
    }

    func testThePromptCanBeSkippedWithoutFailingTheRun() {
        let clock = Date(timeIntervalSince1970: 1_700_000_000)
        var now = clock
        let plan = CastTestPlan(
            name: "prov",
            checks: [CastCheck(id: "P1", group: "Prov", title: "instruktion",
                               expected: "bekräftelse",
                               kind: .prompt(title: "Gör något", body: "och bekräfta"),
                               timeout: 60,
                               timeoutStatus: { .manual })],
            teardown: [])
        let runner = CastTestRunner(plan: plan, now: { now }, schedule: { _, _ in })

        runner.run()
        XCTAssertNotNil(runner.pendingPrompt, "Sviten ska stanna och visa instruktionen.")
        XCTAssertEqual(runner.pendingPrompt?.title, "Gör något")

        runner.skipPrompt()
        XCTAssertEqual(runner.result(for: "P1")?.status, .skipped)
        XCTAssertEqual(runner.failed, 0, "Att hoppa över är inget fel.")
        now = clock.addingTimeInterval(1)
        XCTAssertEqual(runner.state, .finished)
    }

    func testAnUnansweredPromptBecomesManualNotFail() {
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        let plan = CastTestPlan(
            name: "prov",
            checks: [CastCheck(id: "P1", group: "Prov", title: "instruktion",
                               expected: "bekräftelse",
                               kind: .prompt(title: "Gör något", body: "och bekräfta"),
                               timeout: 60,
                               timeoutStatus: { .manual })],
            teardown: [])
        let runner = CastTestRunner(plan: plan, now: { now }, schedule: { _, _ in })

        runner.run()
        now = now.addingTimeInterval(61)
        runner.tick()

        XCTAssertEqual(runner.result(for: "P1")?.status, .manual)
        XCTAssertEqual(runner.failed, 0)
        XCTAssertNil(runner.pendingPrompt)
    }

    func testAnAcknowledgedPromptPasses() {
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        let plan = CastTestPlan(
            name: "prov",
            checks: [CastCheck(id: "P1", group: "Prov", title: "instruktion",
                               expected: "bekräftelse",
                               kind: .prompt(title: "Gör något", body: "och bekräfta"),
                               timeout: 60)],
            teardown: [])
        let runner = CastTestRunner(plan: plan, now: { now }, schedule: { _, _ in })

        runner.run()
        runner.acknowledgePrompt()
        XCTAssertEqual(runner.result(for: "P1")?.status, .pass)
        now = now.addingTimeInterval(1)
        XCTAssertEqual(runner.state, .finished)
    }
}
