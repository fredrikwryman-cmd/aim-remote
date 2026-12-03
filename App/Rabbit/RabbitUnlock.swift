import Foundation

/// Tryckräknaren bakom kaninskärmen. Ren räkning: ingen vy, ingen egen klocka
/// och inget beroende på UIKit, så att den går att prova för sig.
struct RabbitUnlockCounter {
    /// Så många tryck krävs för att låsa upp.
    static let required = 3
    /// Serien måste rymmas inom så här många sekunder, räknat från det första
    /// trycket. Tar den längre tid börjar räkningen om, och trycket som kom
    /// för sent blir i stället det första i en ny serie.
    static let window: Double = 1.5

    private var first: Double?
    private var count = 0

    /// Registrerar ett tryck. Sant när just det här trycket var det som låste
    /// upp; räkningen nollställs då.
    mutating func register(at now: Double) -> Bool {
        if let first, now - first <= RabbitUnlockCounter.window {
            count += 1
        } else {
            first = now
            count = 1
        }
        guard count >= RabbitUnlockCounter.required else { return false }
        reset()
        return true
    }

    /// Nollställer serien.
    mutating func reset() {
        first = nil
        count = 0
    }
}

/// Om kaninskärmen ska visas över huvud taget i den här körningen.
enum RabbitLock {
    /// UI-testerna startar appen med `-tr.remote.onboarded`. Med det
    /// argumentet hoppas kaninskärmen över, precis som startskärmen gör i dag.
    /// Samma avläsning som CastAppDelegate redan gör av samma argument.
    static func isSuppressed(
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Bool {
        arguments.contains("-tr.remote.onboarded")
    }
}
