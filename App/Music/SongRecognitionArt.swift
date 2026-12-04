import SwiftUI

// ===========================================================================
// Delarna skärmen Låtigenkänning är byggd av: färgerna, Archivo-graderna,
// ikonerna och stapelmätaren.
//
// Allt är hämtat ur facit design/latigenkanning/latigenkanning.html. CSS:en
// ger mått, färger och former; PAL ger ikonernas färger; ikonerna är facits
// egna SVG-banor, skrivna av koordinat för koordinat i samma rutnät
// (viewBox) och skalade därifrån.
//
// Det appens tokens redan har — grönt, textfärgerna — tas ur dem (steg 1).
// Ytorna facit har egna värden för (kort, linjer, glas, ringens streck)
// står med facits värden.
// ===========================================================================

// MARK: - Färgerna

struct TRSongColors {
    /// Facits --ink: appens textPrimary.
    var ink: Color
    /// Facits --mut: appens textSecondary.
    var muted: Color
    /// Facits --g: appens accent.
    var accent: Color
    /// Facits --gt: appens tabActive (samma värden i båda teman).
    var accentText: Color
    var line: Color
    var glass: Color
    var card: Color
    var switchOff: Color
    var badge: Color
    /// Ringens streck i vila.
    var tick: Color
    var tickOpacity: Double
    /// Ringens streck vid fel.
    var error: Color
    var errorOpacity: Double
    /// Mitten (.core): toningens två färger.
    var coreInner: Color
    var coreOuter: Color
    /// Texten på en grön knapp (PAL.on).
    var buttonInk: Color
    /// Kryssets färg i den gröna cirkeln (PAL.ck).
    var checkInk: Color
    /// Ikonfärgen i de stora felikonerna (PAL.icm).
    var iconMuted: Color
    /// Ytan bakom frågetecknet i ikonen för ingen träff (PAL.coreS).
    var coreShadow: Color
    /// Facits --mini: minispelarens yta.
    var mini: Color
    /// Facits PAL.ply: paus-, spela- och nästa-ikonen i minispelaren och i
    /// spellistans rader.
    var playerInk: Color

    static func of(_ scheme: ColorScheme) -> TRSongColors {
        scheme == .dark ? .dark : .light
    }

    static let dark: TRSongColors = {
        let tokens = TR.D.Palette.dark
        return TRSongColors(
            ink: tokens.textPrimary,
            muted: tokens.textSecondary,
            accent: tokens.accent,
            accentText: tokens.tabActive,
            line: Color(hex: 0xFFFFFF, opacity: 0.09),
            glass: Color(hex: 0xFFFFFF, opacity: 0.045),
            card: Color(hex: 0x141C21, opacity: 0.72),
            switchOff: Color(hex: 0x2B353C),
            badge: Color(hex: 0x0E3B22),
            tick: Color(hex: 0x1F8A48),
            tickOpacity: 0.75,
            error: Color(hex: 0x1E6A3D),
            errorOpacity: 0.6,
            coreInner: Color(hex: 0x2FE06E, opacity: 0.10),
            coreOuter: Color(hex: 0x081410, opacity: 0.85),
            buttonInk: Color(hex: 0x05230F),
            checkInk: Color(hex: 0x062B14),
            iconMuted: Color(hex: 0x9FC0AE),
            coreShadow: Color(hex: 0x0B1712),
            mini: Color(hex: 0x14221E, opacity: 0.95),
            playerInk: Color(hex: 0xFFFFFF))
    }()

