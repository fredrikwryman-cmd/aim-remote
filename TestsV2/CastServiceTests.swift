import XCTest
@testable import AiMRemoteV2

// SIMULERADE TESTER. Ingen Chromecast, ingen Google Cast-SDK och inget
// nätverk är inblandat: `FakeCastEngine` är en testdubbel som räknar anrop
// och svarar när testet säger till. Testerna visar att CastService sköter
// tillstånd, regler, fel och logg rätt. De säger ingenting om huruvida
// Google Cast fungerar mot en verklig mottagare: det måste provas på en
// riktig enhet.

/// Testdubbel i stället för SDK:t. Räknar anropen och svarar på beställning.
@MainActor
private final class FakeCastEngine: CastEngine {
    weak var delegate: CastEngineDelegate?

    var initializeCalls = 0
    var startDiscoveryCalls = 0
    var stopDiscoveryCalls = 0
    var connectCalls: [String] = []
    var disconnectCalls = 0
    var endSessionCalls = 0
    var loadCalls: [CastMediaSource] = []
    var playCalls = 0
    var pauseCalls = 0
    var stopCalls = 0
    var seekCalls: [Double] = []
    var volumeCalls: [Float] = []
    var refreshCalls = 0

    /// Sätts när SDK:t ska vägra initiera.
    var initializeError: CastEngineError?
    /// Sätts när SDK:t inte ska ta emot anslutningen.
    var connectAccepts = true

    /// Mottagarberedskapen tjänsten läser direkt ur motorn före varje
    /// mediekommando. Den sätts av testet, aldrig av `report(connection:)`:
    /// en session utan beredskap är själva felet 03D rättar.
    var readiness: CastReceiverReadiness = .unavailable

    var sdkVersion = "4.8.6-testdubbel"
    var sessionID: String?
    var sessionOrigin: CastSessionOrigin?

    func initializeIfNeeded() throws {
        initializeCalls += 1
        if let initializeError { throw initializeError }
    }

    func startDiscovery() { startDiscoveryCalls += 1 }
    func stopDiscovery() { stopDiscoveryCalls += 1 }

    func connect(deviceID: String) -> Bool {
        connectCalls.append(deviceID)
        return connectAccepts
    }

    func disconnect() { disconnectCalls += 1 }
    func endSession() { endSessionCalls += 1 }
    func load(_ source: CastMediaSource) { loadCalls.append(source) }
    func play() { playCalls += 1 }
    func pause() { pauseCalls += 1 }
    func stop() { stopCalls += 1 }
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

    func report(playback: CastPlayback) {
        delegate?.castEngine(self, didUpdatePlayback: playback)
    }

    func report(failure: CastFailure) {
        delegate?.castEngine(self, didFail: failure)
    }

    /// Sätter beredskapen och rapporterar den, som motorn gör.
    func report(readiness value: CastReceiverReadiness) {
        readiness = value
        delegate?.castEngine(self, didChangeReadiness: value)
    }

    func report(suspend reason: CastSuspendReason) {
        delegate?.castEngine(self, didSuspend: reason)
    }

    func report(request update: CastRequestUpdate) {
        delegate?.castEngine(self, didUpdateRequest: update)
    }

    /// Ansluten med en användbar mediekanal: det vanliga lyckade fallet.
    /// Sessions-id sätts först, eftersom tjänsten läser det ur motorn när
    /// anslutningen etableras.
    func reportUsableSession(device: CastDevice, session: String = "s-1") {
        sessionID = session
        sessionOrigin = .started
        report(connection: .connected, device: device)
        report(readiness: .ready)
    }
}

/// Kö som inte väntar i verklig tid: tidsgränserna sparas och körs för hand.
@MainActor
private final class FakeCastClock {
    var delays: [Double] = []
    private var work: [() -> Void] = []

    func schedule(_ delay: Double, _ block: @escaping () -> Void) {
        delays.append(delay)
        work.append(block)
    }

