import XCTest
@testable import AiMRemoteV2

// SIMULERADE TESTER för direktiv 03D. Ingen Chromecast, ingen Google
// Cast-SDK och inget nätverk är inblandat. Testerna visar att CastService
// skiljer anslutning från mottagarberedskap, att en död session inte
// återanvänds och att felkod 106 hanteras enligt Googles dokumenterade
// semantik.
//
// De säger ingenting om huruvida Cast fungerar mot en verklig mottagare.
// En testdubbel är inte bevis för fysisk Cast-funktion: det måste
// produktägaren prova på TV:n.

/// Testdubbel i stället för SDK:t. Egen kopia i den här filen, så att
/// 03D-testerna inte ändrar åtkomsten på dubbeln i CastServiceTests.
@MainActor
private final class SessionEngine: CastEngine {
    weak var delegate: CastEngineDelegate?

    var readiness: CastReceiverReadiness = .unavailable

    var sdkVersion = "4.8.6-testdubbel"
    var sessionID: String?
    var sessionOrigin: CastSessionOrigin?

    var connectCalls: [String] = []
    var loadCalls: [CastMediaSource] = []
    var playCalls = 0
    var pauseCalls = 0
    var disconnectCalls = 0
    var endSessionCalls = 0
    var seekCalls: [Double] = []
    var volumeCalls: [Float] = []
    var refreshCalls = 0
    var startDiscoveryCalls = 0
    var connectAccepts = true

    func initializeIfNeeded() throws {}
    func startDiscovery() { startDiscoveryCalls += 1 }
    func stopDiscovery() {}

    func connect(deviceID: String) -> Bool {
        connectCalls.append(deviceID)
        return connectAccepts
    }

    func disconnect() { disconnectCalls += 1 }
    func endSession() { endSessionCalls += 1 }
    func load(_ source: CastMediaSource) { loadCalls.append(source) }
    func play() { playCalls += 1 }
    func pause() { pauseCalls += 1 }
    func stop() {}
    func seek(to position: Double) { seekCalls.append(position) }
    func setVolume(_ volume: Float) { volumeCalls.append(volume) }
    func refreshStatus() { refreshCalls += 1 }

    // Svar tillbaka, som SDK:t hade gjort.

    func report(devices: [CastDevice]) {
        delegate?.castEngine(self, didUpdateDevices: devices)
    }

    func report(connection: CastConnectionState, device: CastDevice? = nil) {
        delegate?.castEngine(self, didChangeConnection: connection, device: device)
    }

    func report(readiness value: CastReceiverReadiness) {
        readiness = value
        delegate?.castEngine(self, didChangeReadiness: value)
    }

    func report(suspend reason: CastSuspendReason) {
        delegate?.castEngine(self, didSuspend: reason)
    }

    func report(playback: CastPlayback) {
        delegate?.castEngine(self, didUpdatePlayback: playback)
    }

    func report(failure: CastFailure) {
        delegate?.castEngine(self, didFail: failure)
    }

    func report(request update: CastRequestUpdate) {
        delegate?.castEngine(self, didUpdateRequest: update)
    }
}

@MainActor
private final class StepClock {
    var delays: [Double] = []
    private var work: [() -> Void] = []

    func schedule(_ delay: Double, _ block: @escaping () -> Void) {
        delays.append(delay)
        work.append(block)
    }

    func fire() {
        let pending = work
        work = []
        pending.forEach { $0() }
    }
}

@MainActor
final class CastSessionTests: XCTestCase {
    private let tv = CastDevice(id: "u-1", name: "Smart TV",
                                model: "TCL Google TV", deviceID: "d-1",
                                address: "192.168.1.30:8009")

    private let clip = CastMediaSource(id: "mp4",
                                       title: "Testklipp",
                                       url: URL(string: "https://example.org/klipp.mp4")!,
                                       contentType: "video/mp4",
                                       isLive: false)

    private func make() -> (CastService, SessionEngine, StepClock) {
        let engine = SessionEngine()
        let clock = StepClock()
        let service = CastService(engine: engine,
                                  enabled: true,
                                  schedule: { clock.schedule($0, $1) })
        return (service, engine, clock)
    }

    /// Initierad, letande och ansluten, men utan mottagarberedskap.
    private func connectedOnly() -> (CastService, SessionEngine, StepClock) {
        let (service, engine, clock) = make()
        service.start()
        service.startDiscovery()
        engine.report(devices: [tv])
        service.connect(to: tv)
        engine.report(connection: .connected, device: tv)
        return (service, engine, clock)
    }

