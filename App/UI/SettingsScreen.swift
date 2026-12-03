import SwiftUI

// Inställningar, ritad efter facit sid 3 (ljust) och sid 4 (mörkt).
// Utseende-raden ritas i samma stil som de övriga raderna på sidorna.
@MainActor
struct SettingsScreen: View {
    @ObservedObject var connection: TVConnection
    @Binding var haptics: Bool
    @Binding var appearanceRaw: String
    var openPanel: (Panel) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Punkt 16: rubriken krymper in i toppfältet när sidan scrollas.
    @State private var scrolled: CGFloat = 0
    // TILLFÄLLIGT (direktiv 41): musikfunktionens testskärm. Motorn lever så
    // länge Inställningar ligger överst; byter man flik stängs mikrofonen.
    // Raden nedan och MusicTestScreen ska ersättas av Fredriks design.
    @StateObject private var music = MusicCenter()
    @State private var musicOpen = false

    private let space = "trSettingsScroll"

    var body: some View {
        let colors = TR.Colors.of(scheme)
        ScrollView {
            VStack(spacing: 0) {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: SettingsScrollKey.self,
                        value: -proxy.frame(in: .named(space)).minY
                    )
                }
                .frame(height: 0)

                Text("Inställningar")
                    .font(TR.Font.largeTitle)
                    .trLabelScaling()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(colors.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 15)
                    .opacity(Double(1 - collapse))
                    .scaleEffect(reduceMotion ? 1 : 1 - collapse * 0.14, anchor: .top)

                hero.padding(.top, 21)

                VStack(spacing: 0) {
                    SettingsRow(icon: "tv", title: "TV och anslutning",
                                value: connection.ready ? connection.tvName : "Välj TV",
                                customIcon: AnyView(
                                    TRDisplayIcon(width: 26, color: colors.textPrimary)
                                )) {
                        openPanel(.connection)
                    }
                    .panelSource(.connection)
                    TRDivider()
                    SettingsRow(icon: "circle.lefthalf.filled", title: "Utseende",
                                value: appearance.title) {
                        openPanel(.appearance)
                    }
                    .panelSource(.appearance)
                    TRDivider()
                    SettingsRow(icon: "questionmark.circle", title: "Hjälp") {
                        openPanel(.help)
                    }
                    .panelSource(.help)
                    TRDivider()
                    SettingsRow(
                        icon: "iphone.radiowaves.left.and.right",
                        title: "Knappvibration",
                        showsChevron: false,
                        accessory: {
                            Toggle("Knappvibration", isOn: $haptics)
                                .labelsHidden()
                                .tint(colors.accent)
                        }
                    )
                    TRDivider()
                    // TILLFÄLLIGT (direktiv 41). Raden finns bara för att
                    // Fredrik ska kunna prova låtigenkänningen på telefonen
                    // och tas bort när den riktiga knappen är designad.
                    SettingsRow(icon: "music.note", title: "Testa låtigenkänning") {
                        musicOpen = true
                    }
                }
                .trCard()
                .padding(.top, 22)

                Text(AppVersion.label)
                    .font(TR.Font.caption)
                    .trLabelScaling()
                    .foregroundStyle(colors.textSecondary)
                    .padding(.top, 23)

                Spacer(minLength: 24)
            }
            .padding(.horizontal, TR.Size.sidePadding)
        }
        .coordinateSpace(name: space)
        .onPreferenceChange(SettingsScrollKey.self) { scrolled = $0 }
        .overlay(alignment: .top) { topBar }
        // TILLFÄLLIGT (direktiv 41). Skärmen ligger som ett lager över
        // Inställningar, inte som ett blad: då stannar kaninlåset och
        // flikfältet där de är, och bakgrunden är appens egen.
        .overlay {
            if musicOpen {
                MusicTestScreen(center: music) { musicOpen = false }
                    .transition(.opacity)
            }
        }
    }

    /// 0 vid toppen, 1 när rubriken sitter i toppfältet.
    private var collapse: CGFloat {
        min(max(scrolled / 48, 0), 1)
    }

    /// Toppfältet ligger som ett lager över sidan, så layouten i vila är
    /// oförändrad. Avdelaren syns först när innehåll ligger under fältet.
    private var topBar: some View {
        let colors = TR.Colors.of(scheme)
        return VStack(spacing: 0) {
            ZStack {
                colors.background.opacity(0.96)
                Text("Inställningar")
                    .font(TR.Font.deviceTitle)
                    .trLabelScaling()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(colors.textPrimary)
            }
            .frame(height: 44)
            Rectangle()
                .fill(colors.divider)
                .frame(height: 1)
                .opacity(scrolled > 4 ? 1 : 0)
        }
        .opacity(Double(collapse))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var appearance: AppearanceMode {
        AppearanceMode(rawValue: appearanceRaw) ?? .standard
    }

    // Kortet: grön appikon, namn och undertext. Ingen chevron i facit.
    private var hero: some View {
        let colors = TR.Colors.of(scheme)
        let shape = RoundedRectangle(cornerRadius: TR.Radius.hero, style: .continuous)
        return Button {
            openPanel(.help)
        } label: {
            HStack(spacing: 18) {
                // Kaninen har tagit den gröna rutans plats, i rutans
                // storlek och på rutans plats. Samma lutning som på
                // låsskärmen och i fjärrens huvud: samma vy, samma sida.
                // Den ritas bara när Inställningar ligger överst — på
                // fjärrfliken finns den här vyn inte alls.
                heroRabbit
                    .frame(width: TR.Size.heroIcon, height: TR.Size.heroIcon)

                wordmark(colors)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, TR.Size.heroPadding)
            .frame(maxWidth: .infinity)
            .frame(height: TR.Size.heroCard)
            .background(shape.fill(colors.panel))
            .overlay(shape.stroke(colors.line, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(TRPressStyle())
        .accessibilityLabel("TechRabbit Remote")
    }

    /// Ordmärket ur bild 4: "TechRabbit" i en rad och "REMOTE" centrerat
    /// under, i versaler med stort teckenavstånd. Byggt som text, inte som
    /// bild. Måtten är tagna ur bilden: versalhöjden i REMOTE är 0,40 av
    /// höjden på TechRabbit, luckan mellan bokstäverna 1,8 versalhöjder och
    /// avståndet mellan raderna 16 av 55 delar av den övre radens höjd.
    private func wordmark(_ colors: TR.Colors) -> some View {
        // Archivo Black, samma familj som appens övriga rubriker. Namnen är
        // PostScript-namn ur typsnittsfilerna och är anmälda i UIAppFonts.
        let under: CGFloat = 10
        let spacing: CGFloat = 12
        return VStack(alignment: .center, spacing: 5) {
            Text("TechRabbit")
                .font(.custom("Archivo-Black", size: 24))
                .trLabelScaling()
                .foregroundStyle(colors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("REMOTE")
                .font(.custom("Archivo-Black", size: under))
                .tracking(spacing)
                // Teckenavståndet läggs även efter sista bokstaven, så
                // raden ser ut att stå en halv lucka för långt åt vänster.
                // Den flyttas tillbaka lika mycket.
                .padding(.leading, spacing)
                .trLabelScaling()
                .foregroundStyle(colors.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    /// Kaninen i kortet. Webbytan är större än den ritade kaninen, så den
    /// skalas efter kaninens höjd och klipps mot rutans ram.
    private var heroRabbit: some View {
        let surface = TechRabbitTiltView.surface(forDrawnHeight: TR.Size.heroIcon)
        return ZStack {
            heroGlow
            TechRabbitTiltView(isActive: true, light: scheme != .dark)
                .frame(width: surface.width, height: surface.height)
        }
    }

    /// Samma glöd som på låsskärmen, med samma färg och samma toning,
    /// nedskalad till kortets kanin. Ingen puls: den hör till låsskärmen.
    private var heroGlow: some View {
        let accent = TR.Colors.of(scheme).accent
        let box = TR.Size.heroIcon * 1.8
        return RadialGradient(
            gradient: Gradient(stops: [
                .init(color: accent.opacity(0.170), location: 0),
                .init(color: accent.opacity(0.125), location: 0.26),
                .init(color: accent.opacity(0.060), location: 0.52),
                .init(color: accent.opacity(0.018), location: 0.76),
                .init(color: accent.opacity(0), location: 1)
            ]),
            center: .center,
            startRadius: 0,
            endRadius: box * 0.52
        )
        .frame(width: box, height: box)
        .allowsHitTesting(false)
    }
}

// Utseende: Mörkt, Ljust och Följ telefonen, med bock vid valt läge. Raderna
// har samma höjd och samma typografi som raderna i Inställningar.
@MainActor
struct AppearancePanel: View {
    @Binding var appearanceRaw: String
    var onClose: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let order: [AppearanceMode] = [.dark, .light, .system]

    var body: some View {
        let colors = TR.Colors.of(scheme)
        GlassSheet(title: "Utseende", top: 220, onClose: onClose) {
            VStack(spacing: 0) {
                ForEach(Array(order.enumerated()), id: \.element.id) { index, mode in
                    if index > 0 { TRDivider() }
                    Button {
                        TRHaptics.selection()
                        if reduceMotion {
                            appearanceRaw = mode.rawValue
                        } else {
                            withAnimation(.easeInOut(duration: TRMotion.theme)) {
                                appearanceRaw = mode.rawValue
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Text(mode.title)
                                .font(TR.Font.body)
                                .trLabelScaling()
                                .foregroundStyle(colors.textPrimary)
                            Spacer(minLength: 8)
                            if appearanceRaw == mode.rawValue {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(colors.accentText)
                            }
                        }
                        .padding(.horizontal, TR.Size.rowPadding)
                        .frame(height: TR.Size.settingsRow)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TRPressStyle())
                    .accessibilityLabel(mode.title)
                    .accessibilityAddTraits(appearanceRaw == mode.rawValue ? .isSelected : [])
                }
            }
            .trCard()
            .padding(.top, 8)

            Text("Följ telefonen betyder att appen byter när iPhone byter mellan ljust och mörkt läge.")
                .font(TR.Font.caption)
                .foregroundStyle(colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
                .padding(.horizontal, 4)
        }
    }
}


/// Hur långt Inställningar har scrollats.
struct SettingsScrollKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