    /// Kör allt som ligger på kö.
    func fire() {
        let pending = work
        work = []
        pending.forEach { $0() }
    }
}

@MainActor
final class CastServiceTests: XCTestCase {
    private let alpha = CastDevice(id: "u-1", name: "Vardagsrummet",
                                   model: "Chromecast", deviceID: "d-1",
                                   address: "192.168.1.20:8009")
    private let beta = CastDevice(id: "u-2", name: "Köket",
                                  model: "Google TV", deviceID: "d-2")

    private func make(enabled: Bool = true)
    -> (CastService, FakeCastEngine, FakeCastClock) {
        let engine = FakeCastEngine()
        let clock = FakeCastClock()
        let service = CastService(engine: engine,
                                  enabled: enabled,
                                  schedule: { clock.schedule($0, $1) })
        return (service, engine, clock)
    }

    /// Initierad, letande, ansluten: övergångarna i ordning.
    private func connected() -> (CastService, FakeCastEngine, FakeCastClock) {
        let (service, engine, clock) = make()
        service.start()
        service.startDiscovery()
        engine.report(devices: [alpha, beta])
        service.connect(to: alpha)
        // Ansluten OCH redo. Beredskapen rapporteras uttryckligen: efter
        // direktiv 03D räcker inte anslutningen för att få ladda media, så
        // hjälparen måste visa hela det lyckade fallet. Testerna som provar
        // ansluten utan beredskap bygger upp tillståndet själva.
        engine.reportUsableSession(device: alpha)
        return (service, engine, clock)
    }

    // MARK: - Statusövergångar

    func testStatusGoesFromIdleThroughDiscoveryToConnected() {
        let (service, engine, _) = make()
        XCTAssertEqual(service.connection, .idle)
        XCTAssertFalse(service.initialized)

        service.start()
        XCTAssertTrue(service.initialized)
        XCTAssertEqual(engine.initializeCalls, 1)

        service.startDiscovery()
        XCTAssertEqual(service.connection, .discovering)
        XCTAssertEqual(engine.startDiscoveryCalls, 1)

        engine.report(devices: [alpha])
        service.connect(to: alpha)
        XCTAssertEqual(service.connection, .connecting)

        engine.report(connection: .connected, device: alpha)
        XCTAssertEqual(service.connection, .connected)
        XCTAssertEqual(service.device, alpha)
        XCTAssertNil(service.failure)
    }

    func testInitializationFailureIsReportedWithCode() {
        let (service, engine, _) = make()
        engine.initializeError = .initializationFailed(code: 19, message: "Redan initierad.")
        service.start()
        XCTAssertFalse(service.initialized)
        XCTAssertEqual(service.failure?.code, 19)
        XCTAssertTrue(service.logText.contains("[kod 19]"))
    }

    // MARK: - Enhetsval

    func testDeviceListIsPublishedAndSelectionPicksTheRightOne() {
        let (service, engine, _) = make()
        service.start()
        engine.report(devices: [alpha, beta])
        XCTAssertEqual(service.devices.count, 2)

        service.connect(to: beta)
        XCTAssertEqual(engine.connectCalls, ["u-2"])
        XCTAssertEqual(service.device, beta)
    }

    func testUnknownDeviceIsRefusedBeforeTheSDKIsCalled() {
        let (service, engine, _) = make()
        service.start()
        engine.report(devices: [alpha])

        service.connect(to: beta)
        XCTAssertTrue(engine.connectCalls.isEmpty)
        XCTAssertEqual(service.connection, .idle)
        XCTAssertEqual(service.failure?.code, CastService.Code.local)
    }

    // MARK: - Anslutningsfel

    func testConnectionFailureFromTheSDKLandsInStateAndLog() {
        let (service, engine, _) = make()
        service.start()
        engine.report(devices: [alpha])
        service.connect(to: alpha)

        engine.report(connection: .failed, device: alpha)
        engine.report(failure: CastFailure(code: 3, message: "Autentiseringen föll."))

        XCTAssertEqual(service.connection, .failed)
        XCTAssertEqual(service.failure?.code, 3)
        XCTAssertTrue(service.logText.contains("[kod 3]"))
    }

