import SwiftUI
import CoreMotion

// Fjärrens bakgrund, byggd i kod efter leveransen
// design/fran-claude-design/tech-rabbit-remote-touch/:
// direktiv/01-fjarr-morkt.md, 02-fjarr-ljust.md och tokens.json.
//
// Tre lager, underifrån och upp:
//   1. basgradient            (linjär, olika riktning per tema)
//   2. grön elliptisk glöd    (nere till höger)
//   3. diagonalt glansband    (följer telefonens lutning)
//
// Allt ritas i ett 390 × 844-system och skalas med aspect fill, så
// måtten i leveransen gäller rakt av på en iPhone 12 och proportionerligt
// på andra storlekar. Kaninskärmen ritar vidare på RemoteBackground och
// är orörd.

// MARK: - Mått och färger ur tokens.json

enum TRCanvas {
    static let design = CGSize(width: 390, height: 844)

    struct Spec {
        var baseStops: [Gradient.Stop]
        var baseStart: UnitPoint
        var baseEnd: UnitPoint
        var glowStops: [Gradient.Stop]
        var glowCenter: CGPoint
        var glowRadius: CGSize
        var shinePeak: Double

        static let dark = Spec(
            baseStops: [
                .init(color: Color(hex: 0x0E161A), location: 0),
                .init(color: Color(hex: 0x0B1319), location: 0.5),
                .init(color: Color(hex: 0x090F14), location: 1)
            ],
            baseStart: .top,
            baseEnd: .bottom,
            glowStops: [
                .init(color: Color(hex: 0x0BC046), location: 0),
                .init(color: Color(hex: 0x07962F, opacity: 0.92), location: 0.35),
                .init(color: Color(hex: 0x05592A, opacity: 0.62), location: 0.7),
                .init(color: Color(hex: 0x04401F, opacity: 0), location: 1)
            ],
            glowCenter: CGPoint(x: 420, y: 720),
            glowRadius: CGSize(width: 520, height: 620),
            shinePeak: 0.40
        )

        static let light = Spec(
            baseStops: [
                .init(color: Color(hex: 0xE0E5EE), location: 0),
                .init(color: Color(hex: 0xEBEEF5), location: 0.45),
                .init(color: Color(hex: 0xEEF1F6), location: 1)
            ],
            // Uppe till höger mot nere till vänster: (390,0) → (0,844).
            baseStart: UnitPoint(x: 1, y: 0),
            baseEnd: UnitPoint(x: 0, y: 1),
            glowStops: [
                .init(color: Color(hex: 0x12C94E), location: 0),
                .init(color: Color(hex: 0x2FD966, opacity: 0.88), location: 0.35),
                .init(color: Color(hex: 0x8FE8AE, opacity: 0.6), location: 0.7),
                .init(color: Color(hex: 0xE6F6EF, opacity: 0), location: 1)
            ],
            glowCenter: CGPoint(x: 415, y: 760),
            glowRadius: CGSize(width: 480, height: 640),
            shinePeak: 0.85
        )

        static func of(_ scheme: ColorScheme) -> Spec {
            scheme == .dark ? .dark : .light
        }
    }

    /// Ytan glöden ritas i, så ellipsen får plats utanför skärmen.
    static let glowFrame = CGRect(x: -200, y: -200, width: 800, height: 1244)

    // Glansbandet.
    enum Shine {
        static let angle: Double = 32.6
        static let center = CGPoint(x: 195, y: 422)
        static let width: CGFloat = 520
        static let length: CGFloat = 3200
        static let blur: CGFloat = 9

        /// Tvärgradientens ljusaste punkt ligger på 0,12 av bredden, alltså
        /// 197,6 pt från bandets geometriska mitt. Utan den här förskjutningen
        /// hamnar ljuspunkten på (28, 316) i vila, långt ut åt vänster, och
        /// rörelsen tar slut åt ena hållet. Bandet flyttas därför så att
        /// ljuspunkten står i (195, 422) när lutningen är lika med baslinjen.
        /// Riktning, utslag, utjämning och opacitet är oförändrade.
        static let corePosition: CGFloat = 0.12
        static var coreOffset: CGSize {
            let inset = (0.5 - corePosition) * width       // 197,6 pt
            let a = angle * .pi / 180
            return CGSize(width: inset * CGFloat(cos(a)),
                          height: inset * CGFloat(sin(a)))
        }

