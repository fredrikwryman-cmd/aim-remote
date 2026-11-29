import XCTest
@testable import AiMRemoteV2

// SIMULERADE TESTER för direktiv 03E. De provar testmotorn, inte Cast.
// Ingen Chromecast, ingen Google Cast-SDK och inget nätverk är inblandat.
//
// Ett godkänt test här betyder att motorn räknar rätt, blockerar rätt och
// rapporterar rätt. Det säger ingenting om huruvida video spelas upp på en
// verklig TV. Fysiskt verifierad uppspelning får aldrig förväxlas med
// simulerade testresultat.

/// Klocka som inte går av sig själv. Tidsgränserna provas genom att flytta
/// den för hand.
@MainActor
private final class FakeClock {
    private(set) var date = Date(timeIntervalSince1970: 1_700_000_000)
    private var pending: [() -> Void] = []

    func now() -> Date { date }

    func schedule(_ delay: Double, _ block: @escaping () -> Void) {
        pending.append(block)
    }

    func advance(_ seconds: Double) {
        date = date.addingTimeInterval(seconds)
    }

    /// Kör det som ligger på kö. Hjärtslaget lägger upp sig själv igen, så
    /// ett anrop motsvarar ett slag.
    func beat() {
        let work = pending
        pending = []
        work.forEach { $0() }
    }

    var queued: Int { pending.count }
}

/// Liten testdubbel för motorn, utan Cast.
/// Räknare som går att dela mellan ett moments stängningar.
@MainActor
private final class Counter {
    var value = 0
}

@MainActor
private final class Probe: CastNetworkProbe {
    var status: CastNetworkStatus = .wifi
    var startCalls = 0
    func start() { startCalls += 1 }
}

@MainActor
private final class Remote: CastRemoteSnapshot {
    var isReady = true
    var statusText = "Ansluten"
    var tvName = "TCL 43P635"
}

/// Testdubbel i stället för Cast-SDK:t, för de prov som kör den riktiga
/// Cast-sviten.
@MainActor
private final class KitEngine: CastEngine {
    weak var delegate: CastEngineDelegate?
    var readiness: CastReceiverReadiness = .unavailable
    var sdkVersion = "4.8.6-testdubbel"
    var sessionID: String?
    var sessionOrigin: CastSessionOrigin?

    var loadCalls: [CastMediaSource] = []
    var stopCalls = 0
    var endSessionCalls = 0
    var volumeCalls: [Float] = []
    var connectCalls: [String] = []

    func initializeIfNeeded() throws {}
    func startDiscovery() {}
    func stopDiscovery() {}
    func connect(deviceID: String) -> Bool { connectCalls.append(deviceID); return true }
    func disconnect() {}
    func endSession() { endSessionCalls += 1 }
    func load(_ source: CastMediaSource) { loadCalls.append(source) }
    func play() {}
    func pause() {}
    func stop() { stopCalls += 1 }
    func seek(to position: Double) {}
    func setVolume(_ volume: Float) { volumeCalls.append(volume) }
    func refreshStatus() {}

    func report(devices: [CastDevice]) {
        delegate?.castEngine(self, didUpdateDevices: devices)
    }

    func report(connection: CastConnectionState, device: CastDevice? = nil) {
        delegate?.castEngine(self, didChangeConnection: connection, device: device)
    }

    func usable(device: CastDevice, session: String = "s-1") {
        sessionID = session
        sessionOrigin = .started
        readiness = .ready
        delegate?.castEngine(self, didChangeConnection: .connected, device: device)
        delegate?.castEngine(self, didChangeReadiness: .ready)
    }

    func report(playback: CastPlayback) {
        delegate?.castEngine(self, didUpdatePlayback: playback)
    }
}

@MainActor
final class CastTestKitTests: XCTestCase {

    private func runner(_ plan: CastTestPlan, clock: FakeClock) -> CastTestRunner {
        CastTestRunner(plan: plan,
                       now: { clock.now() },
                       schedule: { clock.schedule($0, $1) })
    }

    private func check(_ id: String,
                       expected: String = "-",
                       kind: CastCheck.Kind = .expect,
                       dependsOn: [String] = [],
                       timeout: Double = 10,
                       retries: Int = 0,
                       skipWhen: (@MainActor () -> String?)? = nil,
                       start: (@MainActor () -> Void)? = nil,
                       satisfied: @MainActor @escaping () -> Bool = { true }) -> CastCheck {
        CastCheck(id: id,
                  group: "Prov",
                  title: "moment \(id)",
                  expected: expected,
                  kind: kind,
                  dependsOn: dependsOn,
                  timeout: timeout,
                  retries: retries,
                  skipWhen: skipWhen,
                  start: start,
                  satisfied: satisfied,
                  observe: { "observerat \(id)" })
    }

    // MARK: - Tillståndsmaskinen

