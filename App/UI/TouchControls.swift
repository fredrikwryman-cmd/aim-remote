import SwiftUI

// Knapparna i Touch-stil, byggda efter
// design/fran-claude-design/tech-rabbit-remote-leverans/direktiv/01-fjarr.md
// och tokens.json. Beteendet (tryck, repetition, haptik) är detsamma som i
// TRKey: samma gest, samma 350/120 ms-repetition och samma TRHaptics-anrop.
// Bara utseendet är nytt.

/// Den gröna ytan: toning, kant, inre topp- och bottenlinje och skugga.
private struct TouchSurface: ViewModifier {
    var radius: CGFloat
    var pressed: Bool
    var enabled: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let p = TR.D.Palette.of(scheme)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // Nedtryckt halveras skuggans radie och y. Inaktiv har ingen skugga.
        let shadowRadius = enabled ? (pressed ? p.touchShadowRadius / 2 : p.touchShadowRadius) : 0
        let shadowY = enabled ? (pressed ? p.touchShadowY / 2 : p.touchShadowY) : 0
        return content
            .background {
                shape
                    .fill(LinearGradient(stops: TR.D.touchStops,
                                         startPoint: .top, endPoint: .bottom))
                    // 6 % mörkare när knappen är nedtryckt.
                    .overlay { if pressed { shape.fill(TR.D.touchPressedOverlay) } }
                    .overlay { innerLines(shape) }
                    .overlay(shape.strokeBorder(TR.D.touchStroke, lineWidth: 1))
                    .shadow(color: enabled ? p.touchShadow : .clear,
                            radius: shadowRadius, x: 0, y: shadowY)
            }
    }

    /// Ljus linje längs översta innerkanten, mörk längs den nedersta.
    private func innerLines(_ shape: RoundedRectangle) -> some View {
        let p = TR.D.Palette.of(scheme)
        return VStack(spacing: 0) {
            Rectangle().fill(p.touchInnerTop).frame(height: TR.D.touchInnerTopHeight)
            Spacer(minLength: 0)
            Rectangle().fill(p.touchInnerBottom).frame(height: TR.D.touchInnerBottomHeight)
        }
        .clipShape(shape.inset(by: 1))
        .allowsHitTesting(false)
    }
}

/// Tryckbeteendet: samma gest och samma repetition som TRKey.
private struct TouchPress: ViewModifier {
    @Binding var pressed: Bool
    var repeats: Bool
    var action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var repeater: Timer?

    func body(content: Content) -> some View {
        content.gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard isEnabled, !pressed else { return }
                    pressed = true
                    TRHaptics.key()
                    action()
                    if repeats { startRepeat() }
                }
                .onEnded { _ in
                    pressed = false
                    stopRepeat()
                }
        )
    }

    private func startRepeat() {
        repeater?.invalidate()
        repeater = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { _ in
            Task { @MainActor in
                repeater = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { _ in
                    Task { @MainActor in
                        guard pressed else { return }
                        TRHaptics.repeated()
                        action()
                    }
                }
            }
        }
    }

    private func stopRepeat() {
        repeater?.invalidate()
        repeater = nil
    }
}

extension View {
    /// In 70 ms, ut 140 ms, easeOut. Med Minska rörelse ingen skala och
    /// högst 80 ms.
    fileprivate func touchPressAnimation(_ pressed: Bool, _ reduceMotion: Bool) -> some View {
        scaleEffect(reduceMotion ? 1 : (pressed ? TR.D.pressedScale : 1))
            .animation(reduceMotion
                       ? .easeOut(duration: 0.08)
                       : .easeOut(duration: pressed ? TR.D.pressedInMS : TR.D.pressedOutMS),
                       value: pressed)
    }
}

/// Grön Touch-knapp.
struct TouchKey<Label: View>: View {
    var width: CGFloat
    var height: CGFloat
    var radius: CGFloat
    var repeats: Bool = false
    var action: () -> Void
    @ViewBuilder var label: Label

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed = false