    /// Ansluten med en användbar mediekanal.
    private func usable() -> (CastService, SessionEngine, StepClock) {
        let (service, engine, clock) = connectedOnly()
        engine.report(readiness: .ready)
        return (service, engine, clock)
    }

    // MARK: - Ansluten men ännu inte användbar session

    func testConnectedWithoutReceiverReadinessDoesNotAllowMedia() {
        let (service, engine, _) = connectedOnly()

        XCTAssertEqual(service.connection, .connected)
        XCTAssertEqual(service.readiness, .unavailable)
        XCTAssertFalse(service.canLoadMedia,
                       "Ansluten får inte ensamt betyda att media går att ladda.")

        service.load(clip)
        XCTAssertTrue(engine.loadCalls.isEmpty, "Ingen load får nå SDK:t utan beredskap.")
        XCTAssertEqual(service.failure?.code, CastService.Code.notReady)
    }

    func testTransportCommandsAreRefusedWithoutReceiverReadiness() {
        let (service, engine, _) = connectedOnly()
        engine.report(playback: CastPlayback(state: .paused))

        service.play()
        service.pause()
        service.seek(to: 10)
        service.setVolume(0.5)
        service.refreshStatus()

        XCTAssertEqual(engine.playCalls, 0)
        XCTAssertEqual(engine.pauseCalls, 0)
        XCTAssertTrue(engine.seekCalls.isEmpty)
        XCTAssertTrue(engine.volumeCalls.isEmpty)
        XCTAssertEqual(engine.refreshCalls, 0)
    }

    func testReadinessIsReadFromTheEngineAndNotFromTheCachedValue() {
        let (service, engine, _) = usable()
        XCTAssertTrue(service.canLoadMedia)

        // SDK:t tappar mediekanalen utan att rapportera det. Nästa kommando
        // ska läsa det verkliga värdet, inte det publicerade.
        engine.readiness = .unavailable
        service.load(clip)

        XCTAssertTrue(engine.loadCalls.isEmpty)
        XCTAssertEqual(service.readiness, .unavailable)
        XCTAssertEqual(service.failure?.code, CastService.Code.notReady)
    }

    // MARK: - Förlorad session före medieladdning

    func testSessionLostBeforeLoadIsRefusedWithTheStateInTheMessage() {
        let (service, engine, _) = usable()
        engine.report(connection: .idle)

        XCTAssertEqual(service.connection, .idle)
        XCTAssertFalse(service.canLoadMedia)

        service.load(clip)
        XCTAssertTrue(engine.loadCalls.isEmpty)
        XCTAssertEqual(service.failure?.code, CastService.Code.local)
        XCTAssertTrue(service.logText.contains("ingen session"))
    }

    // MARK: - Felkod 106

    func testErrorCode106MarksTheSessionDeadAndBlocksMedia() {
        let (service, engine, _) = usable()

        engine.report(failure: CastFailure(code: CastErrorCode.applicationNotRunningForJoin,
                                           message: "Application is not running for join."))

        XCTAssertTrue(service.needsNewSession,
                      "106 betyder att mottagarappen inte går att ansluta till igen.")
        XCTAssertEqual(service.readiness, .unavailable)
        XCTAssertFalse(service.canLoadMedia)

        service.load(clip)
        XCTAssertTrue(engine.loadCalls.isEmpty)
        XCTAssertEqual(service.failure?.code, CastService.Code.staleSession)
    }

    func testErrorCode106ExplainsItselfInTheLog() {
        let (service, engine, _) = usable()
        engine.report(failure: CastFailure(code: 106, message: "Application is not running for join."))

        XCTAssertTrue(service.logText.contains("[kod 106]"))
        XCTAssertTrue(service.logText.contains("Starta en ny session"))
        XCTAssertTrue(service.logText.contains("Ingen automatisk återanslutning"))
    }

    func testEveryCannotRejoinCodeMarksTheSessionDead() {
        for code in CastErrorCode.cannotRejoin {
            let (service, engine, _) = usable()
            engine.report(failure: CastFailure(code: code, message: "fel \(code)"))
            XCTAssertTrue(service.needsNewSession, "Kod \(code) ska kräva en ny session.")
        }
    }