    func testPlanRunsEveryCheckInOrderAndFinishes() {
        let clock = FakeClock()
        let plan = CastTestPlan(name: "prov",
                                checks: [check("01"), check("02")],
                                teardown: [check("90")])
        let engine = runner(plan, clock: clock)
        engine.run()

        XCTAssertEqual(engine.state, .finished)
        XCTAssertEqual(engine.results.map(\.id), ["01", "02", "90"])
        XCTAssertEqual(engine.passed, 3)
        XCTAssertEqual(engine.failed, 0)
        XCTAssertNil(engine.firstFailure)
    }

    func testRunIDIsStableAndReadable() {
        let clock = FakeClock()
        let engine = runner(CastTestPlan(name: "p", checks: [check("01")], teardown: []),
                            clock: clock)
        engine.run()
        XCTAssertTrue(engine.runID.hasPrefix("CAST-"))
        XCTAssertEqual(engine.runID.count, "CAST-20231114-221320".count)
    }

    func testStartClosureRunsOncePerCheck() {
        let clock = FakeClock()
        var starts = 0
        let plan = CastTestPlan(name: "p",
                                checks: [check("01", start: { starts += 1 })],
                                teardown: [])
        runner(plan, clock: clock).run()
        XCTAssertEqual(starts, 1)
    }

    // MARK: - Beroenden och falska positiva

    func testAFailedCheckBlocksItsDependentAndNeverLetsItPass() {
        let clock = FakeClock()
        var ranSecond = false
        let plan = CastTestPlan(
            name: "p",
            checks: [
                check("01", timeout: 5, satisfied: { false }),
                // Villkoret är sant: utan beroendevakten hade det blivit PASS.
                check("02", dependsOn: ["01"], start: { ranSecond = true }, satisfied: { true })
            ],
            teardown: [])
        let engine = runner(plan, clock: clock)
        engine.run()
        clock.advance(6)
        engine.tick()

        XCTAssertEqual(engine.result(for: "01")?.status, .fail)
        XCTAssertEqual(engine.result(for: "02")?.status, .blocked,
                       "Ett blockerat beroende får aldrig ge ett falskt godkänt.")
        XCTAssertFalse(ranSecond, "Momentet får inte ens startas.")
        XCTAssertEqual(engine.passed, 0)
    }

    func testABlockedCheckAlsoBlocksItsOwnDependent() {
        let clock = FakeClock()
        let plan = CastTestPlan(
            name: "p",
            checks: [
                check("01", timeout: 1, satisfied: { false }),
                check("02", dependsOn: ["01"]),
                check("03", dependsOn: ["02"])
            ],
            teardown: [])
        let engine = runner(plan, clock: clock)
        engine.run()
        clock.advance(2)
        engine.tick()

        XCTAssertEqual(engine.result(for: "02")?.status, .blocked)
        XCTAssertEqual(engine.result(for: "03")?.status, .blocked)
        XCTAssertEqual(engine.blocked, 2)
    }

    func testASkippedDependencySkipsRatherThanBlocks() {
        let clock = FakeClock()
        let plan = CastTestPlan(
            name: "p",
            checks: [
                check("01", kind: .skip("källan stöder det inte")),
                check("02", dependsOn: ["01"])
            ],
            teardown: [])
        let engine = runner(plan, clock: clock)
        engine.run()

        XCTAssertEqual(engine.result(for: "01")?.status, .skipped)
        XCTAssertEqual(engine.result(for: "02")?.status, .skipped,
                       "Ett hoppat beroende är inte ett fel och ska inte redovisas som blockerat.")
        XCTAssertEqual(engine.blocked, 0)
    }

    func testAManualDependencyIsNeverTreatedAsPassed() {
        let clock = FakeClock()
        let plan = CastTestPlan(
            name: "p",
            checks: [
                check("01", kind: .manual("läs av själv")),
                check("02", dependsOn: ["01"], satisfied: { true })
            ],
            teardown: [])
        let engine = runner(plan, clock: clock)
        engine.run()

        XCTAssertEqual(engine.result(for: "01")?.status, .manual)
        XCTAssertEqual(engine.result(for: "02")?.status, .skipped)
        XCTAssertEqual(engine.passed, 0)
    }

    // MARK: - Tidsgränser och återförsök

    func testCheckDoesNotFailBeforeItsTimeout() {
        let clock = FakeClock()
        let plan = CastTestPlan(name: "p",
                                checks: [check("01", timeout: 10, satisfied: { false })],
                                teardown: [])
        let engine = runner(plan, clock: clock)
        engine.run()
        clock.advance(9)
        engine.tick()

        XCTAssertEqual(engine.state, .running)
        XCTAssertTrue(engine.results.isEmpty)
    }

    func testCheckFailsWhenItsTimeoutPasses() {
        let clock = FakeClock()
        let plan = CastTestPlan(name: "p",
                                checks: [check("01", timeout: 10, satisfied: { false })],
                                teardown: [])
        let engine = runner(plan, clock: clock)
        engine.run()
        clock.advance(11)
        engine.tick()

        XCTAssertEqual(engine.result(for: "01")?.status, .fail)
        XCTAssertEqual(engine.result(for: "01")?.note, "Tidsgränsen 10 s gick ut.")
    }

