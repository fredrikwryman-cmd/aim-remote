import SwiftUI

// Tryckbeteendet ur SPEC §2.
//
// "Kommandot skickas direkt vid touchDown. Allt nedan är visuellt och får
// aldrig fördröja kommandot." Därför går inte `Button`: den utlöser vid
// släpp. Här ligger en DragGesture med minimumDistance 0, som ger
// touchDown i onChanged och släppet i onEnded.

/// Tryckets tillstånd för en tangent: nedtryckt, och glöden som tonar ut
/// efteråt.
@MainActor
final class TRPressState: ObservableObject {
    @Published private(set) var isPressed = false
    @Published private(set) var isGlowing = false

    /// Vilken riktning som trycktes, för vippor och styrringen. Nil för en
    /// vanlig tangent.
    @Published private(set) var side: TRPressSide?

    private var downAt: Date?
    private var repeatTask: Task<Void, Never>?
    private var releaseTask: Task<Void, Never>?

    /// Trycket börjar. Kommandot har redan skickats av den som anropar.
    func down(_ side: TRPressSide? = nil, repeating: (() -> Void)? = nil) {
        releaseTask?.cancel()
        releaseTask = nil
        downAt = Date()
        self.side = side
        isPressed = true
        isGlowing = true
        guard let repeating else { return }
        // Upprepning vid håll: efter 400 ms, sedan var 120 ms.
        repeatTask?.cancel()
        repeatTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(TRV2.Motion.Repeat.delay * 1_000_000_000))
            while !Task.isCancelled, self?.isPressed == true {
                repeating()
                try? await Task.sleep(
                    nanoseconds: UInt64(TRV2.Motion.Repeat.interval * 1_000_000_000))
            }
        }
    }

    /// Fingret lämnar ytan eller släpper. Hålls minsta hålltiden ut, så att
    /// ett snabbt tryck ändå visar hela nedtrycket.
    func up() {
        repeatTask?.cancel()
        repeatTask = nil
        let held = downAt.map { Date().timeIntervalSince($0) } ?? TRV2.Motion.minHold
        let remaining = max(TRV2.Motion.minHold - held, 0)
        releaseTask?.cancel()
        releaseTask = Task { @MainActor [weak self] in
            if remaining > 0 {
                try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }
            self?.isPressed = false
            self?.side = nil
            self?.isGlowing = false
        }
    }

    /// Appen gick i bakgrunden, eller anslutningen föll: släpp allt genast.
    func cancel() {
        repeatTask?.cancel()
        repeatTask = nil
        releaseTask?.cancel()
        releaseTask = nil
        isPressed = false
        side = nil
        isGlowing = false
    }
}

/// Vilken del av en vippa eller styrring som trycktes.
enum TRPressSide: Equatable {
    case left, right, up, down, center

    /// Åt vilket håll ytan tippar, i grader kring x- och y-axeln.
    var tilt: (x: Double, y: Double) {
        switch self {
        case .left: return (0, -TRV2.Motion.tilt)
        case .right: return (0, TRV2.Motion.tilt)
        case .up: return (-TRV2.Motion.tilt, 0)
        case .down: return (TRV2.Motion.tilt, 0)
        case .center: return (0, 0)
        }
    }

    /// Hur glöden förskjuts, starkast utåt från tryckt ände.
    var glowOffset: CGSize {
        let d = TRV2.Motion.Glow.rockerOffset
        switch self {
        case .left: return CGSize(width: -d, height: 0)
        case .right: return CGSize(width: d, height: 0)
        case .up: return CGSize(width: 0, height: -d)
        case .down: return CGSize(width: 0, height: d)
        case .center: return .zero
        }
    }
}

// MARK: - Ytan

/// Tangentens yta ur SPEC §1. Top-down: inga synliga sidokanter och ingen
/// tjocklek under knappen. Djupet görs bara med ljus och skugga på ytan.
struct TRSurface<S: InsettableShape>: View {
    let shape: S
    var pressed: Bool
    /// Grön variant: OK och primärknappar.
    var isPrimary: Bool = false
    /// Vilken sida som är nedtryckt. Den halvan mörknar inifrån kanten.
    var darkenFrom: TRPressSide?

