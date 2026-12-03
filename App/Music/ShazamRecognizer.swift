import AVFoundation
import Foundation
import ShazamKit

/// Låtigenkänning med ShazamKit. Mikrofonen är på i högst `window` sekunder
/// och bara efter att användaren själv startat en igenkänning — antingen med
/// knappen eller genom att svara ja på lyssningslägets fråga.
///
/// Inget ljud sparas och ingenting skickas någon annanstans än till Shazams
/// egen katalog, som ramverket sköter.
@MainActor
final class ShazamRecognizer: NSObject, ObservableObject {

    enum Phase: Equatable {
        case idle
        case listening
        case found
        case failed
    }

    /// Hur länge appen lyssnar innan den ger upp. Direktivet säger omkring
    /// tolv sekunder.
    static let window: TimeInterval = 12

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var song: RecognizedSong?
    /// Beskedet till användaren, alltid på svenska. nil betyder inget besked.
    @Published private(set) var message: String?

    /// Anropas när en låt känts igen, så att historiken och spellistan kan
    /// ta emot den.
    var onMatch: ((RecognizedSong) -> Void)?
    /// Anropas när en igenkänning är över, hur den än gick. Lyssningsläget
    /// använder det för att börja lyssna igen.
    var onFinish: (() -> Void)?

    private var session: SHSession?
    private var token: UUID?
    private var deadline: Task<Void, Never>?

    var isRunning: Bool { phase == .listening }

    // MARK: - Starta och stoppa

    func start() {
        guard phase != .listening else { return }
        phase = .listening
        song = nil
        message = nil

        Task {
            guard await MicrophoneAccess.request() else {
                fail(MicrophoneAccess.deniedMessage)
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
        onFinish?()
    }

    private func beginListening() {
        let session = SHSession()
        session.delegate = self
        self.session = session

        do {
            token = try MusicAudioEngine.shared.attach { [weak session] buffer, time in
                session?.matchStreamingBuffer(buffer, at: time)
            }
        } catch {
            let text = (error as? LocalizedError)?.errorDescription
            fail(text ?? "Mikrofonen kunde inte startas.")
            return
        }

        deadline = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.window * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.fail("Ingen låt hittades. Prova igen när musiken hörs tydligare.")
        }
    }

    private func teardown() {
        deadline?.cancel()
        deadline = nil
        if let token {
            MusicAudioEngine.shared.detach(token)
            self.token = nil
        }
        session?.delegate = nil
        session = nil
    }

    // MARK: - Resultat

    private func succeed(_ found: RecognizedSong) {
        guard phase == .listening else { return }
        teardown()
        song = found
        message = nil
        phase = .found
        onMatch?(found)
        onFinish?()
    }

    private func fail(_ text: String) {
        guard phase == .listening else { return }
        teardown()
        message = text
        phase = .failed
        onFinish?()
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
        let offline = (error as NSError).domain == NSURLErrorDomain
        let text = offline
            ? "Appen kunde inte nå Shazam. Kontrollera att telefonen har internet."
            : "Låten kunde inte kännas igen just nu. Prova igen om en stund."
        Task { @MainActor [weak self] in
            self?.fail(text)
        }
    }
}