    /// Koderna är avlästa ur GCKError.h i den installerade 4.8.6, inte ur en
    /// annan SDK-version: numreringen har ändrats mellan versioner.
    func testTheCannotRejoinCodesMatchTheInstalledSDKHeader() {
        XCTAssertEqual(CastErrorCode.applicationNotRunning, 21)
        XCTAssertEqual(CastErrorCode.mediaLoadFailed, 30)
        XCTAssertEqual(CastErrorCode.noMediaSession, 32)
        XCTAssertEqual(CastErrorCode.applicationNotRunningWithNamespaceMismatched, 104)
        XCTAssertEqual(CastErrorCode.applicationNotRunningWhenResumed, 105)
        XCTAssertEqual(CastErrorCode.applicationNotRunningForJoin, 106)
        XCTAssertEqual(CastErrorCode.applicationNotRunningForJoinWhenReconnecting, 107)
        XCTAssertEqual(CastErrorCode.applicationNotRunningWithApplicationIDMismatch, 108)

        // 108 saknas pa Googles referenssida och hittades genom att lasa
        // headerfilen. Den betyder ocksa att mottagarappen inte gar att
        // ansluta till, sa den hor till samma grupp.
        XCTAssertTrue(CastErrorCode.cannotRejoin.contains(108))
        XCTAssertFalse(CastErrorCode.cannotRejoin.contains(CastErrorCode.mediaLoadFailed),
                       "Ett laddningsfel betyder inte att sessionen är död.")
        XCTAssertNotNil(CastErrorCode.meaning(108))
    }

    func testAnOrdinaryFailureDoesNotMarkTheSessionDead() {
        let (service, engine, _) = usable()
        // 30 är MediaLoadFailed: mottagaren körs, mediet gick inte att ladda.
        engine.report(failure: CastFailure(code: CastErrorCode.mediaLoadFailed,
                                           message: "Mediet gick inte att ladda."))

        XCTAssertFalse(service.needsNewSession)
        XCTAssertEqual(service.connection, .connected)
        XCTAssertTrue(service.canLoadMedia, "Ett laddningsfel får inte riva sessionen.")
    }

    // MARK: - Suspended och resumed

    func testSuspendedSessionReportsItsReasonAndBlocksMedia() {
        let (service, engine, _) = usable()

        engine.report(suspend: .appBackgrounded)
        engine.report(connection: .suspended)

        XCTAssertEqual(service.connection, .suspended)
        XCTAssertEqual(service.suspendReason, .appBackgrounded)
        XCTAssertEqual(service.readiness, .unavailable)
        XCTAssertFalse(service.canLoadMedia)

        service.load(clip)
        XCTAssertTrue(engine.loadCalls.isEmpty)
        XCTAssertTrue(service.logText.contains("skäl 1 AppBackgrounded"))
        XCTAssertTrue(service.logText.contains("appen gick i bakgrunden"))
    }

    func testResumedSessionBecomesUsableAgain() {
        let (service, engine, _) = usable()
        engine.report(suspend: .appBackgrounded)
        engine.report(connection: .suspended)
        XCTAssertFalse(service.canLoadMedia)

        // SDK:t återupptar sessionen självt.
        engine.report(connection: .connected, device: tv)
        engine.report(readiness: .ready)

        XCTAssertEqual(service.connection, .connected)
        XCTAssertNil(service.suspendReason)
        XCTAssertTrue(service.canLoadMedia)

        service.load(clip)
        XCTAssertEqual(engine.loadCalls.count, 1)
    }

    func testEverySuspendReasonHasItsDocumentedName() {
        // Värdena är GCKConnectionSuspendReason i SDK 4.8.6.
        XCTAssertEqual(CastSuspendReason.from(-1), .unknown)
        XCTAssertEqual(CastSuspendReason.from(0), .none)
        XCTAssertEqual(CastSuspendReason.from(1), .appBackgrounded)
        XCTAssertEqual(CastSuspendReason.from(2), .networkError)
        XCTAssertEqual(CastSuspendReason.from(3), .networkNotReachable)
        XCTAssertEqual(CastSuspendReason.from(4), .appTerminated)
        XCTAssertEqual(CastSuspendReason.from(99), .unknown,
                       "Ett okänt skäl får inte råka bli ett känt.")
        XCTAssertEqual(CastSuspendReason.appBackgrounded.name, "AppBackgrounded")
    }

