import SwiftUI
import UIKit

/// Kaninskärmen. Möter användaren vid varje kallstart och varje gång appen
/// kommer tillbaka från bakgrunden. Bara kaninen, centrerad, på appens mörka
/// bakgrund: ingen text och ingen knapp.
///
/// Vyn ligger kvar i roten även när den är dold, så att webbvyn inuti
/// TechRabbitTiltView inte laddas om vid varje återkomst. När skärmen är dold
/// är `isLocked` falskt, och då är sensorn avstängd och ytan tar inga tryck.
@available(iOS 16.0, *)
@MainActor
struct RabbitLockScreen: View {
    /// Sant när skärmen ligger över fjärren.
    var isLocked: Bool
    /// Ropas när tre tryck kommit in i tid och glöden hunnit synas.
    var onUnlock: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var counter = RabbitUnlockCounter()
    @State private var glowing = false

    /// Kaninens ruta. Underlaget visar den i 180 × 190; samma proportion här,
    /// uppskalad eftersom kaninen är det enda som syns på skärmen.
    private static let rabbit = CGSize(width: 270, height: 285)
    /// Huvudet sitter under öronen: tryckytan täcker nedre delen av rutan,
    /// mitt i bredden. 167 × 131 punkter, alltså långt över 44 × 44.
    private static let headWidth: CGFloat = 0.62
    private static let headHeight: CGFloat = 0.46

    var body: some View {
        ZStack {
            RemoteBackground()
            ZStack {
                glow
                TechRabbitTiltView(isActive: isLocked)
                    .frame(width: Self.rabbit.width, height: Self.rabbit.height)
                head
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TR.Colors.dark.background)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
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

    /// Mjuk grön glöd i appens accentfärg. Ingen ring närmast kaninen.
    private var glow: some View {
        let accent = TR.Colors.dark.accent
        return RadialGradient(
            gradient: Gradient(stops: [
                .init(color: accent.opacity(0.30), location: 0),
                .init(color: accent.opacity(0.17), location: 0.42),
                .init(color: accent.opacity(0.06), location: 0.72),
                .init(color: accent.opacity(0), location: 1)
            ]),
            center: .center,
            startRadius: 0,
            endRadius: Self.rabbit.width * 0.95
        )
        .frame(width: Self.rabbit.width * 1.9, height: Self.rabbit.width * 1.9)
        .blur(radius: 26)
        .opacity(glowing ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// Osynlig tryckyta över kaninens huvud. Kaninvyn själv tar inga tryck.
    private var head: some View {
        Color.clear
            .frame(width: Self.rabbit.width * Self.headWidth,
                   height: Self.rabbit.height * Self.headHeight)
            .contentShape(Rectangle())
            .offset(y: Self.rabbit.height * (0.5 - Self.headHeight / 2))
            .onTapGesture { tapped() }
            .accessibilityElement()
            .accessibilityLabel("Kaninen")
            .accessibilityAction(named: "Lås upp") { unlock() }
    }

    private func tapped() {
        guard isLocked else { return }
        if counter.register(at: ProcessInfo.processInfo.systemUptime) { unlock() }
    }

    /// Kort haptik, sedan glöden, och därefter tonar skärmen bort mot fjärren.
    /// Med Minska rörelse blir glöden en kort toning i stället.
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
