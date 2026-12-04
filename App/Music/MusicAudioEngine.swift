import AVFoundation

/// Mikrofonen för musikfunktionen. En enda AVAudioEngine delas av
/// låtigenkänningen och lyssningsläget, eftersom två motorer inte kan ta
/// samma ingång. Motorn startar när den första lyssnaren kopplas på och
/// stängs när den sista kopplas bort: mikrofonen är aldrig på utan att
/// någon faktiskt lyssnar.
///
/// Klassen rör ingenting i fjärrkontrollen. Röstknappen till TV:n använder
/// `AudioCapture` som förut.
final class MusicAudioEngine {
    static let shared = MusicAudioEngine()

    /// En lyssnare. Anropas på ljudtråden, inte på huvudtråden: det som ska
    /// nå gränssnittet får hoppa dit själv.
    typealias Sink = (AVAudioPCMBuffer, AVAudioTime) -> Void

    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var sinks: [UUID: Sink] = [:]
    private var tapped = false
    private var tapFormat: AVAudioFormat?

    private init() {}

    /// Formatet som buffertarna levereras i. Finns bara medan motorn går.
    var format: AVAudioFormat? {
        lock.lock()
        defer { lock.unlock() }
        return tapFormat
    }

    /// Kopplar på en lyssnare och startar motorn om den står still.
    /// Returnerar en nyckel som lämnas tillbaka till `detach`.
    func attach(_ sink: @escaping Sink) throws -> UUID {
        let token = UUID()
        lock.lock()
        sinks[token] = sink
        let isFirst = sinks.count == 1
        lock.unlock()

        guard isFirst else { return token }
        do {
            try startEngine()
        } catch {
            lock.lock()
            sinks[token] = nil
            lock.unlock()
            throw error
        }
        return token
    }

    /// Kopplar bort en lyssnare. Var den den sista stängs mikrofonen.
    ///
    /// `releaseSession` säger om ljudsessionen ska stängas av på vägen.
    /// Den lämnas i fred när något annat i appen ska låta: en avstängd
    /// session tystar det som hörs just då.
    func detach(_ token: UUID, releaseSession: Bool = true) {
        lock.lock()
        sinks[token] = nil
        let isEmpty = sinks.isEmpty
        lock.unlock()
        if isEmpty { stopEngine(releaseSession: releaseSession) }
    }

    // MARK: - Motorn

    private func startEngine() throws {
        let session = AVAudioSession.sharedInstance()
        // Vanligt inspelningsläge, inte .measurement. Lyssningsläget och
        // ShazamKit ska känna igen musik som spelas i rummet, och
        // .measurement stänger av telefonens egen ljudbehandling på
        // ingången, bland annat den automatiska nivåjusteringen. Musik på
        // några meters avstånd blir då så svag att klassificeraren inte
        // känner igen den som musik. Röstknappen till TV:n använder
        // AudioCapture och är orörd: där är .measurement rätt, eftersom
        // man talar nära mikrofonen.
        try session.setCategory(.record, mode: .default)
        try session.setActive(true)

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw AppFailure.message("Mikrofonen kunde inte förberedas.")
        }

        lock.lock()
        tapFormat = format
        lock.unlock()

        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, time in
            guard let self else { return }
            self.lock.lock()
            let current = Array(self.sinks.values)
            self.lock.unlock()
            for sink in current { sink(buffer, time) }
        }
        tapped = true
        engine.prepare()
        do {
            try engine.start()
        } catch {
            stopEngine()
            throw error
        }
    }

    private func stopEngine(releaseSession: Bool = true) {
        engine.stop()
        if tapped {
            engine.inputNode.removeTap(onBus: 0)
            tapped = false
        }
        lock.lock()
        tapFormat = nil
        lock.unlock()
        if releaseSession {
            try? AVAudioSession.sharedInstance()
                .setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

/// Mikrofontillståndet, samlat på ett ställe och på svenska.
enum MicrophoneAccess {
    enum State {
        case notDetermined, granted, denied
    }

    static var state: State {
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted: return .granted
        case .denied: return .denied
        default: return .notDetermined
        }
    }

    /// Frågar om mikrofonen om frågan inte är ställd ännu.
    static func request() async -> Bool {
        switch state {
        case .granted:
            return true
        case .denied:
            return false
        case .notDetermined:
            return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    static let deniedMessage =
        "Appen får inte använda mikrofonen. Slå på den för Tech Rabbit Remote i Inställningar på iPhone."
}