    static let light: TRSongColors = {
        let tokens = TR.D.Palette.light
        return TRSongColors(
            ink: tokens.textPrimary,
            muted: tokens.textSecondary,
            accent: tokens.accent,
            accentText: tokens.tabActive,
            line: Color(hex: 0x111417, opacity: 0.08),
            glass: Color(hex: 0xFFFFFF, opacity: 0.55),
            card: Color(hex: 0xF7F8F9, opacity: 0.72),
            switchOff: Color(hex: 0xD5DAE0),
            badge: Color(hex: 0x1FB24E),
            tick: Color(hex: 0x1FB24E),
            tickOpacity: 0.45,
            error: Color(hex: 0x646C75),
            errorOpacity: 0.35,
            coreInner: Color(hex: 0x1FB24E, opacity: 0.08),
            coreOuter: Color(hex: 0xFFFFFF, opacity: 0.85),
            buttonInk: Color(hex: 0x05230F),
            checkInk: Color(hex: 0xFFFFFF),
            iconMuted: Color(hex: 0x646C75),
            coreShadow: Color(hex: 0xEEF1F6),
            mini: Color(hex: 0xFFFFFF, opacity: 0.96),
            playerInk: Color(hex: 0x111417))
    }()
}

// MARK: - Typsnittet

/// Archivo, som i facit (`font: … Archivo`). Filerna ligger redan i appen.
enum TRSongFont {
    static func regular(_ size: CGFloat) -> Font { .custom("Archivo-Regular", size: size) }
    static func medium(_ size: CGFloat) -> Font { .custom("Archivo-Medium", size: size) }
    static func semibold(_ size: CGFloat) -> Font { .custom("Archivo-SemiBold", size: size) }
    static func bold(_ size: CGFloat) -> Font { .custom("Archivo-Bold", size: size) }
}

// MARK: - Banor ur facits SVG

enum TRSongPath {
    static func lines(_ points: [CGPoint], closed: Bool = false) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        if closed { path.closeSubpath() }
        return path
    }

    /// En cirkelbåge angiven som i SVG: 0 grader till höger, växande medurs.
    /// Ritas som en tät polylinje, så att inget hänger på hur en
    /// medurs-flagga tolkas.
    static func arc(center: CGPoint, radius: CGFloat,
                    from: Double, to: Double) -> Path {
        var path = Path()
        let steps = 60
        for step in 0...steps {
            let degrees = from + (to - from) * Double(step) / Double(steps)
            let radians = degrees * .pi / 180
            let point = CGPoint(x: center.x + CGFloat(cos(radians)) * radius,
                                y: center.y + CGFloat(sin(radians)) * radius)
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    static func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                               width: radius * 2, height: radius * 2))
    }

    static func stroke(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }
}

extension GraphicsContext {
    mutating func trLine(_ points: [CGPoint], _ color: Color, _ width: CGFloat) {
        stroke(TRSongPath.lines(points), with: .color(color),
               style: TRSongPath.stroke(width))
    }

    mutating func trFill(_ points: [CGPoint], _ color: Color) {
        fill(TRSongPath.lines(points, closed: true), with: .color(color))
    }

    mutating func trArc(_ center: CGPoint, _ radius: CGFloat,
                        _ from: Double, _ to: Double,
                        _ color: Color, _ width: CGFloat) {
        stroke(TRSongPath.arc(center: center, radius: radius, from: from, to: to),
               with: .color(color), style: TRSongPath.stroke(width))
    }

    mutating func trDot(_ center: CGPoint, _ radius: CGFloat, _ color: Color) {
        fill(TRSongPath.circle(center, radius), with: .color(color))
    }
}

/// En ikon ur facit, ritad i sitt eget rutnät och skalad till `height`
/// punkter. Koordinaterna i `draw` är facits egna.
struct TRSongGlyph: View {
    var box: CGSize
    var height: CGFloat
    var draw: (inout GraphicsContext) -> Void

