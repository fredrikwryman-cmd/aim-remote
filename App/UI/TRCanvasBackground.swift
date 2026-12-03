import SwiftUI

/// Bakgrunden under Fjärr och Inställningar, och därmed bakom panelerna.
/// Byggd i kod efter
/// design/fran-claude-design/tech-rabbit-remote-leverans/bakgrund/BAKGRUND.md
/// och jämförd med bakgrund-ljus.png / bakgrund-mork.png.
///
/// Fyra lager i ordning: bas, diagonal glanspanel, grön glöd och båge.
/// Allt ritas i ett koordinatsystem på 390 × 844 pt och skalas proportionellt
/// så att ytan fylls (aspect fill), centrerat. Går under statusfältet och
/// hemindikatorn och rullar inte med innehållet.
///
/// Kaninskärmen använder inte den här vyn; den ritar vidare på
/// `RemoteBackground`, som är oförändrad.
@MainActor
struct TRCanvasBackground: View {
    @Environment(\.colorScheme) private var scheme

    /// Ritytan som alla mått i BAKGRUND.md är angivna i.
    private static let design = CGSize(width: 390, height: 844)

    var body: some View {
        let spec = scheme == .dark ? Spec.dark : Spec.light
        GeometryReader { geometry in
            let size = geometry.size
            // Aspect fill: skalan tas från den axel som behöver mest, så att
            // ytan alltid täcks. Överskottet hamnar lika mycket på varje sida.
            let scale = max(size.width / Self.design.width,
                            size.height / Self.design.height)
            let drawn = CGSize(width: Self.design.width * scale,
                               height: Self.design.height * scale)
            ZStack {
                spec.base
                layers(spec)
                    .frame(width: Self.design.width, height: Self.design.height)
                    .scaleEffect(scale, anchor: .center)
                    .frame(width: drawn.width, height: drawn.height)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// Lager 2 till 4, ritade i 390 × 844.
    private func layers(_ spec: Spec) -> some View {
        ZStack {
            // 1. Bas.
            LinearGradient(stops: spec.baseStops,
                           startPoint: spec.baseStart, endPoint: spec.baseEnd)

            // 2. Diagonal glanspanel: en triangel med egen toning.
            Path { path in
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: spec.sheenTopX, y: 0))
                path.addLine(to: CGPoint(x: 0, y: spec.sheenLeftY))
                path.closeSubpath()
            }
            .fill(LinearGradient(stops: spec.sheenStops,
                                 startPoint: spec.sheenStart, endPoint: spec.sheenEnd))

            // 3. Grön glöd: elliptisk, byggd som en rund toning som dras isär
            // i höjdled kring sitt eget centrum.
            RadialGradient(stops: spec.glowStops,
                           center: .center, startRadius: 0, endRadius: spec.glowRadiusX)
                .frame(width: spec.glowRadiusX * 2, height: spec.glowRadiusX * 2)
                .scaleEffect(x: 1, y: spec.glowRadiusY / spec.glowRadiusX, anchor: .center)
                .position(spec.glowCenter)

            // 4. Bågen, med sin egen glödlinje under.
            arc(spec)
                .stroke(LinearGradient(stops: spec.arcStops,
                                       startPoint: spec.arcStart, endPoint: spec.arcEnd),
                        lineWidth: spec.arcGlowWidth)
                .blur(radius: spec.arcGlowBlur)
                .opacity(spec.arcGlowOpacity)
            arc(spec)
                .stroke(LinearGradient(stops: spec.arcStops,
                                       startPoint: spec.arcStart, endPoint: spec.arcEnd),
                        lineWidth: spec.arcWidth)
        }
    }

    /// Kubisk kurva, samma som `M0 y0 C c1 c2 slut` i BAKGRUND.md.
    private func arc(_ spec: Spec) -> Path {
        var path = Path()
        path.move(to: spec.arcFrom)
        path.addCurve(to: spec.arcTo, control1: spec.arcControl1, control2: spec.arcControl2)
        return path
    }

    /// Värdena ur BAKGRUND.md. Punkter som SwiftUI vill ha som UnitPoint
    /// räknas om från 390 × 844.
    private struct Spec {
        var base: Color
        var baseStops: [Gradient.Stop]
        var baseStart: UnitPoint
        var baseEnd: UnitPoint

        var sheenTopX: CGFloat
        var sheenLeftY: CGFloat
        var sheenStops: [Gradient.Stop]
        var sheenStart: UnitPoint
        var sheenEnd: UnitPoint

        var glowCenter: CGPoint
        var glowRadiusX: CGFloat
        var glowRadiusY: CGFloat
        var glowStops: [Gradient.Stop]

        var arcFrom: CGPoint
        var arcControl1: CGPoint
        var arcControl2: CGPoint
        var arcTo: CGPoint
        var arcWidth: CGFloat
        var arcStops: [Gradient.Stop]
        var arcStart: UnitPoint
        var arcEnd: UnitPoint
        var arcGlowWidth: CGFloat
        var arcGlowBlur: CGFloat
        var arcGlowOpacity: Double

        /// En punkt i 390 × 844 uttryckt som UnitPoint.
        static func unit(_ x: CGFloat, _ y: CGFloat) -> UnitPoint {
            UnitPoint(x: x / 390, y: y / 844)
        }

        static let light = Spec(
            base: Color(hex: 0xEEF1F6),
            baseStops: [
                .init(color: Color(hex: 0xE0E5EE), location: 0),
                .init(color: Color(hex: 0xEBEEF5), location: 0.45),
                .init(color: Color(hex: 0xEEF1F6), location: 1)
            ],
            baseStart: unit(390, 0),
            baseEnd: unit(0, 844),
            sheenTopX: 291,
            sheenLeftY: 430,
            sheenStops: [
                .init(color: Color(hex: 0xEFF1F6), location: 0),
                .init(color: Color(hex: 0xF2F3F8), location: 1)
            ],
            sheenStart: unit(0, 0),
            sheenEnd: unit(200, 200),
            glowCenter: CGPoint(x: 405, y: 805),
            glowRadiusX: 330,
            glowRadiusY: 470,
            glowStops: [
                .init(color: Color(hex: 0x7EFCB2), location: 0),
                .init(color: Color(hex: 0xA2FAC6, opacity: 0xF2 / 255), location: 0.3),
                .init(color: Color(hex: 0xD2F8E0, opacity: 0xB3 / 255), location: 0.6),
                .init(color: Color(hex: 0xE6F6EF, opacity: 0), location: 1)
            ],
            arcFrom: CGPoint(x: 0, y: 537),
            arcControl1: CGPoint(x: 130, y: 548),
            arcControl2: CGPoint(x: 300, y: 622),
            arcTo: CGPoint(x: 390, y: 795),
            arcWidth: 1.2,
            arcStops: [
                .init(color: Color(hex: 0xFFFFFF, opacity: 0xCC / 255), location: 0),
                .init(color: Color(hex: 0xFFFFFF, opacity: 0xF2 / 255), location: 0.6),
                .init(color: Color(hex: 0xFFFFFF, opacity: 0xB3 / 255), location: 1)
            ],
            arcStart: unit(0, 537),
            arcEnd: unit(390, 795),
            arcGlowWidth: 5,
            arcGlowBlur: 3,
            arcGlowOpacity: 0.6
        )

        static let dark = Spec(
            base: Color(hex: 0x0B1319),
            baseStops: [
                .init(color: Color(hex: 0x0E161A), location: 0),
                .init(color: Color(hex: 0x0B1319), location: 0.5),
                .init(color: Color(hex: 0x090F14), location: 1)
            ],
            baseStart: .top,
            baseEnd: .bottom,
            sheenTopX: 263,
            sheenLeftY: 411,
            sheenStops: [
                .init(color: Color(hex: 0x181D21), location: 0),
                .init(color: Color(hex: 0x2E3337), location: 0.55),
                .init(color: Color(hex: 0x404446), location: 1)
            ],
            sheenStart: unit(0, 300),
            sheenEnd: unit(230, 40),
            glowCenter: CGPoint(x: 410, y: 770),
            glowRadiusX: 380,
            glowRadiusY: 430,
            glowStops: [
                .init(color: Color(hex: 0x06A63A), location: 0),
                .init(color: Color(hex: 0x047A2D, opacity: 0xD9 / 255), location: 0.3),
                .init(color: Color(hex: 0x04401F, opacity: 0x80 / 255), location: 0.65),
                .init(color: Color(hex: 0x04401F, opacity: 0), location: 1)
            ],
            arcFrom: CGPoint(x: 0, y: 529),
            arcControl1: CGPoint(x: 130, y: 540),
            arcControl2: CGPoint(x: 300, y: 612),
            arcTo: CGPoint(x: 390, y: 770),
            arcWidth: 1.0,
            arcStops: [
                .init(color: Color(hex: 0xFFFFFF, opacity: 0x59 / 255), location: 0),
                .init(color: Color(hex: 0xE6F2EE, opacity: 0xB3 / 255), location: 0.5),
                .init(color: Color(hex: 0x46FF7A, opacity: 0xE6 / 255), location: 1)
            ],
            arcStart: unit(0, 529),
            arcEnd: unit(390, 770),
            arcGlowWidth: 6,
            arcGlowBlur: 4,
            arcGlowOpacity: 0.45
        )
    }
}
