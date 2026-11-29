import SwiftUI

// Komponenterna i SPEC §3: TRV2Key, TRPrimaryKey, TRPowerKey och TRV2Rocker.
// Styrringen ligger i TRV2Pad.swift.

/// Tangent med ytan i §1 och trycket i §2. Ikon 20 till 22, valfri höjd.
struct TRV2Key<Label: View>: View {
    var height: CGFloat = TRV2.Size.utilKey
    /// Pill i stället för radie 18. Används av mediaraden och vippor.
    var pill: Bool = false
    var enabled: Bool = true
    /// Tangenter som upprepar vid håll: pilar och volym.
    var repeats: Bool = false
    var onPress: () -> Void
    @ViewBuilder var label: () -> Label

    @StateObject private var press = TRPressState()

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: pill ? TRV2.Radius.pill(height) : TRV2.Radius.key,
                         style: .continuous)
    }

    var body: some View {
        ZStack {
            TRGlow(shape: shape, visible: press.isGlowing)
            TRSurface(shape: shape, pressed: press.isPressed)
            label()
                .foregroundStyle(TRV2.Color.text)
        }
        .frame(height: height)
        .opacity(enabled ? 1 : 0.32)
        .animation(TRV2.Motion.Glow.fadeOut, value: press.isGlowing)
        .trPress(press, enabled: enabled, onDown: onPress,
                 repeating: repeats ? onPress : nil)
        // Anslutningen föll eller appen gick i bakgrunden: släpp genast.
        .onChange(of: enabled) { still in
            if !still { press.cancel() }
        }
    }
}

extension TRV2Key where Label == TRV2KeyIcon {
    /// Tangent med en systemsymbol, 20 till 22 enligt facit.
    init(symbol: String,
         size: CGFloat = 21,
         height: CGFloat = TRV2.Size.utilKey,
         pill: Bool = false,
         enabled: Bool = true,
         repeats: Bool = false,
         onPress: @escaping () -> Void) {
        self.init(height: height, pill: pill, enabled: enabled,
                  repeats: repeats, onPress: onPress) {
            TRV2KeyIcon(symbol: symbol, size: size)
        }
    }
}

struct TRV2KeyIcon: View {
    let symbol: String
    var size: CGFloat = 21

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
    }
}

/// Grön variant. OK och primärknappar, 52 höga och pill.
struct TRPrimaryKey: View {
    var title: String
    var height: CGFloat = TRV2.Size.primaryButton
    var enabled: Bool = true
    var onPress: () -> Void

    @StateObject private var press = TRPressState()

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: TRV2.Radius.pill(height), style: .continuous)
    }

    var body: some View {
        ZStack {
            TRGlow(shape: shape, visible: press.isGlowing)
            TRSurface(shape: shape, pressed: press.isPressed, isPrimary: true)
            Text(title)
                .font(TRV2.Font.row)
                .foregroundStyle(Color.black.opacity(0.88))
        }
        .frame(height: height)
        .opacity(enabled ? 1 : 0.32)
        .animation(TRV2.Motion.Glow.fadeOut, value: press.isGlowing)
        .trPress(press, enabled: enabled, onDown: onPress)
    }
}

/// TRV2Key med strömsymbolen i rött och röd glöd. Röd är enda stället där
/// strömsymbolen får färg: den betyder inte fel här, den ÄR strömknappen.
struct TRPowerKey: View {
    var size: CGFloat = TRV2.Size.power
    var enabled: Bool = true
    var onPress: () -> Void

    @StateObject private var press = TRPressState()

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: TRV2.Radius.pill(size), style: .continuous)
    }

    var body: some View {
        ZStack {
            TRGlow(shape: shape, visible: press.isGlowing, color: TRV2.Color.power)
            TRSurface(shape: shape, pressed: press.isPressed)
            Image(systemName: "power")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(TRV2.Color.power)
        }
        .frame(width: size, height: size)
        .frame(minWidth: TRV2.Size.minHit, minHeight: TRV2.Size.minHit)
        .opacity(enabled ? 1 : 0.32)
        .animation(TRV2.Motion.Glow.fadeOut, value: press.isGlowing)
        .trPress(press, enabled: enabled, onDown: onPress)
        .accessibilityLabel("Av och på")
    }
}

/// Liggande vippa, 56 hög och pill.
///
/// Ett stycke som tippar 3 grader kring mittaxeln åt tryckt sida. Två
/// träffytor, vänster och höger halva ända till mitten. Etiketten ligger
/// centrerad ovanpå och är inte träffbar. Inga synliga segment.
struct TRV2Rocker: View {
    var label: String
    var leftSymbol: String
    var rightSymbol: String
    var height: CGFloat = TRV2.Size.rocker
    var enabled: Bool = true
    /// Volym och pilar upprepar vid håll.
    var repeats: Bool = true
    var onLeft: () -> Void
    var onRight: () -> Void

    @StateObject private var press = TRPressState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: TRV2.Radius.pill(height), style: .continuous)
    }

    var body: some View {
        ZStack {
            TRGlow(shape: shape,
                   visible: press.isGlowing,
                   offset: press.side?.glowOffset ?? .zero)

            TRSurface(shape: shape,
                      pressed: press.isPressed,
                      darkenFrom: press.side)
                .trTilt(press.side, reduceMotion: reduceMotion)

            // Symbolerna och etiketten, ovanpå och utan träffyta.
            HStack {
                Image(systemName: leftSymbol)
                    .font(.system(size: 18, weight: .semibold))
                Spacer()
                Image(systemName: rightSymbol)
                    .font(.system(size: 18, weight: .semibold))
            }
            .foregroundStyle(TRV2.Color.text)
            .padding(.horizontal, 18)
            .allowsHitTesting(false)

            Text(label)
                .font(TRV2.Font.label)
                .foregroundStyle(TRV2.Color.textMuted)
                .allowsHitTesting(false)

            // Träffytorna: varje halva ända till mitten.
            HStack(spacing: 0) {
                half(.left, action: onLeft)
                half(.right, action: onRight)
            }
        }
        .frame(height: height)
        .opacity(enabled ? 1 : 0.32)
        .animation(TRV2.Motion.Glow.fadeOut, value: press.isGlowing)
        .animation(TRV2.Motion.pressIn, value: press.side)
        .onChange(of: enabled) { still in
            if !still { press.cancel() }
        }
    }

    private func half(_ side: TRPressSide, action: @escaping () -> Void) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .trPress(press, side: side, enabled: enabled, onDown: action,
                     repeating: repeats ? action : nil)
    }
}
