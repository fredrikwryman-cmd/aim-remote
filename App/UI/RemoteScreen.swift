import SwiftUI
import UIKit
import AiMCore

// Fjärr i Touch-stil. Byggd efter
// design/fran-claude-design/tech-rabbit-remote-leverans/direktiv/01-fjarr.md
// och skarmar/fjarr-ljus.png, skarmar/fjarr-mork.png.
//
// Samma layout i ljust och mörkt tema; bara färger, skuggor och bakgrund
// skiljer. Ingen panelyta bakom knapparna: bakgrunden syns rakt igenom.
//
// Funktionen är orörd. Varje knapp skickar samma kommando som förut,
// panelerna öppnas som förut och haptiken är densamma.
@MainActor
struct RemoteScreen: View {
    @ObservedObject var connection: TVConnection
    var openPanel: (Panel) -> Void

    @Environment(\.colorScheme) private var scheme

    /// De vertikala måtten. Är HELA skärmens höjd under 700 pt krymps bara
    /// höjderna, enligt avsnittet Andra skärmstorlekar i byggdirektivet.
    /// Bredder och tryckytor ändras aldrig.
    private struct Metrics {
        var headerHeight: CGFloat
        var power: CGFloat
        var sectionGap: CGFloat
        var smallKeyHeight: CGFloat
        var smallKeyGap: CGFloat
        var dpadRow: CGFloat
        var mediaHeight: CGFloat
        var rockerHeight: CGFloat
        var rockerPress: CGFloat { TR.D.Size.rockerPress.height }

        /// Måtten rakt ur designens byggdirektiv 01.
        static let regular = Metrics(
            headerHeight: TR.D.Space.headerHeight,       // 52
            power: TR.D.Size.power,                      // 55
            sectionGap: TR.D.Space.sectionGap,           // 18
            smallKeyHeight: TR.D.Size.smallKey.height,   // 47
            smallKeyGap: TR.D.Space.smallKeyGap,         // 29
            dpadRow: TR.D.Space.dpadRow,                 // 86
            mediaHeight: TR.D.Size.media.height,         // 49
            rockerHeight: TR.D.Size.rocker.height        // 133
        )

        /// Hela skärmens höjd under 700 pt, t.ex. iPhone SE 375 × 667.
        /// Vippan är de två små knapparna plus deras luft plus de 10 pt som
        /// skiljer i facit (133 mot 47 + 29 + 47 = 123); byggdirektivet ger
        /// inget eget mått för vippan på små skärmar.
        static let compact = Metrics(
            headerHeight: 48,
            power: 48,
            sectionGap: 12,
            smallKeyHeight: 44,
            smallKeyGap: 16,
            dpadRow: 64,
            mediaHeight: 44,
            rockerHeight: 44 * 2 + 16 + 10               // 114
        )
    }

    /// Hela skärmens höjd och övre säkra yta, lästa ur fönstret. Ytan som
    /// GeometryReader nedan mäter är redan minskad med säkra ytor och
    /// flikfältet (ca 697 pt på en iPhone 12), så den kan inte svara på
    /// någon av de två frågorna.
    private enum Screen {
        @MainActor static var window: UIWindow? {
            let scenes = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
            return (scenes.first { $0.activationState == .foregroundActive }
                    ?? scenes.first)?.keyWindow
        }
        /// Hela skärmens höjd, säkra ytor inräknade.
        @MainActor static var height: CGFloat { window?.bounds.height ?? 844 }
        /// Övre säkra ytan: 47 på iPhone 12, 59 med Dynamic Island.
        @MainActor static var topInset: CGFloat { window?.safeAreaInsets.top ?? 47 }
    }