    func testSuspendedSessionStillAllowsEndingIt() {
        let (service, engine, _) = usable()
        engine.report(connection: .suspended)

        service.endSession()
        XCTAssertEqual(engine.endSessionCalls, 1)
        XCTAssertEqual(service.connection, .disconnecting)
    }

    // MARK: - Inaktuell sessionsreferens

    func testADeadSessionIsNotReusedAndANewOneNeedsAnExplicitRequest() {
        let (service, engine, _) = usable()
        engine.report(failure: CastFailure(code: 106, message: "join misslyckades"))
        XCTAssertTrue(service.needsNewSession)

        // Ingenting händer av sig själv: inget nytt anslutningsanrop.
        XCTAssertEqual(engine.connectCalls.count, 1)

        // Användaren ber uttryckligen om en ny session.
        service.reconnect()

        XCTAssertEqual(engine.connectCalls.count, 2, "En ny session ska startas, inte den gamla återanvändas.")
        XCTAssertFalse(service.needsNewSession)
        XCTAssertEqual(service.connection, .connecting)
    }

    func testReconnectWithoutAVisibleReceiverAsksForANewSearch() {
        let (service, engine, _) = usable()
        engine.report(failure: CastFailure(code: 106, message: "join misslyckades"))
        // Mottagaren försvann ur listan.
        engine.report(devices: [])

        service.reconnect()

        XCTAssertEqual(engine.connectCalls.count, 1, "Ingen anslutning mot en enhet som inte syns.")
        XCTAssertTrue(service.logText.contains("Leta efter mottagare igen"))
    }

    func testConnectingToANewReceiverClearsTheOldSessionState() {
        let (service, engine, _) = usable()
        service.load(clip)
        engine.report(failure: CastFailure(code: 106, message: "join misslyckades"))

        let other = CastDevice(id: "u-2", name: "Köket", deviceID: "d-2")
        engine.report(devices: [tv, other])
        service.connect(to: other)

        XCTAssertFalse(service.needsNewSession)
        XCTAssertTrue(service.testedSources.isEmpty, "Testade källor hör till den gamla sessionen.")
        XCTAssertEqual(service.device?.id, other.id)
    }

    // MARK: - Avbruten och misslyckad medieladdning

    func testFailedLoadRequestIsRecordedWithItsRequestIDAndCode() {
        let (service, engine, _) = usable()
        service.load(clip)
        XCTAssertEqual(engine.loadCalls.count, 1)

        let failure = CastFailure(code: CastErrorCode.mediaLoadFailed, message: "LOAD failed")
        engine.report(request: CastRequestUpdate(id: 7, kind: "load mp4", outcome: .failed(failure)))

        XCTAssertEqual(service.lastResult?.id, 7)
        XCTAssertEqual(service.lastResult?.failure?.code, CastErrorCode.mediaLoadFailed)
        XCTAssertTrue(service.logText.contains("begäran 7"))
        XCTAssertTrue(service.logText.contains("[kod 30]"))
    }

    func testAbortedRequestIsRecordedWithItsReason() {
        let (service, engine, _) = usable()
        engine.report(request: CastRequestUpdate(id: 9, kind: "load mp4", outcome: .aborted(reason: 2)))

        XCTAssertEqual(service.lastResult?.id, 9)
        XCTAssertTrue(service.logText.contains("avbröts, skäl 2"))
    }

    func testCompletedRequestIsConfirmedAndVisibleAsAResult() {
        let (service, engine, _) = usable()
        service.load(clip)

        engine.report(request: CastRequestUpdate(id: 4, kind: "load mp4", outcome: .sent))
        engine.report(request: CastRequestUpdate(id: 4, kind: "load mp4", outcome: .completed))

        XCTAssertEqual(service.lastResult?.outcome, .completed)
        XCTAssertTrue(service.logText.contains("bekräftad av mottagaren"))
    }

    func testConfirmedTransportCommandCountsAsTested() {
        let (service, engine, _) = usable()
        engine.report(request: CastRequestUpdate(id: 11, kind: "play", outcome: .completed))
        XCTAssertTrue(service.transportTested)
    }

    func testAFailedTransportRequestDoesNotBlockTheNextAttempt() {
        let (service, engine, _) = usable()
        engine.report(playback: CastPlayback(state: .paused))

        service.play()
        XCTAssertEqual(engine.playCalls, 1)

        // Utan nollställning hade vakten mot dubbelskick blockerat nästa
        // försök för alltid, eftersom uppspelningsläget aldrig ändrades.
        engine.report(request: CastRequestUpdate(id: 3, kind: "play",
                                                 outcome: .failed(CastFailure(code: 2, message: "timeout"))))
        service.play()
        XCTAssertEqual(engine.playCalls, 2)
    }

