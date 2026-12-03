import XCTest
@testable import AiMRemoteV2

// SIMULERADE TESTER för direktiv 03G. De provar de fem rättelserna:
// livscykeln, bakgrundstestets tidtagning, naturligt avslutad uppspelning,
// diagnostikens korrelation och rapportfilernas namn.
//
// Ingen Chromecast, ingen Google Cast-SDK och inget nätverk är inblandat.

/// Testdubbel som kan svara på begäranden, för korrelationsproven.
@MainActor
private final class LifecycleEngine: CastEngine {
    weak var delegate: CastEngineDelegate?
    var readiness: CastReceiverReadiness = .unavailable
    var sdkVersion = "4.8.6-testdubbel"
    var sessionID: String?
    var sessionOrigin: CastSessionOrigin?

    var statusCalls = 0
    private var nextID = 500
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
    func setVolume(_ volume: Float) { send("volume") }
    func load(_ source: CastMediaSource) { send("load \(source.id)") }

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

    func fail(_ id: Int?, code: Int) {
        guard let id else { return }
        let failure = CastFailure(code: code, message: "fel \(code)")
        delegate?.castEngine(self, didUpdateRequest: CastRequestUpdate(
            id: id, kind: kinds[id] ?? "begäran", outcome: .failed(failure),
            sessionID: sessionID))
        // Motorn skickar INTE didFail för en statusförfrågan. Dubbeln härmar
        // det, eftersom det är precis den regeln som provas.
        if kinds[id] != "status" {
            delegate?.castEngine(self, didFail: failure)
        }
    }

    func complete(_ id: Int?) {
        guard let id else { return }
        delegate?.castEngine(self, didUpdateRequest: CastRequestUpdate(
            id: id, kind: kinds[id] ?? "begäran", outcome: .completed, sessionID: sessionID))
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

    func publish(_ playback: CastPlayback) {
        delegate?.castEngine(self, didUpdatePlayback: playback)
    }

    func reportMediaStatus() {
        delegate?.castEngine(self, didReceiveFromReceiver: .mediaStatus)
    }
}

@MainActor
private final class QuietProbe: CastNetworkProbe {
    var status: CastNetworkStatus = .wifi
    func start() {}
}

@MainActor
private final class QuietRemote: CastRemoteSnapshot {
    var isReady = true
    var statusText = "Ansluten"
    var tvName = "TCL 43P635"
}

@MainActor
final class CastLifecycleTests: XCTestCase {

    private let device = CastDevice(id: "u-1", name: "Smart TV",
                                    model: "TCL Google TV", deviceID: "d-1")

    private var build: CastBuildInfo {
        CastBuildInfo(version: "1.0.0", build: "23", commit: "abcdef1234567890",
                      iosVersion: "18.7.8")
    }

    /// Klocka som går när testet säger till.
    private final class Clock {
        var date = Date(timeIntervalSince1970: 1_700_000_000)
        func now() -> Date { date }
        func advance(_ seconds: Double) { date = date.addingTimeInterval(seconds) }
    }

    private func makeCoach(_ clock: Clock) -> CastBackgroundCoach {
        CastBackgroundCoach(now: { clock.now() }, center: nil)
    }

    // MARK: - Bakgrundscoachen: tidtagning

    func testTheCoachTimesTheActualBackgroundTransition() {
        let clock = Clock()
        let coach = makeCoach(clock)

        XCTAssertNil(coach.elapsed, "Utan övergång finns ingen tid.")

        coach.didEnterBackground()
        XCTAssertNotNil(coach.leftAt)
        XCTAssertNil(coach.returnedAt)
        XCTAssertNil(coach.elapsed, "Bara halva mätningen är gjord.")

        clock.advance(20)
        coach.willEnterForeground()

        XCTAssertEqual(coach.elapsed ?? 0, 20, accuracy: 0.001)
        XCTAssertTrue(coach.elapsedAccepted)
    }

    func testTheCoachKeepsTheFirstTransitionAndIgnoresRepeats() {
        let clock = Clock()
        let coach = makeCoach(clock)

        coach.didEnterBackground()
        let first = coach.leftAt
        clock.advance(5)
        // En andra notis för samma övergång, eller appdelegatens anrop
        // ovanpå notisen, får inte flytta starttiden.
        coach.didEnterBackground()

        XCTAssertEqual(coach.leftAt, first,
                       "Tidtagningen startar en gång per övergång.")
    }

