import Foundation
import GoogleCast

/// Enda filen som känner Google Cast iOS SDK 4.8.6. Allt ovanför går genom
/// `CastEngine`, så SDK:t kan bytas mot en testdubbel.
///
/// Livscykeln följer Googles dokumentation för iOS-sändare: kontexten sätts en
/// gång med `GCKCastContext.setSharedInstanceWith(_:)`, upptäckten startas för
/// hand eftersom `disableDiscoveryAutostart` är satt, och alla anrop sker på
/// huvudtråden ("All SDK methods must be called from the main thread").
///
/// Lyssnarmetoderna bär de Swift-namn kompilatorn kräver för Googles
/// Objective-C-protokoll. Namnen är hämtade ur Swift 6-felmeddelandena från
/// bygget mot 4.8.6, inte gissade: en `@objc`-selektor räcker inte, Swift
/// kräver att även Swift-namnet matchar det valfria kravet. Av samma skäl
/// lades inga nya valfria lyssnarmetoder till i direktiv 03D: de fem
/// sessionsövergångarna direktivet kräver (start, resume, suspend, end, fail)
/// täcks av de signaturer som redan bevisats bygga mot 4.8.6.
@MainActor
final class GoogleCastEngine: NSObject, CastEngine {
    weak var delegate: CastEngineDelegate?

    /// Googles öppna standardmottagare. Den krävs för att kunna spela en egen
    /// adress utan en egen mottagarapp.
    private let applicationID = kGCKDefaultMediaReceiverApplicationID

    private var sessions: GCKSessionManager?
    private var discovery: GCKDiscoveryManager?

    /// Mediekanalen. Stark med avsikt: var den svag kunde den nollställas av
    /// sig själv när sessionen föll, utan att någon övergång rapporterades,
    /// och ovanför hade anslutningen fortsatt se levande ut. Den nollställs
    /// nu bara i `detach()`, så varje förlust av mediekanalen går genom en
    /// rapporterad beredskapsändring.
    private var mediaClient: GCKRemoteMediaClient?

    /// Sant mellan `didSuspend` och nästa `didStart`/`didResume`. En vilande
    /// session får inte räknas som användbar.
    private var suspended = false

    private(set) var sessionID: String?
    private(set) var sessionOrigin: CastSessionOrigin?

    var sdkVersion: String { kGCKFrameworkVersion }

    /// Begäran-id till vad begäran var, så att svaret går att namnge i
    /// loggen. GCKRequestDelegate får bara tillbaka GCKRequest.
    private var requestKinds: [Int: String] = [:]
    /// Vilken session varje begäran skickades i, så ett sent svar inte kan
    /// tas som bevis för något i en annan session.
    private var requestSessions: [Int: String?] = [:]

    // MARK: - Beredskap

    /// Läses direkt ur SDK:t varje gång, aldrig ur ett sparat värde.
    var readiness: CastReceiverReadiness {
        guard let session = sessions?.currentSession else { return .unavailable }
        guard !suspended else { return .unavailable }
        guard session.remoteMediaClient != nil, mediaClient != nil else { return .preparing }
        return .ready
    }

    private func publishReadiness() {
        delegate?.castEngine(self, didChangeReadiness: readiness)
    }

    // MARK: - Initiering

