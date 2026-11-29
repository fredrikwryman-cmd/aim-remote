#if CAST_TESTVIEW
import AudioToolbox
import Foundation
import UIKit
import UserNotifications

/// Sköter bakgrundsmomentet: signalerar när det börjar, tar tid från den
/// faktiska bakgrundsövergången, och påminner med en lokal notis när det är
/// dags att komma tillbaka.
///
/// Direktiv 03G: i den fysiska körningen registrerades övergången aldrig,
/// och produktägaren hade ingen aning om när han skulle återvända. Tiden mäts
/// nu av appen och påminnelsen kommer från iOS.
@MainActor
final class CastBackgroundCoach {

    /// Hur länge produktägaren ska vara borta, och det intervall som
    /// godtas. Direktivet anger 20 sekunder och 15–35 som accepterat.
    static let away: Double = 20
    static let minimumAway: Double = 15
    static let maximumAway: Double = 35

    static let notificationID = "tr.cast.returnNow"

    enum Authorization: String {
        case notAsked
        case granted
        case denied
        case failed

        var label: String {
            switch self {
            case .notAsked: return "inte efterfrågad"
            case .granted: return "tillåten"
            case .denied: return "nekad"
            case .failed: return "kunde inte efterfrågas"
            }
        }
    }

    private(set) var authorization: Authorization = .notAsked
    /// Sant när en påminnelse faktiskt lades på kö.
    private(set) var notificationScheduled = false
    private(set) var leftAt: Date?
    private(set) var returnedAt: Date?

    private let now: () -> Date
    private let center: UNUserNotificationCenter?
    private let onChange: () -> Void

    /// `center` är nil i enhetstester: notiscentralen hör till en riktig app.
    init(now: @escaping () -> Date = Date.init,
         center: UNUserNotificationCenter? = .current(),
         onChange: @escaping () -> Void = {}) {
        self.now = now
        self.center = center
        self.onChange = onChange
    }

    /// Hur länge appen var i bakgrunden, när båda ändpunkterna är kända.
    var elapsed: Double? {
        guard let leftAt, let returnedAt else { return nil }
        return returnedAt.timeIntervalSince(leftAt)
    }

    /// Sant när tiden ligger inom det accepterade intervallet.
    var elapsedAccepted: Bool {
        guard let elapsed else { return false }
        return elapsed >= Self.minimumAway && elapsed <= Self.maximumAway
    }

    var elapsedDescription: String {
        guard let elapsed else { return "ingen bakgrundsövergång uppmätt" }
        return String(format: "%.1f s borta (godtas %.0f–%.0f s)",
                      elapsed, Self.minimumAway, Self.maximumAway)
    }

    var authorizationNote: String {
        switch authorization {
        case .granted:
            return notificationScheduled
                ? "Påminnelse lagd: ÅTERVÄND NU efter \(Int(Self.away)) s."
                : "Notiser tillåtna, men ingen påminnelse lades."
        case .denied:
            return "Notiser är nekade. Appen kan inte påminna dig, så håll "
                + "koll på klockan: ungefär \(Int(Self.away)) sekunder."
        case .failed:
            return "Notisbehörigheten gick inte att efterfråga. Håll koll på "
                + "klockan i stället: ungefär \(Int(Self.away)) sekunder."
        case .notAsked:
            return "Notisbehörigheten är inte efterfrågad än."
        }
    }

    // MARK: - Förberedelse

    func reset() {
        leftAt = nil
        returnedAt = nil
        notificationScheduled = false
        cancelPending()
    }

    /// Frågar om lov att skicka påminnelsen. Nekas den fungerar momentet
    /// ändå: ljudet och haptiken finns kvar, och instruktionen säger att
    /// tiden måste hållas för hand.
    func requestAuthorization() {
        guard let center else { return }
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if error != nil {
                    self.authorization = .failed
                } else {
                    self.authorization = granted ? .granted : .denied
                }
                self.onChange()
            }
        }
    }

    // MARK: - Signaler

    /// När instruktionen visas. Ljud och haptik, så att momentet inte går att
    /// missa — det var precis vad som hände förra gången.
    func signalStart() {
        AudioServicesPlaySystemSound(1007)
        TRHaptics.play(.warning)
    }

    /// När hela körningen är klar.
    func signalFinish(failed: Bool) {
        AudioServicesPlaySystemSound(failed ? 1073 : 1025)
        TRHaptics.play(failed ? .error : .success)
    }

    // MARK: - Livscykel

    /// Appen gick i bakgrunden. Här, och bara här, startar tidtagningen.
    func didEnterBackground() {
        guard leftAt == nil else { return }
        leftAt = now()
        returnedAt = nil
        scheduleReturnReminder()
        onChange()
    }

    /// Appen kom fram igen.
    func willEnterForeground() {
        guard leftAt != nil, returnedAt == nil else { return }
        returnedAt = now()
        cancelPending()
        TRHaptics.play(.success)
        onChange()
    }

    private func scheduleReturnReminder() {
        guard let center, authorization == .granted else { return }
        let content = UNMutableNotificationContent()
        content.title = "ÅTERVÄND NU"
        content.body = "Gå tillbaka till TechRabbit Remote V2. Bakgrundstestet läser av resultatet."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Self.away, repeats: false)
        let request = UNNotificationRequest(identifier: Self.notificationID,
                                            content: content,
                                            trigger: trigger)
        center.add(request) { [weak self] error in
            DispatchQueue.main.async {
                self?.notificationScheduled = (error == nil)
                self?.onChange()
            }
        }
    }

    private func cancelPending() {
        center?.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        center?.removeDeliveredNotifications(withIdentifiers: [Self.notificationID])
    }
}
#endif