    func testTheCoachIgnoresAForegroundReturnItNeverLeftFor() {
        let clock = Clock()
        let coach = makeCoach(clock)

        coach.willEnterForeground()
        XCTAssertNil(coach.returnedAt,
                     "Utan en bakgrundsövergång finns ingen återkomst att mäta.")
    }

    func testTooShortAndTooLongTimesAreBothRejected() {
        for (away, accepted) in [(5.0, false), (14.9, false), (15.0, true),
                                 (20.0, true), (35.0, true), (35.1, false),
                                 (120.0, false)] {
            let clock = Clock()
            let coach = makeCoach(clock)
            coach.didEnterBackground()
            clock.advance(away)
            coach.willEnterForeground()
            XCTAssertEqual(coach.elapsedAccepted, accepted,
                           "\(away) s borta: godtas ska vara \(accepted).")
        }
    }

    func testTheCoachSaysWhatItMeasuredInPlainWords() {
        let clock = Clock()
        let coach = makeCoach(clock)
        XCTAssertEqual(coach.elapsedDescription, "ingen bakgrundsövergång uppmätt")

        coach.didEnterBackground()
        clock.advance(22.4)
        coach.willEnterForeground()
        XCTAssertTrue(coach.elapsedDescription.contains("22.4"))
        XCTAssertTrue(coach.elapsedDescription.contains("15"))
        XCTAssertTrue(coach.elapsedDescription.contains("35"))
    }

    func testAResetClearsTheMeasurement() {
        let clock = Clock()
        let coach = makeCoach(clock)
        coach.didEnterBackground()
        clock.advance(20)
        coach.willEnterForeground()

        coach.reset()
        XCTAssertNil(coach.leftAt)
        XCTAssertNil(coach.returnedAt)
        XCTAssertNil(coach.elapsed)
    }

    // MARK: - Nekad notisbehörighet

    func testADeniedNotificationPermissionIsExplainedNotHidden() {
        let coach = CastBackgroundCoach(center: nil)
        // Utan notiscentral kan behörigheten inte efterfrågas, vilket är
        // samma läge som en nekad: ingen påminnelse kommer.
        coach.requestAuthorization()
        XCTAssertFalse(coach.notificationScheduled)
        XCTAssertTrue(coach.authorizationNote.contains("inte efterfrågad")
                        || coach.authorizationNote.contains("nekade")
                        || coach.authorizationNote.contains("klockan"),
                      "Produktägaren måste få veta att ingen påminnelse kommer.")
    }

    func testTheBackgroundMomentWorksWithoutNotifications() {
        let clock = Clock()
        let coach = makeCoach(clock)
        // Nekad behörighet: ingen notis läggs, men mätningen fungerar ändå.
        coach.didEnterBackground()
        XCTAssertFalse(coach.notificationScheduled)
        clock.advance(20)
        coach.willEnterForeground()
        XCTAssertTrue(coach.elapsedAccepted,
                      "Momentet ska gå att genomföra utan notisbehörighet.")
    }

    // MARK: - Naturligt avslutad uppspelning

    func testPlaybackThatEndedOnItsOwnIsRecognised() {
        XCTAssertTrue(CastPlayback(state: .idle, idleReason: .finished).endedOnItsOwn)
        XCTAssertFalse(CastPlayback(state: .idle, idleReason: .cancelled).endedOnItsOwn,
                       "Stoppad av ett kommando är inte naturligt avslutad.")
        XCTAssertFalse(CastPlayback(state: .idle, idleReason: .none).endedOnItsOwn)
        XCTAssertFalse(CastPlayback(state: .unknown, idleReason: .finished).endedOnItsOwn,
                       "unknown är inte idle.")
        XCTAssertFalse(CastPlayback(state: .playing).endedOnItsOwn)
    }

    func testTheIdleReasonsMatchTheSDKNumbering() {
        XCTAssertEqual(CastIdleReason.from(0), .none)
        XCTAssertEqual(CastIdleReason.from(1), .finished)
        XCTAssertEqual(CastIdleReason.from(2), .cancelled)
        XCTAssertEqual(CastIdleReason.from(3), .interrupted)
        XCTAssertEqual(CastIdleReason.from(4), .error)
        XCTAssertEqual(CastIdleReason.from(99), .none,
                       "Ett okänt skäl får inte råka bli ett känt.")
    }

