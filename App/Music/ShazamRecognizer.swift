import AVFoundation
import Foundation
import ShazamKit
import os

/// Låtigenkänning med ShazamKit.
///
/// Två vägar. På iOS 17 och senare används Apples egen `SHManagedSession`, som
/// sköter mikrofon, ljudsession och format själv — det är den väg Apple
/// underhåller och den som har minst som kan gå fel. På iOS 16.4–16.x finns
/// ingen `SHManagedSession`, så där matas en `SHSession` från appens egen
/// mikrofon, med buffertarna konverterade till ett format ShazamKit alltid
/// godtar.
///
/// Mikrofonen är på i högst `window` sekunder och bara efter att användaren
/// själv startat en igenkänning. Inget ljud sparas.
@MainActor
final class ShazamRecognizer: NSObject, ObservableObject {

    enum Phase: Equatable {
        case idle
        case listening
        case found
        case failed
    }

    /// Hur länge appen lyssnar innan den ger upp.
    static let window: TimeInterval = 12

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var song: RecognizedSong?
    /// Beskedet till användaren, alltid på svenska. nil betyder inget besked.
    @Published private(set) var message: String?

    /// Varför den senaste igenkänningen misslyckades. Styr vilken av
    /// skärmens felbilder som visas: ingen träff, inget nät eller nekad
    /// mikrofon. Beskedet i `message` är oförändrat.
    enum Failure: Equatable {
        case noMatch, network, microphone, audio, service
    }

    @Published private(set) var failure: Failure?

    /// Anropas allra först i `start()`, innan mikrofonen begärs, så att
    /// det som håller mikrofonen eller ljudsessionen kan släppa den.
    var onStart: (() -> Void)?
    /// Anropas när en låt känts igen, så att historiken och spellistan kan
    /// ta emot den.
    var onMatch: ((RecognizedSong) -> Void)?
    /// Anropas när en igenkänning är över, hur den än gick.
    var onFinish: (() -> Void)?

    private static let log = Logger(subsystem: "se.aim.remote", category: "music")

    private static let noMatchText = "Ingen låt hittades. Prova igen när musiken hörs tydligare."

    // iOS 16-vägen
    private var session: SHSession?
    private var feed: ShazamAudioFeed?
    private var token: UUID?

    // iOS 17-vägen. Typen finns inte på iOS 16, så den hålls som AnyObject
    // och plockas fram bakom #available.
    private var managed: AnyObject?
    private var managedTask: Task<Void, Never>?

    private var deadline: Task<Void, Never>?
    /// Senaste felet från ramverket. Lyssningen fortsätter, och felet
    /// rapporteras först om tiden går ut utan träff.
    private var pending: (text: String, kind: Failure)?

    var isRunning: Bool { phase == .listening }

    // MARK: - Starta och stoppa

    func start() {
        guard phase != .listening else { return }
        phase = .listening
        song = nil
        message = nil
        failure = nil
        pending = nil
        // Lyssningsläget (eller något annat som lyssnar) släpper mikrofonen
        // och ljudsessionen innan igenkänningen tar dem. Ligger den kvar får
        // SHManagedSession inget ljud.
        onStart?()

        Task {
            guard await MicrophoneAccess.request() else {
                fail(MicrophoneAccess.deniedMessage, kind: .microphone)
                return
            }
            guard phase == .listening else { return }
            beginListening()
        }
    }

    func cancel() {
        guard phase == .listening else { return }
        teardown()
        phase = .idle
        message = nil
        failure = nil
        onFinish?()
    }

    /// Nollställer resultatet så att skärmen visar startläget igen. Rör
    /// ingenting i själva igenkänningen: den är redan avslutad när det här
    /// kan hända. Låten står kvar, så att omslagskortet och sidorna som
    /// läser den inte tappar den.
    func reset() {
        guard phase != .listening else { return }
        phase = .idle
        message = nil
        failure = nil
    }

    /// Lägger fram en låt som Låt hittad igen, utan att känna igen något
    /// nytt. Används när ett tryck på en notis ska öppna just den låten.
    ///
    /// Pågår en igenkänning rörs ingenting: den får gå klart, och dess eget
    /// resultat är det som ska visas.
    func show(_ found: RecognizedSong) {
        guard phase != .listening else { return }
        song = found
        message = nil
        failure = nil
        phase = .found
    }

