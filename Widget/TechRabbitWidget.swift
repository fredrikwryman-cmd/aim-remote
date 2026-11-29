import WidgetKit
import SwiftUI
import AppIntents
import AiMCore

// Widgeten ur SPEC §4, sidan "TR Remote V2 Widget".
//
//  Small:  rubrikrad (symbol 20, namn, status) och 2 x 2 knappar:
//          Volym ned, Volym upp, Ljud av, Spela (grön).
//  Medium: rubrikrad med Öppna, och en rad: Volym ned, Bakåt,
//          Spela (64 bred, grön), Framåt, Volym upp.
//
// Status är senast kända med klockslag, aldrig live. Tillstånden är ansluten,
// skickar, nådde inte TV:n och ingen TV.
//
// Widgeten skapar aldrig en egen identitet. Den läser den som appen redan har
// i nyckelringen, via IdentityStore.loadExisting(). Att widgeten förr kallade
// loadOrCreate() och tillverkade en ny nyckel TV:n inte kände igen var skälet
// till att knapparna inte gjorde någonting.

// MARK: - App Intents (iOS 17): skickar kommandot utan att öppna appen.

@available(iOS 17.0, *)
struct SendKeyIntent: AppIntent {
    static var title: LocalizedStringResource = "Skicka till TV:n"
    static var description = IntentDescription("Skickar ett kommando till den TV som är vald i Tech Rabbit Remote.")
    /// Kommandot ska köras i bakgrunden, inte öppna appen.
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Tangent")
    var key: WidgetKeyChoice

    init() {}
    init(key: WidgetKeyChoice) { self.key = key }

