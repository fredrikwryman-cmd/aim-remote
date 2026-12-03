import SwiftUI

// Komponenterna i SPEC §3 som inte är tangenter: rubrik, TV-kort, flikrad,
// bladmeny, listgrupper, toggle, banner och Spelar nu.

/// Rubriken: symbol 34, appTitle, och "TECHRABBIT" i accent under.
///
/// Symbolen är en skyddad tillgång och får skalas men aldrig bytas. Den
/// ligger redan i bundlet som `TRSymbolDark` sedan v1, och det är samma fil
/// som designpaketets `techrabbit-symbol_mork.svg`.
struct TRV2Header: View {
    let title: String
    var symbolSize: CGFloat = 34
    /// Kompakt läge: rubriken flyttar in i TV-kortet och symbolen blir 26.
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            // TRSymbol tar bredden och behåller proportionerna. V2 är bara
            // mörkt tema, så den mörka symbolen är den som visas.
            TRSymbol(width: compact ? 26 : symbolSize)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(TRV2.Font.appTitle)
                    .tracking(-0.5)
                    .foregroundStyle(TRV2.Color.text)
                if !compact {
                    Text("TECHRABBIT")
                        .font(TRV2.Font.brandLabel)
                        .tracking(0.8)
                        .foregroundStyle(TRV2.Color.accent)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(height: compact ? 26 : 48)
    }
}

/// Statusprick med text. Färg har en betydelse, och aldrig färg utan text.
struct TRStatusLine: View {
    let status: TRV2.Status
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(status.color)
                .frame(width: 7, height: 7)
            Text(text)
                .font(TRV2.Font.caption)
                .foregroundStyle(TRV2.Color.textMuted)
                .lineLimit(1)
        }
        .animation(TRV2.Motion.status, value: status)
    }
}

/// TV-kortet: 64 högt, TV-ikon, namn, statusrad och strömknapp 48.
/// Tryck på kortet öppnar Välj TV.
struct TRTVCard: View {
    let name: String
    let status: TRV2.Status
    let statusText: String
    /// Rubriken flyttar in i kortet på små skärmar.
    var inlineTitle: String?
    var powerEnabled: Bool = true
    var onPower: () -> Void
    var onSelect: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            if let inlineTitle {
                TRV2Header(title: inlineTitle, compact: true)
                    .fixedSize()
            } else {
                Image(systemName: "tv")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(TRV2.Color.text)
                    .frame(width: 26)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(TRV2.Font.cardTitle)
                    .foregroundStyle(TRV2.Color.text)
                    .lineLimit(1)
                TRStatusLine(status: status, text: statusText)
            }

            Spacer(minLength: 8)

            TRPowerKey(enabled: powerEnabled, onPress: onPower)
        }
        .padding(.horizontal, 14)
        .frame(height: TRV2.Size.tvCard)
        .background(TRV2.Color.card, in: shape)
        .overlay { shape.strokeBorder(TRV2.Color.cardBorder, lineWidth: 1) }
        // Träffytan för kortet ligger under strömknappen, som vinner.
        .background {
            shape
                .fill(Color.clear)
                .contentShape(shape)
                .onTapGesture(perform: onSelect)
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: TRV2.Radius.card, style: .continuous)
    }
}

/// De tre flikarna.
enum TRV2Tab: String, CaseIterable, Identifiable {
    case remote, watch, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .remote: return "Fjärr"
        case .watch: return "Titta"
        case .settings: return "Inställningar"
        }
    }

    var symbol: String {
        switch self {
        case .remote: return "appletvremote.gen4"
        case .watch: return "play.rectangle"
        case .settings: return "gearshape"
        }
    }

    /// Rubriken bredvid symbolen på varje flik.
    var screenTitle: String {
        switch self {
        case .remote: return "Remote"
        case .watch: return "Titta"
        case .settings: return "Inställningar"
        }
    }
}