    func testAStreamThatEndedOnItsOwnIsNotStoppedAgain() {
        let rig = makeRig(.media)
        rig.engine.publish(CastPlayback(state: .idle, position: 52, duration: 52,
                                        volume: 0.2, idleReason: .finished))

        let stop = check(rig.plan, "23")
        let reason = stop.skipWhen?()
        XCTAssertNotNil(reason, "En ström som tagit slut behöver inget stoppkommando.")
        XCTAssertTrue(reason?.contains("tog slut") ?? false)
    }

    func testAStreamStoppedByACommandIsStillStopped() {
        let rig = makeRig(.media)
        rig.engine.publish(CastPlayback(state: .playing, position: 10, duration: 52, volume: 0.2))

        XCTAssertNil(check(rig.plan, "23").skipWhen?(),
                     "Något spelar: stoppet ska skickas och verifieras.")
    }

    func testTheTeardownSeparatesANaturalEndFromACommand() {
        let rig = makeRig(.media)
        let teardown = check(rig.plan, "44")

        rig.engine.publish(CastPlayback(state: .idle, position: 52, duration: 52,
                                        volume: 0.2, idleReason: .finished))
        XCTAssertTrue(teardown.skipWhen?()?.contains("tog slut av sig själv") ?? false)

        rig.engine.publish(CastPlayback(state: .idle, position: 0, duration: 0,
                                        volume: 0.2, idleReason: .cancelled))
        XCTAssertTrue(teardown.skipWhen?()?.contains("redan stoppad") ?? false)
    }

    func testUnknownAloneNeverSkipsTheStopEither() {
        let rig = makeRig(.media)
        rig.engine.publish(CastPlayback(state: .unknown, position: 0, duration: 0, volume: 0.2))

        XCTAssertNil(check(rig.plan, "44").skipWhen?(),
                     "unknown säger ingenting, så stoppet måste skickas och bekräftas.")
    }

    // MARK: - Diagnostiken

    /// En fallen statusförfrågan satte förr tjänstens globala fel, och den
    /// koden följde sedan med som "felkod" i varje efterföljande moment.
    func testAFailedStatusRequestDoesNotLeakIntoTheGlobalFailure() {
        let (service, engine) = connected()
        service.note("innan")
        XCTAssertNil(service.failure)

        service.load(CastTestView.sources[0])
        engine.complete(service.lastSent?.id)
        engine.publish(CastPlayback(state: .playing, position: 5, duration: 60, volume: 0.2))

        service.refreshStatus()
        let statusID = service.lastSent?.id
        // Felkod 4 är GCKErrorCodeInvalidRequest, den som skräpade ned
        // diagnostiken i den fysiska rapporten.
        engine.fail(statusID, code: 4)

        XCTAssertTrue(service.requestFailed(statusID), "Begäran föll, och det loggas.")
        XCTAssertNil(service.failure,
                     "Men den får inte bli tjänstens fel och följa med till nästa moment.")
        XCTAssertFalse(service.awaitingStatus)
    }

    func testAFailedMediaRequestStillBecomesTheServiceFailure() {
        let (service, engine) = connected()
        service.load(CastTestView.sources[0])
        engine.fail(service.lastSent?.id, code: 30)

        XCTAssertEqual(service.failure?.code, 30,
                       "Ett riktigt mediefel ska synas som tjänstens fel.")
    }

    func testNoStatusRequestIsSentWithoutAMediaSession() {
        let (service, engine) = connected()
        XCTAssertFalse(service.mediaLoaded)

        service.refreshStatus()
        XCTAssertEqual(engine.statusCalls, 0,
                       "Utan mediesession är statusförfrågan ogiltig och svarar felkod 4.")

        service.load(CastTestView.sources[0])
        XCTAssertTrue(service.mediaLoaded)
        service.refreshStatus()
        XCTAssertEqual(engine.statusCalls, 1)
    }

