import SwiftUI

/// Fredriks AI-knapp i fjärrens huvud.
///
/// Byggd efter design/ai-knapp/ai-knapp.html, som är facit för utseende och
/// rörelse. Varje mått och varje tid nedan står i facitets CSS, med regeln
/// angiven i kommentaren.
///
/// Sovläge: tre vita prickar och texten AI.
/// Aktivt läge: AI glider in bakom prickarna, krymper, blir suddig och tonar
/// bort, medan prickarna flyttar sig åt höger och växer till gröna staplar
/// som spelar upp och ned.
///
/// Knappen har ingen form runt sig, precis som 123 och mikrofonen.
@MainActor
struct TRAIButton: View {
    /// Sant medan låtigenkänningen lyssnar.
    var active: Bool
    var action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // .bars span { width:8px; border-radius:4px; height:8px }
    private static let dot: CGFloat = 8
    private static let dotRadius: CGFloat = 4
    // .bars { gap:5px; height:44px }
    private static let dotGap: CGFloat = 5
    private static let barsHeight: CGFloat = 44
    private static let barsWidth: CGFloat = dot * 3 + dotGap * 2   // 34
    // .ai { gap:9px; padding:8px 4px }
    private static let labelGap: CGFloat = 9
    private static let padV: CGFloat = 8
    private static let padH: CGFloat = 4
    // .lbl { font-size:27px; letter-spacing:-.02em }
    private static let labelSize: CGFloat = 27
    private static let labelTracking: CGFloat = -0.02 * 27
    // .on .bars { transform:translateX(22px) }
    private static let barsShift: CGFloat = 22
    // .on .lbl { transform:translateX(-30px) scale(.6); opacity:0; filter:blur(3px) }
    private static let labelShift: CGFloat = 30
    private static let labelScale: CGFloat = 0.6
    private static let labelBlur: CGFloat = 3
    // transition: transform .55s cubic-bezier(.2,.8,.2,1), opacity .45s,
    // filter .45s; background .3s, box-shadow .3s
    private static let slide: Double = 0.55
    private static let fade: Double = 0.45
    private static let tint: Double = 0.3
    // @keyframes eq { 0%,100% { height:14px } 50% { height:44px } }
    private static let low: CGFloat = 14
    private static let high: CGFloat = 44
    /// Varje stapels varv, och hur långt in i varvet den börjar. Facit:
    /// .9s utan förskjutning, .7s med -.3s, 1.1s med -.6s. En negativ
    /// fördröjning i CSS betyder att varvet redan hunnit så långt, så
    /// förskjutningen läggs till tiden.
    private static let spans: [(cycle: Double, offset: Double)] = [
        (0.9, 0.0), (0.7, 0.3), (1.1, 0.6)
    ]

    /// Hela knappens höjd, så att den som placerar den vet vad den tar.
    static var height: CGFloat { barsHeight + padV * 2 }   // 60
    /// Staplarnas mitt, räknat från knappens vänsterkant i sovläge, så att
    /// pratbubblan vet var den ska peka.
    static var barsCenterX: CGFloat { padH + barsWidth / 2 }   // 21

    private var slideCurve: Animation {
        .timingCurve(0.2, 0.8, 0.2, 1, duration: Self.slide)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Self.labelGap) {
                // Prickarna ligger över texten, som i facit: z-index 2 mot 1.
                bars
                    .offset(x: active ? Self.barsShift : 0)
                    .animation(reduceMotion ? nil : slideCurve, value: active)
                    .zIndex(2)

                Text("AI")
                    .font(.custom("Archivo-Black", size: Self.labelSize))
                    .tracking(Self.labelTracking)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize()
                    .opacity(active ? 0 : 1)
                    .blur(radius: active ? Self.labelBlur : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: Self.fade),
                               value: active)
                    .scaleEffect(active ? Self.labelScale : 1)
                    .offset(x: active ? -Self.labelShift : 0)
                    .animation(reduceMotion ? nil : slideCurve, value: active)
                    .zIndex(1)
            }
            .padding(.vertical, Self.padV)
            .padding(.horizontal, Self.padH)
            .contentShape(Rectangle())
        }
        .buttonStyle(TRPressStyle())
        .accessibilityLabel("Känn igen låten")
    }

    // MARK: - Staplarna

    /// Med Minska rörelse spelar staplarna inte: de står gröna och stilla på
    /// sin vilohöjd, precis som facitets @media-regel ger.
    @ViewBuilder
    private var bars: some View {
        if active && !reduceMotion {
            TimelineView(.animation) { timeline in
                row(timeline.date.timeIntervalSinceReferenceDate)
            }
        } else {
            row(nil)
        }
    }

    /// En rad med tre staplar. Utan tid står de på vilohöjden 8 pt.
    private func row(_ time: Double?) -> some View {
        HStack(spacing: Self.dotGap) {
            bar(Self.bar(0, at: time))
            bar(Self.bar(1, at: time))
            bar(Self.bar(2, at: time))
        }
        .frame(width: Self.barsWidth, height: Self.barsHeight)
    }

    private func bar(_ height: CGFloat) -> some View {
        let green = TR.D.Palette.of(scheme).accent
        // box-shadow: 0 0 10px rgba(...,.9), 0 0 22px rgba(...,.45).
        // CSS-oskärpa är ungefär dubbla SwiftUIs radie.
        return RoundedRectangle(cornerRadius: Self.dotRadius, style: .continuous)
            .fill(active ? green : Color.white)
            .frame(width: Self.dot, height: height)
            .shadow(color: active ? green.opacity(0.9) : .clear, radius: 5)
            .shadow(color: active ? green.opacity(0.45) : .clear, radius: 11)
            .animation(reduceMotion ? nil : .easeInOut(duration: Self.tint), value: active)
    }

    /// Stapelns höjd vid en viss tidpunkt. Utan tid: vilohöjden.
    private static func bar(_ index: Int, at time: Double?) -> CGFloat {
        guard let time else { return dot }
        let span = spans[index]
        let phase = (time + span.offset).truncatingRemainder(dividingBy: span.cycle) / span.cycle
        // 0 % och 100 % är låg, 50 % är hög, med mjuk in- och utgång åt
        // båda hållen, som ease-in-out mellan facitets bildrutor.
        let up = phase < 0.5 ? phase / 0.5 : (1 - phase) / 0.5
        let eased = up * up * (3 - 2 * up)
        return low + (high - low) * eased
    }
}