/// Svävande flikrad, 62 hög, tre lika breda flikar.
struct TRTabBar: View {
    @Binding var selection: TRV2Tab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(TRV2Tab.allCases) { tab in
                let active = tab == selection
                VStack(spacing: 3) {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 19, weight: .medium))
                    Text(tab.title)
                        .font(TRV2.Font.label)
                }
                .foregroundStyle(active ? TRV2.Color.accent : TRV2.Color.textMuted)
                .frame(maxWidth: .infinity)
                .frame(height: TRV2.Size.tabBar - 10)
                .background {
                    if active {
                        RoundedRectangle(cornerRadius: TRV2.Radius.tabBar - 6,
                                         style: .continuous)
                            .fill(TRV2.Color.accent.opacity(0.12))
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    guard !active else { return }
                    TRHaptics.play(.selection)
                    withAnimation(TRV2.Motion.tab) { selection = tab }
                }
                .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(5)
        .frame(height: TRV2.Size.tabBar)
        .background(TRV2.Color.tabBar, in: shape)
        .overlay { shape.strokeBorder(Color.white.opacity(0.05), lineWidth: 1) }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: TRV2.Radius.tabBar, style: .continuous)
    }
}

/// Spelar nu, 58 hög, ovanför flikraden. Visas bara när appen äger en
/// session: aldrig för något TV:n spelar av sig själv.
struct TRNowPlaying: View {
    let title: String
    /// "Spelar på X · Cast"
    let detail: String
    var paused: Bool
    var onToggle: () -> Void
    var onOpen: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(TRV2.Color.field)
                .frame(width: 44, height: 34)
                .overlay {
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(TRV2.Color.textTertiary)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(TRV2.Font.row)
                    .foregroundStyle(TRV2.Color.text)
                    .lineLimit(1)
                Text(detail)
                    .font(TRV2.Font.caption)
                    .foregroundStyle(TRV2.Color.textMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button(action: onToggle) {
                Image(systemName: paused ? "play.fill" : "pause.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(TRV2.Color.text)
                    .frame(width: TRV2.Size.minHit, height: TRV2.Size.minHit)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: TRV2.Size.nowPlaying)
        .background(TRV2.Color.card, in: shape)
        .overlay { shape.strokeBorder(TRV2.Color.cardBorder, lineWidth: 1) }
        .background {
            shape.fill(Color.clear).contentShape(shape).onTapGesture(perform: onOpen)
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: TRV2.Radius.card, style: .continuous)
    }
}

/// Bladmeny med handtag, rubrik, stäng-knapp 40 och scrim bakom.
struct TRSheet<Content: View>: View {
    let title: String
    var onClose: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.white.opacity(0.18))
                .frame(width: 38, height: 4)
                .padding(.top, 10)

            HStack {
                Text(title)
                    .font(TRV2.Font.sheetTitle)
                    .foregroundStyle(TRV2.Color.text)
                Spacer(minLength: 12)
                Button {
                    TRHaptics.play(.soft)
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(TRV2.Color.textMuted)
                        .frame(width: TRV2.Size.sheetClose, height: TRV2.Size.sheetClose)
                        .background(TRV2.Color.field, in: Circle())
                }
                .accessibilityLabel("Stäng")
            }
            .padding(.horizontal, TRV2.Space.margin)
            .padding(.top, 14)
            .padding(.bottom, 16)

            content()
                .padding(.horizontal, TRV2.Space.margin)
                .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [TRV2.Color.sheetTop, TRV2.Color.sheetBottom],
                           startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: TRV2.Radius.sheet, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: TRV2.Radius.sheet, style: .continuous)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
        }
    }
}

