import AVFoundation
import Foundation
import SoundAnalysis

/// Spärren som avgör när lyssningsläget får fråga. Ren logik, utan ljud och
/// utan ramverk, så att tröskeln och väntetiden går att testa.
///
/// Tre saker måste stämma innan en fråga ställs:
/// 1. klassificeraren är minst `threshold` säker på att det är musik,
/// 2. den har varit det `needed` avsnitt i rad, så att ett enstaka utslag
///    inte räcker,
/// 3. det har gått minst `cooldown` sekunder sedan förra frågan.
struct ListeningGate {

    /// Hög tröskel enligt direktivet. Apples klassificerare ger ett värde
    /// mellan 0 och 1 för etiketten "music".
    static let threshold: Double = 0.85
    /// Antal avsnitt i rad över tröskeln.
    static let needed = 3
    /// Väntetiden efter en fråga, i sekunder.
    static let cooldown: TimeInterval = 90

    /// Etiketten i Apples inbyggda klassificerare som betyder musik.
    static let label = "music"

    private var streak = 0
    private var lastAsk: TimeInterval?

    /// Väger in ett nytt avsnitt. true betyder att appen ska fråga nu.
    /// Returneras true räknas frågan som ställd, och väntetiden börjar.
    mutating func consider(confidence: Double, at now: TimeInterval) -> Bool {
        guard confidence >= Self.threshold else {
            streak = 0
            return false
        }
        streak += 1
        guard streak >= Self.needed else { return false }
        if let lastAsk, now - lastAsk < Self.cooldown { return false }
        lastAsk = now
        streak = 0
        return true
    }

    /// Nollställer raden men behåller väntetiden. Används när läget slås på
    /// igen under samma körning.
    mutating func resetStreak() {
        streak = 0
    }

    /// Nollställer allt. Används när läget slås av.
    mutating func reset() {
        streak = 0
        lastAsk = nil
    }
}

/// Analysatorn lever bredvid huvudtråden, eftersom ljudet kommer dit. Lådan
/// håller den och räknar bildrutor bakom ett lås, så att inget delas ohindrat.
private final class StreamAnalyzerBox {
    private let lock = NSLock()
    private var analyzer: SNAudioStreamAnalyzer?
    private var position: AVAudioFramePosition = 0

    func install(_ analyzer: SNAudioStreamAnalyzer) {
        lock.lock()
        self.analyzer = analyzer
        position = 0
        lock.unlock()
    }

    func clear() {
        lock.lock()
        analyzer?.completeAnalysis()
        analyzer = nil
        lock.unlock()
    }

    func analyze(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let current = analyzer
        let at = position
        position += AVAudioFramePosition(buffer.frameLength)
        lock.unlock()
        current?.analyze(buffer, atAudioFramePosition: at)
    }
}

/// Lyssningsläget. Användaren slår på det själv. Med Apples inbyggda
/// ljudklassificerare känner appen igen att det spelas musik, och först när
/// den är säker nog frågar den om användaren vill veta vilken låt det är.
///
/// Läget stängs när appen går i bakgrunden, och det syns alltid i
/// gränssnittet att det är på.
@MainActor
final class ListeningMode: NSObject, ObservableObject {

    @Published private(set) var isOn = false
    /// Sant medan frågan ligger framme och väntar på ja eller nej.
    @Published private(set) var isAsking = false
    /// Senaste säkerheten klassificeraren rapporterat, 0 till 1. Visas i
    /// testgränssnittet så att tröskeln går att se i praktiken.
    @Published private(set) var confidence: Double = 0
    @Published private(set) var message: String?

    /// Anropas när användaren svarat ja på frågan.
    var onAccept: (() -> Void)?

    private var gate = ListeningGate()
    private let box = StreamAnalyzerBox()
    private var token: UUID?
    private var soundRequest: SNClassifySoundRequest?

    // MARK: - Av och på

    func turnOn() {
        guard !isOn else { return }
        message = nil
        Task {
            guard await MicrophoneAccess.request() else {
                message = MicrophoneAccess.deniedMessage
                return
            }
            guard !isOn else { return }
            start()
        }
    }

    func turnOff() {
        guard isOn || token != nil else { return }
        stopAnalysis()
        gate.reset()
        isOn = false
        isAsking = false
        confidence = 0
    }

    /// Frågan besvarad med ja: analysen pausas medan igenkänningen kör.
    func accept() {
        guard isAsking else { return }
        isAsking = false
        stopAnalysis()
        onAccept?()
    }

    /// Frågan besvarad med nej. Väntetiden har redan börjat.
    func decline() {
        guard isAsking else { return }
        isAsking = false
        gate.resetStreak()
    }

    /// Igenkänningen startar: analysen pausas så att mikrofonen och
    /// ljudsessionen släpps. Läget står kvar påslaget, och
    /// `resumeAfterRecognition` startar analysen igen när igenkänningen är
    /// klar. Utan den här pausen håller motorn ingången, och
    /// `SHManagedSession` får inget ljud att känna igen.
    func pauseForRecognition() {
        guard token != nil else { return }
        stopAnalysis()
    }

    /// Anropas när en igenkänning är klar, så att läget lyssnar igen.
    func resumeAfterRecognition() {
        guard isOn, token == nil else { return }
        gate.resetStreak()
        start()
    }

    // MARK: - Analysen

    private func start() {
        do {
            let sound = try SNClassifySoundRequest(classifierIdentifier: .version1)
            soundRequest = sound
            let box = self.box
            token = try MusicAudioEngine.shared.attach { buffer, _ in
                box.analyze(buffer)
            }
            guard let format = MusicAudioEngine.shared.format else {
                stopAnalysis()
                message = "Mikrofonen kunde inte förberedas."
                return
            }
            let analyzer = SNAudioStreamAnalyzer(format: format)
            try analyzer.add(sound, withObserver: self)
            box.install(analyzer)
            isOn = true
            message = nil
        } catch {
            stopAnalysis()
            isOn = false
            message = "Lyssningsläget kunde inte startas på den här telefonen."
        }
    }

    private func stopAnalysis() {
        box.clear()
        if let token {
            MusicAudioEngine.shared.detach(token)
            self.token = nil
        }
        soundRequest = nil
        confidence = 0
    }

    /// Väger in ett avsnitt och ställer frågan när spärren släpper igenom.
    private func handle(confidence value: Double, at now: TimeInterval) {
        guard isOn, !isAsking else { return }
        confidence = value
        if gate.consider(confidence: value, at: now) {
            isAsking = true
            TRHaptics.selection()
        }
    }
}

// Klassificeraren svarar på en egen kö. Bara talet följer med till
// huvudtråden; SoundAnalysis egna objekt stannar här.
extension ListeningMode: SNResultsObserving {

    nonisolated func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let classification = result as? SNClassificationResult else { return }
        let music = classification.classifications.first { $0.identifier == ListeningGate.label }
        let value = music?.confidence ?? 0
        let now = ProcessInfo.processInfo.systemUptime
        Task { @MainActor [weak self] in
            self?.handle(confidence: value, at: now)
        }
    }

    nonisolated func request(_ request: SNRequest, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.isOn else { return }
            self.turnOff()
            self.message = "Lyssningsläget stoppades av ett fel i ljudanalysen."
        }
    }

    nonisolated func requestDidComplete(_ request: SNRequest) {}
}