    var body: some View {
        label
            .foregroundStyle(TR.D.touchIcon)
            .frame(width: width, height: height)
            .modifier(TouchSurface(radius: radius, pressed: pressed, enabled: isEnabled))
            .opacity(isEnabled ? 1 : TR.D.disabledOpacity)
            .touchPressAnimation(pressed, reduceMotion)
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .modifier(TouchPress(pressed: $pressed, repeats: repeats, action: action))
            .accessibilityAddTraits(.isButton)
    }
}

/// Kanal- och Volym-vippan: en grön pelare med en tryckyta överst, en
/// etikett i mitten som inte går att trycka på, och en tryckyta nederst.
struct TouchRocker: View {
    var title: String
    var upLabel: String
    var downLabel: String
    var width: CGFloat
    var height: CGFloat
    var pressHeight: CGFloat
    var radius: CGFloat = TR.D.Radius.rocker
    var labelFont: SwiftUI.Font = TR.D.Font.rockerLabel
    var iconSize: CGFloat = 30
    var up: () -> Void
    var down: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var upPressed = false
    @State private var downPressed = false

    var body: some View {
        VStack(spacing: 0) {
            zone(up: true)
            // Etiketten är inte tryckbar och ligger mellan tryckytorna.
            Text(title)
                .font(labelFont)
                .trLabelScaling()
                .foregroundStyle(TR.D.touchIcon)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .frame(height: max(height - pressHeight * 2, 0))
                .allowsHitTesting(false)
            zone(up: false)
        }
        .frame(width: width, height: height)
        .modifier(TouchSurface(radius: radius,
                               pressed: upPressed || downPressed,
                               enabled: isEnabled))
        .opacity(isEnabled ? 1 : TR.D.disabledOpacity)
        .touchPressAnimation(upPressed || downPressed, reduceMotion)
    }

    private func zone(up isUp: Bool) -> some View {
        let pressed = isUp ? $upPressed : $downPressed
        return RemoteScreen.icon(isUp ? "chevron-upp-vippa" : "chevron-ned-vippa", iconSize)
            .foregroundStyle(TR.D.touchIcon)
            .frame(width: width, height: pressHeight)
            .contentShape(Rectangle())
            .modifier(TouchPress(pressed: pressed, repeats: true,
                                 action: isUp ? up : down))
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(isUp ? upLabel : downLabel)
    }
}

/// Ikon eller text utan knappyta: 123, mikrofon, tillbaka, hem.
struct TouchGhost<Label: View>: View {
    var width: CGFloat = TR.D.Size.ghostHit.width
    var height: CGFloat = TR.D.Size.ghostHit.height
    var action: () -> Void
    @ViewBuilder var label: Label

    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed = false

    var body: some View {
        label
            .foregroundStyle(TR.D.Palette.of(scheme).icon)
            .frame(width: max(width, TR.D.Size.minHit),
                   height: max(height, TR.D.Size.minHit))
            .contentShape(Rectangle())
            .opacity(isEnabled
                     ? (pressed ? TR.D.ghostPressedOpacity : 1)
                     : TR.D.disabledOpacity)
            .scaleEffect(reduceMotion ? 1 : (pressed ? TR.D.ghostPressedScale : 1))
            .animation(reduceMotion
                       ? .easeOut(duration: 0.08)
                       : .easeOut(duration: pressed ? TR.D.pressedInMS : TR.D.pressedOutMS),
                       value: pressed)
            .modifier(TouchPress(pressed: $pressed, repeats: false, action: action))
            .accessibilityAddTraits(.isButton)
    }
}

/// Strömknappen: rund yta med radiell toning, kant och skugga. Symbolen är
/// röd i båda teman.
struct TouchPowerKey: View {
    var size: CGFloat = TR.D.Size.power
    var action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed = false

    var body: some View {
        let p = TR.D.Palette.of(scheme)
        RemoteScreen.icon("strom", size * 27 / 55)
            .foregroundStyle(p.powerIcon)
            .frame(width: size, height: size)
            .background {
                Circle()
                    .fill(RadialGradient(stops: p.powerFill, center: p.powerCenter,
                                         startRadius: 0, endRadius: size * 0.78))
                    .overlay(Circle().strokeBorder(p.powerStroke, lineWidth: 1))
                    .shadow(color: isEnabled ? p.powerShadow : .clear, radius: 9, x: 0, y: 8)
            }
            .opacity(isEnabled ? 1 : TR.D.disabledOpacity)
            .touchPressAnimation(pressed, reduceMotion)
            .contentShape(Circle())
            .modifier(TouchPress(pressed: $pressed, repeats: false, action: action))
            .accessibilityAddTraits(.isButton)
    }
}