    func initializeIfNeeded() throws {
        guard !GCKCastContext.isSharedInstanceInitialized() else {
            attachIfNeeded()
            return
        }
        let criteria = GCKDiscoveryCriteria(applicationID: applicationID)
        let options = GCKCastOptions(discoveryCriteria: criteria)
        // Inget letande förrän testvyn ber om det, så ingen dialog om lokalt
        // nätverk visas bara för att appen startar.
        options.disableDiscoveryAutostart = true
        // Analytikloggningen skickar enhetens id till Google. Den stängs av.
        options.disableAnalyticsLogging = true
        // "Avsluta session" ska stoppa mottagaren, inte bara lämna den.
        options.stopReceiverApplicationWhenEndingSession = true
        // Produktbeslut i direktiv 03E: uppspelningen ska kunna fortsätta
        // medan användaren gör annat på telefonen. Googles standard är `true`,
        // vilket vilar sessionen så fort appen bakgrundas och var den första
        // halvan av kedjan som gav felkod 106 i den fysiska testningen.
        //
        // `false` betyder bara att SDK:t inte sänker sessionen med flit. Det
        // ger ingen exekveringstid i bakgrunden: iOS suspenderar appen ändå,
        // och ingen background mode begärs. Mottagaren fortsätter spela av
        // egen kraft, eftersom det är TV:n som hämtar strömmen — inte
        // telefonen som skickar den. Ingen keep-alive, ingen timer och
        // ingenting som håller appen vaken.
        options.suspendSessionsWhenBackgrounded = false
        // Formen utan felparameter är den Google visar i sin Swift-dokumentation.
        // Den kastar ett undantag om kontexten redan är satt, därför vaktas
        // anropet av isSharedInstanceInitialized ovan.
        GCKCastContext.setSharedInstanceWith(options)
        attachIfNeeded()
        delegate?.castEngine(self, didLog: "GoogleCast \(kGCKFrameworkVersion).", code: nil)
        delegate?.castEngine(self,
                             didLog: "Mottagarapp \(applicationID) (Default Media Receiver).",
                             code: nil)
    }

    private func attachIfNeeded() {
        guard sessions == nil else { return }
        let context = GCKCastContext.sharedInstance()
        // GCKSessionManager och GCKDiscoveryManager håller sina lyssnare
        // svagt ("The listener is weakly held, so the app must retain it").
        // Den här motorn hålls stark av CastService, som hålls stark av
        // appdelegaten, så kedjan lever hela appens livstid.
        context.sessionManager.add(self)
        context.discoveryManager.add(self)
        sessions = context.sessionManager
        discovery = context.discoveryManager
    }

    // MARK: - Upptäckt

    func startDiscovery() {
        discovery?.startDiscovery()
        publishDevices()
    }

    func stopDiscovery() {
        discovery?.stopDiscovery()
    }

    fileprivate func publishDevices() {
        guard let discovery else {
            delegate?.castEngine(self, didUpdateDevices: [])
            return
        }
        var found: [CastDevice] = []
        var index: UInt = 0
        let count = UInt(discovery.deviceCount)
        while index < count {
            found.append(Self.describe(discovery.device(at: index)))
            index += 1
        }
        delegate?.castEngine(self, didUpdateDevices: found)
    }

    /// GCKDevice översatt till vår egen typ. Nätverksadressen tas från
    /// `networkAddress`, som täcker både IPv4 och IPv6; `ipAddress` är
    /// utgången i SDK:t.
    private static func describe(_ device: GCKDevice) -> CastDevice {
        var address: String?
        if let ip = device.networkAddress.ipAddress, !ip.isEmpty {
            address = "\(ip):\(device.servicePort)"
        }
        return CastDevice(id: device.uniqueID,
                          name: device.friendlyName ?? device.deviceID,
                          model: device.modelName,
                          deviceID: device.deviceID,
                          address: address)
    }

    // MARK: - Session

    /// Startar en ny mottagarsession. `startSession(with:)` svarar `false` när
    /// en session redan är etablerad, vilket är SDK:ts egen vakt mot dubbla
    /// sessioner.
    func connect(deviceID: String) -> Bool {
        guard let sessions, let device = discovery?.device(withUniqueID: deviceID) else {
            return false
        }
        if sessions.currentSession != nil {
            // En död session som ännu inte avslutats skulle få
            // startSession att svara false. Den städas bort först, så att
            // ingen gammal sessionsreferens återanvänds.
            delegate?.castEngine(self,
                                 didLog: "En tidigare session fanns kvar och avslutas före den nya.",
                                 code: nil)
            _ = sessions.endSessionAndStopCasting(false)
        }
        suspended = false
        return sessions.startSession(with: device)
    }

    /// Lämnar mottagaren igång och kopplar bara från den här telefonen. Med
    /// bara en ansluten sändare stoppar mottagaren ändå uppspelningen: det är
    /// SDK:ts dokumenterade beteende och går inte att välja bort.
    func disconnect() {
        _ = sessions?.endSessionAndStopCasting(false)
    }

