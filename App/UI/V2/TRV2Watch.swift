// Det stabila målet kompilerar varken Cast eller Player, så den här filen
// ligger bakom CAST_TESTVIEW: LocalPlayer, CastHandoff, WebBrowser och
// CastService finns inte där. Läcker en enda sådan referens in i det
// stabila målet faller bygget.
#if CAST_TESTVIEW
import SwiftUI

// Titta ur designsidan "TR Remote V2 Titta".
//
// "Titta samlar webbläsare, spelare, Cast och session i ett flöde: hitta
// video, spela, flytta."
//
// Startskärmen är adressfält, senaste sidor och läget just nu. Inga utvalda
// tjänster och inga påhittade miniatyrer, enligt facit.

/// Senaste sidor. Sparas bara på telefonen och rensas under Inställningar.
@MainActor
final class TRV2WatchHistory: ObservableObject {
    struct Page: Identifiable, Codable, Equatable {
        var id: String { url }
        let url: String
        let title: String
        let date: Date
    }

    static let shared = TRV2WatchHistory()
    private static let key = "tr.watch.history.v1"
    private static let limit = 12

    @Published private(set) var pages: [Page] = []

    init() { load() }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let decoded = try? JSONDecoder().decode([Page].self, from: data)
        else { return }
        pages = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(pages) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    /// Samma adress flyttas upp i stället för att läggas till igen.
    func record(url: String, title: String) {
        let trimmed = url.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != "about:blank" else { return }
        pages.removeAll { $0.url == trimmed }
        pages.insert(Page(url: trimmed,
                          title: title.isEmpty ? trimmed : title,
                          date: Date()),
                     at: 0)
        if pages.count > Self.limit { pages.removeLast(pages.count - Self.limit) }
        save()
    }

    func clear() {
        pages = []
        UserDefaults.standard.removeObject(forKey: Self.key)
    }

    /// "Senast öppnad i går", "Senast öppnad 12 nov".
    static func when(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            return "Senast öppnad \(f.string(from: date))"
        }
        if calendar.isDateInYesterday(date) { return "Senast öppnad i går" }
        let days = calendar.dateComponents([.day], from: date, to: Date()).day ?? 0
        if days < 7 {
            let f = DateFormatter()
            f.locale = Locale(identifier: "sv_SE")
            f.dateFormat = "EEEE"
            return "Senast öppnad i \(f.string(from: date))"
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "sv_SE")
        f.dateFormat = "d MMM"
        return "Senast öppnad \(f.string(from: date))"
    }
}

/// Startskärmen i Titta.
struct TRV2WatchScreen: View {
    @ObservedObject var connection: TVConnection
    @ObservedObject var player: LocalPlayer
    @ObservedObject var handoff: CastHandoff
    @ObservedObject var browser: WebBrowser
    @ObservedObject var cast: CastService
    @ObservedObject var history = TRV2WatchHistory.shared

    /// Öppnar webbläsaren, eventuellt på en adress.
    var open: (String?) -> Void
    var openPlayer: () -> Void

    @State private var address = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TRV2Header(title: TRV2Tab.watch.screenTitle)

                addressField

                if !history.pages.isEmpty {
                    recent
                }

                sessionCard

                if history.pages.isEmpty {
                    TRV2Rabbit(width: 140, tilts: false)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }

                Text("Historiken sparas bara på telefonen. Rensas under "
                    + "Inställningar.")
                    .font(TRV2.Font.caption)
                    .foregroundStyle(TRV2.Color.textTertiary)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, TRV2.Space.margin)
            .padding(.bottom, 20)
        }
    }

    // MARK: - Adressfält

    private var addressField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundStyle(TRV2.Color.textTertiary)
            TextField("Sök eller skriv adress", text: $address)
                .font(TRV2.Font.row)
                .foregroundStyle(TRV2.Color.text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.webSearch)
                .submitLabel(.go)
                .onSubmit {
                    let value = address.trimmingCharacters(in: .whitespaces)
                    guard !value.isEmpty else { return }
                    address = ""
                    open(value)
                }
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
        .background(TRV2.Color.field,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(TRV2.Color.cardBorder, lineWidth: 1)
        }
    }

    // MARK: - Senaste sidor

    private var recent: some View {
        TRListGroup(label: "Senaste sidor") {
            ForEach(history.pages) { page in
                TRRow(symbol: "globe",
                      label: page.title,
                      value: nil) {
                    open(page.url)
                }
            }
        }
    }

    // MARK: - Läget just nu

    @ViewBuilder
    private var sessionCard: some View {
        if let active = handoff.active, let media = active.media {
            TRBanner(status: .ok,
                     title: media.title,
                     text: active.location == .receiver
                        ? "Spelar på \(tvName) över Cast."
                        : "Spelar på den här telefonen.",
                     primary: ("Öppna spelaren", openPlayer),
                     secondary: active.location == .receiver
                        ? ("Ta tillbaka", { handoff.handOffToPhone() })
                        : ("Flytta till TV:n", { handoff.handOffToReceiver() }))
        } else if let obstacle = handoff.obstacleToReceiver {
            TRBanner(status: .waiting,
                     title: "Går inte att flytta nu",
                     text: obstacle)
        } else {
            TRBanner(status: .off,
                     title: "Ingen aktiv session",
                     text: "Öppna en sida med video. När Remote hittar en "
                         + "spelare kan du öppna den här eller skicka den "
                         + "till TV:n.",
                     primary: player.media != nil
                        ? ("Öppna spelaren", openPlayer) : nil,
                     secondary: ("Öppna webbläsaren", { open(nil) }))
        }
    }

    private var tvName: String {
        connection.tvName.isEmpty ? "TV:n" : connection.tvName
    }
}
#endif