    func testRetriesRunTheStartClosureAgainBeforeFailing() {
        let clock = FakeClock()
        var starts = 0
        let plan = CastTestPlan(
            name: "p",
            checks: [check("01", timeout: 5, retries: 2,
                           start: { starts += 1 }, satisfied: { false })],
            teardown: [])
        let engine = runner(plan, clock: clock)
        engine.run()
        XCTAssertEqual(starts, 1)

        clock.advance(6)
        engine.tick()
        XCTAssertEqual(starts, 2)
        XCTAssertEqual(engine.state, .running)

        clock.advance(6)
        engine.tick()
        XCTAssertEqual(starts, 3)

        clock.advance(6)
        engine.tick()
        XCTAssertEqual(engine.result(for: "01")?.status, .fail)
        XCTAssertEqual(engine.result(for: "01")?.attempts, 3)
    }

    func testARetriedCheckThatSucceedsIsPassed() {
        let clock = FakeClock()
        // Faller första försöket, lyckas det andra: motsvarar något som
        // hinner bli klart när det får en chans till.
        let attempts = Counter()
        let plan = CastTestPlan(
            name: "p",
            checks: [check("01", timeout: 5, retries: 1,
                           start: { attempts.value += 1 },
                           satisfied: { attempts.value >= 2 })],
            teardown: [])
        let engine = runner(plan, clock: clock)
        engine.run()
        XCTAssertEqual(engine.state, .running)

        clock.advance(6)
        engine.tick()

        XCTAssertEqual(engine.result(for: "01")?.status, .pass)
        XCTAssertEqual(engine.result(for: "01")?.attempts, 2)
    }

    // MARK: - Hold

    func testHoldPassesOnlyAfterTheConditionHasKept() {
        let clock = FakeClock()
        let plan = CastTestPlan(name: "p",
                                checks: [check("01", kind: .hold(3), timeout: 12,
                                               satisfied: { true })],
                                teardown: [])
        let engine = runner(plan, clock: clock)
        engine.run()
        XCTAssertTrue(engine.results.isEmpty, "Ett hold får inte godkännas direkt.")

        clock.advance(1)
        engine.tick()
        XCTAssertTrue(engine.results.isEmpty)

        clock.advance(3)
        engine.tick()
        XCTAssertEqual(engine.result(for: "01")?.status, .pass)
    }

    func testHoldFailsWhenTheConditionBreaks() {
        let clock = FakeClock()
        var stable = true
        let plan = CastTestPlan(name: "p",
                                checks: [check("01", kind: .hold(3), timeout: 12,
                                               satisfied: { stable })],
                                teardown: [])
        let engine = runner(plan, clock: clock)
        engine.run()
        clock.advance(1)
        engine.tick()

        stable = false
        engine.tick()

        XCTAssertEqual(engine.result(for: "01")?.status, .fail)
        XCTAssertEqual(engine.result(for: "01")?.note, "Tillståndet höll inte hela tiden.")
    }

    // MARK: - Villkorad överhoppning

    func testSkipWhenIsEvaluatedWhenTheCheckStartsNotWhenThePlanIsBuilt() {
        let clock = FakeClock()
        var live = false
        let plan = CastTestPlan(
            name: "p",
            checks: [
                check("01", start: { live = true }),
                check("02", skipWhen: { live ? "direktström" : nil })
            ],
            teardown: [])
        let engine = runner(plan, clock: clock)
        engine.run()

        XCTAssertEqual(engine.result(for: "02")?.status, .skipped)
        XCTAssertEqual(engine.result(for: "02")?.note, "direktström")
    }

    // MARK: - Avbrytning och återställning

    func testCancelSkipsTheRestButStillRunsTeardown() {
        let clock = FakeClock()
        var restored = false
        let plan = CastTestPlan(
            name: "p",
            checks: [
                check("01", timeout: 30, satisfied: { false }),
                check("02"),
                check("03")
            ],
            teardown: [check("90", start: { restored = true })])
        let engine = runner(plan, clock: clock)
        engine.run()
        engine.cancel()

        XCTAssertEqual(engine.state, .cancelled)
        XCTAssertTrue(restored, "Återställningen måste köras även vid avbrytning.")
        XCTAssertEqual(engine.result(for: "01")?.status, .skipped)
        XCTAssertEqual(engine.result(for: "02")?.status, .skipped)
        XCTAssertEqual(engine.result(for: "03")?.status, .skipped)
        XCTAssertEqual(engine.result(for: "90")?.status, .pass)
        XCTAssertEqual(engine.result(for: "01")?.note, "Avbruten av användaren.")
    }