    // MARK: - Request-timeout och callbacks

    func testUnansweredRequestIsReportedAfterTheTimeout() {
        let (service, engine, clock) = usable()
        engine.report(request: CastRequestUpdate(id: 21, kind: "load mp4", outcome: .sent))

        XCTAssertTrue(clock.delays.contains(CastService.requestTimeout))
        clock.fire()

        XCTAssertTrue(service.logText.contains("begäran 21 obesvarad"))
        XCTAssertTrue(service.logText.contains("[kod \(CastService.Code.timeout)]"))
    }

    func testAnsweredRequestDoesNotReportATimeout() {
        let (service, engine, clock) = usable()
        engine.report(request: CastRequestUpdate(id: 22, kind: "load mp4", outcome: .sent))
        engine.report(request: CastRequestUpdate(id: 22, kind: "load mp4", outcome: .completed))

        clock.fire()
        XCTAssertFalse(service.logText.contains("obesvarad"))
    }

    // MARK: - Upprepade anslutningsförsök

    func testThreeFailedAttemptsInARowStopTheFourth() {
        let (service, engine, _) = make()
        service.start()
        service.startDiscovery()
        engine.report(devices: [tv])
        engine.connectAccepts = false

        for _ in 0..<CastService.connectAttemptLimit {
            service.connect(to: tv)
        }
        XCTAssertEqual(engine.connectCalls.count, CastService.connectAttemptLimit)

        service.connect(to: tv)
        XCTAssertEqual(engine.connectCalls.count, CastService.connectAttemptLimit,
                       "Ingen oändlig återanslutningsslinga.")
        XCTAssertEqual(service.failure?.code, CastService.Code.attemptLimit)
    }

    func testANewSearchAllowsConnectingAgain() {
        let (service, engine, _) = make()
        service.start()
        service.startDiscovery()
        engine.report(devices: [tv])
        engine.connectAccepts = false
        for _ in 0...CastService.connectAttemptLimit {
            service.connect(to: tv)
        }
        XCTAssertEqual(service.failure?.code, CastService.Code.attemptLimit)

        // Användaren letar om. Det är den uttryckliga omstarten.
        service.stopDiscovery()
        service.startDiscovery()
        engine.connectAccepts = true
        service.connect(to: tv)

        XCTAssertEqual(engine.connectCalls.count, CastService.connectAttemptLimit + 1)
        XCTAssertEqual(service.connection, .connecting)
    }

    func testASuccessfulConnectionResetsTheAttemptCounter() {
        let (service, engine, _) = make()
        service.start()
        service.startDiscovery()
        engine.report(devices: [tv])
        engine.connectAccepts = false
        service.connect(to: tv)
        engine.connectAccepts = true
        service.connect(to: tv)
        engine.report(connection: .connected, device: tv)

        engine.report(connection: .idle)
        engine.connectAccepts = false
        for _ in 0..<CastService.connectAttemptLimit {
            service.connect(to: tv)
        }
        // Räknaren började om vid den lyckade anslutningen, så alla tre
        // försöken fick gå fram.
        XCTAssertEqual(engine.connectCalls.count, 2 + CastService.connectAttemptLimit)
    }

    func testNoDoubleSessionWhileConnecting() {
        let (service, engine, _) = make()
        service.start()
        service.startDiscovery()
        engine.report(devices: [tv])

        service.connect(to: tv)
        service.connect(to: tv)

        XCTAssertEqual(engine.connectCalls.count, 1, "Inga överlappande anslutningsanrop.")
    }

    // MARK: - Appens livscykel

    func testApplicationLifecycleEventsLandInTheLog() {
        let (service, _, _) = usable()

        service.applicationDidEnterBackground()
        service.applicationWillEnterForeground()
        service.applicationWillTerminate()

        XCTAssertTrue(service.logText.contains("Appen gick i bakgrunden"))
        XCTAssertTrue(service.logText.contains("skäl 1"))
        XCTAssertTrue(service.logText.contains("Appen kom fram igen"))
        XCTAssertTrue(service.logText.contains("Appen avslutas"))
    }

    // MARK: - Det sekventiella testflödet