    /// Headerns överkant ska ligga 59 pt från skärmens överkant på alla
    /// telefoner. Innehållet börjar vid den säkra ytans kant, så det som
    /// fattas läggs till här.
    private static let headerTopFromScreen: CGFloat = 59

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            // Kompakt läge avgörs av HELA skärmens höjd, inte av ytan som
            // blir över mellan säkra ytor och flikfält. En iPhone 12 har
            // 844 pt skärm men bara ca 697 pt kvar här, och ritade därför
            // fjärren i kompakta mått i bygge 33.
            let m = Screen.height < 700 ? Metrics.compact : Metrics.regular
            // Knappområdet behåller 390-måtten och centreras horisontellt.
            let keysWidth = min(TR.D.Space.keysWidth, size.width)
            VStack(spacing: 0) {
                header(m)
                status(m).padding(.top, TR.D.Space.statusTop)
                keys(m)
                    .frame(width: keysWidth)
                    .padding(.top, TR.D.Space.keysTop)
                // Allt som blir över hamnar under mediaraden. Ingen luft
                // ovanför blocket och ingen vertikal centrering.
                Spacer(minLength: 0)
            }
            .padding(.top, max(0, Self.headerTopFromScreen - Screen.topInset))
            .frame(width: size.width, height: size.height, alignment: .top)
        }
    }

    // MARK: - Header

    private func header(_ m: Metrics) -> some View {
        let p = TR.D.Palette.of(scheme)
        return HStack(spacing: TR.D.Space.headerGap) {
            TouchPowerKey(size: m.power) { connection.press(.power) }
                .accessibilityLabel("Slå på eller av TV:n")

            VStack(alignment: .leading, spacing: 0) {
                // TV-namnet kommer alltid från anslutningen, aldrig fast text.
                Text(connection.tvName)
                    .font(TR.D.Font.tvName)
                    .tracking(TR.D.Font.tvNameTracking)
                    .trLabelScaling()
                    .foregroundStyle(p.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text("Tech Rabbit Remote")
                    .font(TR.D.Font.headerSubtitle)
                    .trLabelScaling()
                    .foregroundStyle(p.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Spacer(minLength: 8)

            // Etiketten "Välj TV" ligger kvar, se rapporten: designen vill
            // kalla den "TV och anslutning", men befintliga tester letar upp
            // knappen på den gamla etiketten och de får inte ändras.
            Button {
                openPanel(.chooseTV)
            } label: {
                Image(systemName: "tv")
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(p.icon)
                    .frame(width: TR.D.Size.tvHit.width, height: TR.D.Size.tvHit.height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TRPressStyle())
            .accessibilityLabel("Välj TV")
            .panelSource(.chooseTV)
        }
        .padding(.leading, TR.D.Space.headerLeading)
        .padding(.trailing, TR.D.Space.headerTrailing)
        .frame(height: m.headerHeight)
    }

    // MARK: - Statusrad

    private func status(_ m: Metrics) -> some View {
        let p = TR.D.Palette.of(scheme)
        let connected = state == .connected
        return HStack(spacing: TR.D.Space.statusDotGap) {
            HStack(spacing: TR.D.Space.statusDotGap) {
                Circle()
                    .fill(dotColor(p))
                    .frame(width: TR.D.Size.statusDot, height: TR.D.Size.statusDot)
                Text(state.text)
                    .font(connected ? TR.D.Font.status : TR.D.Font.statusOff)
                    .tracking(connected ? TR.D.Font.statusTracking : 0)
                    .trLabelScaling()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(textColor(p))
            }
            // VoiceOver läser hela statusen, inte bara ordet. Beteendet är
            // oförändrat sedan före ombyggnaden; byggdirektivet säger
            // ingenting om statusraden i sitt VoiceOver-avsnitt.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenStatus)

            Spacer(minLength: 8)

            // Ansluten: ingen knapp, enligt byggdirektivet.
            if !connected {
                TouchConnectPill(title: state.pill) { openPanel(.chooseTV) }
                    .disabled(state == .connecting)
                    .accessibilityLabel(state == .disconnected ? "Anslut till TV" : state.pill)
                    .transition(.opacity)
            }
        }
        .padding(.leading, TR.D.Space.statusLeading)
        .padding(.trailing, TR.D.Space.statusTrailing)
        .frame(height: TR.D.Space.statusHeight)
        .animation(.easeInOut(duration: TRMotion.swap), value: state)
    }

    private func dotColor(_ p: TR.D.Palette) -> Color {
        switch state {
        case .connected, .connecting: return p.statusOnDot
        case .failed: return p.danger
        case .disconnected: return p.statusOffDot
        }
    }

    private func textColor(_ p: TR.D.Palette) -> Color {
        switch state {
        case .connected: return p.statusOnText
        case .failed: return p.danger
        case .connecting: return p.statusOffText
        case .disconnected: return p.statusOffText
        }
    }

    private var spokenStatus: String {
        switch state {
        case .connected: return "Ansluten till \(connection.tvName)"
        case .connecting: return "Ansluter till \(connection.tvName)"
        case .disconnected: return "Inte ansluten till \(connection.tvName)"
        case .failed: return "Kunde inte ansluta till \(connection.tvName)"
        }
    }

    private var state: RemoteState {
        if connection.notice != nil && !connection.ready { return .failed }
        if connection.busy { return .connecting }
        return connection.ready ? .connected : .disconnected
    }

    // MARK: - Knappområdet

    private func keys(_ m: Metrics) -> some View {
        VStack(spacing: m.sectionGap) {
            topGrid(m)
            dpad(m)
            media(m)
        }
        .padding(.top, TR.D.Space.keysPadTop)
        .padding(.horizontal, TR.D.Space.keysPadSides)
    }

    // Sektion 1: Kanal, två gånger två små knappar, Volym.
    private func topGrid(_ m: Metrics) -> some View {
        HStack(spacing: TR.D.Space.topGridGap) {
            TouchRocker(title: "Kanal", upLabel: "Nästa kanal",
                        downLabel: "Föregående kanal",
                        width: TR.D.Space.topGridColumn, height: m.rockerHeight,
                        pressHeight: m.rockerPress,
                        up: { connection.press(.channelUp) },
                        down: { connection.press(.channelDown) })
                .disabled(!connection.ready)

            VStack(spacing: m.smallKeyGap) {
                smallKey("list.bullet.rectangle", 30, "Öppna menyn", m) {
                    connection.press(.guide)
                }
                .disabled(!connection.ready)
                smallKey("gearshape", 30, "TV:ns inställningar", m) {
                    connection.press(.settings)
                }
                .disabled(!connection.ready)
            }

            VStack(spacing: m.smallKeyGap) {
                smallKey("speaker.slash", 29, "Stäng av ljudet", m) {
                    connection.press(.mute)
                }
                .disabled(!connection.ready)
                // Tangentbordet öppnar en panel i appen och behöver ingen TV.
                smallKey("keyboard", 32, "Öppna tangentbord", m) {
                    openPanel(.keyboard)
                }
                .panelSource(.keyboard)
            }

            TouchRocker(title: "Volym", upLabel: "Höj volymen",
                        downLabel: "Sänk volymen",
                        width: TR.D.Space.topGridColumn, height: m.rockerHeight,
                        pressHeight: m.rockerPress,
                        up: { connection.press(.volumeUp) },
                        down: { connection.press(.volumeDown) })
                .disabled(!connection.ready)
        }
        .frame(height: m.rockerHeight)
    }

    // Sektion 2: styrkorset.
    private func dpad(_ m: Metrics) -> some View {
        VStack(spacing: TR.D.Space.dpadRowGap) {
            HStack(spacing: TR.D.Space.dpadColumnGap) {
                TouchGhost(action: { openPanel(.numbers) }) {
                    Text("123")
                        .font(TR.D.Font.numeric)
                        .tracking(TR.D.Font.numericTracking)
                }
                .accessibilityLabel("Sifferknappar")
                .panelSource(.numbers)

                dpadKey("chevron.up", "Upp", m) { connection.press(.up) }
                    .disabled(!connection.ready)

                TouchGhost(action: { Task { await connection.toggleVoice() } }) {
                    Image(systemName: connection.recording ? "stop.fill" : "mic")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(connection.recording
                                         ? TR.D.Palette.of(scheme).danger
                                         : TR.D.Palette.of(scheme).icon)
                }
                .accessibilityLabel(connection.recording ? "Stoppa röststyrning" : "Röststyrning")
                .disabled(!connection.ready)
            }
            HStack(spacing: TR.D.Space.dpadColumnGap) {
                dpadKey("chevron.left", "Vänster", m) { connection.press(.left) }
                    .disabled(!connection.ready)
                TouchKey(width: TR.D.Space.dpadColumn, height: m.dpadRow,
                         radius: TR.D.Radius.dpad,
                         action: { connection.press(.ok) }) {
                    Text("OK")
                        .font(TR.D.Font.ok)
                        .tracking(TR.D.Font.okTracking)
                }
                .accessibilityLabel("Bekräfta")
                .disabled(!connection.ready)
                dpadKey("chevron.right", "Höger", m) { connection.press(.right) }
                    .disabled(!connection.ready)
            }
            HStack(spacing: TR.D.Space.dpadColumnGap) {
                TouchGhost(action: { connection.press(.back) }) {
                    Image(systemName: "arrow.left").font(.system(size: 26, weight: .regular))
                }
                .accessibilityLabel("Gå tillbaka")
                .disabled(!connection.ready)

                dpadKey("chevron.down", "Ned", m) { connection.press(.down) }
                    .disabled(!connection.ready)

                TouchGhost(action: { connection.press(.home) }) {
                    Image(systemName: "house").font(.system(size: 26, weight: .regular))
                }
                .accessibilityLabel("Till startsidan")
                .disabled(!connection.ready)
            }
        }
    }

    // Sektion 3: mediatangenterna.
    private func media(_ m: Metrics) -> some View {
        HStack(spacing: TR.D.Space.mediaGap) {
            // "Spola bakåt" ligger kvar, se rapporten: designen vill kalla
            // den "Föregående", men ett befintligt test letar upp knappen på
            // den gamla etiketten.
            mediaKey("backward", "Spola bakåt", m) { connection.press(.rewind) }
            mediaKey("play", "Spela", m) { connection.press(.play) }
            mediaKey("pause", "Pausa", m, bold: true) { connection.press(.pause) }
            mediaKey("forward", "Nästa", m) { connection.press(.fastForward) }
        }
        .disabled(!connection.ready)
    }

    // MARK: - Byggstenar

    private func smallKey(_ icon: String, _ size: CGFloat, _ label: String, _ m: Metrics,
                          action: @escaping () -> Void) -> some View {
        TouchKey(width: TR.D.Size.smallKey.width, height: m.smallKeyHeight,
                 radius: min(TR.D.Radius.smallKey, m.smallKeyHeight / 2),
                 action: action) {
            Image(systemName: icon).font(.system(size: size * 0.74, weight: .semibold))
        }
        .accessibilityLabel(label)
    }

    private func dpadKey(_ icon: String, _ label: String, _ m: Metrics,
                         action: @escaping () -> Void) -> some View {
        TouchKey(width: TR.D.Space.dpadColumn, height: m.dpadRow,
                 radius: TR.D.Radius.dpad, repeats: true, action: action) {
            Image(systemName: icon).font(.system(size: 22, weight: .bold))
        }
        .accessibilityLabel(label)
    }

    private func mediaKey(_ icon: String, _ label: String, _ m: Metrics,
                          bold: Bool = false,
                          action: @escaping () -> Void) -> some View {
        TouchKey(width: TR.D.Size.media.width, height: m.mediaHeight,
                 radius: min(TR.D.Radius.media, m.mediaHeight / 2),
                 action: action) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: bold ? .bold : .semibold))
        }
        .accessibilityLabel(label)
    }
}