    func testTheMediaSessionIsForgottenWhenPlaybackGoesIdle() {
        let (service, engine) = connected()
        service.load(CastTestView.sources[0])
        XCTAssertTrue(service.mediaLoaded)

        engine.publish(CastPlayback(state: .idle, idleReason: .finished))
        XCTAssertFalse(service.mediaLoaded)

        engine.statusCalls = 0
        service.refreshStatus()
        XCTAssertEqual(engine.statusCalls, 0,
                       "Efter att strömmen tagit slut finns ingen mediesession att fråga.")
    }

    func testAMomentReportsItsOwnRequestIDAndNoOneElses() {
        let rig = makeRig(.media)
        let load = check(rig.plan, "11")
        let confirm = check(rig.plan, "12")

        load.start?()
        let ownID = rig.suite.loadRequestID
        XCTAssertNotNil(ownID)

        // En senare, orelaterad begäran.
        rig.service.refreshStatus()
        XCTAssertNotEqual(rig.service.lastSent?.id, ownID)

        // Momentet ska ändå redovisa SITT id.
        XCTAssertEqual(confirm.evidence().requestID, ownID,
                       "Ett moment får aldrig redovisa ett annat kommandos begäran-id.")
    }

    func testAMomentWithoutItsOwnRequestReportsNoRequestID() {
        let rig = makeRig(.media)
        rig.service.refreshStatus()

        // Moment 08 har ingen egen begäran. Förr hade det ärvt det senaste
        // id:t som råkade finnas.
        XCTAssertNil(check(rig.plan, "08").evidence().requestID)
    }

    func testACorrelatedMomentReportsItsOwnFailureCode() {
        let rig = makeRig(.media)
        check(rig.plan, "11").start?()
        rig.engine.fail(rig.suite.loadRequestID, code: 30)

        let evidence = check(rig.plan, "12").evidence()
        XCTAssertEqual(evidence.code, 30)
        XCTAssertEqual(evidence.requestID, rig.suite.loadRequestID)
    }

    // MARK: - Rapportfilerna

    func testTheArtifactNameCarriesBuildAndRunID() {
        let stem = CastTestController.artifactStem(build: "23", runID: "CAST-20261129-120000")
        XCTAssertEqual(stem, "TechRabbitRemoteV2-b23-CAST-20261129-120000")
        XCTAssertTrue(stem.contains("b23"), "Buildnummer ska finnas i filnamnet.")
        XCTAssertTrue(stem.contains("CAST-20261129-120000"),
                      "Körnings-ID ska finnas i filnamnet.")
    }

    func testTwoRunsNeverShareAFileName() {
        let a = CastTestController.artifactStem(build: "23", runID: "CAST-20261129-120000")
        let b = CastTestController.artifactStem(build: "23", runID: "CAST-20261129-120501")
        XCTAssertNotEqual(a, b)
    }

    func testTheReportCarriesTheBackgroundMeasurementAndIdleReason() {
        let clock = Clock()
        let coach = makeCoach(clock)
        coach.didEnterBackground()
        clock.advance(21)
        coach.willEnterForeground()

        let (service, engine) = connected()
        engine.publish(CastPlayback(state: .idle, position: 52, duration: 52,
                                    volume: 0.2, idleReason: .finished))

        let plan = CastTestPlan(name: "prov",
                                checks: [CastCheck(id: "01", group: "Prov", title: "moment",
                                                   expected: "-")],
                                teardown: [])
        let runner = CastTestRunner(plan: plan, now: { clock.now() }, schedule: { _, _ in })
        runner.run()

        let data = CastTestReport.data(runner: runner, service: service, build: build,
                                       network: QuietProbe(), remote: QuietRemote(),
                                       coach: coach)

        XCTAssertEqual(data.backgroundSeconds ?? 0, 21, accuracy: 0.001)
        XCTAssertTrue(data.backgroundAccepted)
        XCTAssertNotNil(data.backgroundLeftAt)
        XCTAssertNotNil(data.backgroundReturnedAt)
        XCTAssertTrue(data.idleReason.contains("tog slut"))
        XCTAssertTrue(CastTestReport.jsonRoundTrips(data),
                      "JSON måste gå att läsa tillbaka oförändrad.")

        let text = CastTestReport.markdown(data)
        XCTAssertTrue(text.contains("## Bakgrundsmomentet"))
        XCTAssertTrue(text.contains("Tid borta"))
        XCTAssertTrue(text.contains("Idle-skäl"))
    }