    func perform() async throws -> some IntentResult {
        // Läget "skickar" i facit: ringen på tangenten som trycktes, övriga
        // dämpade. Det kräver att väntan skrivs ned FÖRE sändningen.
        WidgetState.pending = key.rawValue
        WidgetCenter.shared.reloadAllTimelines()
        do {
            try await WidgetTVCommand.send(key.tvKey)
            WidgetState.record(nil)
        } catch let failure as WidgetTVCommand.Failure {
            WidgetState.record(failure.widgetText)
        } catch {
            WidgetState.record("Gick inte fram")
        }
        WidgetState.pending = nil
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

@available(iOS 17.0, *)
enum WidgetKeyChoice: String, AppEnum {
    case volumeDown, volumeUp, mute, play, rewind, fastForward

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Tangent")
    static var caseDisplayRepresentations: [WidgetKeyChoice: DisplayRepresentation] = [
        .volumeDown: "Volym ned",
        .volumeUp: "Volym upp",
        .mute: "Ljud av",
        .play: "Spela",
        .rewind: "Spola bakåt",
        .fastForward: "Spola framåt"
    ]

    var tvKey: TVKey {
        switch self {
        case .volumeDown: return .volumeDown
        case .volumeUp: return .volumeUp
        case .mute: return .mute
        case .play: return .play
        case .rewind: return .rewind
        case .fastForward: return .fastForward
        }
    }
}

enum WidgetState {
    /// Sattes senaste kommandot inte fram? Läses av vyn.
    static var lastFailed: Bool {
        get { Shared.defaults.bool(forKey: "widget.lastFailed") }
        set { Shared.defaults.set(newValue, forKey: "widget.lastFailed") }
    }

    /// Varför det inte gick, i korthet. Nil när det gick fram.
    ///
    /// Förr fanns bara en boolesk flagga, så widgeten kunde säga "Inte
    /// ansluten" men aldrig vilket av skälen det var. Utan det går
    /// nekad nätverksåtkomst inte att skilja från en identitet som inte
    /// syns, och felsökningen står still.
    static var lastReason: String? {
        get { Shared.defaults.string(forKey: "widget.lastReason") }
        set { Shared.defaults.set(newValue, forKey: "widget.lastReason") }
    }

    /// När det senaste försöket gjordes. Visar att knappen faktiskt körde
    /// något, vilket en tyst widget inte gör.
    static var lastAttempt: Date? {
        get { Shared.defaults.object(forKey: "widget.lastAttempt") as? Date }
        set { Shared.defaults.set(newValue, forKey: "widget.lastAttempt") }
    }

    /// Vilken tangent som väntar på svar just nu, som råvärde. Nil när inget
    /// är på väg.
    static var pending: String? {
        get { Shared.defaults.string(forKey: "widget.pending") }
        set { Shared.defaults.set(newValue, forKey: "widget.pending") }
    }

    static func record(_ reason: String?) {
        lastReason = reason
        lastFailed = reason != nil
        lastAttempt = Date()
    }
}

// MARK: - Tidslinje

struct RemoteEntry: TimelineEntry {
    let date: Date
    let tvName: String?
    let failed: Bool
    /// Varför det inte gick. Nil när allt gick fram.
    let reason: String?
    /// När senaste knapptrycket kördes.
    let attempt: Date?
    /// Tangenten som väntar på svar, som råvärde.
    let pending: String?
}

struct RemoteProvider: TimelineProvider {
    func placeholder(in context: Context) -> RemoteEntry {
        RemoteEntry(date: Date(), tvName: "TCL 43P635", failed: false,
                    reason: nil, attempt: nil, pending: nil)
    }
    func getSnapshot(in context: Context, completion: @escaping (RemoteEntry) -> Void) {
        completion(current())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<RemoteEntry>) -> Void) {
        completion(Timeline(entries: [current()], policy: .never))
    }
    private func current() -> RemoteEntry {
        RemoteEntry(date: Date(),
                    tvName: Shared.activeTVName,
                    failed: WidgetState.lastFailed,
                    reason: WidgetState.lastReason,
                    attempt: WidgetState.lastAttempt,
                    pending: WidgetState.pending)
    }
}

// MARK: - Tokens

/// Samma värden som `1-spec/tokens.json`. Widgeten är ett eget mål och kan
/// inte läsa appens TRV2-tokens, så de står här.
private enum WK {
    static let text = Color(red: 0.949, green: 0.961, blue: 0.969)        // #F2F5F7
    static let muted = Color(red: 0.604, green: 0.647, blue: 0.682)       // #9AA5AE
    static let accent = Color(red: 0.110, green: 0.941, blue: 0.220)      // #1CF038
    static let okTop = Color(red: 0.275, green: 0.945, blue: 0.376)       // #46F160
    static let okBottom = Color(red: 0.090, green: 0.702, blue: 0.184)    // #17B32F
    static let keyTop = Color(red: 0.208, green: 0.255, blue: 0.290)      // #35414A
    static let keyBottom = Color(red: 0.106, green: 0.137, blue: 0.157)   // #1B2328
    static let warning = Color(red: 0.925, green: 0.494, blue: 0.0)       // #EC7E00
    static let error = Color(red: 0.886, green: 0.231, blue: 0.290)       // #E23B4A
    static let bgTop = Color(red: 0.043, green: 0.086, blue: 0.110)       // #0B161C
    static let bgBottom = Color(red: 0.020, green: 0.039, blue: 0.059)    // #050A0F
    static let line = Color.white.opacity(0.07)
}

/// Tangenterna widgeten visar. Egen typ, så vyn går att bygga även för
/// iOS 16 där AppEnum saknas.
enum WidgetKey: String, CaseIterable {
    case volumeDown, volumeUp, mute, play, rewind, fastForward

    @available(iOS 17.0, *)
    var choice: WidgetKeyChoice {
        WidgetKeyChoice(rawValue: rawValue) ?? .play
    }

    var symbol: String {
        switch self {
        case .volumeDown: return "speaker.wave.1"
        case .volumeUp: return "speaker.wave.3"
        case .mute: return "speaker.slash"
        case .play: return "play.fill"
        case .rewind: return "backward.fill"
        case .fastForward: return "forward.fill"
        }
    }

    var label: String {
        switch self {
        case .volumeDown: return "Volym ned"
        case .volumeUp: return "Volym upp"
        case .mute: return "Ljud av"
        case .play: return "Spela"
        case .rewind: return "Spola bakåt"
        case .fastForward: return "Spola framåt"
        }
    }

    /// Den gröna i facit.
    var isPrimary: Bool { self == .play }
}

// MARK: - Vyn

struct RemoteWidgetView: View {
    var entry: RemoteEntry
    @Environment(\.widgetFamily) private var family

    private var small: Bool { family == .systemSmall }