    func testTeardownRunsEvenWhenACheckFails() {
        let clock = FakeClock()
        var restored = false
        let plan = CastTestPlan(
            name: "p",
            checks: [check("01", timeout: 2, satisfied: { false })],
            teardown: [check("90", start: { restored = true })])
        let engine = runner(plan, clock: clock)
        engine.run()
        clock.advance(3)
        engine.tick()

        XCTAssertEqual(engine.state, .finished)
        XCTAssertEqual(engine.failed, 1)
        XCTAssertTrue(restored, "Återställningen måste köras även efter ett fel.")
    }

    func testTeardownIsNotBlockedByAFailedDependencyEarlier() {
        let clock = FakeClock()
        let plan = CastTestPlan(
            name: "p",
            checks: [check("01", timeout: 1, satisfied: { false })],
            teardown: [check("90"), check("91")])
        let engine = runner(plan, clock: clock)
        engine.run()
        clock.advance(2)
        engine.tick()

        XCTAssertEqual(engine.result(for: "90")?.status, .pass)
        XCTAssertEqual(engine.result(for: "91")?.status, .pass)
    }

    func testCancelDoesNothingWhenNothingIsRunning() {
        let clock = FakeClock()
        let engine = runner(CastTestPlan(name: "p", checks: [], teardown: []), clock: clock)
        engine.cancel()
        XCTAssertEqual(engine.state, .idle)
    }

    func testHeartbeatStopsWhenTheRunIsOver() {
        let clock = FakeClock()
        let plan = CastTestPlan(name: "p", checks: [check("01")], teardown: [])
        let engine = runner(plan, clock: clock)
        engine.run()
        XCTAssertEqual(engine.state, .finished)

        // Slaget som låg på kö får inte lägga upp ett nytt.
        clock.beat()
        XCTAssertEqual(clock.queued, 0)
    }

    // MARK: - Tid

    func testIndividualAndTotalTimeIsRecorded() {
        let clock = FakeClock()
        var ready = false
        let plan = CastTestPlan(
            name: "p",
            checks: [check("01", timeout: 30, satisfied: { ready })],
            teardown: [])
        let engine = runner(plan, clock: clock)
        engine.run()
        clock.advance(4)
        ready = true
        engine.tick()

        XCTAssertEqual(engine.result(for: "01")?.seconds ?? 0, 4, accuracy: 0.01)
        XCTAssertEqual(engine.elapsed, 4, accuracy: 0.01)
    }

    // MARK: - Rapporten

    private func finishedRun() -> (CastTestRunner, CastService, KitEngine, Probe, Remote) {
        let clock = FakeClock()
        let engine = KitEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        let probe = Probe()
        let remote = Remote()
        let plan = CastTestPlan(name: "prov",
                                checks: [check("01"), check("02", kind: .manual("läs av"))],
                                teardown: [check("90")])
        let runner = CastTestRunner(plan: plan,
                                    now: { clock.now() },
                                    schedule: { clock.schedule($0, $1) })
        service.start()
        engine.report(devices: [CastDevice(id: "u-1", name: "Smart TV",
                                           model: "TCL Google TV", deviceID: "d-1")])
        runner.run()
        return (runner, service, engine, probe, remote)
    }

    private var build: CastBuildInfo {
        CastBuildInfo(version: "1.0.0", build: "21", commit: "abc1234", iosVersion: "18.1")
    }

    /// Coach utan notiscentral: ett enhetstest har ingen app att be om lov.
    private func silentCoach() -> CastBackgroundCoach {
        CastBackgroundCoach(center: nil)
    }

    func testReportDataCarriesEverythingTheDirectiveAsksFor() {
        let (runner, service, _, probe, remote) = finishedRun()
        let data = CastTestReport.data(runner: runner, service: service,
                                       build: build, network: probe, remote: remote,
                                       coach: silentCoach())

        XCTAssertEqual(data.runID, runner.runID)
        XCTAssertEqual(data.appVersion, "1.0.0")
        XCTAssertEqual(data.appBuild, "21")
        XCTAssertEqual(data.commit, "abc1234")
        XCTAssertEqual(data.iosVersion, "18.1")
        XCTAssertEqual(data.sdkVersion, "4.8.6-testdubbel")
        XCTAssertEqual(data.network, "wifi")
        XCTAssertTrue(data.remoteReady)
        XCTAssertEqual(data.counts.total, 3)
        XCTAssertEqual(data.results.count, 3)
        XCTAssertFalse(data.diagnostics.isEmpty)
        XCTAssertNotNil(data.startedAt)
        XCTAssertNotNil(data.finishedAt)
    }

    func testManualMomentsAreListedAsRemainingWork() {
        let (runner, service, _, probe, remote) = finishedRun()
        let data = CastTestReport.data(runner: runner, service: service,
                                       build: build, network: probe, remote: remote,
                                       coach: silentCoach())
        XCTAssertTrue(data.manualPoints.contains { $0.contains("MANUAL_VERIFICATION_REQUIRED") })
    }

