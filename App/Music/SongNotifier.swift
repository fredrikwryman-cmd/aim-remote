import Foundation
import UserNotifications

/// Var en träff ska visas. Fredriks beslut i direktiv 65: syns appen visas
/// omslagskortet som förut, och ingen notis. Är appen i bakgrunden eller
/// skärmen låst kommer träffen fram som en notis i stället.
///
/// Regeln ligger här som ren data, utan notiscentral och utan huvudtråd, så
/// att den går att prova.
enum MatchPresentation: Equatable {
    /// Omslagskortet som växer ur AI-knappen.
    case coverCard
    /// En lokal notis.
    case notification

    static func forMatch(inForeground: Bool) -> MatchPresentation {
        inForeground ? .coverCard : .notification
    }
}

/// Innehållet i notisen om en hittad låt, som ren data.
///
/// Fredriks beslut i direktiv 65: notisen bär bara låtens titel och artist,
/// ingen annan text. Rubriken är titeln, raden under är artisten. Låtens
/// identitet följer med i `userInfo`, så att ett tryck kan öppna Låt hittad
/// för just den låten.
///
/// Identiteten, inte `id`, är det som följer med. En låt som känns igen en
/// andra gång slås ihop med den gamla raden i historiken och behåller då
/// DESS `id`, så id:t i träffen finns inte alltid i listan efteråt.
/// `identity` är samma sträng i båda fallen.
struct SongNotification: Equatable {

    /// Nyckeln identiteten ligger under i notisens `userInfo`.
    static let identityKey = "tr.song.identity"

    /// Notisens rubrik: låtens titel.
    let title: String
    /// Notisens text: artisten, och ingenting annat.
    let body: String
    /// Låtens identitet, för att hitta tillbaka till den vid ett tryck.
    let identity: String
    /// Omslaget, när träffen har ett. Bilden är frivillig: titeln och
    /// artisten är det som måste fram.
    let artworkURL: URL?

    init(song: RecognizedSong) {
        title = song.title
        body = song.artist
        identity = song.identity
        artworkURL = song.artworkURL
    }

    /// Det som läggs i notisen utöver texten. Exakt en nyckel, så att inget
    /// annat om låten följer med ut ur appen.
    var userInfo: [String: String] { [Self.identityKey: identity] }

    /// Identiteten ur en notis appen fått ett tryck på, eller nil när
    /// notisen inte är vår.
    static func identity(from userInfo: [AnyHashable: Any]) -> String? {
        guard let value = userInfo[identityKey] as? String, !value.isEmpty else { return nil }
        return value
    }
}

/// Notiserna om hittade låtar, bakom en egen dörr.
///
/// Klassen rör ingenting annat i appen. Går notiser inte att visa — nekat
/// tillstånd, ett fel i notiscentralen — fortsätter lyssningen ändå, utan
/// notis. Det är Fredriks beslut i direktiv 65.
@MainActor
final class SongNotifier: NSObject, ObservableObject {

    /// En enda, eftersom delegaten måste kopplas på innan appen är klar med
    /// starten. Se `install()`.
    static let shared = SongNotifier()

    /// Identiteten på låten användaren tryckte på i en notis. Den som tar
    /// hand om trycket nollställer den.
    @Published var tapped: String?

    /// Kopplar på delegaten.
    ///
    /// Apple kräver att delegaten är satt innan appen är klar med starten,
    /// annars kan ett tryck på notisen som väckte appen tappas. Därför
    /// anropas den ur `AiMRemoteApp.init()` och inte ur en vy.
    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    /// Ställer iPhones egen fråga om notiser, men bara om den inte är
    /// ställd ännu.
    ///
    /// Anropas när Lyssningsläge slås på, inte vid appstart, och först efter
    /// att frågan om mikrofonen är besvarad. Svaret används inte: nekas
    /// notiser lyssnar appen vidare utan dem.
    func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// Visar en notis om en hittad låt. Gör ingenting utan tillstånd.
    func show(_ song: RecognizedSong) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            break
        default:
            return
        }

        let note = SongNotification(song: song)
        let content = UNMutableNotificationContent()
        content.title = note.title
        content.body = note.body
        content.sound = .default
        content.userInfo = note.userInfo as [AnyHashable: Any]
        if let cover = await Self.cover(note.artworkURL) {
            content.attachments = [cover]
        }
        // Utan trigger visas notisen med en gång.
        let request = UNNotificationRequest(identifier: UUID().uuidString,
                                            content: content,
                                            trigger: nil)
        try? await center.add(request)
    }

    /// Omslaget som bild i notisen.
    ///
    /// Misslyckas något — inget nät, ett svar som inte är en bild, en fil
    /// som inte går att skriva — visas notisen utan bild. Titeln och
    /// artisten är det som måste fram.
    private static func cover(_ url: URL?) async -> UNNotificationAttachment? {
        guard let url else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard !data.isEmpty else { return nil }
            if let http = response as? HTTPURLResponse, http.statusCode != 200 { return nil }
            let folder = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("tr-notisomslag", isDirectory: true)
            try FileManager.default.createDirectory(at: folder,
                                                    withIntermediateDirectories: true)
            // Filändelsen säger systemet vad bilden är. Stämmer den inte
            // kastar `UNNotificationAttachment`, och då blir det ingen bild.
            let file = folder.appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(url.pathExtension.isEmpty ? "jpg" : url.pathExtension)
            try data.write(to: file)
            // Systemet flyttar filen till sitt eget förråd.
            return try UNNotificationAttachment(identifier: UUID().uuidString, url: file)
        } catch {
            return nil
        }
    }
}

// Notiscentralen svarar på en egen kö, så bara identiteten följer med till
// huvudtråden.
extension SongNotifier: UNUserNotificationCenterDelegate {

    /// Appen syns: notisen visas inte. Träffen blir ett omslagskort i
    /// stället, som förut. Appen schemalägger ingen notis i förgrunden, så
    /// det här är ett andra lås om en ändå skulle komma fram.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([])
    }

    /// Ett tryck på notisen. Identiteten läggs fram; `MusicCenter` plockar
    /// upp den och öppnar Låt hittad för låten.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let identity = SongNotification.identity(
            from: response.notification.request.content.userInfo)
        Task { @MainActor [weak self] in
            guard let identity else { return }
            self?.tapped = identity
        }
        completionHandler()
    }
}