    private func beginListening() {
        startDeadline()
        if #available(iOS 17.0, *) {
            beginManaged()
        } else {
            beginOwnAudio()
        }
    }

    private func startDeadline() {
        deadline = Task {
            try? await Task.sleep(nanoseconds: UInt64(Self.window * 1_000_000_000))
            guard !Task.isCancelled else { return }
            // Tiden ute. Fanns ett fel på vägen är det det som redovisas,
            // annars var det helt enkelt ingen träff.
            if let pending {
                fail(pending.text, kind: pending.kind)
            } else {
                fail(Self.noMatchText, kind: .noMatch)
            }
        }
    }

    // MARK: - iOS 17: Apples egen session

    @available(iOS 17.0, *)
    private func beginManaged() {
        let session = SHManagedSession()
        managed = session
        managedTask = Task { [weak self] in
            // Förinspelningen startar innan första matchningsförsöket.
            // Utan den går början av fönstret till att få mikrofonen och
            // ljudsessionen på plats i stället för till ljud, och vägen hit
            // är extra kall: `onStart` har just stängt av ljudsessionen och
            // rivit ner motorn.
            await session.prepare()
            // `results` i stället för `result()`. `result()` ger ett enda
            // svar och sessionen går sedan i vila, så ett avsnitt utan
            // träff avslutade hela igenkänningen långt före tidsgränsen.
            // Strömmen fortsätter nu tills en träff kommer eller
            // `startDeadline` löper ut, precis som på iOS 16-vägen.
            for await result in session.results {
                guard !Task.isCancelled, let owner = self else { return }
                switch result {
                case .match(let match):
                    owner.succeed(Self.song(from: match))
                    return
                case .noMatch:
                    // Bara ett avsnitt som inte gav träff. Lyssningen
                    // fortsätter.
                    continue
                case .error(let error, _):
                    // Felet läggs undan och redovisas först om tiden går ut
                    // utan träff. Ett ljudfel som inte går över av sig
                    // självt avbryter inne i `report`.
                    owner.report(error, immediate: false)
                @unknown default:
                    continue
                }
            }
        }
    }

    // MARK: - iOS 16: appens egen mikrofon

    private func beginOwnAudio() {
        let session = SHSession()
        session.delegate = self
        self.session = session

        guard let feed = ShazamAudioFeed(session: session) else {
            fail("Mikrofonen kunde inte förberedas.")
            return
        }
        self.feed = feed

        do {
            token = try MusicAudioEngine.shared.attach { buffer, _ in
                // Tidsstämpeln sätts i målformatets takt inne i matningen, så
                // att ShazamKit får en sammanhängande ström även när
                // mikrofonens format är ett annat.
                feed.feed(buffer)
            }
        } catch {
            let text = (error as? LocalizedError)?.errorDescription
            Self.log.error("Latigenkanning: \(Self.describe(error as NSError), privacy: .public)")
            fail(text ?? "Mikrofonen kunde inte startas.")
        }
    }

    private func teardown() {
        deadline?.cancel()
        deadline = nil
        if let token {
            MusicAudioEngine.shared.detach(token)
            self.token = nil
        }
        feed = nil
        session?.delegate = nil
        session = nil
        managedTask?.cancel()
        managedTask = nil
        if #available(iOS 17.0, *), let session = managed as? SHManagedSession {
            // await krävs om metoden är isolerad; är den inte det blir det
            // bara en varning, och anropet gör samma sak.
            Task { await session.cancel() }
        }
        managed = nil
    }

    // MARK: - Resultat

    private func succeed(_ found: RecognizedSong) {
        guard phase == .listening else { return }
        teardown()
        song = found
        message = nil
        failure = nil
        phase = .found
        onMatch?(found)
        onFinish?()
    }

    private func fail(_ text: String, kind: Failure = .service) {
        guard phase == .listening else { return }
        teardown()
        message = text
        failure = kind
        phase = .failed
        onFinish?()
    }

    /// Lägger undan ett fel utan att avbryta. Går tiden ut utan träff är det
    /// det här felet som visas.
    private func remember(_ text: String, _ kind: Failure) {
        guard phase == .listening else { return }
        pending = (text, kind)
    }

    // MARK: - Felen

    /// Namnen i `SHError.Code`, slagna upp på nummer. Numren läses ur felet
    /// och behöver därför ingen symbol ur ramverket.
    private static let shazamCodeNames: [Int: String] = [
        100: "invalidAudioFormat",
        101: "audioDiscontinuity",
        200: "signatureInvalid",
        201: "signatureDurationInvalid",
        202: "matchAttemptFailed",
        300: "customCatalogInvalid",
        301: "customCatalogInvalidURL",
        400: "mediaLibrarySyncFailed",
        500: "internalError",
        501: "mediaItemFetchFailed"
    ]

    /// Felet i text: ShazamKits kod med namn och nummer, domän, och det
    /// underliggande felet när det finns.
    private static func describe(_ error: NSError) -> String {
        var parts: [String] = []
        if error.domain.contains("ShazamKit"), let name = shazamCodeNames[error.code] {
            parts.append("SHError.\(name) (\(error.code))")
        }
        parts.append("\(error.domain) kod \(error.code)")
        if let under = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            parts.append("under: \(under.domain) kod \(under.code)")
            if let deeper = under.userInfo[NSUnderlyingErrorKey] as? NSError {
                parts.append("djupare: \(deeper.domain) kod \(deeper.code)")
            }
        }
        return parts.joined(separator: " · ")
    }

    /// Sant när felet, eller något fel under det, är ett nätverksfel.
    private static func isOffline(_ error: NSError) -> Bool {
        var current: NSError? = error
        var steps = 0
        while let error = current, steps < 4 {
            if error.domain == NSURLErrorDomain { return true }
            current = error.userInfo[NSUnderlyingErrorKey] as? NSError
            steps += 1
        }
        return false
    }

    /// Översätter ett fel från ramverket till ett svenskt besked, och skriver
    /// den exakta koden till appens logg.
    private func report(_ error: Error, immediate: Bool) {
        let ns = error as NSError
        let detail = Self.describe(ns)
        Self.log.error("Latigenkanning: \(detail, privacy: .public)")

        let shazam = ns.domain.contains("ShazamKit")
        let text: String
        let kind: Failure
        var fatal = immediate

        if shazam && (ns.code == 100 || ns.code == 101) {
            // Ljudet duger inte. Det går inte över av sig självt.
            text = "Ljudet från mikrofonen kunde inte läsas av ShazamKit."
            kind = .audio
            fatal = true
        } else if shazam && (ns.code == 200 || ns.code == 201) {
            // Signaturen var ogiltig eller för kort. Det är inte ett fel hos
            // tjänsten, utan samma sak som ingen träff.
            text = Self.noMatchText
            kind = .noMatch
        } else if Self.isOffline(ns) {
            text = "Appen kunde inte nå Shazam. Kontrollera att telefonen har internet."
            kind = .network
        } else {
            text = "Låten kunde inte kännas igen just nu. Prova igen om en stund."
            kind = .service
        }

        if fatal {
            fail(text, kind: kind)
        } else {
            remember(text, kind)
        }
    }

    /// Plockar ut det appen sparar ur en träff.
    private static func song(from match: SHMatch) -> RecognizedSong {
        let item = match.mediaItems.first
        return RecognizedSong(title: item?.title ?? "Okänd låt",
                              artist: item?.artist ?? "Okänd artist",
                              artworkURL: item?.artworkURL,
                              appleMusicURL: item?.appleMusicURL,
                              appleMusicID: item?.appleMusicID)
    }
}