    func testMarkdownIsReadableAndNamesTheRun() {
        let (runner, service, _, probe, remote) = finishedRun()
        let data = CastTestReport.data(runner: runner, service: service,
                                       build: build, network: probe, remote: remote,
                                       coach: silentCoach())
        let text = CastTestReport.markdown(data)

        XCTAssertTrue(text.contains("# Cast-testkörning \(runner.runID)"))
        XCTAssertTrue(text.contains("## Sammanfattning"))
        XCTAssertTrue(text.contains("## Testresultat"))
        XCTAssertTrue(text.contains("| 01 |"))
        XCTAssertTrue(text.contains("Cast SDK"))
        XCTAssertTrue(text.contains("Simulerade kodtester bevisar ingenting"))
    }

    func testJSONIsValidAndRoundTrips() throws {
        let (runner, service, _, probe, remote) = finishedRun()
        let data = CastTestReport.data(runner: runner, service: service,
                                       build: build, network: probe, remote: remote,
                                       coach: silentCoach())

        XCTAssertTrue(CastTestReport.jsonRoundTrips(data))

        let text = try XCTUnwrap(CastTestReport.json(data))
        let raw = try XCTUnwrap(text.data(using: .utf8))
        // Går den att läsa som godtycklig JSON är den syntaktiskt giltig.
        let object = try JSONSerialization.jsonObject(with: raw)
        let dictionary = try XCTUnwrap(object as? [String: Any])
        XCTAssertEqual(dictionary["runID"] as? String, runner.runID)
        XCTAssertNotNil(dictionary["results"])

        let decoded = try CastTestReport.decoder().decode(CastTestReportData.self, from: raw)
        XCTAssertEqual(decoded, data)
    }

    func testStatusStringsAreTheOnesTheDirectiveNames() {
        XCTAssertEqual(CastCheckStatus.pass.rawValue, "PASS")
        XCTAssertEqual(CastCheckStatus.fail.rawValue, "FAIL")
        XCTAssertEqual(CastCheckStatus.blocked.rawValue, "BLOCKED")
        XCTAssertEqual(CastCheckStatus.skipped.rawValue, "SKIPPED")
        XCTAssertEqual(CastCheckStatus.manual.rawValue, "MANUAL_VERIFICATION_REQUIRED")
        XCTAssertEqual(CastCheckStatus.allCases.count, 5)
    }

    func testOnlyPassUnlocksADependent() {
        for status in CastCheckStatus.allCases {
            XCTAssertEqual(status.unlocksDependents, status == .pass,
                           "\(status.rawValue) får bara släppa vidare om det är PASS.")
        }
    }

    func testScrubRemovesLinesThatCouldCarryASecret() {
        XCTAssertEqual(CastTestReport.scrub("Bearer abc123"),
                       "[rad borttagen: kunde innehålla en hemlighet]")
        XCTAssertEqual(CastTestReport.scrub("api-key=hemlig"),
                       "[rad borttagen: kunde innehålla en hemlighet]")
        XCTAssertEqual(CastTestReport.scrub("Ansluten till Smart TV."),
                       "Ansluten till Smart TV.")
        // Den svenska loggtexten om nyckelringen ska inte strykas.
        XCTAssertEqual(CastTestReport.scrub("Nyckelringsgruppen är egen."),
                       "Nyckelringsgruppen är egen.")
    }

    // MARK: - Cast-sviten

    private func castPlan(service: CastService,
                          context: CastSuiteContext,
                          probe: Probe,
                          remote: Remote,
                          mode: CastTestMode = .full,
                          coach: CastBackgroundCoach? = nil) -> CastTestPlan {
        CastTestPlan.plan(mode, CastTestPlan.Inputs(service: service,
                                                    suite: context,
                                                    network: probe,
                                                    remote: remote,
                                                    coach: coach ?? silentCoach(),
                                                    sources: CastTestView.sources,
                                                    build: build,
                                                    validateReport: { (true, "provad separat") }))
    }

    private func isolatedContext() -> CastSuiteContext {
        let context = CastSuiteContext()
        let suite = UserDefaults(suiteName: "se.aim.remote.v2.tests.\(UUID().uuidString)")!
        context.defaults = suite
        return context
    }

    func testTheCastPlanCoversEveryMomentTheDirectiveLists() {
        let engine = KitEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        let plan = castPlan(service: service, context: isolatedContext(),
                            probe: Probe(), remote: Remote())
        let ids = Set(plan.allIDs)

        // 01 till 48, utom 28 som är uppdelat: 28a paus, 28b återupptagning,
        // 28c sökning och 28d verifiering av sökningen.
        for number in 1...48 where number != 28 {
            let id = String(format: "%02d", number)
            XCTAssertTrue(ids.contains(id), "Moment \(id) saknas i sviten.")
        }
        for id in ["28a", "28b", "28c", "28d"] {
            XCTAssertTrue(ids.contains(id), "Moment \(id) saknas i sviten.")
        }
        // Bakgrundsmomenten, med B0 som säkrar tillräcklig speltid.
        for id in ["B1", "B2", "B3", "B4", "B5"] {
            XCTAssertTrue(ids.contains(id), "Bakgrundsmoment \(id) saknas.")
        }
        XCTAssertEqual(plan.teardown.map(\.id), ["44", "45", "46", "47", "48"])
    }

