import SwiftUI

// Tryckbeteendet ur SPEC §2, rättat efter fysisk test av build 25.
//
// "Kommandot skickas direkt vid touchDown. Allt nedan är visuellt och får
// aldrig fördröja kommandot."
//
// Build 25 föll på tre saker som alla låg här:
//
//  1. DragGesture gav inget tillförlitligt släpp. onEnded uteblir när gesten
//     avbryts, och eftersom nedtrycket spärrade nästa tryck blev tangenten
//     död för alltid. Nu används onLongPressGesture med minimumDuration 0,
//     vars `pressing` drivs av UIKit och lämnar false även vid avbrott.
//  2. Hålltiden på 200 ms sköt upp släppet och spärrade nästa tryck under
//     tiden. Den är borta. Släppet sker direkt.
//  3. Ytan och glöden kostade för mycket att rita. Se TRSurface och TRGlow.

/// Tryckets tillstånd för en tangent.
@MainActor
final class TRPressState: ObservableObject {
    @Published private(set) var isPressed = false

    /// Vilken riktning som trycktes, för vippor och styrringen. Nil för en
    /// vanlig tangent.
    @Published private(set) var side: TRPressSide?

    private var repeatTask: Task<Void, Never>?
    /// Nödbroms: skulle ett släpp ändå utebli släpps tangenten av sig själv.
    /// Ingen håller en tangent i tio sekunder, och en död tangent är värre
    /// än en som släpper för tidigt.
    private var watchdog: Task<Void, Never>?

    /// Trycket börjar. Kommandot har redan skickats av den som anropar.
    func down(_ side: TRPressSide? = nil, repeating: (() -> Void)? = nil) {
        self.side = side
        isPressed = true

        watchdog?.cancel()
        watchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled else { return }
            self?.up()
        }

        guard let repeating else { return }
        // Upprepning vid håll: efter 400 ms, sedan var 120 ms.
        repeatTask?.cancel()
        repeatTask = Task { @MainActor [weak self] in
            try? await Task.sleep(
                nanoseconds: UInt64(TRV2.Motion.Repeat.delay * 1_000_000_000))
            while !Task.isCancelled, self?.isPressed == true {
                repeating()
                TRHaptics.play(.key)
                try? await Task.sleep(
                    nanoseconds: UInt64(TRV2.Motion.Repeat.interval * 1_000_000_000))
            }
        }
    }

    /// Släpp, avbrott eller fingret utanför ytan. Alltid omedelbart: ingen
    /// visuell hålltid får spärra nästa tryck.
    func up() {
        repeatTask?.cancel()
        repeatTask = nil
        watchdog?.cancel()
        watchdog = nil
        isPressed = false
        side = nil
    }

    /// Appen gick i bakgrunden, eller anslutningen föll.
    func cancel() { up() }
}

/// Vilken del av en vippa eller styrring som trycktes.
enum TRPressSide: Equatable {
    case left, right, up, down, center

