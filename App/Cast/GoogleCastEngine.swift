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
/// Lyssnarna är skrivna med `@objc` och hela selektorn ur SDK:ts headerfiler.
/// Protokollen är Objective-C-protokoll med valfria metoder och hittas på
/// selektor, så den formen kan inte glida isär från SDK:t när Swifts
/// namnöversättning ändras.
@MainActor
final class GoogleCastEngine: NSObject, CastEngine {
    weak var delegate: CastEngineDelegate?

    /// Googles öppna standardmottagare. Den krävs för att kunna spela en egen
    /// adress utan en egen mottagarapp.
    private let applicationID = kGCKDefaultMediaReceiverApplicationID

    private var sessions: GCKSessionManager?
    private var discovery: GCKDiscoveryManager?
    private weak var mediaClient: GCKRemoteMediaClient?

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
        options.suspendSessionsWhenBackgrounded = true
        // Formen utan felparameter är den Google visar i sin Swift-dokumentation.
        // Den kastar ett undantag om kontexten redan är satt, därför vaktas
        // anropet av isSharedInstanceInitialized ovan.
        GCKCastContext.setSharedInstanceWith(options)
        attachIfNeeded()
        delegate?.castEngine(self, didLog: "GoogleCast \(kGCKFrameworkVersion).", code: nil)
    }

    private func attachIfNeeded() {
        guard sessions == nil else { return }
        let context = GCKCastContext.sharedInstance()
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

    func connect(deviceID: String) -> Bool {
        guard let sessions, let device = discovery?.device(withUniqueID: deviceID) else {
            return false
        }
        return sessions.startSession(with: device)
    }

    /// Lämnar mottagaren igång och kopplar bara från den här telefonen.
    func disconnect() {
        _ = sessions?.endSessionAndStopCasting(false)
    }

    /// Avslutar sessionen och stoppar mottagarappen.
    func endSession() {
        _ = sessions?.endSessionAndStopCasting(true)
    }

    // MARK: - Media

    func load(_ source: CastMediaSource) {
        guard let client = mediaClient else {
            delegate?.castEngine(self,
                                 didFail: CastFailure(code: GCKErrorCode.noMediaSession.rawValue,
                                                      message: "Ingen mediekanal."))
            return
        }
        let media = GCKMediaInformationBuilder(contentURL: source.url)
        media.contentID = source.url.absoluteString
        media.contentType = source.contentType
        media.streamType = source.isLive ? .live : .buffered
        let request = GCKMediaLoadRequestDataBuilder()
        request.mediaInformation = media.build()
        request.autoplay = NSNumber(value: true)
        client.loadMedia(with: request.build()).delegate = self
    }

    func play() {
        mediaClient?.play().delegate = self
    }

    func pause() {
        mediaClient?.pause().delegate = self
    }

    func stop() {
        mediaClient?.stop().delegate = self
    }

    func seek(to position: Double) {
        let options = GCKMediaSeekOptions()
        options.interval = position
        options.relative = false
        options.resumeState = .unchanged
        mediaClient?.seek(with: options).delegate = self
    }

    func setVolume(_ volume: Float) {
        // Mottagarens egen volym, inte strömmens: det är den knapparna på
        // enheten styr och den som testvyn visar.
        sessions?.currentSession?.setDeviceVolume(volume).delegate = self
    }

    func refreshStatus() {
        guard let client = mediaClient else { return }
        client.requestStatus().delegate = self
        publishPlayback(client.mediaStatus, from: client)
    }

    fileprivate func publishPlayback(_ status: GCKMediaStatus?, from client: GCKRemoteMediaClient) {
        let session = sessions?.currentSession
        let duration = status?.mediaInformation?.streamDuration ?? 0
        let playback = CastPlayback(state: Self.describe(status?.playerState ?? .unknown),
                                    position: client.approximateStreamPosition(),
                                    duration: duration.isFinite && duration > 0 ? duration : 0,
                                    volume: session?.currentDeviceVolume ?? 0,
                                    muted: session?.currentDeviceMuted ?? false)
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

    fileprivate func attach(_ session: GCKSession, state: CastConnectionState) {
        mediaClient?.remove(self)
        mediaClient = session.remoteMediaClient
        mediaClient?.add(self)
        delegate?.castEngine(self, didChangeConnection: state, device: Self.describe(session.device))
        if let client = mediaClient {
            publishPlayback(client.mediaStatus, from: client)
        }
    }

    fileprivate func detach() {
        mediaClient?.remove(self)
        mediaClient = nil
    }
}

// MARK: - Upptäckt tillbaka från SDK:t

extension GoogleCastEngine: GCKDiscoveryManagerListener {
    @objc(didUpdateDeviceList)
    func discoveryDidUpdateDeviceList() {
        publishDevices()
    }
}

// MARK: - Sessionens livscykel

extension GoogleCastEngine: GCKSessionManagerListener {
    @objc(sessionManager:didStartSession:)
    func sessionDidStart(_ manager: GCKSessionManager, session: GCKSession) {
        attach(session, state: .connected)
    }

    @objc(sessionManager:didResumeSession:)
    func sessionDidResume(_ manager: GCKSessionManager, session: GCKSession) {
        attach(session, state: .connected)
    }

    @objc(sessionManager:didFailToStartSession:withError:)
    func sessionDidFailToStart(_ manager: GCKSessionManager,
                               session: GCKSession,
                               error: Error) {
        detach()
        delegate?.castEngine(self,
                             didChangeConnection: .failed,
                             device: nil)
        delegate?.castEngine(self, didFail: Self.describe(error))
    }

    @objc(sessionManager:didEndSession:withError:)
    func sessionDidEnd(_ manager: GCKSessionManager,
                       session: GCKSession,
                       error: Error?) {
        detach()
        if let error {
            delegate?.castEngine(self, didFail: Self.describe(error))
        }
        delegate?.castEngine(self, didChangeConnection: .idle, device: nil)
    }

    @objc(sessionManager:didSuspendSession:withReason:)
    func sessionDidSuspend(_ manager: GCKSessionManager,
                           session: GCKSession,
                           reason: GCKConnectionSuspendReason) {
        delegate?.castEngine(self, didLog: "Sessionen vilar, skäl \(reason.rawValue).", code: nil)
    }

    @objc(sessionManager:session:didReceiveDeviceVolume:muted:)
    func sessionDidReceiveVolume(_ manager: GCKSessionManager,
                                 session: GCKSession,
                                 volume: Float,
                                 muted: Bool) {
        guard let client = mediaClient else { return }
        publishPlayback(client.mediaStatus, from: client)
    }
}

// MARK: - Uppspelningsstatus

extension GoogleCastEngine: GCKRemoteMediaClientListener {
    @objc(remoteMediaClient:didUpdateMediaStatus:)
    func mediaClientDidUpdate(_ client: GCKRemoteMediaClient, status: GCKMediaStatus?) {
        publishPlayback(status, from: client)
    }
}

// MARK: - Begäranden

extension GoogleCastEngine: GCKRequestDelegate {
    @objc(request:didFailWithError:)
    func requestDidFail(_ request: GCKRequest, error: GCKError) {
        delegate?.castEngine(self, didFail: Self.describe(error))
    }

    @objc(request:didAbortWithReason:)
    func requestDidAbort(_ request: GCKRequest, reason: GCKRequestAbortReason) {
        delegate?.castEngine(self,
                             didLog: "Begäran \(request.requestID) avbröts, skäl \(reason.rawValue).",
                             code: nil)
    }
}