    var body: some View {
        shape
            .fill(fill)
            .overlay {
                // Kupad glans. Ellipsen i facit är 90 x 60 procent av ytan;
                // EllipticalGradient är den närmaste SwiftUI-formen.
                if !pressed {
                    shape.fill(
                        EllipticalGradient(
                            colors: [isPrimary ? TRV2.Color.okDome : TRV2.Color.keyDome,
                                     Color.clear],
                            center: UnitPoint(x: 0.5, y: 0.02),
                            startRadiusFraction: 0,
                            endRadiusFraction: 0.62
                        )
                    )
                }
            }
            .overlay {
                // Mörkning av tryckt halva: gradient svart 22 % mot 0,
                // inifrån den tryckta kanten.
                if let darkenFrom {
                    shape.fill(
                        LinearGradient(colors: [Color.black.opacity(0.22),
                                                Color.black.opacity(0)],
                                       startPoint: Self.start(darkenFrom),
                                       endPoint: Self.end(darkenFrom))
                    )
                }
            }
            .overlay {
                // Inre kanter: ljus överkant, mörk nederkant, svag ram.
                shape
                    .strokeBorder(innerTop, lineWidth: TRV2.KeySurface.innerTopWidth)
                    .mask(
                        LinearGradient(colors: [.white, .clear],
                                       startPoint: .top, endPoint: .center)
                    )
            }
            .overlay {
                shape
                    .strokeBorder(innerBottom, lineWidth: TRV2.KeySurface.innerBottomWidth)
                    .mask(
                        LinearGradient(colors: [.clear, .white],
                                       startPoint: .center, endPoint: .bottom)
                    )
            }
            .overlay {
                shape.strokeBorder(TRV2.KeySurface.innerRim, lineWidth: 1)
            }
            .overlay {
                shape.strokeBorder(TRV2.KeySurface.outline, lineWidth: 1)
                    .blendMode(.multiply)
            }
            // Yttre skuggor tas bort vid nedtryck: ytan ligger ned i ytan.
            .shadow(color: pressed ? .clear : TRV2.KeySurface.shadowNear,
                    radius: TRV2.KeySurface.shadowNearRadius,
                    y: TRV2.KeySurface.shadowNearY)
            .shadow(color: pressed ? .clear : TRV2.KeySurface.shadowFar,
                    radius: TRV2.KeySurface.shadowFarRadius,
                    y: TRV2.KeySurface.shadowFarY)
            // Inre skugga vid nedtryck.
            .overlay {
                if pressed {
                    shape
                        .strokeBorder(Color.black.opacity(0.45), lineWidth: 4)
                        .blur(radius: 3)
                        .mask(shape.fill(Color.white))
                }
            }
    }

    private var fill: AnyShapeStyle {
        if pressed { return AnyShapeStyle(TRV2.KeySurface.pressedGradient) }
        return AnyShapeStyle(isPrimary ? TRV2.KeySurface.okGradient : TRV2.KeySurface.gradient)
    }

    private static func start(_ side: TRPressSide) -> UnitPoint {
        switch side {
        case .left: return .leading
        case .right: return .trailing
        case .up: return .top
        case .down: return .bottom
        case .center: return .center
        }
    }

    private static func end(_ side: TRPressSide) -> UnitPoint {
        switch side {
        case .left: return .trailing
        case .right: return .leading
        case .up: return .bottom
        case .down: return .top
        case .center: return .center
        }
    }

    private var innerTop: Color {
        isPrimary ? TRV2.KeySurface.okInnerTop : TRV2.KeySurface.innerTop
    }

    private var innerBottom: Color {
        isPrimary ? TRV2.KeySurface.okInnerBottom : TRV2.KeySurface.innerBottom
    }
}

// MARK: - Glöden

/// Glöden runt en tryckt tangent. Mjuk, utan skarp kant närmast knappen.
struct TRGlow<S: Shape>: View {
    let shape: S
    var visible: Bool
    var color: Color = TRV2.Color.accent
    var offset: CGSize = .zero

    var body: some View {
        shape
            .fill(color.opacity(visible ? TRV2.Motion.Glow.opacity : 0))
            .blur(radius: TRV2.Motion.Glow.radius)
            // Spridningen görs med ett andra, bredare lager i stället för en
            // kontur: facit säger uttryckligen ingen skarp kant.
            .overlay {
                shape
                    .fill(color.opacity(visible ? TRV2.Motion.Glow.opacity * 0.6 : 0))
                    .blur(radius: TRV2.Motion.Glow.radius + TRV2.Motion.Glow.spread * 2)
            }
            .offset(offset)
            .allowsHitTesting(false)
    }
}

// MARK: - Tryckgesten

/// Lägger tryckbeteendet på en vy. Kommandot går i `onDown`, vid touchDown.
struct TRPressGesture: ViewModifier {
    @ObservedObject var state: TRPressState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var side: TRPressSide?
    var enabled: Bool = true
    var onDown: () -> Void
    var repeating: (() -> Void)?

    func body(content: Content) -> some View {
        content
            // Reduce Motion: ingen skala. Bara mörkning och glöd.
            .scaleEffect(scale)
            .animation(state.isPressed ? TRV2.Motion.pressIn : TRV2.Motion.release,
                       value: state.isPressed)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard enabled, !state.isPressed else { return }
                        // Kommandot först, det visuella sedan.
                        onDown()
                        state.down(side, repeating: repeating)
                    }
                    .onEnded { _ in
                        guard enabled else { return }
                        state.up()
                    },
                including: enabled ? .all : .subviews
            )
    }

    private var scale: CGFloat {
        guard state.isPressed, !reduceMotion else { return 1 }
        return TRV2.Motion.pressScale
    }
}

extension View {
    /// Tryckbeteendet ur SPEC §2.
    func trPress(_ state: TRPressState,
                 side: TRPressSide? = nil,
                 enabled: Bool = true,
                 onDown: @escaping () -> Void,
                 repeating: (() -> Void)? = nil) -> some View {
        modifier(TRPressGesture(state: state,
                                side: side,
                                enabled: enabled,
                                onDown: onDown,
                                repeating: repeating))
    }

    /// Tippningen för vippor och styrringen. Reduce Motion stänger av den.
    func trTilt(_ side: TRPressSide?, reduceMotion: Bool) -> some View {
        let tilt = side?.tilt ?? (x: 0, y: 0)
        return self
            .rotation3DEffect(.degrees(reduceMotion ? 0 : tilt.x),
                              axis: (x: 1, y: 0, z: 0),
                              perspective: 0.6)
            .rotation3DEffect(.degrees(reduceMotion ? 0 : tilt.y),
                              axis: (x: 0, y: 1, z: 0),
                              perspective: 0.6)
    }
}