enum RemoteState {
    case connected, connecting, disconnected, failed

    var text: String {
        switch self {
        case .connected: return "Ansluten"
        case .connecting: return "Ansluter…"
        case .disconnected: return "Inte ansluten"
        case .failed: return "Kunde inte ansluta"
        }
    }
    var pill: String {
        switch self {
        case .connected: return "Koppla från"
        case .connecting: return "Ansluter…"
        case .disconnected: return "Anslut"
        case .failed: return "Försök igen"
        }
    }
    func textColor(_ colors: TR.Colors) -> Color {
        switch self {
        case .connected: return colors.accentText
        case .failed: return colors.danger
        default: return colors.textPrimary
        }
    }
    func dotColor(_ colors: TR.Colors) -> Color {
        switch self {
        case .connected, .connecting: return colors.accent
        case .failed: return colors.danger
        case .disconnected: return colors.textSecondary
        }
    }
}

// Punkten i statusraden. Pulserar under anslutning. Används av
// Inställningar tills den skärmen byggs om i direktiv 35.
struct StatusDot: View {
    var state: RemoteState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false
    @State private var blinkScale: CGFloat = 1
    @State private var blinkOpacity: Double = 0

    var body: some View {
        let colors = TR.Colors.of(scheme)
        Circle()
            .fill(state.dotColor(colors))
            .frame(width: TR.Size.statusDot, height: TR.Size.statusDot)
            .opacity(state == .connecting && dim && !reduceMotion ? 0.4 : 1)
            .animation(
                state == .connecting && !reduceMotion
                    ? .easeInOut(duration: 1).repeatForever(autoreverses: true)
                    : .default,
                value: dim
            )
            .overlay {
                Circle()
                    .fill(colors.accent)
                    .frame(width: TR.Size.statusDot, height: TR.Size.statusDot)
                    .scaleEffect(blinkScale)
                    .opacity(blinkOpacity)
                    .allowsHitTesting(false)
            }
            .onAppear { start() }
            .accessibilityHidden(true)
    }

    private func start() {
        dim = true
        guard state == .connected else { return }
        blinkOpacity = 1
        if reduceMotion {
            withAnimation(TRMotion.crossfade) { blinkOpacity = 0 }
        } else {
            withAnimation(.easeOut(duration: 0.45)) {
                blinkScale = 2.6
                blinkOpacity = 0
            }
        }
    }
}