/// Anslut-knappen i statusraden när TV:n inte är ansluten.
struct TouchConnectPill: View {
    var title: String
    var action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed = false

    var body: some View {
        let p = TR.D.Palette.of(scheme)
        let dark = scheme == .dark
        let size = dark ? TR.D.Size.connectDark : TR.D.Size.connectLight
        let radius = dark ? TR.D.Radius.connectDark : TR.D.Radius.connectLight
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return Text(title)
            .font(TR.D.Font.connect)
            .tracking(TR.D.Font.connectTracking)
            .trLabelScaling()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(p.connectText)
            .frame(minWidth: size.width, minHeight: size.height)
            .padding(.horizontal, 10)
            .background(shape.fill(p.connectFill))
            .overlay(shape.strokeBorder(p.connectStroke, lineWidth: 1))
            .opacity(isEnabled ? 1 : TR.D.disabledOpacity)
            // Utökad tryckyta 8 pt runt om.
            .padding(8)
            .contentShape(Rectangle())
            .scaleEffect(reduceMotion ? 1 : (pressed ? 0.97 : 1))
            .animation(reduceMotion
                       ? .easeOut(duration: 0.08)
                       : .easeOut(duration: pressed ? TR.D.pressedInMS : TR.D.pressedOutMS),
                       value: pressed)
            .modifier(TouchPress(pressed: $pressed, repeats: false, action: action))
            .accessibilityAddTraits(.isButton)
    }
}

/// Flikfältet: ingen container, två flikar à halva bredden, understrykning
/// under den aktiva.
struct TouchTabBar: View {
    @Binding var selection: MainTab
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            // Ikonerna är leveransens egna, ritade som vektorer i
            // tillgångarna. Fjärr har en egen bild för valt läge.
            item(.remote, icon: "flik-fjarr-inaktiv", selectedIcon: "flik-fjarr-aktiv",
                 title: "Fjärr")
            item(.settings, icon: "flik-installningar", selectedIcon: "flik-installningar",
                 title: "Inställningar")
        }
        .frame(height: TR.D.Space.tabBarHeight, alignment: .top)
        .padding(.leading, TR.D.Space.tabLeading)
        .padding(.trailing, TR.D.Space.tabTrailing)
    }

    private func item(_ tab: MainTab, icon: String, selectedIcon: String,
                      title: String) -> some View {
        let p = TR.D.Palette.of(scheme)
        let selected = selection == tab
        return Button {
            guard selection != tab else { return }
            TRHaptics.selection()
            withAnimation(.easeInOut(duration: TRMotion.swap)) { selection = tab }
        } label: {
            VStack(spacing: 0) {
                Image(selected ? selectedIcon : icon)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: TR.D.Size.tabGlyph, height: TR.D.Size.tabGlyph)
                    .foregroundStyle(selected ? p.tabIconActive : p.tabInactive)
                Text(title)
                    .font(selected ? TR.D.Font.tabActive : TR.D.Font.tab)
                    .tracking(TR.D.Font.tabTracking)
                    .trLabelScaling()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(height: 20)
                    .padding(.top, TR.D.Space.tabGlyphToText)
                RoundedRectangle(cornerRadius: TR.D.Radius.tabUnderline, style: .continuous)
                    .fill(selected ? p.tabActive : .clear)
                    .frame(width: TR.D.Size.tabUnderline.width,
                           height: TR.D.Size.tabUnderline.height)
                    .padding(.top, TR.D.Space.tabTextToUnderline)
                Spacer(minLength: 0)
            }
            .padding(.top, TR.D.Space.tabPadTop)
            .foregroundStyle(selected ? p.tabActive : p.tabInactive)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(TRPressStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
