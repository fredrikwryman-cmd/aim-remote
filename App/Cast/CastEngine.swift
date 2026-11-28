import Foundation

/// Gränssnittet mot Google Cast. CastService känner bara det här protokollet,
/// så SDK:t kan bytas mot en testdubbel utan att tjänsten ändras.
///
/// Allt anropas på huvudtråden: Google Cast iOS SDK kräver det ("All SDK
/// methods must be called from the main thread").
@MainActor
protocol CastEngine: AnyObject {
    var delegate: CastEngineDelegate? { get set }

    /// Initierar Cast-kontexten. Kastar om SDK:t vägrar. Anropas en gång.
    func initializeIfNeeded() throws

    func startDiscovery()
    func stopDiscovery()

    /// Startar en session mot enheten. `false` när SDK:t inte tar emot
    /// begäran, till exempel när id:t inte längre finns bland de upptäckta.
    func connect(deviceID: String) -> Bool
    func disconnect()
    func endSession()

    func load(_ source: CastMediaSource)
    func play()
    func pause()
    func stop()
    func seek(to position: TimeInterval)
    func setVolume(_ volume: Float)

    /// Ber mottagaren om färsk status. Svaret kommer via delegaten.
    func refreshStatus()
}

/// SDK:ts svar tillbaka till CastService. Alla anrop sker på huvudtråden.
@MainActor
protocol CastEngineDelegate: AnyObject {
    func castEngine(_ engine: CastEngine, didUpdateDevices devices: [CastDevice])
    func castEngine(_ engine: CastEngine, didChangeConnection state: CastConnectionState, device: CastDevice?)
    func castEngine(_ engine: CastEngine, didUpdatePlayback playback: CastPlayback)
    func castEngine(_ engine: CastEngine, didFail failure: CastFailure)
    func castEngine(_ engine: CastEngine, didLog text: String, code: Int?)
}

/// Fel från vårt eget lager, innan eller utan SDK:t. Koden är den som hamnar
/// i loggen.
enum CastEngineError: Error, Equatable {
    case initializationFailed(code: Int, message: String)

    var failure: CastFailure {
        switch self {
        case let .initializationFailed(code, message):
            return CastFailure(code: code, message: message)
        }
    }
}

/// Om testvyn är kompilerad in. Flaggan sätts i project.yml: på i Debug, av i
/// Release, och går att slå på för ett Ad Hoc-bygge.
enum CastFeature {
    static var testViewCompiledIn: Bool {
        #if CAST_TESTVIEW
        return true
        #else
        return false
        #endif
    }
}
