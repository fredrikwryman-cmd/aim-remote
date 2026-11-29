import CoreMotion
import SwiftUI

// Kaninen ur 4-kanin-animation.
//
// VAD SOM ÄR BYGGT OCH VAD SOM INTE ÄR DET
//
// Facit (`techrabbit-lutning.html`) är en WebGL fragment-shader: den
// förskjuter bilden pixel för pixel i 12 varv efter en djupkarta, lägger
// reflex, gröna ögon med puls och grön dimma bakom, och styr allt med gyrot.
//
// Den shadern går inte att göra i SwiftUI på iOS 16.4, som appen står på:
// `layerEffect` och `ShaderLibrary` kräver iOS 17. Ett eget Metal-lager i en
// MTKView hade gått, men det är ett per-pixel-pass som ritas varje bildruta,
// och build 25 föll just på rendering jag inte kunde prova.
//
// Det som är byggt är därför kaninen som en bild som lutar med gyrot: hela
// bilden roteras i stället för att förskjutas i djupled. Lutningen känns,
// men parallaxen mellan nära och fjärran gör det inte. Ögonens puls och
// reflexen finns inte, eftersom de kräver att lagren är åtskilda.
//
// Rörelsesensorn startas när vyn visas och stoppas när den försvinner, så
// den aldrig går i onödan.

/// Läser telefonens lutning. En instans per vy som visar kaninen, och den
/// stoppas när vyn försvinner.
@MainActor
final class TRTiltReader: ObservableObject {
    /// Lutningen, −1 till 1 i vardera led.
    @Published private(set) var x: Double = 0
    @Published private(set) var y: Double = 0

    /// Fullt utslag vid 20 grader, enligt facit.
    private static let fullDeflection: Double = 20

    private let motion = CMMotionManager()

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 30.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            let degrees = 180.0 / Double.pi
            let roll = data.attitude.roll * degrees
            // Telefonen hålls sällan plant, så lutningen framåt mäts från
            // cirka 30 grader och inte från noll.
            let pitch = data.attitude.pitch * degrees - 30
            let limit = Self.fullDeflection
            self?.y = max(min(roll / limit, 1), -1)
            self?.x = max(min(pitch / limit, 1), -1)
        }
    }

    func stop() {
        guard motion.isDeviceMotionActive else { return }
        motion.stopDeviceMotionUpdates()
        x = 0
        y = 0
    }
}

/// Kaninen med grön dimma bakom och lutning efter telefonen.
struct TRV2Rabbit: View {
    var width: CGFloat = 220
    /// Hur mycket bilden roteras vid fullt utslag. Facit anger lutning i
    /// djupled, som inte går att överföra rakt till en platt bild; åtta
    /// grader är valt för att kännas som facit utan att se vridet ut.
    var maximumTilt: Double = 8
    /// Läser gyrot. Facit vill ha kaninen i varje flikrubrik, men en
    /// rörelsesensor per vy vore samma misstag som build 25 gjorde med
    /// renderingen. Bara den stora kaninen på välkomstskärmen lutar.
    var tilts: Bool = true

    @StateObject private var tilt = TRTiltReader()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var active: Bool { tilts && !reduceMotion }

    var body: some View {
        ZStack {
            // Grön dimma bakom, enligt facit. Ett lager, ingen oskärpa.
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [TRV2.Color.accent.opacity(0.26), .clear],
                        center: .center, startRadius: 0, endRadius: width * 0.62)
                )
                .frame(width: width * 1.5, height: width * 1.5)

            Image("TRRabbit")
                .resizable()
                .scaledToFit()
                .frame(width: width)
                .rotation3DEffect(.degrees(active ? tilt.y * maximumTilt : 0),
                                  axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .rotation3DEffect(.degrees(active ? -tilt.x * maximumTilt : 0),
                                  axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                .animation(.easeOut(duration: 0.12), value: tilt.x)
                .animation(.easeOut(duration: 0.12), value: tilt.y)
        }
        .accessibilityHidden(true)
        .onAppear { if tilts, !reduceMotion { tilt.start() } }
        .onDisappear { tilt.stop() }
    }
}