        /// Tvärgradienten över bandets bredd. Skarp framkant.
        static let cross: [Gradient.Stop] = [
            .init(color: .white.opacity(0), location: 0),
            .init(color: .white.opacity(0.55), location: 0.07),
            .init(color: .white.opacity(1), location: 0.12),
            .init(color: .white.opacity(0.72), location: 0.22),
            .init(color: .white.opacity(0.38), location: 0.4),
            .init(color: .white.opacity(0.14), location: 0.65),
            .init(color: .white.opacity(0.04), location: 0.85),
            .init(color: .white.opacity(0), location: 1)
        ]

        /// Längdmasken gäller −900 till 900 pt längs bandet. Resten av de
        /// 3200 punkterna är genomskinliga, därför räknas stoppen om till
        /// sin plats i hela längden.
        static let maskFrom: CGFloat = -900
        static let maskTo: CGFloat = 900
        static let maskStops: [(CGFloat, Double)] = [
            (0, 0), (0.3, 0.3), (0.5, 1), (0.7, 0.3), (1, 0)
        ]

        static var maskGradient: [Gradient.Stop] {
            let span = (maskTo - maskFrom) / length            // 1800/3200
            let start = (length / 2 + maskFrom) / length       // 0.21875
            var out: [Gradient.Stop] = [.init(color: .white.opacity(0), location: 0)]
            for (pos, op) in maskStops {
                out.append(.init(color: .white.opacity(op),
                                 location: start + pos * span))
            }
            out.append(.init(color: .white.opacity(0), location: 1))
            return out
        }
    }
}

// MARK: - Lutningen

/// Ren matematik, utan Core Motion. Baslinjen glider mot nuläget med
/// 0,004 per bildruta, fullt utslag vid 25°, utjämning 0,12 per bildruta.
struct TRShineDynamics {
    static let drift: Double = 0.004
    static let fullDegrees: Double = 25
    static let smoothing: Double = 0.12

    private var baseline: SIMD2<Double>?
    private var value = SIMD2<Double>.zero

    /// Tar emot tyngdkraften och svarar med lutningen i −1…1 per axel.
    mutating func ingest(gravity g: SIMD3<Double>) -> SIMD2<Double> {
        guard g.x.isFinite, g.y.isFinite, g.z.isFinite,
              (g.x * g.x + g.y * g.y + g.z * g.z) > 0.1 else { return value }
        let angle = SIMD2(atan2(g.x, (g.y * g.y + g.z * g.z).squareRoot()),
                          atan2(g.z, -g.y))
        if baseline == nil { baseline = angle }
        var zero = baseline ?? angle
        let full = Self.fullDegrees * .pi / 180
        func wrapped(_ v: Double) -> Double { atan2(sin(v), cos(v)) }
        let target = SIMD2(min(1, max(-1, wrapped(angle.x - zero.x) / full)),
                           min(1, max(-1, wrapped(angle.y - zero.y) / full)))
        value += (target - value) * Self.smoothing
        zero += SIMD2(wrapped(angle.x - zero.x), wrapped(angle.y - zero.y)) * Self.drift
        baseline = zero
        return value
    }

    /// Bandets mitt i 390 × 844-systemet, båda axlarna inverterade.
    static func position(_ tilt: SIMD2<Double>) -> CGPoint {
        CGPoint(x: TRCanvas.Shine.center.x - CGFloat(tilt.x) * 300,
                y: TRCanvas.Shine.center.y - CGFloat(tilt.y) * 460)
    }

    /// Opaciteten faller med avståndet från vilopunkten.
    static func fade(at p: CGPoint) -> Double {
        let dx = (p.x - TRCanvas.Shine.center.x) / 1.15
        let dy = (p.y - TRCanvas.Shine.center.y) / 1.6
        let d = Double((dx * dx + dy * dy).squareRoot())
        return pow(cos(min(1, d / 360) * .pi / 2), 1.2)
    }
}