    /// Åt vilket håll ytan tippar, i grader.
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
/// tjocklek under knappen. Djupet görs med ljus och skugga på ytan.
///
/// Build 25 ritade sex overlays, två skuggor, två masker och en
/// multiply-blend per tangent. Varje mask och varje skugga är ett eget
/// renderingspass, så sjutton tangenter blev över trettio pass per bildruta.
/// Nu är det en fyllning, kupan, en gradientkontur och en skugga.
///
/// Gradientkonturen är nyckeln: den ger ljus överkant och mörk nederkant i
/// ETT pass, där build 25 använde två konturer med var sin gradientmask.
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
            .overlay { dome }
            .overlay { darkening }
            .overlay {
                shape.strokeBorder(edge, lineWidth: pressed ? 1.5 : 1.2)
            }
            .shadow(color: pressed ? .clear : TRV2.KeySurface.shadowFar,
                    radius: TRV2.KeySurface.shadowFarRadius,
                    y: TRV2.KeySurface.shadowFarY)
    }

    /// Kupad glans, bara när tangenten är uppe.
    @ViewBuilder
    private var dome: some View {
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

    @ViewBuilder
    private var darkening: some View {
        if let darkenFrom {
            shape.fill(
                LinearGradient(colors: [Color.black.opacity(0.22),
                                        Color.black.opacity(0)],
                               startPoint: Self.start(darkenFrom),
                               endPoint: Self.end(darkenFrom))
            )
        }
    }

    private var fill: AnyShapeStyle {
        if pressed { return AnyShapeStyle(TRV2.KeySurface.pressedGradient) }
        return AnyShapeStyle(isPrimary ? TRV2.KeySurface.okGradient
                                       : TRV2.KeySurface.gradient)
    }

    /// Ljus överkant, mörk nederkant, i en kontur.
    private var edge: LinearGradient {
        if pressed {
            return LinearGradient(colors: [Color.black.opacity(0.5),
                                           Color.white.opacity(0.06)],
                                  startPoint: .top, endPoint: .bottom)
        }
        return LinearGradient(
            colors: [isPrimary ? TRV2.KeySurface.okInnerTop : TRV2.KeySurface.innerTop,
                     isPrimary ? TRV2.KeySurface.okInnerBottom : TRV2.KeySurface.innerBottom],
            startPoint: .top, endPoint: .bottom)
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
}

// MARK: - Glöden

/// Glöden runt en tryckt tangent. Mjuk, utan skarp kant närmast knappen.
///
/// Build 25 la två oskärpor, radie 22 och 34, i vyträdet för VARJE tangent
/// och höll dem där med opacity 0 när de inte syntes. En oskärpa med noll
/// opacitet rastreras ändå, så telefonen ritade över trettio oskärpelager
/// per bildruta. Nu finns lagret bara medan glöden syns, och det är ett
/// lager i stället för två. Som mest en eller två tangenter glöder samtidigt.
struct TRGlow<S: Shape>: View {
    let shape: S
    var visible: Bool
    var color: Color = TRV2.Color.accent
    var offset: CGSize = .zero

    var body: some View {
        ZStack {
            if visible {
                shape
                    .fill(color.opacity(TRV2.Motion.Glow.opacity))
                    .blur(radius: TRV2.Motion.Glow.radius)
                    .offset(offset)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Tryckgesten

/// Lägger tryckbeteendet på en vy. Kommandot och haptiken går vid touchDown.
///
/// `onLongPressGesture(minimumDuration: 0)` används i stället för en
/// DragGesture, därför att dess `pressing` drivs av UIKit och lämnar false
/// även när gesten avbryts. Ett uteblivet släpp var orsaken till att
/// tangenter fastnade nedtryckta i build 25.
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
            .onLongPressGesture(minimumDuration: 0, maximumDistance: .infinity,
                                pressing: handle, perform: {})
            // Faller anslutningen eller går appen i bakgrunden mitt i ett
            // tryck kommer inget släpp. Då släpps tangenten här.
            .onChange(of: enabled) { still in
                if !still { state.up() }
            }
    }

    private func handle(_ down: Bool) {
        guard enabled else {
            if !down { state.up() }
            return
        }
        if down {
            guard !state.isPressed else { return }
            // Kommandot och haptiken först, det visuella sedan.
            onDown()
            TRHaptics.play(.key)
            state.down(side, repeating: repeating)
        } else {
            state.up()
        }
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
    /// Ett rotation3DEffect med sammansatt axel, inte två nästlade: varje
    /// 3D-effekt är ett eget lager.
    func trTilt(_ side: TRPressSide?, reduceMotion: Bool) -> some View {
        let tilt = side?.tilt ?? (x: 0, y: 0)
        let useX = abs(tilt.x) > abs(tilt.y)
        let degrees = reduceMotion ? 0 : (useX ? tilt.x : tilt.y)
        let axis: (x: CGFloat, y: CGFloat, z: CGFloat) = useX ? (1, 0, 0) : (0, 1, 0)
        return rotation3DEffect(.degrees(degrees), axis: axis, perspective: 0.6)
    }
}