    func testConnectionRefusedBySDKMarksFailureAtOnce() {
        let (service, engine, _) = make()
        service.start()
        engine.report(devices: [alpha])
        engine.connectAccepts = false

        service.connect(to: alpha)
        XCTAssertEqual(service.connection, .failed)
        XCTAssertEqual(service.failure?.code, CastService.Code.local)
    }

    // MARK: - Frånkoppling

    func testDisconnectClearsDeviceAndPlayback() {
        let (service, engine, _) = connected()
        engine.report(playback: CastPlayback(state: .playing, position: 12, duration: 60, volume: 0.4))

        service.disconnect()
        XCTAssertEqual(service.connection, .disconnecting)
        XCTAssertEqual(engine.disconnectCalls, 1)

        engine.report(connection: .idle)
        XCTAssertEqual(service.connection, .idle)
        XCTAssertNil(service.device)
        XCTAssertEqual(service.playback, CastPlayback())
    }

    func testEndSessionNeedsASessionAndCallsTheSDKOnce() {
        let (service, engine, _) = make()
        service.start()
        service.endSession()
        XCTAssertEqual(engine.endSessionCalls, 0)

        let (live, liveEngine, _) = connected()
        live.endSession()
        XCTAssertEqual(liveEngine.endSessionCalls, 1)
        XCTAssertEqual(live.connection, .disconnecting)
    }

    // MARK: - Uppspelningsstatus och position

    func testPlaybackStatusIsMirrored() {
        let (service, engine, _) = connected()
        engine.report(playback: CastPlayback(state: .buffering, position: 0, duration: 0, volume: 0.2))
        XCTAssertEqual(service.playback.state, .buffering)

        engine.report(playback: CastPlayback(state: .playing, position: 3.5, duration: 52.4, volume: 0.6))
        XCTAssertEqual(service.playback.state, .playing)
        XCTAssertEqual(service.playback.volume, 0.6)
    }

    func testPositionAndDurationFollowTheStatus() {
        let (service, engine, _) = connected()
        XCTAssertEqual(service.playback.position, 0)

        engine.report(playback: CastPlayback(state: .playing, position: 41.25, duration: 120))
        XCTAssertEqual(service.playback.position, 41.25, accuracy: 0.001)
        XCTAssertEqual(service.playback.duration, 120, accuracy: 0.001)

        // Utan mediesession är en statusförfrågan ogiltig och svarar felkod 4
        // (GCKErrorCodeInvalidRequest). Den ställs inte.
        service.refreshStatus()
        XCTAssertEqual(engine.refreshCalls, 0)

        // Med något laddat går den fram.
        service.load(CastMediaSource(id: "mp4",
                                     title: "Testklipp",
                                     url: URL(string: "https://example.org/klipp.mp4")!,
                                     contentType: "video/mp4",
                                     isLive: false))
        service.refreshStatus()
        XCTAssertEqual(engine.refreshCalls, 1)

        service.seek(to: 60)
        XCTAssertEqual(engine.seekCalls, [60])
    }

    func testNegativeSeekIsRefused() {
        let (service, engine, _) = connected()
        service.seek(to: -5)
        XCTAssertTrue(engine.seekCalls.isEmpty)
        XCTAssertEqual(service.failure?.code, CastService.Code.invalidSource)
    }

    func testVolumeIsClampedBeforeItReachesTheSDK() {
        let (service, engine, _) = connected()
        service.setVolume(1.8)
        service.setVolume(-0.4)
        XCTAssertEqual(engine.volumeCalls, [1, 0])
    }

    // MARK: - Ogiltig mediekälla

    func testInvalidMediaSourceIsRefusedBeforeTheSDKIsCalled() {
        let (service, engine, _) = connected()
        let bad = CastMediaSource(id: "fil",
                                  title: "Lokal fil",
                                  url: URL(string: "file:///tmp/klipp.mp4")!,
                                  contentType: "video/mp4",
                                  isLive: false)
        service.load(bad)
        XCTAssertTrue(engine.loadCalls.isEmpty)
        XCTAssertEqual(service.failure?.code, CastService.Code.invalidSource)
    }