    var body: some View {
        let scale = height / box.height
        return Canvas { context, _ in
            context.scaleBy(x: scale, y: scale)
            draw(&context)
        }
        .frame(width: box.width * scale, height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - Ikonerna

enum TRSongIcon {

    private static func glyph(_ width: CGFloat, _ height: CGFloat, _ side: CGFloat,
                              _ draw: @escaping (inout GraphicsContext) -> Void) -> TRSongGlyph {
        TRSongGlyph(box: CGSize(width: width, height: height), height: side, draw: draw)
    }

    /// Facits `x`.
    static func close(_ color: Color, side: CGFloat = 22) -> TRSongGlyph {
        glyph(24, 24, side) { context in
            context.trLine([CGPoint(x: 5, y: 5), CGPoint(x: 19, y: 19)], color, 2.4)
            context.trLine([CGPoint(x: 19, y: 5), CGPoint(x: 5, y: 19)], color, 2.4)
        }
    }

    /// Facits `back`.
    static func back(_ color: Color, side: CGFloat = 22) -> TRSongGlyph {
        glyph(24, 24, side) { context in
            context.trLine([CGPoint(x: 15, y: 4), CGPoint(x: 7, y: 12),
                            CGPoint(x: 15, y: 20)], color, 2.6)
        }
    }

    /// Facits `note`: fylld notfigur.
    static func notes(_ color: Color, side: CGFloat = 22) -> TRSongGlyph {
        glyph(24, 24, side) { context in
            context.trFill([CGPoint(x: 9, y: 17.5), CGPoint(x: 9, y: 6),
                            CGPoint(x: 20, y: 3.5), CGPoint(x: 20, y: 15)], color)
            context.trFill([CGPoint(x: 9, y: 6), CGPoint(x: 20, y: 3.5),
                            CGPoint(x: 20, y: 6.5), CGPoint(x: 9, y: 9)], color)
            context.trDot(CGPoint(x: 6, y: 17.5), 3, color)
            context.trDot(CGPoint(x: 17, y: 15), 3, color)
        }
    }

    /// Facits `note2`: samma notfigur men med dragen linje.
    static func notesOutline(_ color: Color, side: CGFloat) -> TRSongGlyph {
        glyph(24, 24, side) { context in
            context.trLine([CGPoint(x: 9, y: 17.5), CGPoint(x: 9, y: 6),
                            CGPoint(x: 20, y: 3.5), CGPoint(x: 20, y: 15)], color, 2)
            context.trDot(CGPoint(x: 6, y: 17.5), 3, color)
            context.trDot(CGPoint(x: 17, y: 15), 3, color)
        }
    }

    /// Facits `plus`.
    static func plus(_ color: Color, side: CGFloat = 20) -> TRSongGlyph {
        glyph(24, 24, side) { context in
            context.trLine([CGPoint(x: 12, y: 5), CGPoint(x: 12, y: 19)], color, 2.4)
            context.trLine([CGPoint(x: 5, y: 12), CGPoint(x: 19, y: 12)], color, 2.4)
        }
    }

    /// Facits `ok` och `check`: samma bana, olika storlek och färg.
    static func check(_ color: Color, side: CGFloat = 20, width: CGFloat = 3) -> TRSongGlyph {
        glyph(24, 24, side) { context in
            context.trLine([CGPoint(x: 5, y: 12.5), CGPoint(x: 9.5, y: 17),
                            CGPoint(x: 19, y: 7.5)], color, width)
        }
    }

    /// Facits `checkc`: grön cirkel med kryss.
    static func checkInCircle(_ green: Color, _ ink: Color, side: CGFloat = 26) -> TRSongGlyph {
        glyph(26, 26, side) { context in
            context.trDot(CGPoint(x: 13, y: 13), 12, green)
            context.trLine([CGPoint(x: 7.5, y: 13.5), CGPoint(x: 11.5, y: 17.5),
                            CGPoint(x: 18.5, y: 9.5)], ink, 2.8)
        }
    }

    /// Facits `retry`.
    static func retry(_ color: Color, side: CGFloat = 22) -> TRSongGlyph {
        glyph(24, 24, side) { context in
            context.trArc(CGPoint(x: 12, y: 12), 8, 0, 315, color, 2.6)
            context.trLine([CGPoint(x: 20, y: 4), CGPoint(x: 20, y: 9),
                            CGPoint(x: 15, y: 9)], color, 2.6)
        }
    }

    /// Facits `ext`.
    static func external(_ color: Color, side: CGFloat = 22) -> TRSongGlyph {
        glyph(24, 24, side) { context in
            context.trLine([CGPoint(x: 14, y: 4), CGPoint(x: 20, y: 4),
                            CGPoint(x: 20, y: 10)], color, 2.4)
            context.trLine([CGPoint(x: 20, y: 4), CGPoint(x: 11, y: 13)], color, 2.4)
            var box = Path()
            box.move(to: CGPoint(x: 18, y: 14))
            box.addLine(to: CGPoint(x: 18, y: 19))
            box.addQuadCurve(to: CGPoint(x: 17, y: 20), control: CGPoint(x: 18, y: 20))
            box.addLine(to: CGPoint(x: 5, y: 20))
            box.addQuadCurve(to: CGPoint(x: 4, y: 19), control: CGPoint(x: 4, y: 20))
            box.addLine(to: CGPoint(x: 4, y: 7))
            box.addQuadCurve(to: CGPoint(x: 5, y: 6), control: CGPoint(x: 4, y: 6))
            box.addLine(to: CGPoint(x: 10, y: 6))
            context.stroke(box, with: .color(color), style: TRSongPath.stroke(2.4))
        }
    }

    /// Facits `list`: tre rader och en spelpil.
    static func listPlay(_ color: Color, side: CGFloat = 22) -> TRSongGlyph {
        glyph(26, 22, side) { context in
            context.trLine([CGPoint(x: 3, y: 4), CGPoint(x: 17, y: 4)], color, 2.4)
            context.trLine([CGPoint(x: 3, y: 11), CGPoint(x: 13, y: 11)], color, 2.4)
            context.trLine([CGPoint(x: 3, y: 18), CGPoint(x: 13, y: 18)], color, 2.4)
            context.trFill([CGPoint(x: 17, y: 11), CGPoint(x: 23, y: 15),
                            CGPoint(x: 17, y: 19)], color)
        }
    }

    /// Facits `listp`: tre rader och ett plus.
    static func listPlus(_ color: Color, side: CGFloat = 20) -> TRSongGlyph {
        glyph(26, 22, side) { context in
            context.trLine([CGPoint(x: 3, y: 4), CGPoint(x: 17, y: 4)], color, 2.2)
            context.trLine([CGPoint(x: 3, y: 11), CGPoint(x: 13, y: 11)], color, 2.2)
            context.trLine([CGPoint(x: 3, y: 18), CGPoint(x: 11, y: 18)], color, 2.2)
            context.trLine([CGPoint(x: 20, y: 14), CGPoint(x: 20, y: 21)], color, 2.2)
            context.trLine([CGPoint(x: 16, y: 18), CGPoint(x: 24, y: 18)], color, 2.2)
        }
    }

    /// Facits `play`: en liggande triangel med runda hörn.
    /// `M7 4.5v15a1 1 0 0 0 1.5.9l12-7.5a1 1 0 0 0 0-1.8l-12-7.5A1 1 0 0 0 7 4.5z`
    static func play(_ color: Color, side: CGFloat = 22) -> TRSongGlyph {
        glyph(24, 24, side) { context in
            var path = Path()
            path.move(to: CGPoint(x: 7, y: 4.5))
            path.addLine(to: CGPoint(x: 20.5, y: 12))
            path.addLine(to: CGPoint(x: 7, y: 19.5))
            path.closeSubpath()
            context.fill(path, with: .color(color))
            // Hörnen är runda i facit (r = 1).
            context.stroke(path, with: .color(color),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round,
                                              lineJoin: .round))
        }
    }

    /// Facits `pause`: två stolpar med hörnradie 1,5.
    static func pause(_ color: Color, side: CGFloat = 24) -> TRSongGlyph {
        glyph(24, 24, side) { context in
            for x in [CGFloat(5), CGFloat(14)] {
                let bar = CGRect(x: x, y: 4, width: 5, height: 16)
                context.fill(Path(roundedRect: bar, cornerRadius: 1.5),
                             with: .color(color))
            }
        }
    }

    /// Facits `next`: en triangel och en stolpe med hörnradie 1.
    static func next(_ color: Color, side: CGFloat = 24) -> TRSongGlyph {
        glyph(24, 24, side) { context in
            context.trFill([CGPoint(x: 4, y: 5), CGPoint(x: 15, y: 12),
                            CGPoint(x: 4, y: 19)], color)
            let bar = CGRect(x: 16, y: 5, width: 3, height: 14)
            context.fill(Path(roundedRect: bar, cornerRadius: 1),
                         with: .color(color))
        }
    }

    /// Facits `listn`: tre rader, en not och en fylld notkropp. Används i
    /// ringen när spellistan är tom.
    static func listNote(_ color: Color, side: CGFloat = 52) -> TRSongGlyph {
        glyph(26, 22, side) { context in
            context.trLine([CGPoint(x: 2, y: 5), CGPoint(x: 13, y: 5)], color, 2)
            context.trLine([CGPoint(x: 2, y: 11), CGPoint(x: 11, y: 11)], color, 2)
            context.trLine([CGPoint(x: 2, y: 17), CGPoint(x: 11, y: 17)], color, 2)
            context.trLine([CGPoint(x: 17, y: 17), CGPoint(x: 17, y: 4),
                            CGPoint(x: 23, y: 2.5)], color, 2)
            context.trDot(CGPoint(x: 15, y: 17), 2.6, color)
        }
    }

    /// Facits `star`.
    static func star(_ filled: Bool, _ green: Color, _ ink: Color,
                     side: CGFloat = 26) -> TRSongGlyph {
        let points = [CGPoint(x: 12, y: 3), CGPoint(x: 14.7, y: 8.6),
                      CGPoint(x: 20.8, y: 9.4), CGPoint(x: 16.3, y: 13.6),
                      CGPoint(x: 17.4, y: 19.6), CGPoint(x: 12, y: 16.7),
                      CGPoint(x: 6.6, y: 19.6), CGPoint(x: 7.7, y: 13.6),
                      CGPoint(x: 3.2, y: 9.4), CGPoint(x: 9.3, y: 8.6)]
        return glyph(24, 24, side) { context in
            if filled { context.trFill(points, green) }
            context.stroke(TRSongPath.lines(points, closed: true),
                           with: .color(filled ? green : ink),
                           style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
        }
    }

    /// Facits `trash`.
    static func trash(_ color: Color, side: CGFloat = 24) -> TRSongGlyph {
        glyph(24, 24, side) { context in
            context.trLine([CGPoint(x: 4, y: 7), CGPoint(x: 20, y: 7)], color, 1.8)
            context.trLine([CGPoint(x: 10, y: 7), CGPoint(x: 10, y: 4),
                            CGPoint(x: 14, y: 4), CGPoint(x: 14, y: 7)], color, 1.8)
            context.trLine([CGPoint(x: 6, y: 7), CGPoint(x: 7, y: 20),
                            CGPoint(x: 17, y: 20), CGPoint(x: 18, y: 7)], color, 1.8)
            context.trLine([CGPoint(x: 10, y: 11), CGPoint(x: 10, y: 17)], color, 1.8)
            context.trLine([CGPoint(x: 14, y: 11), CGPoint(x: 14, y: 17)], color, 1.8)
        }
    }

    /// Facits `qnote`: noter med ett frågetecken. Visas vid ingen träff.
    static func questionNote(_ icon: Color, _ behind: Color,
                             side: CGFloat = 74) -> TRSongGlyph {
        glyph(64, 64, side) { context in
            context.trLine([CGPoint(x: 22, y: 44), CGPoint(x: 22, y: 16),
                            CGPoint(x: 44, y: 11), CGPoint(x: 44, y: 38)], icon, 3.5)
            context.trDot(CGPoint(x: 17, y: 44), 6, icon)
            context.trDot(CGPoint(x: 39, y: 38), 6, icon)
            context.trDot(CGPoint(x: 48, y: 48), 8, behind)
            // Frågetecknets krok: bågen r 2,6 den långa vägen runt, och
            // svansen ned, som i facits bana.
            context.trArc(CGPoint(x: 48.1, y: 45.43), 2.6, 252, 358.5, icon, 2.5)
            var tail = Path()
            tail.move(to: CGPoint(x: 48.9, y: 47.9))
            tail.addCurve(to: CGPoint(x: 48, y: 49.3),
                          control1: CGPoint(x: 48.3, y: 48.2),
                          control2: CGPoint(x: 48, y: 48.7))
            context.stroke(tail, with: .color(icon), style: TRSongPath.stroke(2.5))
            context.trDot(CGPoint(x: 48, y: 53), 0.6, icon)
        }
    }

    /// Facits `wifi`: wifi med ett streck över. Visas när nätet saknas.
    static func wifiOff(_ icon: Color, side: CGFloat = 74) -> TRSongGlyph {
        glyph(64, 64, side) { context in
            context.trArc(CGPoint(x: 32, y: 48.238), 32, 226.57, 313.43, icon, 4)
            context.trArc(CGPoint(x: 32, y: 49.094), 22, 227.01, 312.99, icon, 4)
            context.trArc(CGPoint(x: 32, y: 49.944), 12, 228.19, 311.81, icon, 4)
            context.trDot(CGPoint(x: 32, y: 49), 3, icon)
            context.trLine([CGPoint(x: 48, y: 12), CGPoint(x: 18, y: 54)], icon, 4)
        }
    }

    /// Facits `mic`: mikrofon med ett streck över. Visas när mikrofonen nekas.
    static func micOff(_ icon: Color, side: CGFloat = 74) -> TRSongGlyph {
        glyph(64, 64, side) { context in
            let capsule = Path(roundedRect: CGRect(x: 24, y: 8, width: 16, height: 30),
                               cornerRadius: 8)
            context.stroke(capsule, with: .color(icon), style: TRSongPath.stroke(3.5))
            context.trArc(CGPoint(x: 32, y: 30), 16, 0, 180, icon, 3.5)
            context.trLine([CGPoint(x: 32, y: 46), CGPoint(x: 32, y: 55)], icon, 3.5)
            context.trLine([CGPoint(x: 24, y: 55), CGPoint(x: 40, y: 55)], icon, 3.5)
            context.trLine([CGPoint(x: 50, y: 10), CGPoint(x: 14, y: 54)], icon, 3.5)
        }
    }
}

// MARK: - Stapelmätaren

/// Facits `bars()`: fem staplar, 4 pt breda med 4 pt mellanrum, höjderna
/// 45, 75, 100, 75 och 45 procent. Rörelsen är facits @keyframes eq med
/// samma takter och förskjutningar. Minska rörelse: stillastående staplar.
struct TRSongBars: View {
    var height: CGFloat
    var color: Color
    var animated: Bool = false

    static let count = 5
    static let barWidth: CGFloat = 4
    static let gap: CGFloat = 4
    static let ratios: [CGFloat] = [0.45, 0.75, 1, 0.75, 0.45]
    static let cycles: [Double] = [0.9, 0.7, 1.05, 0.8, 1.1]
    static let delays: [Double] = [0, -0.2, -0.5, -0.3, 0]
    static let low: CGFloat = 0.35

    static var width: CGFloat {
        CGFloat(count) * (barWidth + gap) - gap
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if animated && !reduceMotion {
            TimelineView(.animation) { timeline in
                row(timeline.date.timeIntervalSinceReferenceDate)
            }
        } else {
            row(nil)
        }
    }

    private func row(_ time: Double?) -> some View {
        HStack(spacing: Self.gap) {
            ForEach(0..<Self.count, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(color)
                    .frame(width: Self.barWidth, height: height * Self.ratios[index])
                    .scaleEffect(x: 1, y: Self.scale(index, time), anchor: .center)
            }
        }
        .frame(width: Self.width, height: height)
        .accessibilityHidden(true)
    }

    /// eq: 35 procent i båda ändar och 100 i mitten, mjukt emellan.
    private static func scale(_ index: Int, _ time: Double?) -> CGFloat {
        guard let time else { return 1 }
        let cycle = cycles[index % count]
        let shifted = (time - delays[index % count]) / cycle
        var phase = shifted - shifted.rounded(.down)
        if phase < 0 { phase += 1 }
        let up = phase < 0.5 ? phase / 0.5 : (1 - phase) / 0.5
        let eased = up * up * (3 - 2 * up)
        return low + (1 - low) * CGFloat(eased)
    }
}
