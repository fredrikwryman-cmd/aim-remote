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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Driver statusradens lugna andning när TV:n är ansluten.
    @State private var breathing = false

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
        var rockerPress: CGFloat
        var rockerRadius: CGFloat
        var keyRadius: CGFloat
        var dpadRadius: CGFloat
        var mediaRadius: CGFloat
        var dpadRowGap: CGFloat
        var statusHeight: CGFloat
        var statusTop: CGFloat
        var keysTop: CGFloat
        var keysPadTop: CGFloat
        var ghost: CGSize
        var tvHit: CGSize
        /// Ikonernas ritade storlek. Leveransen anger dem i punkter och
        /// vektorerna har 24 × 24 viewBox, så ramen är storleken rakt av.
        var keyIcon: CGFloat
        var muteIcon: CGFloat
        var keyboardIcon: CGFloat
        var dpadIcon: CGFloat
        var mediaIcon: CGFloat
        var ghostIcon: CGFloat
        var rockerIcon: CGFloat
        var tvIcon: CGFloat
        var rockerLabel: SwiftUI.Font
        var okFont: SwiftUI.Font
        var numericFont: SwiftUI.Font
        var statusFont: SwiftUI.Font

        /// Måtten rakt ur byggdirektivens tabeller för 390 × 844.
        static let regular = Metrics(
            headerHeight: TR.D.Space.headerHeight,       // 52
            power: TR.D.Size.power,                      // 55
            sectionGap: TR.D.Space.sectionGap,           // 18
            smallKeyHeight: TR.D.Size.smallKey.height,   // 47
            smallKeyGap: TR.D.Space.smallKeyGap,         // 29
            dpadRow: TR.D.Space.dpadRow,                 // 86
            mediaHeight: TR.D.Size.media.height,         // 49
            rockerHeight: TR.D.Size.rocker.height,       // 133
            rockerPress: TR.D.Size.rockerPress.height,   // 52
            rockerRadius: TR.D.Radius.rocker,            // 38
            keyRadius: TR.D.Radius.smallKey,             // 24
            dpadRadius: TR.D.Radius.dpad,                // 26
            mediaRadius: TR.D.Radius.media,              // 25
            dpadRowGap: TR.D.Space.dpadRowGap,           // 12
            statusHeight: TR.D.Space.statusHeight,       // 34
            statusTop: TR.D.Space.statusTop,             // 8
            keysTop: TR.D.Space.keysTop,                 // 11
            keysPadTop: TR.D.Space.keysPadTop,           // 20
            ghost: TR.D.Size.ghostHit,                   // 60 × 60
            tvHit: TR.D.Size.tvHit,                      // 48 × 44
            keyIcon: 30, muteIcon: 29, keyboardIcon: 32,
            dpadIcon: 30, mediaIcon: 30, ghostIcon: 33, rockerIcon: 30, tvIcon: 34,
            rockerLabel: TR.D.Font.rockerLabel,
            okFont: TR.D.Font.ok,
            numericFont: TR.D.Font.numeric,
            statusFont: TR.D.Font.status
        )

        /// Hela skärmens höjd under 700 pt, t.ex. iPhone SE 375 × 667.
        /// Tabellen "Kompakt läge" i byggdirektiven.
        static let compact = Metrics(
            headerHeight: 48,
            power: 48,
            sectionGap: 12,
            smallKeyHeight: 44,
            smallKeyGap: 24,
            dpadRow: 64,
            mediaHeight: 44,
            rockerHeight: 112,
            rockerPress: 44,
            rockerRadius: 34,
            keyRadius: 22,
            dpadRadius: 22,
            mediaRadius: 22,
            dpadRowGap: 8,
            statusHeight: 30,
            statusTop: 6,
            keysTop: 8,
            keysPadTop: 12,
            ghost: CGSize(width: 60, height: 52),
            tvHit: CGSize(width: 44, height: 40),
            keyIcon: 22, muteIcon: 22, keyboardIcon: 22,
            dpadIcon: 24, mediaIcon: 20, ghostIcon: 24, rockerIcon: 22, tvIcon: 26,
            rockerLabel: .system(size: 13, weight: .bold),
            okFont: .system(size: 20, weight: .bold),
            numericFont: .system(size: 26, weight: .regular),
            statusFont: .system(size: 15, weight: .regular)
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
                keys(m)
                    .frame(width: keysWidth)
                    .padding(.top, m.keysTop)
                // Allt som blir över hamnar under mediaraden. Ingen luft
                // ovanför blocket och ingen vertikal centrering.
                Spacer(minLength: 0)
            }
            // Rubrikradens överkant 59 pt från skärmens överkant. Innehållet
            // börjar vid den säkra ytans kant, så skillnaden läggs till här.
            // I kompakt läge ligger den i stället 8 pt under säkra ytan.
            .padding(.top, m.headerHeight == Metrics.compact.headerHeight
                     ? 8 : max(0, Self.headerTopFromScreen - Screen.topInset))
            .frame(width: size.width, height: size.height, alignment: .top)
        }
    }

    /// Leveransens egna ikoner. De ligger som vektorer i tillgångarna med
    /// 24 × 24 viewBox, så ramen är ikonens storlek i punkter rakt av.
    /// Färgen kommer från knappen de sitter i.
    nonisolated static func icon(_ name: String, _ size: CGFloat) -> some View {
        Image(name)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
    }

    // MARK: - Header

    private func header(_ m: Metrics) -> some View {
        let p = TR.D.Palette.of(scheme)
        // Huvudet bär nu både TV-namnet och statusraden. Ramen är lika hög
        // som rubrikraden plus den gamla statusradens plats, så knappområdet
        // börjar på samma y som förut: 59 + 52 + 8 + 34 + 11 = 164.
        return HStack(alignment: .top, spacing: TR.D.Space.headerGap) {
            TouchPowerKey(size: m.power) { connection.press(.power) }
                .accessibilityLabel("Slå på eller av TV:n")
                // Strömknappen står kvar mitt i rubrikraden, inte mitt i den
                // högre ramen: 55 centrerad i 52 ger överkant 57,5.
                .padding(.top, (m.headerHeight - m.power) / 2)

            VStack(alignment: .leading, spacing: 1) {
                // TV-namnet kommer alltid från anslutningen, aldrig fast text.
                Text(connection.tvName)
                    .font(TR.D.Font.tvName)
                    .tracking(TR.D.Font.tvNameTracking)
                    .trLabelScaling()
                    .foregroundStyle(p.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                // Statusraden står direkt under namnet, på den plats
                // "Tech Rabbit Remote" hade.
                statusLine(m)
            }
            .padding(.top, 4.5)

            Spacer(minLength: 8)

            // Kaninen har tagit TV-ikonens plats och gör exakt det ikonen
            // gjorde. Etiketten "Välj TV" ligger kvar, se rapporten:
            // designen vill kalla den "TV och anslutning", men befintliga
            // tester letar upp knappen på den gamla etiketten.
            Button {
                openPanel(.chooseTV)
            } label: {
                headRabbit(m)
                    .frame(width: m.tvHit.width, height: m.tvHit.height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TRPressStyle())
            .accessibilityLabel("Välj TV")
            .accessibilityIdentifier("valjTV")
            .panelSource(.chooseTV)
            // Tryckytan är oförändrad och står mitt för strömknappen:
            // (52 - 44) / 2 = 4. Kaninen är större än ytan och hänger
            // utanför den lika mycket åt alla håll, så båda har samma mitt.
            .padding(.top, (m.headerHeight - m.tvHit.height) / 2)
        }
        .padding(.leading, TR.D.Space.headerLeading)
        .padding(.trailing, TR.D.Space.headerTrailing)
        .frame(height: m.headerHeight + m.statusTop + m.statusHeight, alignment: .top)
    }

    /// Den lilla kaninen uppe till höger. Samma lutning, samma spegling och
    /// samma tak som på låsskärmen: det är samma vy och samma sida. Ingen
    /// glöd och ingen puls här. Den ritas bara när fjärren är uppe — ligger
    /// Inställningar överst finns den här vyn inte alls.
    private func headRabbit(_ m: Metrics) -> some View {
        // Lika hög som strömknappen till vänster, mätt på den ritade
        // kaninen. Webbytan runt den är större och hänger utanför
        // tryckytan, som är kvar på sina 48 × 44.
        let surface = TechRabbitTiltView.surface(forDrawnHeight: m.power)
        return TechRabbitTiltView(isActive: true, light: scheme != .dark)
            .frame(width: surface.width, height: surface.height)
    }

    // MARK: - Statusrad

    /// Punkt och text direkt under TV-namnet. Ansluten andas: punkten och
    /// texten tonar lugnt upp och ned, ungefär två sekunder per puls. Övriga
    /// statusar står stilla, och med Minska rörelse står allt stilla.
    private func statusLine(_ m: Metrics) -> some View {
        let p = TR.D.Palette.of(scheme)
        let connected = state == .connected
        let pulsing = connected && !reduceMotion
        return HStack(spacing: TR.D.Space.statusDotGap) {
            HStack(spacing: TR.D.Space.statusDotGap) {
                Circle()
                    .fill(dotColor(p))
                    .frame(width: TR.D.Size.statusDot, height: TR.D.Size.statusDot)
                Text(state.text)
                    .font(connected ? m.statusFont : TR.D.Font.statusOff)
                    .tracking(connected ? TR.D.Font.statusTracking : 0)
                    .trLabelScaling()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(textColor(p))
            }
            .opacity(pulsing && breathing ? 0.45 : 1)
            .animation(pulsing
                       ? .easeInOut(duration: 1).repeatForever(autoreverses: true)
                       : .easeInOut(duration: TRMotion.swap),
                       value: breathing)
            .onAppear { breathing = true }
            // VoiceOver läser hela statusen, inte bara ordet. Pulsen och
            // etiketten ligger på punkten och texten, inte på knappen
            // bredvid: den ska varken andas eller läsas som en del av
            // statusen.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenStatus)

            // Anslut-knappen, oförändrad sedan före direktiv 39, nu till
            // höger om statustexten. Ansluten: ingen knapp.
            if !connected {
                TouchConnectPill(title: state.pill) { openPanel(.chooseTV) }
                    .disabled(state == .connecting)
                    .accessibilityLabel(state == .disconnected ? "Anslut till TV" : state.pill)
                    .transition(.opacity)
            }

            Spacer(minLength: 0)
        }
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
        .padding(.top, m.keysPadTop)
        .padding(.horizontal, TR.D.Space.keysPadSides)
    }

    // Sektion 1: Kanal, två gånger två små knappar, Volym.
    private func topGrid(_ m: Metrics) -> some View {
        HStack(spacing: TR.D.Space.topGridGap) {
            TouchRocker(title: "Kanal", upLabel: "Nästa kanal",
                        downLabel: "Föregående kanal",
                        width: TR.D.Space.topGridColumn, height: m.rockerHeight,
                        pressHeight: m.rockerPress, radius: m.rockerRadius,
                        labelFont: m.rockerLabel, iconSize: m.rockerIcon,
                        up: { connection.press(.channelUp) },
                        down: { connection.press(.channelDown) })
                .disabled(!connection.ready)

            VStack(spacing: m.smallKeyGap) {
                smallKey("lista", m.keyIcon, "Öppna menyn", m) {
                    connection.press(.guide)
                }
                .disabled(!connection.ready)
                smallKey("kugghjul", m.keyIcon, "TV:ns inställningar", m) {
                    connection.press(.settings)
                }
                .disabled(!connection.ready)
            }

            VStack(spacing: m.smallKeyGap) {
                smallKey("ljud-av", m.muteIcon, "Stäng av ljudet", m) {
                    connection.press(.mute)
                }
                .disabled(!connection.ready)
                // Tangentbordet öppnar en panel i appen och behöver ingen TV.
                smallKey("tangentbord", m.keyboardIcon, "Öppna tangentbord", m) {
                    openPanel(.keyboard)
                }
                .panelSource(.keyboard)
            }

            TouchRocker(title: "Volym", upLabel: "Höj volymen",
                        downLabel: "Sänk volymen",
                        width: TR.D.Space.topGridColumn, height: m.rockerHeight,
                        pressHeight: m.rockerPress, radius: m.rockerRadius,
                        labelFont: m.rockerLabel, iconSize: m.rockerIcon,
                        up: { connection.press(.volumeUp) },
                        down: { connection.press(.volumeDown) })
                .disabled(!connection.ready)
        }
        .frame(height: m.rockerHeight)
    }

    // Sektion 2: styrkorset.
    private func dpad(_ m: Metrics) -> some View {
        VStack(spacing: m.dpadRowGap) {
            HStack(spacing: TR.D.Space.dpadColumnGap) {
                TouchGhost(width: TR.D.Size.numericHit.width,
                           height: m.ghost.height,
                           action: { openPanel(.numbers) }) {
                    Text("123")
                        .font(m.numericFont)
                        .tracking(TR.D.Font.numericTracking)
                }
                .accessibilityLabel("Sifferknappar")
                .panelSource(.numbers)
                // Kolumnen är lika bred som pilarnas, så 123 hamnar mitt
                // över vänsterpilen i stället för 14,5 pt in mot mitten.
                // Ramen läggs sist, så panelen växer ur knappen och inte
                // ur kolumnen.
                .frame(width: TR.D.Space.dpadColumn)

                dpadKey("chevron-upp-styrkors", "Upp", m) { connection.press(.up) }
                    .disabled(!connection.ready)

                TouchGhost(width: m.ghost.width, height: m.ghost.height,
                           action: { Task { await connection.toggleVoice() } }) {
                    // Leveransen har ingen bild för inspelningsläget, så
                    // den kvadraten är kvar som SF Symbol.
                    Group {
                        if connection.recording {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 26, weight: .regular))
                        } else {
                            Self.icon("mikrofon", m.ghostIcon)
                        }
                    }
                        .foregroundStyle(connection.recording
                                         ? TR.D.Palette.of(scheme).danger
                                         : TR.D.Palette.of(scheme).icon)
                }
                .accessibilityLabel(connection.recording ? "Stoppa röststyrning" : "Röststyrning")
                .disabled(!connection.ready)
                .frame(width: TR.D.Space.dpadColumn)
            }
            HStack(spacing: TR.D.Space.dpadColumnGap) {
                dpadKey("chevron-vanster-styrkors", "Vänster", m) { connection.press(.left) }
                    .disabled(!connection.ready)
                TouchKey(width: TR.D.Space.dpadColumn, height: m.dpadRow,
                         radius: m.dpadRadius,
                         action: { connection.press(.ok) }) {
                    Text("OK")
                        .font(m.okFont)
                        .tracking(TR.D.Font.okTracking)
                }
                .accessibilityLabel("Bekräfta")
                .disabled(!connection.ready)
                dpadKey("chevron-hoger-styrkors", "Höger", m) { connection.press(.right) }
                    .disabled(!connection.ready)
            }
            HStack(spacing: TR.D.Space.dpadColumnGap) {
                TouchGhost(width: m.ghost.width, height: m.ghost.height,
                           action: { connection.press(.back) }) {
                    Self.icon("tillbaka", m.ghostIcon)
                }
                .accessibilityLabel("Gå tillbaka")
                .disabled(!connection.ready)
                .frame(width: TR.D.Space.dpadColumn)

                dpadKey("chevron-ned-styrkors", "Ned", m) { connection.press(.down) }
                    .disabled(!connection.ready)

                TouchGhost(width: m.ghost.width, height: m.ghost.height,
                           action: { connection.press(.home) }) {
                    Self.icon("hem", m.ghostIcon)
                }
                .accessibilityLabel("Till startsidan")
                .disabled(!connection.ready)
                .frame(width: TR.D.Space.dpadColumn)
            }
        }
    }

    // Sektion 3: mediatangenterna.
    private func media(_ m: Metrics) -> some View {
        HStack(spacing: TR.D.Space.mediaGap) {
            // "Spola bakåt" ligger kvar, se rapporten: designen vill kalla
            // den "Föregående", men ett befintligt test letar upp knappen på
            // den gamla etiketten.
            mediaKey("foregaende", "Spola bakåt", m) { connection.press(.rewind) }
            mediaKey("spela", "Spela", m) { connection.press(.play) }
            mediaKey("pausa", "Pausa", m) { connection.press(.pause) }
            mediaKey("nasta", "Nästa", m) { connection.press(.fastForward) }
        }
        .disabled(!connection.ready)
    }

    // MARK: - Byggstenar

    private func smallKey(_ icon: String, _ size: CGFloat, _ label: String, _ m: Metrics,
                          action: @escaping () -> Void) -> some View {
        TouchKey(width: TR.D.Size.smallKey.width, height: m.smallKeyHeight,
                 radius: min(m.keyRadius, m.smallKeyHeight / 2),
                 action: action) {
            Self.icon(icon, size)
        }
        .accessibilityLabel(label)
    }

    private func dpadKey(_ icon: String, _ label: String, _ m: Metrics,
                         action: @escaping () -> Void) -> some View {
        TouchKey(width: TR.D.Space.dpadColumn, height: m.dpadRow,
                 radius: m.dpadRadius, repeats: true, action: action) {
            Self.icon(icon, m.dpadIcon)
        }
        .accessibilityLabel(label)
    }

    private func mediaKey(_ icon: String, _ label: String, _ m: Metrics,
                          action: @escaping () -> Void) -> some View {
        TouchKey(width: TR.D.Size.media.width, height: m.mediaHeight,
                 radius: min(m.mediaRadius, m.mediaHeight / 2),
                 action: action) {
            Self.icon(icon, m.mediaIcon)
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
