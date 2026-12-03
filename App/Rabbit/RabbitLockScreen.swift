import SwiftUI
import UIKit

/// Kaninskärmen. Möter användaren vid varje kallstart och varje gång appen
/// kommer tillbaka från bakgrunden. Bara kaninen, centrerad, på appens mörka
/// bakgrund med en grön dimma bakom sig: ingen text och ingen knapp.
///
/// Vyn ligger kvar i roten även när den är dold, så att webbvyn inuti
/// TechRabbitTiltView inte laddas om vid varje återkomst. När skärmen är dold
/// är `isLocked` falskt, och då är sensorn avstängd, ytan tar inga tryck och
/// ingenting av lagret syns för VoiceOver.
///
/// Allt innehåll mäts mot den yta vyn faktiskt får och klipps mot den. Lagret
/// får aldrig bli större än skärmen: `AiMRemoteApp` lägger det som en overlay,
/// och en overlay kan inte ändra storleken på det den ligger över.
@available(iOS 16.0, *)
@MainActor
struct RabbitLockScreen: View {
    /// Sant när skärmen ligger över fjärren.
    var isLocked: Bool
    /// Ropas när tre tryck kommit in i tid och glöden hunnit svara.
    var onUnlock: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var counter = RabbitUnlockCounter()
    @State private var glowing = false

    /// Kaninen tar 75 % av skärmens bredd.
    private static let widthShare: CGFloat = 0.75
    /// Underlagets proportion, 180 × 190.
    private static let aspect: CGFloat = 190.0 / 180.0
    /// Huvudet sitter under öronen: tryckytan täcker nedre delen av kaninens
    /// ruta, mitt i bredden.
    private static let headWidth: CGFloat = 0.62
    private static let headHeight: CGFloat = 0.46

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let rabbitWidth = size.width * Self.widthShare
            let rabbitHeight = rabbitWidth * Self.aspect
            ZStack {
                RemoteBackground()
                glow(in: size)
                TechRabbitTiltView(isActive: isLocked)
                    .frame(width: rabbitWidth, height: rabbitHeight)
                head(width: rabbitWidth, height: rabbitHeight)
            }
            .frame(width: size.width, height: size.height)
        }
        .background(TR.Colors.dark.background)
        // Ingenting i lagret får hänga utanför skärmens kanter. Klippningen
        // ligger före ignoresSafeArea, annars klipps den utvidgade ytan bort.
        .clipped()
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(!isLocked)
        // Statusraden ska vara ljus medan kaninen ligger uppe. Önskemålet
        // skickas från en egen liten vy som bara finns då, i stället för att
        // skicka nil härifrån när skärmen är dold: nil är också ett värde och
        // skulle slå ut det RemoteRoot önskar, alltså appens ljusa läge.
        // Vyn bär ingenting annat, så att den får skapas om fritt.
        .overlay(alignment: .center) {
            if isLocked {
                Color.clear
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .preferredColorScheme(.dark)
            }
        }
        .onChange(of: isLocked) { locked in
            if locked {
                counter.reset()
                glowing = false
            }
        }
    }

    /// Stor, mjuk grön dimma bakom kaninen i appens accentfärg, som tonar ut
    /// mot mörkt långt innan skärmens kant. Ingen skarp ring. Den syns hela
    /// tiden medan skärmen är uppe och blir starkare vid upplåsning.
    private func glow(in size: CGSize) -> some View {
        let accent = TR.Colors.dark.accent
        let strength: Double = glowing ? 1.9 : 1.0
        return RadialGradient(
            gradient: Gradient(stops: [
                .init(color: accent.opacity(0.170 * strength), location: 0),
                .init(color: accent.opacity(0.125 * strength), location: 0.26),
                .init(color: accent.opacity(0.060 * strength), location: 0.52),
                .init(color: accent.opacity(0.018 * strength), location: 0.76),
                .init(color: accent.opacity(0), location: 1)
            ]),
            center: .center,
            startRadius: 0,
            endRadius: max(size.width, size.height) * 0.52
        )
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    /// Osynlig tryckyta över kaninens huvud. Kaninvyn själv tar inga tryck.
    private func head(width: CGFloat, height: CGFloat) -> some View {
        Color.clear
            .frame(width: width * Self.headWidth, height: height * Self.headHeight)
            .contentShape(Rectangle())
            .offset(y: height * (0.5 - Self.headHeight / 2))
            .onTapGesture { tapped() }
            .accessibilityElement()
            .accessibilityLabel("Kaninen")
            .accessibilityAction(named: "Lås upp") { unlock() }
    }

    private func tapped() {
        guard isLocked else { return }
        if counter.register(at: ProcessInfo.processInfo.systemUptime) { unlock() }
    }

    /// Kort haptik, glöden tar i, och därefter tonar skärmen bort mot fjärren.
    /// Med Minska rörelse blir påtagningen en kort toning i stället.
    private func unlock() {
        guard isLocked else { return }
        counter.reset()
        TRHaptics.play(.success)
        let rise: Animation = reduceMotion
            ? TRMotion.crossfade
            : Animation.easeOut(duration: TRMotion.theme)
        withAnimation(rise) { glowing = true }
        let hold = reduceMotion ? TRMotion.swap : TRMotion.theme
        DispatchQueue.main.asyncAfter(deadline: .now() + hold) { onUnlock() }
    }
}
