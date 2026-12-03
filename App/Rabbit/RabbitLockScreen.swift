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
    /// Vilket tema appen visar. Ljust tema får den ljusa kaninen, den ljusa
    /// bakgrunden och en mörk statusrad; mörkt är oförändrat.
    @Environment(\.colorScheme) private var scheme
    @State private var counter = RabbitUnlockCounter()
    @State private var glowing = false
    @State private var beat: CGFloat = 1

    /// Den SYNLIGA kaninen tar 75 % av skärmens bredd.
    private static let widthShare: CGFloat = 0.75

    // Webbscenen ritar kaninen med marginal inuti sin egen ruta, så rutan och
    // kaninen är inte samma sak. Talen nedan är uppmätta ur
    // TechRabbit-Original.html: vertexdatan projiceras genom scenens egen
    // vertex-shader i neutralt läge, och bara de hörn vars texel i fotot är
    // ogenomskinliga (alfa >= 0,025, samma gräns som fragment-shaderns
    // discard) räknas. Det som blir kvar är den kanin ögat ser, ytterkant öra
    // till öra respektive huvudets bredd. Huvudet är det breddaste: kinderna
    // når 0,50941 av rutan och öronens ytterkanter 0,50774.
    //
    // Resultat: i neutralt läge täcker den ritade kaninen 0,50941 av rutans
    // bredd och 0,75753 av dess höjd. Med rutan på 75 % av skärmen, som i
    // bygge 29, blev den synliga kaninen därför bara 38 % av skärmbredden.
    private static let drawnWidthShare: CGFloat = 0.50941
    private static let drawnHeightShare: CGFloat = 0.75753
    /// Rutans proportion, 180 × 190. Oförändrad, så kaninen skalas likformigt.
    private static let aspect: CGFloat = 190.0 / 180.0

    /// Huvudet sitter under öronen: tryckytan täcker nedre delen av den
    /// SYNLIGA kaninen, mitt i bredden.
    private static let headWidth: CGFloat = 0.62
    private static let headHeight: CGFloat = 0.46

    // Upplåsningen tar ungefär en sekund: glöden stiger, ligger kvar en stund
    // och tonar sedan bort samtidigt som fjärren kommer fram. Bortoningen ägs
    // av AiMRemoteApp, som tonar hela lagret på TRMotion.push (0,32 s) när
    // onUnlock ropas. 0,25 + 0,35 + 0,32 = 0,92 s.
    private static let glowRise: Double = 0.25
    private static let glowHold: Double = 0.35

    /// Tryckpulsen: kaninen förstoras 6 % och är tillbaka direkt.
    private static let beatScale: CGFloat = 1.06
    private static let beatDuration: Double = 0.15

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            // Rutan webbvyn får är större än kaninen, just så mycket att den
            // ritade kaninen landar på 75 % av skärmens bredd.
            let surfaceWidth = size.width * Self.widthShare / Self.drawnWidthShare
            let surfaceHeight = surfaceWidth * Self.aspect
            // Den synliga kaninen, som glöden och tryckytan rättar sig efter.
            let rabbitWidth = size.width * Self.widthShare
            let rabbitHeight = surfaceHeight * Self.drawnHeightShare
            ZStack {
                backdrop
                glow(in: size)
                TechRabbitTiltView(isActive: isLocked, light: scheme != .dark)
                    .frame(width: surfaceWidth, height: surfaceHeight)
                    // Pulsen är en ren transform och rör inte layouten.
                    .scaleEffect(beat)
                if isLocked {
                    head(width: rabbitWidth, height: rabbitHeight)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .background(TR.Colors.of(scheme).background)
        // Ingenting i lagret får hänga utanför skärmens kanter. Klippningen
        // ligger före ignoresSafeArea, annars klipps den utvidgade ytan bort.
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(!isLocked)
        // Här satt tidigare en liten vy som bad om mörk statusrad medan
        // kaninen låg uppe. I direktiv 39 blev önskemålet beroende av
        // `scheme`, som den här vyn själv läser — en vy som både läser
        // colorScheme och skriver preferredColorScheme får SwiftUI att
        // växla fram och tillbaka och bygga om innehållet om och om igen.
        // Vyn är borta: statusraden följer appens eget utseendeval, som
        // RemoteRoot redan ber om, och kaninskärmen slutar bygga om sig.
        .onChange(of: isLocked) { locked in
            if locked {
                counter.reset()
                glowing = false
                beat = 1
            }
        }
    }

    /// Låsskärmens egen bakgrund. Mörkt läge är oförändrat: samma lodräta
    /// toning som förut, hämtad ur RemoteBackground. Ljust läge är samma
    /// uppbyggnad speglad i ljusa toner — en jämn yta som mörknar nedåt.
    /// Fjärrens bakgrund med glöd och glansband hör inte hemma här.
    private var backdrop: some View {
        Group {
            if scheme == .dark {
                LinearGradient(
                    colors: [Color(hex: 0x0C171D), Color(hex: 0x050A0E)],
                    startPoint: .top, endPoint: .bottom
                )
            } else {
                ZStack {
                    TR.Colors.light.background
                    LinearGradient(
                        colors: [Color.black.opacity(0), Color.black.opacity(0.06)],
                        startPoint: .top, endPoint: .bottom
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Stor, mjuk grön dimma bakom kaninen i appens accentfärg, som tonar ut
    /// mot mörkt långt innan skärmens kant. Ingen skarp ring. Den syns hela
    /// tiden medan skärmen är uppe och blir starkare vid upplåsning.
    private func glow(in size: CGSize) -> some View {
        let accent = TR.Colors.of(scheme).accent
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

    /// Osynlig tryckyta över kaninens huvud, mätt mot den synliga kaninen och
    /// inte mot webbvyns ruta. Kaninvyn själv tar inga tryck. Ytan finns bara
    /// medan skärmen är uppe, så att den inte ligger kvar i
    /// tillgänglighetsträdet ovanpå fjärren.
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
        let unlocking = counter.register(at: ProcessInfo.processInfo.systemUptime)
        pulse()
        // Tick och puls går i samma ögonblick: båda ligger här, i samma
        // synkrona vända. Tryck ett och två får ticket. Tredje trycket, det
        // som låser upp, får bara upplåsningens felhaptik och inget tick,
        // så att de två inte krockar i haptikens 80-millisekundersgrind.
        // TRHaptics läser raden Knappvibration i Inställningar, precis som
        // all annan haptik i appen.
        if unlocking {
            unlock()
        } else {
            TRHaptics.play(.key)
        }
    }

    /// Mycket snabb puls vid varje tryck: 6 % större och direkt tillbaka,
    /// 0,15 s från början till slut. Med Minska rörelse ingen puls.
    private func pulse() {
        guard !reduceMotion else { return }
        let half = Self.beatDuration / 2
        withAnimation(.easeOut(duration: half)) { beat = Self.beatScale }
        DispatchQueue.main.asyncAfter(deadline: .now() + half) {
            withAnimation(.easeIn(duration: half)) { beat = 1 }
        }
    }

    /// Tredje trycket: iOS felhaptik, glöden tar i, och därefter tonar
    /// skärmen bort mot fjärren. Med Minska rörelse blir påtagningen en kort
    /// toning i stället.
    private func unlock() {
        guard isLocked else { return }
        counter.reset()
        TRHaptics.play(.error)
        let rise: Animation = reduceMotion
            ? TRMotion.crossfade
            : Animation.easeOut(duration: Self.glowRise)
        withAnimation(rise) { glowing = true }
        let hold = reduceMotion ? TRMotion.swap : Self.glowHold
        DispatchQueue.main.asyncAfter(deadline: .now() + hold) { onUnlock() }
    }
}
