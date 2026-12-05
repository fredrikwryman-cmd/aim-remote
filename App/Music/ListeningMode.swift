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

    /// Tröskeln enligt Fredriks beslut i direktiv 62: 0,5 två avsnitt i rad,
    /// sänkt från 0,85 tre avsnitt i rad. Musik som spelas några meter bort
    /// gav sällan så höga värden, så lyssningsläget startade nästan aldrig
    /// en igenkänning. Apples klassificerare ger ett värde mellan 0 och 1
    /// för etiketten "music".
    static let threshold: Double = 0.5
    /// Antal avsnitt i rad över tröskeln.
    static let needed = 2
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
///
/// Själva analysen läggs på en egen seriell kö och aldrig på ljudtråden.
/// Apple kräver att `SNAudioStreamAnalyzer` matas från en seriell kö, och
/// klassificeraren är en modellkörning: körs den inne i tappen hinner
/// ljudtråden inte lämna bufferten i tid, och strömmen klassificeraren ser
/// blir hackig. Apples egen exempelkod lägger därför analysen på en egen kö.
private final class StreamAnalyzerBox {
    private let queue = DispatchQueue(label: "se.aim.remote.listening.analysis")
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
        let leaving = analyzer
        analyzer = nil
        lock.unlock()
        // Avslutningen läggs sist i kön, så att den inte krockar med ljud
        // som redan är på väg in i analysen.
        queue.async { leaving?.completeAnalysis() }
    }

    func analyze(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let current = analyzer
        let at = position
        position += AVAudioFramePosition(buffer.frameLength)
        lock.unlock()
        guard let current, let clone = Self.copied(buffer) else { return }
        queue.async { current.analyze(clone, atAudioFramePosition: at) }
    }

    /// En egen kopia av ljudet. Tappens buffert gäller bara inne i anropet
    /// och återanvänds sedan, så den kan inte lämnas vidare till en annan kö.
    private static func copied(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard buffer.frameLength > 0,
              let clone = AVAudioPCMBuffer(pcmFormat: buffer.format,
                                           frameCapacity: buffer.frameLength)
        else { return nil }
        clone.frameLength = buffer.frameLength
        let source = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        let target = UnsafeMutableAudioBufferListPointer(clone.mutableAudioBufferList)
        guard source.count == target.count else { return nil }
        for index in 0..<target.count {
            guard let read = source[index].mData, let write = target[index].mData
            else { return nil }
            let bytes = min(Int(source[index].mDataByteSize),
                            Int(target[index].mDataByteSize))
            memcpy(write, read, bytes)
        }
        return clone
    }
}

/// Lyssningsläget. Användaren slår på det själv. Med Apples inbyggda
/// ljudklassificerare känner appen igen att det spelas musik, och först när
/// den är säker nog startar den en igenkänning. Ingen fråga ställs.
///
/// Läget fortsätter när appen går i bakgrunden och när skärmen låses
/// (Fredriks beslut, direktiv 65). Det syns alltid i gränssnittet att det
/// är på.
@MainActor
final class ListeningMode: NSObject, ObservableObject {

    @Published private(set) var isOn = false
    /// Sant medan analysen står stilla för att appen själv spelar musik.
    /// Reglaget står kvar påslaget; det är bara mikrofonen som är utlånad.
    @Published private(set) var standingBy = false
    /// Senaste säkerheten klassificeraren rapporterat, 0 till 1. Visas i
    /// testgränssnittet så att tröskeln går att se i praktiken.
    @Published private(set) var confidence: Double = 0
    @Published private(set) var message: String?

    /// Anropas när läget hört musik säkert nog. Igenkänningen startar då
    /// direkt, utan att användaren får en fråga.
    var onMusicHeard: (() -> Void)?

    /// Anropas när läget faktiskt slagits på, alltså efter att frågan om
    /// mikrofonen besvarats med ja. Används för att ställa frågan om notiser
    /// första gången den behövs — direktiv 65 — och läget vet ingenting om
    /// notiser självt.
    var onTurnedOn: (() -> Void)?