    /// Avslutar sessionen och stoppar mottagarappen.
    func endSession() {
        _ = sessions?.endSessionAndStopCasting(true)
    }

    // MARK: - Media

    func load(_ source: CastMediaSource) {
        guard let client = mediaClient, readiness.canLoadMedia else {
            delegate?.castEngine(self,
                                 didFail: CastFailure(code: CastErrorCode.noMediaSession,
                                                      message: "Ingen användbar mediekanal: ingenting laddas."))
            publishReadiness()
            return
        }
        let media = GCKMediaInformationBuilder(contentURL: source.url)
        media.contentID = source.url.absoluteString
        media.contentType = source.contentType
        media.streamType = source.isLive ? .live : .buffered
        // Metadata är valfri enligt Googles dokumentation, men mottagaren
        // visar titeln medan den buffrar, vilket gör det synligt på TV:n att
        // laddningen faktiskt nådde fram.
        let metadata = GCKMediaMetadata(metadataType: .movie)
        metadata.setString(source.title, forKey: kGCKMetadataKeyTitle)
        media.metadata = metadata
        // GCKHLSVideoSegmentFormat, SDK 4.8.6: Undefined 0, MPEG2_TS 1,
        // FMP4 2. Värdena sätts via rawValue eftersom de numeriska värdena är
        // avlästa ur Googles referens, medan Swift-stavningen av namnen inte
        // är verifierad mot 4.8.6. Google dokumenterar inte vad mottagaren
        // gör när fältet lämnas Undefined, så det sätts uttryckligen för en
        // HLS-källa.
        switch source.hlsSegment {
        case .notHLS:
            break
        case .mpeg2TS:
            if let format = GCKHLSVideoSegmentFormat(rawValue: 1) {
                media.hlsVideoSegmentFormat = format
            }
        case .fragmentedMP4:
            if let format = GCKHLSVideoSegmentFormat(rawValue: 2) {
                media.hlsVideoSegmentFormat = format
            }
        }
        let request = GCKMediaLoadRequestDataBuilder()
        request.mediaInformation = media.build()
        request.autoplay = NSNumber(value: true)
        // Startposition, för överlämningen från telefonen. Sätts bara när den
        // är större än noll: standardvärdet är kGCKInvalidTimeInterval, och
        // en nolla skulle i onödan säga "börja om från början" för en
        // direktström som ska börja vid live-kanten.
        if source.startTime > 0 {
            request.startTime = source.startTime
        }
        track(client.loadMedia(with: request.build()), kind: "load \(source.id)")
    }

    func play() {
        guard let client = mediaClient else { return }
        track(client.play(), kind: "play")
    }

    func pause() {
        guard let client = mediaClient else { return }
        track(client.pause(), kind: "pause")
    }

    func stop() {
        guard let client = mediaClient else { return }
        track(client.stop(), kind: "stop")
    }

    func seek(to position: Double) {
        guard let client = mediaClient else { return }
        let options = GCKMediaSeekOptions()
        options.interval = position
        options.relative = false
        options.resumeState = .unchanged
        track(client.seek(with: options), kind: "seek")
    }

    func setVolume(_ volume: Float) {
        // Mottagarens egen volym, inte strömmens: det är den knapparna på
        // enheten styr och den som testvyn visar.
        guard let session = sessions?.currentSession else { return }
        track(session.setDeviceVolume(volume), kind: "volume")
    }

    /// Ber mottagaren om färsk status. Publicerar INGET synkront: det
    /// cachade `mediaStatus` är just det föråldrade värde som fick
    /// seek-momenten att godkännas innan sökningen ens hade bekräftats.
    /// Svaret kommer via `remoteMediaClient(_:didUpdate:)`.
    func refreshStatus() {
        guard let client = mediaClient else { return }
        track(client.requestStatus(), kind: "status")
    }

    /// Kopplar svaret till begäran och rapporterar att den gick ut. Utan det
    /// här syntes bara fel: en load som lyckades gav ingen rad alls.
    private func track(_ request: GCKRequest, kind: String) {
        let id = Int(request.requestID)
        requestKinds[id] = kind
        requestSessions[id] = sessionID
        request.delegate = self
        delegate?.castEngine(self,
                             didUpdateRequest: CastRequestUpdate(id: id,
                                                                 kind: kind,
                                                                 outcome: .sent,
                                                                 sessionID: sessionID))
    }

