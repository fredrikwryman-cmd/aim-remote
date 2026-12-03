import Foundation
import CoreMotion

/// En enda CMMotionManager för hela appen.
///
/// Apple skriver uttryckligen att en app ska skapa EN instans av
/// CMMotionManager, och att flera instanser påverkar takten som data
/// levereras i. Fram till direktiv 39 fanns två: kaninen på låsskärmen och
/// glansbandet. Direktiv 39 lade kaniner i fjärrens huvud och i
/// Inställningar, och fjärrens kanin lever så länge fjärrfliken är vald,
/// alltså även bakom låsskärmen. Då kördes tre till fyra instanser samtidigt.
///
/// Räknaren gör att den som startar sist inte startar om, och att den som
/// slutar sist är den som stänger av sensorn. Varje start ska ha exakt ett
/// stop.
@available(iOS 16.0, *)
@MainActor
final class TRDeviceMotion {
    static let shared = TRDeviceMotion()

    private let manager = CMMotionManager()
    private var users = 0

    private init() {}

    var isAvailable: Bool { manager.isDeviceMotionAvailable }

    /// Tyngdkraften i enhetens eget system, eller nil innan första mätningen.
    var gravity: CMAcceleration? { manager.deviceMotion?.gravity }

    func start() {
        users += 1
        guard users == 1, manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 60
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical)
    }

    func stop() {
        guard users > 0 else { return }
        users -= 1
        if users == 0 { manager.stopDeviceMotionUpdates() }
    }
}
