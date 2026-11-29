import WidgetKit
import SwiftUI
import AppIntents
import AiMCore

// MARK: - App Intents (iOS 17): skickar kommandot utan att öppna appen.

@available(iOS 17.0, *)
struct SendKeyIntent: AppIntent {
    static var title: LocalizedStringResource = "Skicka till TV:n"
    static var description = IntentDescription("Skickar ett mediakommando till den TV som är vald i Tech Rabbit Remote.")
    /// Kommandot ska köras i bakgrunden, inte öppna appen.
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Tangent")
    var key: WidgetKeyChoice

    init() {}
    init(key: WidgetKeyChoice) { self.key = key }

    func perform() async throws -> some IntentResult {
        do {
            try await WidgetTVCommand.send(key.tvKey)
            WidgetState.record(nil)
        } catch let failure as WidgetTVCommand.Failure {
            WidgetState.record(failure.widgetText)
        } catch {
            WidgetState.record("Gick inte fram")
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

@available(iOS 17.0, *)
enum WidgetKeyChoice: String, AppEnum {
    case rewind, play, fastForward

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Tangent")
    static var caseDisplayRepresentations: [WidgetKeyChoice: DisplayRepresentation] = [
        .rewind: "Spola bakåt",
        .play: "Spela",
        .fastForward: "Spola framåt"
    ]

    var tvKey: TVKey {
        switch self {
        case .rewind: return .rewind
        case .play: return .play
        case .fastForward: return .fastForward
        }
    }
    var symbol: String {
        switch self {
        case .rewind: return "backward"
        case .play: return "play"
        case .fastForward: return "forward"
        }
    }
    var label: String {
        switch self {
        case .rewind: return "Spola bakåt"
        case .play: return "Spela"
        case .fastForward: return "Spola framåt"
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
    /// Varfor det inte gick. Nil nar allt gick fram.
    let reason: String?
    /// Nar senaste knapptrycket kordes.
    let attempt: Date?
}

struct RemoteProvider: TimelineProvider {
    func placeholder(in context: Context) -> RemoteEntry {
        RemoteEntry(date: Date(), tvName: "TCL 43P635", failed: false,
                    reason: nil, attempt: nil)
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
                    attempt: WidgetState.lastAttempt)
    }
}

// MARK: - Vy enligt F2 med dark-tokens

struct RemoteWidgetView: View {
    var entry: RemoteEntry
    @Environment(\.widgetFamily) private var family

    // Facit sid 5, mörka tokens.
    private let text = Color(red: 0.949, green: 0.961, blue: 0.969)        // #F2F5F7
    private let muted = Color(red: 0.604, green: 0.647, blue: 0.682)       // #9AA5AE
    private let green = Color(red: 0.169, green: 0.890, blue: 0.435)       // #2BE36F
    private let keyTop = Color(red: 0.169, green: 0.208, blue: 0.235)      // #2B353C
    private let keyBottom = Color(red: 0.090, green: 0.122, blue: 0.145)   // #171F25
    private let line = Color.white.opacity(0.07)

    var body: some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 10 : 14) {
            HStack(spacing: 10) {
                Image(systemName: "appletvremote.gen4.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.black)
                    .frame(width: 40, height: 40)
                    .background(green, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Tv-kontroll")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(text)
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(entry.failed || entry.tvName == nil ? green.opacity(0.9) : muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                keyButton(.rewind)
                keyButton(.play)
                keyButton(.fastForward)
            }
            if family != .systemSmall { Spacer(minLength: 0) }
        }
        .padding(family == .systemSmall ? 12 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Ett tryck utanför knapparna öppnar appen.
        .widgetURL(URL(string: "techrabbit://remote"))
    }

    private var subtitle: String {
        if entry.tvName == nil { return "Ingen TV vald" }
        // Skalet i klartext i stallet for ett allmant "Inte ansluten".
        // Utan det gick det inte att se VARFOR en knapp inte gjorde nagot.
        if let reason = entry.reason { return reason }
        return entry.tvName ?? ""
    }

    @ViewBuilder
    private func keyButton(_ choice: WidgetKeyChoiceShim) -> some View {
        if #available(iOS 17.0, *) {
            Button(intent: SendKeyIntent(key: choice.real)) {
                label(choice)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(choice.label)
        } else {
            label(choice)
        }
    }

    private func label(_ choice: WidgetKeyChoiceShim) -> some View {
        Image(systemName: choice.symbol)
            .font(.system(size: 16))
            .foregroundStyle(text)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background(
                LinearGradient(colors: [keyTop, keyBottom], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: 19, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 19, style: .continuous).stroke(line, lineWidth: 1)
            )
    }
}

/// Liten omväg så att vyn kan byggas även för iOS 16, där AppEnum saknas.
enum WidgetKeyChoiceShim: CaseIterable {
    case rewind, play, fastForward

    @available(iOS 17.0, *)
    var real: WidgetKeyChoice {
        switch self {
        case .rewind: return .rewind
        case .play: return .play
        case .fastForward: return .fastForward
        }
    }
    var symbol: String {
        switch self {
        case .rewind: return "backward"
        case .play: return "play"
        case .fastForward: return "forward"
        }
    }
    var label: String {
        switch self {
        case .rewind: return "Spola bakåt"
        case .play: return "Spela"
        case .fastForward: return "Spola framåt"
        }
    }
}

struct TechRabbitWidget: Widget {
    let kind = "TechRabbitRemoteWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: RemoteProvider()) { entry in
            if #available(iOS 17.0, *) {
                RemoteWidgetView(entry: entry)
                    .containerBackground(for: .widget) {
                        LinearGradient(
                            colors: [Color(red: 0.078, green: 0.110, blue: 0.129),
                                     Color(red: 0.027, green: 0.063, blue: 0.082)],
                            startPoint: .top, endPoint: .bottom
                        )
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