    private func kind(of request: GCKRequest) -> (id: Int, kind: String, session: String?) {
        let id = Int(request.requestID)
        return (id, requestKinds[id] ?? "begäran", requestSessions[id] ?? nil)
    }

    private func forget(_ id: Int) {
        requestKinds[id] = nil
        requestSessions[id] = nil
    }

    fileprivate func publishPlayback(_ status: GCKMediaStatus?, from client: GCKRemoteMediaClient) {
        let session = sessions?.currentSession
        let duration = status?.mediaInformation?.streamDuration ?? 0
        let playback = CastPlayback(state: Self.describe(status?.playerState ?? .unknown),
                                    position: client.approximateStreamPosition(),
                                    duration: duration.isFinite && duration > 0 ? duration : 0,
                                    volume: session?.currentDeviceVolume ?? 0,
                                    muted: session?.currentDeviceMuted ?? false,
                                    // Skälet till idle. Utan det går en ström
                                    // som tagit slut inte att skilja från en
                                    // som stoppats av ett kommando.
                                    idleReason: CastIdleReason.from(status?.idleReason.rawValue ?? 0))
        delegate?.castEngine(self, didUpdatePlayback: playback)
    }

    private static func describe(_ state: GCKMediaPlayerState) -> CastPlaybackState {
        switch state {
        case .idle: return .idle
        case .playing: return .playing
        case .paused: return .paused
        case .buffering: return .buffering
        case .loading: return .loading
        case .unknown: return .unknown
        @unknown default: return .unknown
        }
    }

    /// Översätter ett NSError från SDK:t. kGCKErrorDomain ger GCKErrorCode;
    /// andra domäner behåller sin egen kod och får domänen i texten.
    fileprivate static func describe(_ error: Error) -> CastFailure {
        let value = error as NSError
        let message = value.domain == kGCKErrorDomain
            ? value.localizedDescription
            : "\(value.domain): \(value.localizedDescription)"
        return CastFailure(code: value.code, message: message)
    }

    fileprivate func attach(_ session: GCKSession,
                            state: CastConnectionState,
                            origin: CastSessionOrigin,
                            how: String) {
        suspended = false
        sessionID = session.sessionID
        sessionOrigin = origin
        mediaClient?.remove(self)
        mediaClient = session.remoteMediaClient
        mediaClient?.add(self)
        let device = Self.describe(session.device)
        delegate?.castEngine(self, didLog: "\(how): \(device.name) · session \(session.sessionID ?? "utan id").", code: nil)
        if mediaClient == nil {
            // Session utan mediekanal. Den får inte redovisas som användbar.
            delegate?.castEngine(self,
                                 didLog: "Sessionen har ingen mediekanal: inga mediekommandon går att skicka.",
                                 code: nil)
        }
        delegate?.castEngine(self, didChangeConnection: state, device: device)
        publishReadiness()
        if let client = mediaClient {
            publishPlayback(client.mediaStatus, from: client)
        }
    }

    fileprivate func detach() {
        mediaClient?.remove(self)
        mediaClient = nil
        requestKinds = [:]
        requestSessions = [:]
        sessionID = nil
        sessionOrigin = nil
        publishReadiness()
    }
}

// MARK: - Upptäckt tillbaka från SDK:t

extension GoogleCastEngine: GCKDiscoveryManagerListener {
    func didUpdateDeviceList() {
        publishDevices()
    }
}

// MARK: - Sessionens livscykel

extension GoogleCastEngine: GCKSessionManagerListener {
    func sessionManager(_ manager: GCKSessionManager, didStart session: GCKSession) {
        attach(session, state: .connected, origin: .started,
               how: "Ny mottagarsession startad")
    }

    func sessionManager(_ manager: GCKSessionManager, didResumeSession session: GCKSession) {
        // Återupptagningen sköts av SDK:t självt: GCKSessionManager
        // "handles the automatic resumption of suspended sessions" och väntar
        // en kort stund på att enheten upptäcks igen. Vi startar alltså aldrig
        // en egen återanslutningsslinga.
        attach(session, state: .connected, origin: .resumed,
               how: "Session återupptagen av SDK:t (join lyckades)")
    }