/// Banner: kort med 3 pt vänsterkant i statusfärg, rubrik, text och
/// en eller två knappar 44 höga. Felet visas där det uppstod, och det finns
/// alltid minst en väg vidare.
struct TRBanner: View {
    let status: TRV2.Status
    let title: String
    let text: String
    var primary: (title: String, action: () -> Void)?
    var secondary: (title: String, action: () -> Void)?

    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(status.color)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(TRV2.Font.cardTitle)
                    .foregroundStyle(TRV2.Color.text)
                Text(text)
                    .font(TRV2.Font.body)
                    .lineSpacing(TRV2.Font.bodyLine)
                    .foregroundStyle(TRV2.Color.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if primary != nil || secondary != nil {
                    HStack(spacing: 10) {
                        if let primary {
                            TRPrimaryKey(title: primary.title, height: 44,
                                         onPress: primary.action)
                        }
                        if let secondary {
                            Button(action: secondary.action) {
                                Text(secondary.title)
                                    .font(TRV2.Font.row)
                                    .foregroundStyle(TRV2.Color.textMuted)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                                    .background(TRV2.Color.field,
                                                in: Capsule())
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
        .background(TRV2.Color.card, in: shape)
        .overlay { shape.strokeBorder(TRV2.Color.cardBorder, lineWidth: 1) }
        .clipShape(shape)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: TRV2.Radius.card, style: .continuous)
    }
}

/// Listgrupp med rader, min 56 höga.
struct TRListGroup<Content: View>: View {
    var label: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let label {
                Text(label.uppercased())
                    .font(TRV2.Font.label)
                    .tracking(0.6)
                    .foregroundStyle(TRV2.Color.textTertiary)
                    .padding(.leading, 4)
            }
            VStack(spacing: 0) {
                content()
            }
            .background(TRV2.Color.card, in: shape)
            .overlay { shape.strokeBorder(TRV2.Color.cardBorder, lineWidth: 1) }
            .clipShape(shape)
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: TRV2.Radius.card, style: .continuous)
    }
}

/// En rad: ikon 22, etikett, värde, och chevron eller toggle.
struct TRRow<Trailing: View>: View {
    let symbol: String?
    let label: String
    var value: String?
    var destructive: Bool = false
    var action: (() -> Void)?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(destructive ? TRV2.Color.errorText : TRV2.Color.textMuted)
                    .frame(width: 22)
            }
            Text(label)
                .font(TRV2.Font.row)
                .foregroundStyle(destructive ? TRV2.Color.errorText : TRV2.Color.text)
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(TRV2.Font.body)
                    .foregroundStyle(TRV2.Color.textMuted)
                    .lineLimit(1)
            }
            trailing()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .onTapGesture {
            guard let action else { return }
            TRHaptics.play(.selection)
            action()
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(TRV2.Color.divider)
                .frame(height: 1)
                .padding(.leading, symbol == nil ? 14 : 48)
        }
    }
}

extension TRRow where Trailing == TRChevron {
    init(symbol: String?, label: String, value: String? = nil,
         destructive: Bool = false, action: (() -> Void)? = nil) {
        self.init(symbol: symbol, label: label, value: value,
                  destructive: destructive, action: action) {
            TRChevron(hidden: action == nil)
        }
    }
}

struct TRChevron: View {
    var hidden: Bool = false

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(TRV2.Color.textTertiary)
            .opacity(hidden ? 0 : 1)
    }
}

/// Toggle 50 x 30, på = grön gradient.
struct TRToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Capsule()
            .fill(isOn
                  ? AnyShapeStyle(TRV2.KeySurface.okGradient)
                  : AnyShapeStyle(TRV2.Color.field))
            .frame(width: 50, height: 30)
            .overlay {
                Capsule().strokeBorder(Color.white.opacity(isOn ? 0.25 : 0.08), lineWidth: 1)
            }
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 24, height: 24)
                    .padding(.horizontal, 3)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            }
            .frame(minWidth: TRV2.Size.minHit, minHeight: TRV2.Size.minHit)
            .contentShape(Rectangle())
            .onTapGesture {
                TRHaptics.play(.medium)
                withAnimation(TRV2.Motion.status) { isOn.toggle() }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(isOn ? "på" : "av")
    }
}