    func testTheVersionLineIsReadableAndCommitFallsBackHonestly() {
        XCTAssertEqual(build.versionLine, "1.0.0 (23)")
        let blank = CastBuildInfo(version: "", build: "", commit: "", iosVersion: "18.0")
        XCTAssertEqual(blank.commit, "", "Tomt är tomt: rapporten ska inte hitta på en commit.")
    }

    // MARK: - Bakgrundsmomenten i sviten

    func testTheBackgroundGroupLoadsALongEnoughSource() {
        let rig = makeRig(.background)
        let ids = rig.plan.checks.map(\.id)
        XCTAssertTrue(ids.contains("B1"), "Bakgrundsläget ska ladda sin egen källa.")
        XCTAssertTrue(ids.contains("B5"), "Tiden borta ska verifieras.")

        // Den längsta verifierade källan är HLS-strömmen: uppmätt 600 s,
        // mot MP4:ans 52. Bakgrundsmomentet behöver speltid kvar.
        let load = check(rig.plan, "B1")
        load.start?()
        XCTAssertEqual(rig.service.lastCommand, "load hls")
    }

    func testTheTimingMomentIsManualWhenTheTimeWasWrong() {
        let rig = makeRig(.background)
        let timing = check(rig.plan, "B5")

        XCTAssertFalse(timing.satisfied(), "Ingen mätning: inte godkänt.")
        XCTAssertEqual(timing.timeoutStatus?(), .manual,
                       "Fel tid är inte ett funktionsfel i Cast.")
    }

    func testTheTimingMomentPassesOnAnAcceptedTime() {
        let clock = Clock()
        let coach = makeCoach(clock)
        let rig = makeRig(.background, coach: coach)
        coach.didEnterBackground()
        clock.advance(20)
        coach.willEnterForeground()

        XCTAssertTrue(check(rig.plan, "B5").satisfied())
    }

    func testTheInstructionMomentSignalsAndSaysWhetherAReminderWillCome() {
        let rig = makeRig(.background)
        let prompt = check(rig.plan, "B2")
        guard case .prompt = prompt.kind else {
            return XCTFail("B2 ska stanna och vänta på en bekräftelse.")
        }
        // Startar momentet utan att krascha, och skriver en rad om notiserna.
        prompt.start?()
        XCTAssertTrue(rig.service.logText.contains("Bakgrundsmomentet väntar"))
        XCTAssertFalse(prompt.observe().isEmpty)
    }

    // MARK: - Riggning

    private struct Rig {
        let service: CastService
        let engine: LifecycleEngine
        let suite: CastSuiteContext
        let plan: CastTestPlan
        let coach: CastBackgroundCoach
    }

    private func connected() -> (CastService, LifecycleEngine) {
        let engine = LifecycleEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        service.start()
        engine.report(devices: [device])
        engine.usable(device: device)
        return (service, engine)
    }

    private func makeRig(_ mode: CastTestMode,
                         coach supplied: CastBackgroundCoach? = nil) -> Rig {
        let engine = LifecycleEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        let suite = CastSuiteContext()
        suite.defaults = UserDefaults(suiteName: "se.aim.remote.v2.lifecycle.\(UUID().uuidString)")!
        let coach = supplied ?? CastBackgroundCoach(center: nil)
        let plan = CastTestPlan.plan(mode, CastTestPlan.Inputs(
            service: service,
            suite: suite,
            network: QuietProbe(),
            remote: QuietRemote(),
            coach: coach,
            sources: CastTestView.sources,
            build: build,
            validateReport: { (true, "provad separat") }))

        service.start()
        engine.report(devices: [device])
        engine.usable(device: device)
        engine.publish(CastPlayback(state: .playing, position: 10, duration: 60, volume: 0.2))
        return Rig(service: service, engine: engine, suite: suite, plan: plan, coach: coach)
    }

    private func check(_ plan: CastTestPlan, _ id: String) -> CastCheck {
        let found = (plan.checks + plan.teardown).first { $0.id == id }
        return found ?? CastCheck(id: id, group: "saknas",
                                  title: "moment \(id) finns inte i sviten",
                                  expected: "-", satisfied: { false })
    }
}