    func sessionManager(_ manager: GCKSessionManager,
                        didFailToStart session: GCKSession,
                        withError error: any Error) {
        detach()
        let failure = Self.describe(error)
        delegate?.castEngine(self, didChangeConnection: .failed, device: nil)
        delegate?.castEngine(self, didFail: failure)
    }

    func sessionManager(_ manager: GCKSessionManager,
                        didEnd session: GCKSession,
                        withError error: (any Error)?) {
        detach()
        suspended = false
        if let error {
            delegate?.castEngine(self, didFail: Self.describe(error))
        }
        delegate?.castEngine(self, didChangeConnection: .idle, device: nil)
    }

    func sessionManager(_ manager: GCKSessionManager,
                        didSuspend session: GCKSession,
                        with reason: GCKConnectionSuspendReason) {
        // Före 03D skrevs bara en loggrad här. Anslutningsläget stod kvar på
        // "connected", så testvyn visade ansluten medan sessionen vilade och
        // medieknapparna var aktiva. Nu rapporteras ett eget läge och
        // beredskapen faller.
        suspended = true
        let named = CastSuspendReason.from(reason.rawValue)
        delegate?.castEngine(self, didSuspend: named)
        delegate?.castEngine(self, didChangeConnection: .suspended, device: nil)
        publishReadiness()
    }

    func sessionManager(_ manager: GCKSessionManager,
                        session: GCKSession,
                        didReceiveDeviceVolume volume: Float,
                        muted: Bool) {
        // Mottagarens egen volymrapport. Den, och bara den, duger som bevis
        // för att en volymändring gick fram.
        delegate?.castEngine(self,
                             didReceiveFromReceiver: .deviceVolume(volume: volume, muted: muted))
        guard let client = mediaClient else { return }
        publishPlayback(client.mediaStatus, from: client)
    }
}

// MARK: - Uppspelningsstatus

extension GoogleCastEngine: GCKRemoteMediaClientListener {
    func remoteMediaClient(_ client: GCKRemoteMediaClient, didUpdate mediaStatus: GCKMediaStatus?) {
        // Färsk mediestatus från mottagaren. Räknas ovanför, så ett moment
        // kan kräva en NY rapport och inte nöja sig med den förra.
        delegate?.castEngine(self, didReceiveFromReceiver: .mediaStatus)
        publishPlayback(mediaStatus, from: client)
    }
}

// MARK: - Begäranden

extension GoogleCastEngine: GCKRequestDelegate {
    func requestDidComplete(_ request: GCKRequest) {
        let found = kind(of: request)
        forget(found.id)
        delegate?.castEngine(self,
                             didUpdateRequest: CastRequestUpdate(id: found.id,
                                                                 kind: found.kind,
                                                                 outcome: .completed,
                                                                 sessionID: found.session))
    }

    func request(_ request: GCKRequest, didFailWithError error: GCKError) {
        let found = kind(of: request)
        forget(found.id)
        let failure = Self.describe(error)
        delegate?.castEngine(self,
                             didUpdateRequest: CastRequestUpdate(id: found.id,
                                                                 kind: found.kind,
                                                                 outcome: .failed(failure),
                                                                 sessionID: found.session))
        // En fallen statusförfrågan är hushållning, inte ett testfel. Förr
        // satte den tjänstens globala `failure`, och den felkoden följde
        // sedan med som "felkod" i varje efterföljande testmoment. Det var
        // den läckande felkod 4 (InvalidRequest) i den fysiska rapporten.
        guard found.kind != "status" else { return }
        delegate?.castEngine(self, didFail: failure)
    }

    func request(_ request: GCKRequest, didAbortWith abortReason: GCKRequestAbortReason) {
        let found = kind(of: request)
        forget(found.id)
        delegate?.castEngine(self,
                             didUpdateRequest: CastRequestUpdate(id: found.id,
                                                                 kind: found.kind,
                                                                 outcome: .aborted(reason: abortReason.rawValue),
                                                                 sessionID: found.session))
    }
}