    func testEveryCastMomentHasAnExpectationWrittenDown() {
        let engine = KitEngine()
        let service = CastService(engine: engine, enabled: true, schedule: { _, _ in })
        let plan = castPlan(service: service, context: isolatedContext(),
                            probe: Probe(), remote: Remote())
        for check in plan.checks + plan.teardown {
            XCTAssertFalse(check.expected.isEmpty, "Moment \(check.id) saknar förväntat värde.")
            XCTAssertFalse(check.title.isEmpty, "Moment \(check.id) saknar titel.")
        }
    }

    /// Det här är felet 03D rättade, nu bevakat av testmotorn: en session som
    /// finns men inte är användbar får inte ge godkända medie-moment.
    func testAConnectedButNotReadySessionBlocksEveryMediaMoment() {
        let clock = FakeClock()
        let kit = KitEngine()
        let service = CastService(engine: kit, enabled: true, schedule: { _, _ in })
        let context = isolatedContext()
        let probe = Probe()
        let device = CastDevice(id: "u-1", name: "Smart TV", deviceID: "d-1")
        let plan = castPlan(service: service, context: context, probe: probe, remote: Remote())
        let engine = runner(plan, clock: clock)

        engine.run()
        kit.report(devices: [device])
        engine.tick()
        // Ansluten, men mediekanalen blir aldrig klar.
        kit.sessionID = "s-1"
        kit.sessionOrigin = .started
        kit.report(connection: .connected, device: device)
        engine.tick()

        // Låt varje tidsgräns gå ut.
        for _ in 0..<60 {
            clock.advance(40)
            engine.tick()
        }

        XCTAssertEqual(engine.result(for: "08")?.status, .pass, "Sessionen fanns.")
        XCTAssertEqual(engine.result(for: "09")?.status, .fail, "Beredskapen blev aldrig klar.")
        XCTAssertEqual(engine.result(for: "10")?.status, .blocked)
        XCTAssertEqual(engine.result(for: "11")?.status, .blocked)
        XCTAssertEqual(engine.result(for: "13")?.status, .blocked)
        XCTAssertEqual(engine.result(for: "24")?.status, .blocked)
        XCTAssertTrue(kit.loadCalls.isEmpty, "Ingen laddning får skickas utan beredskap.")
    }

    func testTheSuiteNeverConnectsToAnArbitraryReceiver() {
        let context = isolatedContext()
        let one = CastDevice(id: "u-1", name: "Vardagsrummet", deviceID: "d-1")
        let two = CastDevice(id: "u-2", name: "Köket", deviceID: "d-2")

        XCTAssertNil(context.receiver(among: [one, two]),
                     "Två mottagare och inget sparat val: sviten får inte gissa.")
        XCTAssertEqual(context.receiver(among: [one])?.id, one.id,
                       "En enda mottagare är inte godtycklig.")

        context.rememberReceiver(two)
        XCTAssertEqual(context.receiver(among: [one, two])?.id, two.id)
        XCTAssertEqual(context.rememberedReceiverID(), two.id)
    }

    func testARememberedReceiverThatIsGoneIsNotUsed() {
        let context = isolatedContext()
        let one = CastDevice(id: "u-1", name: "Vardagsrummet", deviceID: "d-1")
        let two = CastDevice(id: "u-2", name: "Köket", deviceID: "d-2")
        context.rememberReceiver(two)
        context.chosenDevice = nil

        XCTAssertNil(context.receiver(among: [one, CastDevice(id: "u-3", name: "Sovrum",
                                                              deviceID: "d-3")]),
                     "Den sparade mottagaren syns inte: välj inte någon annan.")
    }

    // MARK: - Bakgrund och förgrund

    func testTheControllerOnlyRecordsABackgroundVisitDuringARun() {
        let kit = KitEngine()
        let service = CastService(engine: kit, enabled: true, schedule: { _, _ in })
        let controller = CastTestController(service: service,
                                            sources: CastTestView.sources,
                                            build: build)

        controller.applicationDidEnterBackground()
        XCTAssertFalse(controller.context.backgroundVisited,
                       "Utan pågående körning finns ingenting att mäta.")
    }