// Ramverket svarar på en egen kö, så varje svar lämnas vidare till
// huvudtråden. Bara värdena följer med: ShazamKits egna objekt stannar här.
extension ShazamRecognizer: SHSessionDelegate {

    nonisolated func session(_ session: SHSession, didFind match: SHMatch) {
        guard let item = match.mediaItems.first else { return }
        let title = item.title ?? "Okänd låt"
        let artist = item.artist ?? "Okänd artist"
        let artwork = item.artworkURL
        let link = item.appleMusicURL
        let appleID = item.appleMusicID
        Task { @MainActor [weak self] in
            self?.succeed(RecognizedSong(title: title,
                                         artist: artist,
                                         artworkURL: artwork,
                                         appleMusicURL: link,
                                         appleMusicID: appleID))
        }
    }

    nonisolated func session(_ session: SHSession,
                             didNotFindMatchFor signature: SHSignature,
                             error: Error?) {
        // Utan fel är det här bara ett ljudavsnitt som inte gav träff.
        // Lyssningen fortsätter tills tiden går ut.
        guard let error else { return }
        Task { @MainActor [weak self] in
            self?.report(error, immediate: false)
        }
    }
}

/// Matar en `SHSession` med mikrofonens ljud i ett format ShazamKit alltid
/// godtar: PCM, mono, 48 kHz. Mikrofonens eget format rörs inte — tappen i
/// `MusicAudioEngine` delas med lyssningsläget, och konverteringen sker här,
/// för den här lyssnaren bara.
///
/// Lever på ljudtråden och håller sitt eget lås.
private final class ShazamAudioFeed {
    private let lock = NSLock()
    private let session: SHSession
    private let target: AVAudioFormat
    private var converter: AVAudioConverter?
    private var sourceFormat: AVAudioFormat?
    /// Löpande bildrutor i målformatets takt, så att strömmen blir
    /// sammanhängande och ShazamKit inte ser ett hopp i tiden.
    private var sampleTime: AVAudioFramePosition = 0

    init?(session: SHSession) {
        guard let target = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                         sampleRate: 48_000,
                                         channels: 1,
                                         interleaved: false) else { return nil }
        self.session = session
        self.target = target
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }

        let source = buffer.format
        guard source.sampleRate > 0, source.channelCount > 0 else { return }

        if sourceFormat != source {
            converter = AVAudioConverter(from: source, to: target)
            converter?.sampleRateConverterQuality = AVAudioQuality.high.rawValue
            sourceFormat = source
            sampleTime = 0
        }
        guard let converter else { return }

        let ratio = target.sampleRate / source.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard capacity > 0,
              let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity)
        else { return }

        var provided = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, inputStatus in
            if provided {
                inputStatus.pointee = .noDataNow
                return nil
            }
            provided = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, out.frameLength > 0 else { return }

        let time = AVAudioTime(sampleTime: sampleTime, atRate: target.sampleRate)
        sampleTime += AVAudioFramePosition(out.frameLength)
        session.matchStreamingBuffer(out, at: time)
    }
}
