import Foundation
import Network
import Security
import CryptoKit
import Combine
import AVFoundation
import WidgetKit
import UIKit
import AiMCore

@MainActor
final class TVConnection: ObservableObject {
    @Published private(set) var status = "Inte ansluten"
    @Published private(set) var ready = false
    @Published private(set) var busy = false
    @Published private(set) var needsCode = false
    @Published private(set) var recording = false
    @Published private(set) var awaitingVoice = false
    @Published var notice: String?
    @Published var host = UserDefaults.standard.string(forKey: "tv.host") ?? ""
    @Published var tvName = UserDefaults.standard.string(forKey: "tv.name") ?? "TCL 43P635"
    /// Sparade TV-apparater och den som är aktiv.
    @Published private(set) var savedTVs: [SavedTV] = []
    @Published private(set) var activeTVID: String?
    /// Sant när en känd adress visade ett annat certifikat. Gränssnittet
    /// erbjuder då "Parkoppla igen".
    @Published private(set) var needsRepair = false

    private let store: SavedTVStore

    init(store: SavedTVStore? = nil) {
        // Nyckelringen flyttas till den delade gruppen innan listan läses, så
        // att widgeten ser samma identitet och samma pinning.
        if Shared.sharedGroupAvailable {
            KeychainMigrator.run(group: Shared.keychainGroup, using: SystemKeychainMover())
        }
        self.store = store ?? SavedTVStore()
        migrateLegacyIfNeeded()
        refreshSaved()
        if let active = self.store.active {
            host = active.host
            tvName = active.name
        }
        publishToWidget()
    }

    /// Den TV som sparades före listan blir första posten. Går att köra om.
    private func migrateLegacyIfNeeded() {
        let legacyHost = UserDefaults.standard.string(forKey: "tv.host")
        let legacyName = UserDefaults.standard.string(forKey: "tv.name")
        var pin: Data?
        if let legacyHost, !legacyHost.isEmpty { pin = try? TrustStore.read(host: legacyHost) }
        store.migrateLegacy(host: legacyHost, name: legacyName, fingerprint: pin)
    }

    private func refreshSaved() {
        savedTVs = store.all
        activeTVID = store.activeID
        publishToWidget()
    }

    /// Widgeten läser aktiv TV ur App Group. Ändras den laddas den om.
    private func publishToWidget() {
        let active = store.active
        let name = active?.name ?? (host.isEmpty ? nil : tvName)
        let changed = Shared.activeTVID != active?.id || Shared.activeTVName != name
        guard changed else { return }
        Shared.activeTVID = active?.id
        Shared.activeTVName = name
        WidgetCenter.shared.reloadAllTimelines()
    }

    private var connection: NWConnection?
    private var identity: ClientIdentity?
    private var peerKey: SecKey?
    private var peerCertificate: Data?
    private var frames = FrameBuffer()
    private var pairing = PairingExchange()
    private var remote = RemoteExchange(appVersion: AppVersion.marketing)
    private var isPairing = false
    private var generation = UUID()
    private var deadline: DispatchWorkItem?
    private var voiceDeadline: DispatchWorkItem?
    private var voiceID: UInt64?
    private var audio = AudioCapture()
    private var audioBytes = Data()
    /// Startar om anslutningen av sig sjalv. Skapas vid forsta anvandningen,
    /// eftersom den behover en fardig TVConnection att peka pa.
    private lazy var reconnector = ReconnectCoordinator(target: self)
    /// Den korta frist iOS ger nar appen lamnar skarmen.
    private var backgroundHold: UIBackgroundTaskIdentifier = .invalid
    /// Sant nar forsoket startades av appen sjalv. Da skrivs felet bara i
    /// statusraden; en ruta per misslyckat omforsok vore outhardligt.
    private var automatic = false
    /// Det pagaende forsoket, sa att anslutningsloggen kan skriva en rad nar
    /// det avgors. Bara korta avtryck, aldrig nyckel eller certifikat.
    private var attemptIdentity = "-"
    private var attemptExpected = "-"
    private var attemptPresented = "-"
    private var attemptLogged = true

    func connect(pair: Bool = false) {
        connect(pair: pair, automatic: false)
    }