    func testValidMediaSourceIsLoadedAndMarkedLoading() {
        let (service, engine, _) = connected()
        let good = CastMediaSource(id: "mp4",
                                   title: "Testklipp",
                                   url: URL(string: "https://example.org/klipp.mp4")!,
                                   contentType: "video/mp4",
                                   isLive: false)
        service.load(good)
        XCTAssertEqual(engine.loadCalls.count, 1)
        XCTAssertEqual(service.playback.state, .loading)
    }

    func testLoadWithoutSessionIsRefused() {
        let (service, engine, _) = make()
        service.start()
        let good = CastMediaSource(id: "mp4",
                                   title: "Testklipp",
                                   url: URL(string: "https://example.org/klipp.mp4")!,
                                   contentType: "video/mp4",
                                   isLive: false)
        service.load(good)
        XCTAssertTrue(engine.loadCalls.isEmpty)
        XCTAssertEqual(service.failure?.code, CastService.Code.local)
    }

    // MARK: - Timeout

    func testConnectionTimeoutFallsBackAndDisconnects() {
        let (service, engine, clock) = make()
        service.start()
        engine.report(devices: [alpha])
        service.connect(to: alpha)

        XCTAssertEqual(clock.delays, [CastService.connectTimeout])
        clock.fire()

        XCTAssertEqual(service.connection, .failed)
        XCTAssertEqual(service.failure?.code, CastService.Code.timeout)
        XCTAssertEqual(engine.disconnectCalls, 1)
    }

    func testTimeoutDoesNothingWhenTheSessionArrivedInTime() {
        let (service, engine, clock) = make()
        service.start()
        engine.report(devices: [alpha])
        service.connect(to: alpha)
        engine.report(connection: .connected, device: alpha)

        clock.fire()
        XCTAssertEqual(service.connection, .connected)
        XCTAssertNil(service.failure)
        XCTAssertEqual(engine.disconnectCalls, 0)
    }

    // MARK: - Upprepade kommandon

    func testRepeatedConnectWhileConnectingIsIgnored() {
        let (service, engine, _) = make()
        service.start()
        engine.report(devices: [alpha])
        service.connect(to: alpha)
        service.connect(to: alpha)
        service.connect(to: beta)
        XCTAssertEqual(engine.connectCalls, ["u-1"])
    }

    func testRepeatedConnectWhenAlreadyConnectedIsIgnored() {
        let (service, engine, _) = connected()
        service.connect(to: alpha)
        XCTAssertEqual(engine.connectCalls, ["u-1"])
        XCTAssertTrue(service.logText.contains("redan ansluten"))
    }

    func testRepeatedPlayAndPauseAreIgnoredInTheWrongState() {
        let (service, engine, _) = connected()
        engine.report(playback: CastPlayback(state: .playing))

        service.play()
        XCTAssertEqual(engine.playCalls, 0)

        service.pause()
        service.pause()
        XCTAssertEqual(engine.pauseCalls, 1)

        engine.report(playback: CastPlayback(state: .paused))
        service.pause()
        XCTAssertEqual(engine.pauseCalls, 1)
        service.play()
        XCTAssertEqual(engine.playCalls, 1)
    }

    func testRepeatedStartDiscoveryIsIgnored() {
        let (service, engine, _) = make()
        service.start()
        service.startDiscovery()
        service.startDiscovery()
        XCTAssertEqual(engine.startDiscoveryCalls, 1)
    }

    func testRepeatedLoadOfTheSameSourceWhileLoadingIsIgnored() {
        let (service, engine, _) = connected()
        let good = CastMediaSource(id: "mp4",
                                   title: "Testklipp",
                                   url: URL(string: "https://example.org/klipp.mp4")!,
                                   contentType: "video/mp4",
                                   isLive: false)
        service.load(good)
        service.load(good)
        XCTAssertEqual(engine.loadCalls.count, 1)
    }