    private var gate = ListeningGate()
    private let box = StreamAnalyzerBox()
    private var token: UUID?
    private var soundRequest: SNClassifySoundRequest?
    /// Sant medan en igenkänning håller mikrofonen.
    private var recognizing = false

    // MARK: - Av och på

    func turnOn() {
        guard !isOn else { return }
        // Läget slås på med en gång, innan frågan om mikrofonen ställs.
        // Reglaget läser `isOn`, och satte vi den först efteråt hann
        // reglaget hoppa tillbaka till av och skriva av läget igen.
        isOn = true
        message = nil
        Task {
            guard await MicrophoneAccess.request() else {
                isOn = false
                message = MicrophoneAccess.deniedMessage
                return
            }
            // Mikrofonen är beviljad och läget är på. Nu, och inte vid
            // appstart, är det dags för frågan om notiser.
            onTurnedOn?()
            // Slogs läget av under frågan, eller är mikrofonen utlånad till
            // musiken eller till en igenkänning, startar analysen inte här.
            // Den startar när mikrofonen blir fri.
            resumeIfFree()
        }
    }

    func turnOff() {
        guard isOn || token != nil else { return }
        // Spelar musiken rörs inte ljudsessionen, så att den inte tystnar.
        stopAnalysis(releaseSession: !standingBy)
        gate.reset()
        isOn = false
        standingBy = false
        recognizing = false
        confidence = 0
    }

    /// Igenkänningen startar: analysen pausas så att mikrofonen och
    /// ljudsessionen släpps. Läget står kvar påslaget, och
    /// `resumeAfterRecognition` startar analysen igen när igenkänningen är
    /// klar. Utan den här pausen håller motorn ingången, och
    /// `SHManagedSession` får inget ljud att känna igen.
    func pauseForRecognition() {
        recognizing = true
        guard token != nil else { return }
        // Igenkänningen tar ljudsessionen själv, som förut.
        stopAnalysis()
    }

    /// Anropas när en igenkänning är klar, så att läget lyssnar igen.
    func resumeAfterRecognition() {
        recognizing = false
        resumeIfFree()
    }

    /// Appen har börjat spela musik själv. Mikrofonen och ljudanalysen
    /// släpps, men ljudsessionen rörs inte: musiken ska inte tystna.
    /// Reglaget står kvar påslaget.
    func pauseForPlayback() {
        standingBy = true
        guard token != nil else { return }
        stopAnalysis(releaseSession: false)
    }

    /// Musiken är pausad eller slut: läget lyssnar igen om reglaget står på
    /// och ingen igenkänning håller mikrofonen.
    func resumeAfterPlayback() {
        standingBy = false
        resumeIfFree()
    }

    /// Startar analysen igen, men bara när mikrofonen är fri.
    private func resumeIfFree() {
        guard isOn, token == nil, !recognizing, !standingBy else { return }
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
                // Utan format lyssnar ingenting. Läget slås av, annars står
                // reglaget kvar på och säger att appen lyssnar fast den inte
                // gör det.
                isOn = false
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

    private func stopAnalysis(releaseSession: Bool = true) {
        box.clear()
        if let token {
            MusicAudioEngine.shared.detach(token, releaseSession: releaseSession)
            self.token = nil
        }
        soundRequest = nil
        confidence = 0
    }

    /// Väger in ett avsnitt och startar en igenkänning när spärren släpper
    /// igenom. Tröskeln och väntetiden ligger kvar i `ListeningGate`:
    /// `consider` räknar frågan som ställd, så nästa start kan komma först
    /// efter väntetiden.
    private func handle(confidence value: Double, at now: TimeInterval) {
        guard isOn else { return }
        confidence = value
        if gate.consider(confidence: value, at: now) {
            // Igenkänningen pausar analysen själv, genom `onStart` i
            // ShazamRecognizer, så mikrofonen är fri när den börjar.
            onMusicHeard?()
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