    private func connect(pair: Bool, automatic: Bool) {
        self.automatic = automatic
        let clean = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty, clean.count <= 253,
              clean.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              !clean.contains("/"), !clean.contains("://") else {
            notice = "Välj din TV eller ange dess IP-adress."
            attemptIdentity = "-"; attemptExpected = "-"; attemptPresented = "-"
            attemptLogged = false
            log("Avbröts", "Ingen TV vald och ingen adress angiven.")
            return
        }
        disconnect()
        host = clean
        do {
            identity = try IdentityStore.loadOrCreate()
            let saved = store.tv(host: clean)
            let pin = try saved?.fingerprint ?? TrustStore.read(host: clean)
            if pin == nil && !pair {
                status = "TV:n behöver parkopplas"; notice = "Tryck på Parkoppla och ange koden som visas på TV:n."
                attemptIdentity = ConnectionLog.identityLabel(identity?.identity)
                attemptExpected = "-"
                attemptPresented = "-"
                attemptLogged = false
                log("Avbröts", "Inget pinnat certifikat sparat för adressen. Parkoppling behövs.")
                return
            }
            isPairing = pair
            attemptIdentity = ConnectionLog.identityLabel(identity?.identity)
            attemptExpected = ConnectionLog.short(pin)
            attemptPresented = "-"
            attemptLogged = false
            pairing = PairingExchange()
            remote = RemoteExchange(appVersion: AppVersion.marketing)
            frames = FrameBuffer()
            peerCertificate = nil; peerKey = nil
            busy = true; status = pair ? "Startar parkoppling…" : "Ansluter…"
            let token = generation
            let tls = NWProtocolTLS.Options()
            guard let identity, let secIdentity = sec_identity_create(identity.identity) else {
                throw AppFailure.message("Appens klientidentitet kunde inte öppnas.")
            }
            sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secIdentity)
            sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { [weak self] _, trust, complete in
                let trustRef = sec_trust_copy_ref(trust).takeRetainedValue()
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token,
                          let chain = SecTrustCopyCertificateChain(trustRef) as? [SecCertificate],
                          let cert = chain.first, let key = SecCertificateCopyKey(cert) else {
                        complete(false); return
                    }
                    let raw = SecCertificateCopyData(cert) as Data
                    let fingerprint = Data(SHA256.hash(data: raw))
                    self.attemptPresented = ConnectionLog.short(fingerprint)
                    // Parkopplingen styrker certifikatet med koden på skärmen.
                    // I övriga fall avgör fingeravtrycket, aldrig adressen.
                    switch TVTrust.decide(saved: self.store.all, host: clean,
                                          fingerprint: fingerprint, pairing: pair) {
                    case .pairing:
                        break
                    case .accept(let id, let hostChanged):
                        if hostChanged {
                            // Samma certifikat på ny adress: bara host uppdateras.
                            self.store.upsert(name: self.tvName, host: clean,
                                              fingerprint: fingerprint, makeActive: false)
                        }
                        self.store.setActive(id)
                        self.refreshSaved()
                    case .mismatch(let name):
                        complete(false)
                        self.needsRepair = true
                        self.fail("TV:n på \(clean) visar ett annat certifikat än \(name). Parkoppla igen om det är din TV.")
                        return
                    case .unknown:
                        // Kan vara en parkoppling gjord innan listan fanns.
                        guard pin == fingerprint else {
                            complete(false)
                            self.needsRepair = true
                            self.fail("TV:ns identitet har ändrats. Parkoppla på nytt om det är din TV.")
                            return
                        }
                    }
                    self.peerCertificate = raw; self.peerKey = key
                    complete(true)
                }
            }, .main)
            let tcp = NWProtocolTCP.Options()
            tcp.connectionTimeout = 12
            let parameters = NWParameters(tls: tls, tcp: tcp)
            let port = NWEndpoint.Port(rawValue: pair ? 6467 : 6466)!
            let channel = NWConnection(host: NWEndpoint.Host(clean), port: port, using: parameters)
            connection = channel
            channel.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token else { return }
                    switch state {
                    case .ready:
                        if pair { self.send(self.pairing.request) }
                        self.receive(token: token)
                    case .failed(let error), .waiting(let error):
                        self.failed(with: error)
                    case .cancelled: self.fail("Anslutningen stängdes.")
                    default: break
                    }
                }
            }
            channel.start(queue: .main)
            armDeadline(seconds: 15)
        } catch { fail(error.localizedDescription) }
    }

    func submit(code: String) {
        guard needsCode, let identity, let peerKey else { return }
        do {
            let digest = try IdentityStore.pairingDigest(code: code, clientKey: identity.publicKey, serverKey: peerKey)
            send(try pairing.submit(digest: digest))
            needsCode = false; busy = true; status = "Kontrollerar koden…"
            armDeadline(seconds: 15)
        } catch { notice = error.localizedDescription }
    }

    func press(_ key: TVKey) {
        guard ready else { notice = "Anslut till TV:n först."; return }
        send(RemoteExchange.key(key))
    }
    func sendText(_ value: String) -> Bool {
        guard ready else { notice = "Anslut till TV:n först."; return false }
        do { send(try remote.text(value)); return true }
        catch { notice = "Öppna ett textfält på TV:n först. Textinmatning stöds inte av alla TV-appar."; return false }
    }
    /// Byter till en sparad TV och ansluter direkt.
    func select(_ tv: SavedTV) {
        disconnect()
        store.setActive(tv.id)
        refreshSaved()
        host = tv.host
        tvName = tv.name
        needsRepair = false
        UserDefaults.standard.set(tv.host, forKey: "tv.host")
        UserDefaults.standard.set(tv.name, forKey: "tv.name")
        connect()
    }

    /// Tar bort en TV ur listan och dess pinning. Var den aktiv blir appen
    /// "Inte ansluten".
    func forget(id: String) {
        guard let tv = store.tv(id: id) else { return }
        let wasActive = store.activeID == tv.id || tv.host == host
        if wasActive { disconnect() }
        store.forget(id: tv.id)
        refreshSaved()
        if wasActive {
            needsRepair = false
            host = ""
            UserDefaults.standard.removeObject(forKey: "tv.host")
            status = "Inte ansluten"
        }
    }

    /// Glömmer den TV som är aktiv just nu.
    func forget() {
        if let id = store.activeID ?? store.tv(host: host)?.id {
            forget(id: id)
            return
        }
        disconnect(); TrustStore.forget(host: host)
        UserDefaults.standard.removeObject(forKey: "tv.host")
        status = "Parkopplingen är glömd på iPhone"
    }

    func reconnectIfSaved() {
        guard !ready, !busy else { return }
        if let active = store.active {
            host = active.host
            tvName = active.name
            connect(pair: false, automatic: true)
            return
        }
        guard !host.isEmpty else { return }
        if (try? TrustStore.read(host: host)) != nil {
            connect(pair: false, automatic: true)
        }
    }

    // MARK: - Automatisk aterupptagning

    /// Appen blev aktiv: anslut till aktiv TV utan att anvandaren trycker.
    func sceneBecameActive() {
        endBackgroundHold()
        reconnector.appBecameActive()
    }

    /// Appen lamnade skarmen. Anslutningen behalls den stund iOS tillater och
    /// stangs sedan snyggt. Inga omforsok laggs pa ko medan appen ar borta.
    func sceneLeftForeground() {
        reconnector.appLeftForeground()
        beginBackgroundHold()
    }

    /// Den vanliga korta fristen, samma som varje app far. Inget bakgrundslage
    /// i Info.plist: ingen falsk ljud-, VoIP- eller platsbakgrund.
    private func beginBackgroundHold() {
        // Finns ingen anslutning att behalla behovs ingen frist.
        guard ready || busy else { disconnect(); return }
        guard backgroundHold == .invalid else { return }
        backgroundHold = UIApplication.shared.beginBackgroundTask(withName: "tr.remote.keepalive") {
            [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.disconnect()
                self.endBackgroundHold()
            }
        }
        // Nekas fristen stangs anslutningen genast i stallet.
        if backgroundHold == .invalid { disconnect() }
    }

    private func endBackgroundHold() {
        guard backgroundHold != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundHold)
        backgroundHold = .invalid
    }
    func disconnect() {
        endVoice()
        generation = UUID()
        deadline?.cancel(); deadline = nil
        connection?.stateUpdateHandler = nil
        connection?.cancel(); connection = nil
        ready = false; busy = false; needsCode = false
        status = "Inte ansluten"
    }
    /// TLS-varningar som motparten skickar när DEN avvisar vårt
    /// klientcertifikat. Koderna i errSSLPeer-familjen betyder att felet kom
    /// från TV:n och inte härifrån: -9825 är errSSLPeerBadCert, alltså att
    /// TV:n svarade med TLS-varningen bad_certificate.
    ///
    /// Det inträffar när TV:n inte längre har telefonens certifikat under
    /// klientnamnet appen parkopplar med. Då är det ingen mening att försöka
    /// igen, och "kontrollera att TV:n är på" är fel svar: TV:n är på och
    /// svarar, den känner bara inte igen telefonen.
    private static let peerRejectedOurCertificate: Set<OSStatus> = [
        -9825,  // errSSLPeerBadCert
        -9826,  // errSSLPeerUnsupportedCert
        -9827,  // errSSLPeerCertRevoked
        -9828,  // errSSLPeerCertExpired
        -9829,  // errSSLPeerCertUnknown
        -9831,  // errSSLPeerUnknownCA
        -9832   // errSSLPeerAccessDenied
    ]

    /// Översätter ett anslutningsfel till ett besked användaren kan göra
    /// något med.
    private func failed(with error: NWError) {
        if case .tls(let status) = error,
           Self.peerRejectedOurCertificate.contains(status) {
            // needsRepair sätts FÖRE fail: det stänger av de automatiska
            // återförsöken, som annars fortsätter i evighet mot en TV som
            // kommer att avvisa varje försök, och det låser upp
            // Parkoppla igen i panelen.
            needsRepair = true
            fail("\(tvName) känner inte igen den här telefonen längre och "
                + "avvisade dess certifikat (\(status)). Parkoppla igen för "
                + "att lämna telefonens certifikat till TV:n på nytt. "
                + "Telefonens egen identitet är kvar och behöver inte raderas.")
            return
        }
        fail("TV:n kunde inte nås. Kontrollera att den är på. \(error.localizedDescription)")
    }

    private func fail(_ message: String) {
        log("Misslyckades", message)
        let wasAutomatic = automatic
        disconnect()
        status = message
        // Ett automatiskt forsok skriver inte en ruta: det kommer ett nytt
        // forsok strax, och anvandaren har inte bett om nagot.
        if !wasAutomatic { notice = message }
        automatic = wasAutomatic
        // Ett annat certifikat pa en kand adress ar inget att forsoka igen
        // med: det kraver att anvandaren parkopplar om.
        if !needsRepair { reconnector.connectionDropped() }
    }
    /// Skriver en rad om det pagaende forsoket. Varje forsok ger en rad:
    /// attemptLogged hindrar att samma forsok skrivs tva ganger nar ett fel
    /// utloser bade verify-blocket och stateUpdateHandler.
    private func log(_ result: String, _ reason: String) {
        guard !attemptLogged else { return }
        attemptLogged = true
        ConnectionLog.shared.record(ConnectionLogEntry(
            tvName: tvName,
            host: host,
            identity: attemptIdentity,
            expected: attemptExpected,
            presented: attemptPresented,
            result: result,
            reason: reason
        ))
    }

    private func armDeadline(seconds: Double) {
        deadline?.cancel()
        let token = generation
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.generation == token else { return }
            self.fail("TV:n svarade inte i tid. Försök ansluta igen.")
        }
        deadline = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }
    private func send(_ message: Data) {
        guard let connection else { return }
        let token = generation
        // Length and payload are one write, so rapid button presses cannot interleave frames.
        connection.send(content: FrameBuffer.wrap(message), completion: .contentProcessed { [weak self] error in
            if let error {
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token else { return }
                    self.fail("Kommandot kunde inte skickas. \(error.localizedDescription)")
                }
            }
        })
    }
    private func receive(token: UUID) {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, complete, error in
            Task { @MainActor [weak self] in
                guard let self, self.generation == token else { return }
                do {
                    if let data, !data.isEmpty {
                        for message in try self.frames.append(data) {
                            guard self.generation == token else { return }
                            try self.handle(message)
                        }
                    }
                    guard self.generation == token else { return }
                    if let error { throw error }
                    if complete { throw AppFailure.message("TV:n stängde anslutningen. Anslut igen eller parkoppla på nytt.") }
                    self.receive(token: token)
                } catch { self.fail(error.localizedDescription) }
            }
        }
    }
    private func handle(_ message: Data) throws {
        if isPairing {
            if let reply = try pairing.receive(message) { send(reply) }
            if pairing.phase == .waitingCode {
                needsCode = true; busy = false; status = "Ange koden som visas på TV:n"
                armDeadline(seconds: 120)
            } else if pairing.phase == .complete {
                guard let cert = peerCertificate else { throw AppFailure.message("TV-certifikatet saknas.") }
                let fingerprint = Data(SHA256.hash(data: cert))
                store.upsert(name: tvName, host: host, fingerprint: fingerprint)
                refreshSaved()
                needsRepair = false
                // Skrivs även på det gamla stället, så att en nedgradering fungerar.
                try TrustStore.write(host: host, data: fingerprint)
                UserDefaults.standard.set(host, forKey: "tv.host")
                UserDefaults.standard.set(tvName, forKey: "tv.name")
                connect()
            } else { armDeadline(seconds: 15) }
        } else {
            let result = try remote.receive(message)
            result.replies.forEach { send($0) }
            for event in result.events {
                switch event {
                case .started(let on):
                    ready = true; busy = false; needsRepair = false
                    automatic = false
                    reconnector.connected()
                    log("Ansluten", on ? "" : "TV:n står i standby.")
                    status = on ? "Ansluten" : "Ansluten · TV i standby"
                    if let id = store.tv(host: host)?.id {
                        store.touch(id: id)
                        store.setActive(id)
                        refreshSaved()
                    }
                    UserDefaults.standard.set(host, forKey: "tv.host")
                    UserDefaults.standard.set(tvName, forKey: "tv.name")
                case .voiceSession(let id):
                    if awaitingVoice { try beginAudio(id) }
                case .rejected: notice = "TV:n kunde inte utföra det senaste kommandot."
                case .textAvailable: break
                case .deviceInfo(let vendor, let model):
                    // TV:n har sagt vad den är. Namnet ersätter nätverksnamnet
                    // och sparas med TV:n, så det syns direkt nästa gång.
                    if let name = Self.displayName(vendor: vendor, model: model),
                       name != tvName {
                        tvName = name
                        if let id = store.tv(host: host)?.id {
                            store.rename(id: id, to: name)
                            refreshSaved()
                        }
                        UserDefaults.standard.set(name, forKey: "tv.name")
                        log("TV", name)
                    }
                }
            }
            if ready { armDeadline(seconds: 60) }
        }
    }

    /// Märke och modell som TV:n skickar, hopsatta till ett namn: "TCL 43P635".
    /// Saknas modellen behålls nätverksnamnet, alltså nil härifrån. Börjar
    /// modellen redan med märket sätts det inte dit två gånger.
    static func displayName(vendor: String, model: String) -> String? {
        let v = vendor.trimmingCharacters(in: .whitespacesAndNewlines)
        let m = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !m.isEmpty else { return nil }
        guard !v.isEmpty else { return m }
        if m.lowercased().hasPrefix(v.lowercased()) { return m }
        return "\(v) \(m)"
    }

    func toggleVoice() async {
        if recording || awaitingVoice { endVoice(); return }
        guard ready, remote.features & 8 != 0 else {
            notice = "TV:n har inte aktiverat röstinmatning för den här anslutningen."; return
        }
        let token = generation
        let allowed = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            AVAudioSession.sharedInstance().requestRecordPermission { continuation.resume(returning: $0) }
        }
        guard generation == token, ready else { return }
        guard allowed else { notice = "Tillåt mikrofon för Tech Rabbit Remote i iPhones inställningar."; return }
        awaitingVoice = true
        send(RemoteExchange.key(.search))
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.awaitingVoice else { return }
            self.endVoice(); self.notice = "TV:n startade ingen röstsession. Prova igen eller använd tangentbordet."
        }
        voiceDeadline = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: item)
    }
    private func beginAudio(_ id: UInt64) throws {
        voiceDeadline?.cancel()
        voiceID = id; audioBytes.removeAll(); awaitingVoice = false
        send(RemoteExchange.voiceBegin(id))
        audio.onPCM = { [weak self] bytes in
            guard let self, self.recording, let id = self.voiceID else { return }
            self.audioBytes.append(bytes)
            while self.audioBytes.count >= 8192 {
                self.send(RemoteExchange.voiceChunk(id, Data(self.audioBytes.prefix(8192))))
                self.audioBytes.removeFirst(8192)
            }
        }
        audio.onFailure = { [weak self] message in self?.endVoice(); self?.notice = message }
        do { try audio.start(); recording = true }
        catch { endVoice(); throw error }
        let item = DispatchWorkItem { [weak self] in self?.endVoice() }
        voiceDeadline = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: item)
    }
    func endVoice() {
        voiceDeadline?.cancel(); voiceDeadline = nil
        audio.stop()
        if let id = voiceID {
            if !audioBytes.isEmpty {
                audioBytes.append(Data(repeating: 0, count: max(0, 8192 - audioBytes.count)))
                send(RemoteExchange.voiceChunk(id, audioBytes))
            }
            send(RemoteExchange.voiceEnd(id))
        }
        voiceID = nil; audioBytes.removeAll(); recording = false; awaitingVoice = false
    }
}

/// Det aterkopplingen behover veta om anslutningen. Ingen pinning och ingen
/// sakerhetslogik ligger har: beginConnecting gar genom samma connect() som
/// forut, med samma krav pa ett pinnat certifikat.
extension TVConnection: ReconnectTarget {
    var isConnected: Bool { ready }
    var isConnecting: Bool { busy }
    var hasActiveTV: Bool {
        if savedTVs.contains(where: { $0.id == activeTVID }) { return true }
        guard !host.isEmpty else { return false }
        return (try? TrustStore.read(host: host)) != nil
    }
    func beginConnecting() { reconnectIfSaved() }
}