    var body: some View {
        VStack(alignment: .leading, spacing: small ? 8 : 12) {
            header
            if small {
                // 2 x 2: Volym ned, Volym upp / Ljud av, Spela.
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        key(.volumeDown)
                        key(.volumeUp)
                    }
                    HStack(spacing: 6) {
                        key(.mute)
                        key(.play)
                    }
                }
            } else {
                HStack(spacing: 6) {
                    key(.volumeDown)
                    key(.rewind)
                    key(.play, width: 64)
                    key(.fastForward)
                    key(.volumeUp)
                }
            }
        }
        .padding(small ? 12 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Ett tryck utanför knapparna öppnar appen. Facit: läget "nådde inte
        // TV:n" ska gå att trycka på för att komma vidare i appen.
        .widgetURL(URL(string: "techrabbit://remote"))
    }

    // MARK: Rubrikrad

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "appletvremote.gen4.fill")
                .font(.system(size: 20))
                .foregroundStyle(WK.text)
                .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 1) {
                Text(entry.tvName ?? "Tv-kontroll")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(WK.text)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Circle()
                        .fill(state.color)
                        .frame(width: 6, height: 6)
                    Text(state.text)
                        .font(.system(size: 11))
                        .foregroundStyle(WK.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }

            Spacer(minLength: 0)

            if !small {
                Text("Öppna")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(WK.accent)
            }
        }
    }

    /// Tillstånden i facit. Statusen är senast kända med klockslag, aldrig
    /// live: widgeten har ingen anslutning till TV:n mellan tryckningarna.
    private enum Status {
        case noTV, sending, failed(String), connected(Date?)

        var color: Color {
            switch self {
            case .noTV: return WK.muted
            case .sending: return WK.warning
            case .failed: return WK.error
            case .connected: return WK.accent
            }
        }

        var text: String {
            switch self {
            case .noTV: return "Ingen TV vald"
            case .sending: return "Skickar…"
            case .failed(let why): return why
            case .connected(let when):
                guard let when else { return "Klar" }
                let f = DateFormatter()
                f.dateFormat = "HH:mm"
                return "Skickat \(f.string(from: when))"
            }
        }
    }

    private var state: Status {
        if entry.tvName == nil { return .noTV }
        if entry.pending != nil { return .sending }
        if let reason = entry.reason { return .failed(reason) }
        return .connected(entry.attempt)
    }

    private var sending: Bool { entry.pending != nil }

    // MARK: Tangenter

    @ViewBuilder
    private func key(_ which: WidgetKey, width: CGFloat? = nil) -> some View {
        if #available(iOS 17.0, *) {
            Button(intent: SendKeyIntent(key: which.choice)) {
                face(which, width: width)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(which.label)
        } else {
            // iOS 16 har inga interaktiva widgetar. Tangenterna visas men
            // hela widgeten öppnar appen i stället.
            face(which, width: width)
        }
    }

    private func face(_ which: WidgetKey, width: CGFloat?) -> some View {
        let waiting = entry.pending == which.rawValue
        return ZStack {
            if waiting {
                // Ringen på den tangent som trycktes.
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(which.isPrimary ? .black : WK.text)
            } else {
                Image(systemName: which.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(which.isPrimary
                                     ? Color.black.opacity(0.88) : WK.text)
            }
        }
        .frame(maxWidth: width == nil ? .infinity : nil)
        .frame(width: width, height: small ? 38 : 40)
        .background(
            LinearGradient(colors: which.isPrimary
                           ? [WK.okTop, WK.okBottom] : [WK.keyTop, WK.keyBottom],
                           startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: (small ? 38 : 40) / 2, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: (small ? 38 : 40) / 2, style: .continuous)
                .stroke(WK.line, lineWidth: 1)
        )
        // Skickar: övriga tangenter dämpas, enligt facit.
        .opacity(sending && !waiting ? 0.4 : 1)
    }
}

struct TechRabbitWidget: Widget {
    let kind = "TechRabbitRemoteWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: RemoteProvider()) { entry in
            if #available(iOS 17.0, *) {
                RemoteWidgetView(entry: entry)
                    .containerBackground(for: .widget) {
                        LinearGradient(colors: [WK.bgTop, WK.bgBottom],
                                       startPoint: .top, endPoint: .bottom)
                    }
            } else {
                RemoteWidgetView(entry: entry)
            }
        }
        .configurationDisplayName("Tv-kontroll")
        .description("Styr TV:n direkt från hemskärmen.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct TechRabbitWidgetBundle: WidgetBundle {
    var body: some Widget {
        TechRabbitWidget()
    }
}
