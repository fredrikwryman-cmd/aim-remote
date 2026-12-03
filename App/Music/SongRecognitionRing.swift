import SwiftUI

// ===========================================================================
// Ringen på skärmen Låtigenkänning.
//
// Måtten och färgerna kommer ur facits `ringSVG()`: 64 streck i en ruta på
// 270 × 270, mitten i (135, 135), innerradie 104, streckbredd 5,5 med runda
// ändar. Rörelsen kommer ur facits `animRing()`: stilla i vila, vågande vid
// lyssning, lugnt andande vid träff, dämpad vid fel.
// ===========================================================================

enum TRRing {
    static let count = 64
    static let box: CGFloat = 270
    static let center = CGPoint(x: 135, y: 135)
    static let inner: CGFloat = 104
    static let width: CGFloat = 5.5
    /// Mitten (.core).
    static let coreSide: CGFloat = 156
    /// Märket med krysset i läge 04 (.badge).
    static let badgeSide: CGFloat = 50
    static let badgeTop: CGFloat = 6

    enum Mode {
        case idle, listen, hit, error
    }

    /// Strecklängden för streck `index` vid tiden `seconds`, ur animRing().
    static func length(_ mode: Mode, _ index: Int, _ seconds: Double) -> CGFloat {
        let i = Double(index)
        switch mode {
        case .listen:
            let wave = sin(i * 0.55 + seconds * 5.2) * 14
                + sin(i * 1.7 - seconds * 3.1) * 10
                + sin(i * 0.21 + seconds * 1.3) * 6
            return CGFloat(8 + max(0, wave))
        case .hit:
            return CGFloat(13 + sin(i * 0.4 + seconds * 2.2) * 3)
        case .idle, .error:
            return 11
        }
    }

    /// Minska rörelse: strecken står stilla. Lyssningsläget står på 18, de
    /// andra på sin egen vilolängd (animRing: `if(reduce)len=…?18:len`).
    static func still(_ mode: Mode, _ index: Int) -> CGFloat {
        mode == .listen ? 18 : length(mode, index, 0)
    }

    /// Vid lyssning följer streckets genomskinlighet dess längd.
    static func opacity(_ length: CGFloat) -> Double {
        0.35 + min(1, Double(length) / 26) * 0.65
    }
}

@MainActor
struct SongRecognitionRing<Core: View>: View {
    var mode: TRRing.Mode
    /// Sant när mitten visar ett omslag: då är kanten tjockare och grön
    /// (facits `.core.cov`).
    var cover: Bool = false
    /// Märket med krysset ovanför mitten, i läge 04.
    var badge: Bool = false
    @ViewBuilder var core: () -> Core

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var moving: Bool {
        !reduceMotion && (mode == .listen || mode == .hit)
    }

    var body: some View {
        ZStack {
            if moving {
                TimelineView(.animation) { timeline in
                    ticks(timeline.date.timeIntervalSinceReferenceDate)
                }
            } else {
                ticks(nil)
            }
            centre
            if badge { badgeView }
        }
        .frame(width: TRRing.box, height: TRRing.box)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    // MARK: - Strecken

    @ViewBuilder
    private func ticks(_ time: Double?) -> some View {
        if mode == .hit {
            // Facits filter: en suddig kopia under den skarpa (feMerge).
            ZStack {
                canvas(time).blur(radius: 2.2)
                canvas(time)
            }
        } else {
            canvas(time)
        }
    }

    private func canvas(_ time: Double?) -> some View {
        let colors = TRSongColors.of(scheme)
        let ringMode = mode
        return Canvas { context, _ in
            for index in 0..<TRRing.count {
                let angle = Double(index) / Double(TRRing.count) * 2 * .pi - .pi / 2
                let length = time.map { TRRing.length(ringMode, index, $0) }
                    ?? TRRing.still(ringMode, index)
                var path = Path()
                path.move(to: CGPoint(
                    x: TRRing.center.x + CGFloat(cos(angle)) * TRRing.inner,
                    y: TRRing.center.y + CGFloat(sin(angle)) * TRRing.inner))
                path.addLine(to: CGPoint(
                    x: TRRing.center.x + CGFloat(cos(angle)) * (TRRing.inner + length),
                    y: TRRing.center.y + CGFloat(sin(angle)) * (TRRing.inner + length)))

                let shade: Color
                switch ringMode {
                case .idle:
                    shade = colors.tick.opacity(colors.tickOpacity)
                case .error:
                    shade = colors.error.opacity(colors.errorOpacity)
                case .listen:
                    shade = colors.accent.opacity(TRRing.opacity(length))
                case .hit:
                    shade = colors.accent
                }
                context.stroke(path, with: .color(shade),
                               style: StrokeStyle(lineWidth: TRRing.width, lineCap: .round))
            }
        }
        .frame(width: TRRing.box, height: TRRing.box)
    }

    // MARK: - Mitten

    private var centre: some View {
        let colors = TRSongColors.of(scheme)
        let shape = Circle()
        return shape
            .fill(RadialGradient(
                stops: [.init(color: colors.coreInner, location: 0),
                        .init(color: colors.coreOuter, location: 0.7)],
                center: UnitPoint(x: 0.5, y: 0.35),
                startRadius: 0,
                // Facit: `circle at 50% 35%` med standardutbredning, alltså
                // till det hörn som ligger längst bort.
                endRadius: 127.9))
            .overlay {
                core()
                    .frame(width: TRRing.coreSide, height: TRRing.coreSide)
                    .clipShape(shape)
            }
            .overlay {
                shape.strokeBorder(colors.accent.opacity(cover ? 0.45 : 0.3),
                                   lineWidth: cover ? 2 : 1)
            }
            .frame(width: TRRing.coreSide, height: TRRing.coreSide)
            .shadow(color: cover ? colors.accent.opacity(0.25) : .black.opacity(0.45),
                    radius: cover ? 15 : 20)
    }

    private var badgeView: some View {
        let colors = TRSongColors.of(scheme)
        return Circle()
            .fill(colors.badge)
            .overlay { Circle().strokeBorder(colors.accent, lineWidth: 2) }
            .overlay { TRSongIcon.check(.white, side: 26, width: 3) }
            .frame(width: TRRing.badgeSide, height: TRRing.badgeSide)
            .shadow(color: colors.accent.opacity(0.6), radius: 11)
            .position(x: TRRing.box / 2,
                      y: TRRing.badgeTop + TRRing.badgeSide / 2)
            .frame(width: TRRing.box, height: TRRing.box)
    }
}