    func testTheStepFlowFollowsTheRealState() {
        let (service, engine, _) = make()
        XCTAssertEqual(service.step, .initialize)

        service.start()
        XCTAssertEqual(service.step, .discover)

        service.startDiscovery()
        engine.report(devices: [tv])
        XCTAssertEqual(service.step, .connect)

        service.connect(to: tv)
        XCTAssertEqual(service.step, .connecting)

        engine.report(connection: .connected, device: tv)
        XCTAssertEqual(service.step, .confirmSession,
                       "Ansluten utan beredskap är inte en användbar session.")

        engine.report(readiness: .ready)
        XCTAssertEqual(service.step, .loadMP4)

        service.load(clip)
        XCTAssertEqual(service.step, .loadHLS)

        service.load(CastMediaSource(id: "hls",
                                     title: "HLS",
                                     url: URL(string: "https://example.org/strom.m3u8")!,
                                     contentType: "application/x-mpegURL",
                                     isLive: false,
                                     hlsSegment: .fragmentedMP4))
        XCTAssertEqual(service.step, .transport)

        engine.report(request: CastRequestUpdate(id: 1, kind: "play", outcome: .completed))
        XCTAssertEqual(service.step, .endSession)
    }

    func testTheStepFlowPointsAtANewSessionAfter106() {
        let (service, engine, _) = usable()
        engine.report(failure: CastFailure(code: 106, message: "join misslyckades"))

        XCTAssertEqual(service.step, .reconnect)
        XCTAssertTrue(service.step.instruction.contains("Anslut igen"))
    }

    func testTheStepFlowExplainsASuspendedSession() {
        let (service, engine, _) = usable()
        engine.report(connection: .suspended)

        XCTAssertEqual(service.step, .suspendedWaiting)
        XCTAssertTrue(service.step.instruction.contains("bakgrunden"))
    }

    func testEveryStepInTheDirectiveFlowIsNumbered() {
        let numbered: [CastTestStep] = [.discover, .connect, .confirmSession,
                                        .loadMP4, .loadHLS, .transport, .endSession]
        XCTAssertEqual(numbered.compactMap(\.number), [1, 2, 3, 4, 5, 6, 7])
        XCTAssertNil(CastTestStep.initialize.number)
        for step in numbered {
            XCTAssertFalse(step.instruction.isEmpty, "\(step) måste säga vad som ska göras.")
        }
    }

    // MARK: - Oberoende mellan Cast och fjärranslutning

    func testCastStateNeverTouchesTheRemoteProtocol() {
        // Ingen TVConnection, ingen IdentityStore och ingen SharedStore
        // förekommer här: CastService tar bara en CastEngine. Att det här
        // testet går igenom utan att något av fjärrlagret finns är hela
        // poängen.
        let (service, engine, _) = usable()
        engine.report(failure: CastFailure(code: 106, message: "join misslyckades"))
        service.reconnect()
        engine.report(connection: .connected, device: tv)
        engine.report(readiness: .ready)

        XCTAssertTrue(service.canLoadMedia)
        XCTAssertEqual(service.device?.id, tv.id)
    }

    // MARK: - Loggen

    func testTheLogIsBoundedAndTheReportCarriesTheState() {
        let (service, engine, _) = usable()
        for _ in 0..<(CastService.logLimit + 50) {
            engine.report(devices: [tv])
        }
        XCTAssertEqual(service.log.count, CastService.logLimit)

        let report = service.report
        XCTAssertTrue(report.contains("Cast-testlogg"))
        XCTAssertTrue(report.contains("mottagarberedskap: ready"))
        XCTAssertTrue(report.contains("Smart TV"))
    }

    func testPositionOnlyUpdatesDoNotFillTheLog() {
        let (service, engine, _) = usable()
        engine.report(playback: CastPlayback(state: .playing, position: 1, duration: 60, volume: 0.5))
        let afterFirst = service.log.count

        // Bara positionen rör sig. Förr skrev varje sådan uppdatering en rad
        // och tryckte ut sessionshändelserna ur den begränsade loggen.
        for second in 2...20 {
            engine.report(playback: CastPlayback(state: .playing,
                                                 position: Double(second),
                                                 duration: 60,
                                                 volume: 0.5))
        }
        XCTAssertEqual(service.log.count, afterFirst)
        XCTAssertEqual(service.playback.position, 20, accuracy: 0.001)
    }
}