    func testTheBackgroundMomentIsManualAndNeverClaimsToControlIOS() {
        let kit = KitEngine()
        let service = CastService(engine: kit, enabled: true, schedule: { _, _ in })
        let plan = castPlan(service: service, context: isolatedContext(),
                            probe: Probe(), remote: Remote())
        guard let background = plan.checks.first(where: { $0.id == "B2" }) else {
            return XCTFail("Bakgrundsinstruktionen B2 saknas i sviten.")
        }
        guard case let .prompt(title, body) = background.kind else {
            return XCTFail("Bakgrundsmomentet måste stanna och vänta på en bekräftelse: "
                + "motorn kan inte lägga appen i bakgrunden själv, och en loggrad "
                + "som glider förbi räcker inte.")
        }
        XCTAssertTrue(title.contains("hemskärmen"))
        XCTAssertTrue(title.contains("20 sekunder"), "Instruktionen ska säga hur länge.")
        XCTAssertTrue(body.contains("ÅTERVÄND NU"), "Påminnelsen ska nämnas.")
        XCTAssertTrue(body.contains("15 och 35"), "Det accepterade intervallet ska stå.")
        XCTAssertTrue(body.contains("hoppa över"))
        // Uteblivet manuellt moment är inte ett funktionsfel.
        XCTAssertEqual(background.timeoutStatus?(), .manual)
    }

    /// Lämnade produktägaren aldrig appen är det INTE ett funktionsfel i
    /// Cast-sessionen. Det var precis vad den fysiska körningen redovisade.
    func testAnUnperformedBackgroundMomentIsNotReportedAsAFunctionalFault() {
        let kit = KitEngine()
        let service = CastService(engine: kit, enabled: true, schedule: { _, _ in })
        let coach = silentCoach()
        let plan = castPlan(service: service, context: isolatedContext(),
                            probe: Probe(), remote: Remote(), coach: coach)
        let check = plan.checks.first { $0.id == "B3" }

        // Ingen uppmätt bakgrundsövergång: momentet utfördes inte.
        XCTAssertNil(coach.leftAt)
        XCTAssertEqual(check?.timeoutStatus?(), .manual,
                       "Momentet utfördes inte: MANUAL, inte FAIL.")

        // Gjorde han det, men sessionen föll, ÄR det ett fel.
        coach.didEnterBackground()
        XCTAssertEqual(check?.timeoutStatus?(), .fail)
    }

    func testTheBackgroundComparisonIsSkippedWhenThePositionWasNeverRead() {
        let kit = KitEngine()
        let service = CastService(engine: kit, enabled: true, schedule: { _, _ in })
        let context = isolatedContext()
        let plan = castPlan(service: service, context: context, probe: Probe(), remote: Remote())
        let check = plan.checks.first { $0.id == "B4" }

        context.backgroundPosition = 0
        XCTAssertNotNil(check?.skipWhen?(), "Utan en position att jämföra mot går det inte.")

        context.backgroundPosition = 12
        XCTAssertNil(check?.skipWhen?())
    }

    func testEveryTargetedModeReusesTheSameChecks() {
        let kit = KitEngine()
        let service = CastService(engine: kit, enabled: true, schedule: { _, _ in })
        let full = castPlan(service: service, context: isolatedContext(),
                            probe: Probe(), remote: Remote(), mode: .full)
        let fullIDs = Set(full.allIDs)

        for mode in CastTestMode.allCases where mode != .full {
            let plan = castPlan(service: service, context: isolatedContext(),
                                probe: Probe(), remote: Remote(), mode: mode)
            XCTAssertFalse(plan.checks.isEmpty, "\(mode.rawValue) saknar moment.")
            if mode == .guided { continue }
            // Inget riktat läge får hitta på egna moment: de ska vara samma
            // moment som den fullständiga körningen använder.
            for id in plan.checks.map(\.id) {
                XCTAssertTrue(fullIDs.contains(id),
                              "\(mode.rawValue) har ett eget moment \(id).")
            }
        }
    }

    func testTheGuidedMomentsAreMarkedAsTheOwnersObservationNotAsPass() {
        let kit = KitEngine()
        let service = CastService(engine: kit, enabled: true, schedule: { _, _ in })
        let plan = castPlan(service: service, context: isolatedContext(),
                            probe: Probe(), remote: Remote(), mode: .guided)

        XCTAssertEqual(plan.checks.count, 6)
        for check in plan.checks {
            guard case .prompt = check.kind else {
                return XCTFail("\(check.id) ska vara ett guidat moment.")
            }
            XCTAssertEqual(check.acknowledgedStatus, .manual,
                           "\(check.id): en bekräftelse från produktägaren är en "
                            + "iakttagelse, inte ett maskinmätt godkänt.")
            XCTAssertEqual(check.timeoutStatus?(), .manual)
        }
    }

    // MARK: - Parallell funktionalitet

    func testTheParallelRemoteCheckIsSkippedWhenTheRemoteWasNotConnected() {
        let kit = KitEngine()
        let service = CastService(engine: kit, enabled: true, schedule: { _, _ in })
        let context = isolatedContext()
        let plan = castPlan(service: service, context: context, probe: Probe(), remote: Remote())
        let check = plan.checks.first { $0.id == "41" }

        context.remoteWasReady = false
        XCTAssertNotNil(check?.skipWhen?())

        context.remoteWasReady = true
        XCTAssertNil(check?.skipWhen?())
    }