    func testRepeatedStartIsIgnored() {
        let (service, engine, _) = make()
        service.start()
        service.start()
        XCTAssertEqual(engine.initializeCalls, 1)
    }

    // MARK: - Avslagen flagga

    func testDisabledFlagKeepsTheSDKUntouched() {
        let (service, engine, clock) = make(enabled: false)
        service.start()
        service.startDiscovery()
        service.connect(to: alpha)
        service.load(CastMediaSource(id: "mp4",
                                     title: "Testklipp",
                                     url: URL(string: "https://example.org/klipp.mp4")!,
                                     contentType: "video/mp4",
                                     isLive: false))
        service.play()
        service.seek(to: 10)
        service.setVolume(0.5)
        service.refreshStatus()

        XCTAssertFalse(service.enabled)
        XCTAssertFalse(service.initialized)
        XCTAssertEqual(engine.initializeCalls, 0)
        XCTAssertEqual(engine.startDiscoveryCalls, 0)
        XCTAssertTrue(engine.connectCalls.isEmpty)
        XCTAssertTrue(engine.loadCalls.isEmpty)
        XCTAssertEqual(engine.playCalls, 0)
        XCTAssertTrue(engine.seekCalls.isEmpty)
        XCTAssertTrue(engine.volumeCalls.isEmpty)
        XCTAssertEqual(engine.refreshCalls, 0)
        XCTAssertTrue(clock.delays.isEmpty)
        XCTAssertTrue(service.logText.contains("avstängd"))
    }

    func testCommandsBeforeStartAreRefusedEvenWhenEnabled() {
        let (service, engine, _) = make()
        service.startDiscovery()
        service.connect(to: alpha)
        XCTAssertEqual(engine.startDiscoveryCalls, 0)
        XCTAssertTrue(engine.connectCalls.isEmpty)
        XCTAssertTrue(service.logText.contains("inte initierad"))
    }

    // MARK: - CastService utan aktiv fjärranslutning

    func testCastWorksWithoutAnyTVConnection() {
        // Ingen TVConnection skapas i det här testet: Cast ska stå på egna
        // ben, med egen status och egna fel.
        let (service, engine, _) = connected()
        engine.report(playback: CastPlayback(state: .playing, position: 5, duration: 60, volume: 0.3))

        XCTAssertEqual(service.connection, .connected)
        XCTAssertEqual(service.playback.state, .playing)
        XCTAssertNil(service.failure)
    }

    func testCastKeepsItsOwnFailureWithoutDroppingItsOwnSession() {
        // Cast har egen status och egna fel. Ett fel från mottagaren får inte
        // ensamt riva sessionen, och ingenting i tjänsten rör det egna
        // fjärrprotokollet: CastService tar bara en CastEngine, och inget
        // test här skapar någon TVConnection.
        let (service, engine, _) = connected()
        engine.report(failure: CastFailure(code: 14, message: "Mottagaren svarar inte."))

        XCTAssertEqual(service.failure?.code, 14)
        XCTAssertEqual(service.connection, .connected)
        XCTAssertTrue(service.logText.contains("[kod 14]"))
    }

    // MARK: - Logg

    func testLogHasTimestampAndKeepsItsLimit() {
        let (service, engine, _) = make()
        service.start()
        engine.report(failure: CastFailure(code: 30, message: "Mediet gick inte att ladda."))

        let first = service.log.first
        XCTAssertNotNil(first)
        XCTAssertTrue(service.log.contains { $0.code == 30 })
        XCTAssertTrue(service.logText.contains("[kod 30]"))

        for _ in 0..<(CastService.logLimit + 20) {
            engine.report(devices: [alpha])
        }
        XCTAssertEqual(service.log.count, CastService.logLimit)

        service.clearLog()
        XCTAssertEqual(service.logText, "Loggen är tom.")
    }
}
