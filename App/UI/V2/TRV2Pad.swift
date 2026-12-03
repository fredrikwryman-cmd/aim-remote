import SwiftUI

// Styrringen ur SPEC §3 och §2.
//
// Oval 350 x 250. Fyra träffytor som trianglar från centrum till hörnen,
// klippta av ovalen. OK som oval 136 x 92 i mitten med egen träffyta.
// Avdelare 2 pt i #0E1519 från OK:s kant mot ovalens kant.
//
// Trianglarna klippta av ovalen är precis en elliptisk sektor, så formen
// ritas som en sektor i stället för att klippa en triangel. Då stämmer både
// det som syns och det som går att träffa, utan att en tryckning strax
// utanför ovalen fångas av en osynlig triangelspets.

/// En elliptisk sektor: centrum plus bågen mellan två diagonaler.
struct TRPadSector: Shape {
    let side: TRPressSide

    func path(in rect: CGRect) -> Path {
        // Parametervinkel: 0 höger, 90 nedåt, 180 vänster, 270 uppåt.
        let span: (start: Double, end: Double)
        switch side {
        case .right: span = (-45, 45)
        case .down: span = (45, 135)
        case .left: span = (135, 225)
        case .up: span = (225, 315)
        case .center: span = (0, 360)
        }
        var path = Path()
        path.move(to: .zero)
        path.addArc(center: .zero,
                    radius: 1,
                    startAngle: .degrees(span.start),
                    endAngle: .degrees(span.end),
                    clockwise: false)
        path.closeSubpath()
        // Enhetscirkeln skalas till ovalens halvaxlar och flyttas till mitten.
        return path
            .applying(CGAffineTransform(scaleX: rect.width / 2, y: rect.height / 2))
            .applying(CGAffineTransform(translationX: rect.midX, y: rect.midY))
    }
}

/// Avdelarna: fyra streck längs diagonalerna, från OK:s kant mot ovalens.
private struct TRPadDividers: Shape {
    let ok: CGSize

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        // Diagonalriktningarna i ovalens eget skalade rum.
        let directions: [(Double, Double)] = [(1, 1), (-1, 1), (-1, -1), (1, -1)]
        for (sx, sy) in directions {
            let unit = CGPoint(x: sx / 2.0.squareRoot(), y: sy / 2.0.squareRoot())
            let from = CGPoint(x: center.x + unit.x * ok.width / 2,
                               y: center.y + unit.y * ok.height / 2)
            let to = CGPoint(x: center.x + unit.x * rect.width / 2,
                             y: center.y + unit.y * rect.height / 2)
            path.move(to: from)
            path.addLine(to: to)
        }
        return path
    }
}

/// Styrringen: fyra riktningar plus OK.
struct TROvalPad: View {
    var size: CGSize = TRV2.Size.ovalPad
    var enabled: Bool = true
    var onUp: () -> Void
    var onDown: () -> Void
    var onLeft: () -> Void
    var onRight: () -> Void
    var onOK: () -> Void

    @StateObject private var ring = TRPressState()
    @StateObject private var ok = TRPressState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var okSize: CGSize {
        // OK krymper med ringen, men aldrig under träffytan.
        let scale = min(size.width / TRV2.Size.ovalPad.width,
                        size.height / TRV2.Size.ovalPad.height)
        return CGSize(width: max(TRV2.Size.okOval.width * scale, TRV2.Size.minHit),
                      height: max(TRV2.Size.okOval.height * scale, TRV2.Size.minHit))
    }

    var body: some View {
        ZStack {
            TRGlow(shape: Ellipse(),
                   visible: ring.isPressed,
                   offset: ring.side?.glowOffset ?? .zero)

            // Ringens yta, avdelare och pilar. Ingen träffyta här: den
            // ligger i sektorerna nedan, som har ovalens form.
            ZStack {
                TRSurface(shape: Ellipse(),
                          pressed: false,
                          darkenFrom: ring.side)

                TRPadDividers(ok: okSize)
                    .stroke(TRV2.Color.padDivider, lineWidth: 2)

                arrows
            }
            .trTilt(ring.side, reduceMotion: reduceMotion)
            .allowsHitTesting(false)

            // De fyra riktningarnas träffytor.
            sectors

            // OK ligger överst, annars skulle sektorerna täcka mitten. Den
            // tippar med samma värde som ringen, så den följer med ändå.
            okButton
                .trTilt(ring.side, reduceMotion: reduceMotion)
        }
        .frame(width: size.width, height: size.height)
        .opacity(enabled ? 1 : 0.32)
        .animation(TRV2.Motion.Glow.fadeOut, value: ring.isPressed)
        .animation(TRV2.Motion.pressIn, value: ring.side)
        .onChange(of: enabled) { still in
            if !still { ring.cancel(); ok.cancel() }
        }
    }

    private var arrows: some View {
        ZStack {
            arrow("chevron.up", x: 0, y: -(size.height / 2 - 30))
            arrow("chevron.down", x: 0, y: size.height / 2 - 30)
            arrow("chevron.left", x: -(size.width / 2 - 34), y: 0)
            arrow("chevron.right", x: size.width / 2 - 34, y: 0)
        }
        .allowsHitTesting(false)
    }

    private func arrow(_ symbol: String, x: CGFloat, y: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(TRV2.Color.text)
            .offset(x: x, y: y)
    }

    private var okButton: some View {
        ZStack {
            TRGlow(shape: Ellipse(), visible: ok.isPressed)
            TRSurface(shape: Ellipse(), pressed: ok.isPressed, isPrimary: true)
            Text("OK")
                .font(TRV2.Font.ok)
                .foregroundStyle(Color.black.opacity(0.88))
                .allowsHitTesting(false)
        }
        .frame(width: okSize.width, height: okSize.height)
        .animation(TRV2.Motion.Glow.fadeOut, value: ok.isPressed)
        .trPress(ok, enabled: enabled, onDown: onOK)
    }

    /// Fyra sektorer. Pilarna upprepar vid håll, enligt §2.
    private var sectors: some View {
        ZStack {
            sector(.up, action: onUp)
            sector(.down, action: onDown)
            sector(.left, action: onLeft)
            sector(.right, action: onRight)
        }
    }

    private func sector(_ side: TRPressSide, action: @escaping () -> Void) -> some View {
        TRPadSector(side: side)
            .fill(Color.clear)
            .contentShape(TRPadSector(side: side))
            .trPress(ring, side: side, enabled: enabled,
                     onDown: action, repeating: action)
    }
}