    /// Fjärrprotokollet kvitterar inte ett lyckat kommando, så momentet får
    /// aldrig redovisas som godkänt.
    func testTheRemoteCommandMomentIsSkippedWithItsReasonSpelledOut() {
        let kit = KitEngine()
        let service = CastService(engine: kit, enabled: true, schedule: { _, _ in })
        let plan = castPlan(service: service, context: isolatedContext(),
                            probe: Probe(), remote: Remote())
        let check = plan.checks.first { $0.id == "42" }
        guard case let .skip(reason)? = check?.kind else {
            return XCTFail("Moment 42 ska vara hoppat, inte godkänt.")
        }
        XCTAssertTrue(reason.contains("kvitterar inte"))
    }

    // MARK: - Volymen

    func testTheVolumeChangeIsSmallAndNeverLoud() {
        let kit = KitEngine()
        let service = CastService(engine: kit, enabled: true, schedule: { _, _ in })
        let context = isolatedContext()
        let plan = castPlan(service: service, context: context, probe: Probe(), remote: Remote())
        let change = plan.checks.first { $0.id == "31" }

        // Hög utgångsvolym: sviten sänker.
        context.originalVolume = 0.8
        change?.start?()
        XCTAssertEqual(context.volumeTarget ?? 0, 0.70, accuracy: 0.001)

        // Låg utgångsvolym: sviten höjer, men bara en liten bit.
        context.originalVolume = 0.02
        change?.start?()
        XCTAssertEqual(context.volumeTarget ?? 0, 0.12, accuracy: 0.001)

        // Aldrig över taket, vilken utgångsvolym som helst.
        for start in stride(from: Float(0), through: 1.0, by: 0.05) {
            context.originalVolume = start
            change?.start?()
            let target = context.volumeTarget ?? -1
            XCTAssertLessThanOrEqual(target, max(start, CastTestPlan.volumeCeiling),
                                     "Volymen får aldrig höjas över taket.")
            // Förändringen måste alltid gå att skilja från utgångsvärdet.
            XCTAssertGreaterThanOrEqual(abs(target - start),
                                        CastTestPlan.volumeMinimumChange,
                                        "Ändringen måste gå att skilja från baslinjen.")
        }
    }

    /// Kärnan i direktiv 03F: toleransen måste vara mindre än förändringen,
    /// annars godkänns en oförändrad volym.
    func testTheVolumeToleranceIsSmallerThanTheChangeItVerifies() {
        XCTAssertLessThan(CastTestPlan.volumeTolerance, CastTestPlan.volumeStep,
                          "En tolerans större än förändringen godkänner en oförändrad volym.")
        XCTAssertLessThan(CastTestPlan.volumeMinimumChange, CastTestPlan.volumeStep)
        XCTAssertLessThan(CastTestPlan.seekTolerance, CastTestPlan.seekMinimumMove,
                          "Samma sak för sökningen: toleransen måste vara mindre än flytten.")
    }

    func testTheTeardownRestoresTheVolumeItSaved() {
        let kit = KitEngine()
        let service = CastService(engine: kit, enabled: true, schedule: { _, _ in })
        let context = isolatedContext()
        let device = CastDevice(id: "u-1", name: "Smart TV", deviceID: "d-1")
        let plan = castPlan(service: service, context: context, probe: Probe(), remote: Remote())
        let restore = plan.teardown.first { $0.id == "45" }

        service.start()
        kit.report(devices: [device])
        kit.usable(device: device)

        context.originalVolume = 0.42
        context.volumeRestored = false
        XCTAssertNil(restore?.skipWhen?(), "Volymen var ändrad och måste återställas.")
        restore?.start?()
        XCTAssertEqual(kit.volumeCalls.last ?? -1, 0.42, accuracy: 0.001)
    }

    func testTheTeardownSkipsTheVolumeWhenItWasNeverTouched() {
        let kit = KitEngine()
        let service = CastService(engine: kit, enabled: true, schedule: { _, _ in })
        let context = isolatedContext()
        let plan = castPlan(service: service, context: context, probe: Probe(), remote: Remote())
        let restore = plan.teardown.first { $0.id == "45" }

        context.originalVolume = nil
        XCTAssertEqual(restore?.skipWhen?(), "Volymen lästes aldrig, så ingenting ändrades.")

        context.originalVolume = 0.4
        context.volumeRestored = true
        XCTAssertEqual(restore?.skipWhen?(), "Volymen återställdes redan i moment 34.")
    }

    // MARK: - Oberoende

    func testTheSuiteOnlyReadsTheRemoteAndCannotChangeIt() {
        // CastRemoteSnapshot har tre läsbara värden och ingen metod. Det är
        // själva garantin: det finns ingenting att anropa. Att det här bygger
        // och går igenom utan att TVConnection finns i testet är poängen.
        let remote = Remote()
        XCTAssertTrue(remote.isReady)
        XCTAssertEqual(remote.tvName, "TCL 43P635")
        XCTAssertFalse(remote.statusText.isEmpty)
    }
}