/// Läser lutningen och driver bandet. Sensorn startas bara när fjärren
/// syns och appen är aktiv, och stoppas annars.
@MainActor
final class TRShineMotion: ObservableObject {
    @Published private(set) var position = TRCanvas.Shine.center
    @Published private(set) var fade: Double = 1

    private let motion = CMMotionManager()
    private var link: CADisplayLink?
    private var dynamics = TRShineDynamics()

    func start() {
        guard link == nil, motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 60
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical)
        let l = CADisplayLink(target: self, selector: #selector(step))
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() {
        link?.invalidate()
        link = nil
        motion.stopDeviceMotionUpdates()
    }

    @objc private func step() {
        guard let g = motion.deviceMotion?.gravity else { return }
        let tilt = dynamics.ingest(gravity: SIMD3(g.x, g.y, g.z))
        let p = TRShineDynamics.position(tilt)
        position = p
        fade = TRShineDynamics.fade(at: p)
    }
}

// MARK: - Vyn

@MainActor
struct TRCanvasBackground: View {
    /// Sant bara när fjärren syns och appen är aktiv.
    var motionActive: Bool = true

    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var motion = TRShineMotion()

    private var running: Bool { motionActive && scenePhase == .active && !reduceMotion }

    var body: some View {
        let spec = TRCanvas.Spec.of(scheme)
        GeometryReader { geo in
            let size = geo.size
            // Aspect fill: måtten i leveransen gäller i 390 × 844 och
            // skalas upp till skärmen, centrerat och klippt.
            let k = max(size.width / TRCanvas.design.width,
                        size.height / TRCanvas.design.height)
            let dx = (size.width - TRCanvas.design.width * k) / 2
            let dy = (size.height - TRCanvas.design.height * k) / 2

            ZStack(alignment: .topLeading) {
                LinearGradient(stops: spec.baseStops,
                               startPoint: spec.baseStart, endPoint: spec.baseEnd)
                    .frame(width: TRCanvas.design.width, height: TRCanvas.design.height)

                glow(spec)
                shine(spec)
            }
            .frame(width: TRCanvas.design.width, height: TRCanvas.design.height,
                   alignment: .topLeading)
            .scaleEffect(k, anchor: .topLeading)
            .offset(x: dx, y: dy)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear { if running { motion.start() } }
        .onDisappear { motion.stop() }
        .onChange(of: running) { on in on ? motion.start() : motion.stop() }
    }

    /// Den gröna glöden. Elliptisk: en rund radiell gradient som dras isär
    /// i höjdled kring sitt eget centrum.
    private func glow(_ spec: TRCanvas.Spec) -> some View {
        let f = TRCanvas.glowFrame
        let r = spec.glowRadius
        return RadialGradient(stops: spec.glowStops,
                              center: UnitPoint(
                                x: (spec.glowCenter.x - f.minX) / f.width,
                                y: (spec.glowCenter.y - f.minY) / f.height),
                              startRadius: 0, endRadius: r.width)
            .frame(width: f.width, height: f.height)
            .scaleEffect(x: 1, y: r.height / r.width,
                         anchor: UnitPoint(
                            x: (spec.glowCenter.x - f.minX) / f.width,
                            y: (spec.glowCenter.y - f.minY) / f.height))
            .offset(x: f.minX, y: f.minY)
    }

    /// Glansbandet. Ritas en gång och flyttas sedan med offset och
    /// opacitet, så varje bildruta bara blir en förflyttning.
    private func shine(_ spec: TRCanvas.Spec) -> some View {
        let s = TRCanvas.Shine.self
        let p = reduceMotion ? s.center : motion.position
        let fade = reduceMotion ? 1 : motion.fade
        return Rectangle()
            .fill(LinearGradient(stops: s.cross,
                                 startPoint: .leading, endPoint: .trailing))
            .frame(width: s.width, height: s.length)
            .mask(
                LinearGradient(stops: TRCanvas.Shine.maskGradient,
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: s.width, height: s.length)
            )
            .blur(radius: s.blur)
            .rotationEffect(.degrees(s.angle))
            .frame(width: TRCanvas.design.width, height: TRCanvas.design.height)
            .offset(x: p.x - s.center.x + s.coreOffset.width,
                    y: p.y - s.center.y + s.coreOffset.height)
            .opacity(spec.shinePeak * fade)
    }
}
