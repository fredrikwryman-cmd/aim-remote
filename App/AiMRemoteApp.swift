import SwiftUI
import UIKit

@main
@MainActor
struct AiMRemoteApp: App {
    @StateObject private var connection = TVConnection()
    /// Utseendet ägs här och sätts i RemoteRoot, som är vyn som läser det.
    @AppStorage("tr.remote.theme") private var appearanceRaw = AppearanceMode.standard.rawValue
    @AppStorage("tr.remote.onboarded") private var onboarded = false
    @Environment(\.scenePhase) private var scenePhase
    /// Splashen visas vid varje kallstart, före allt annat, och försvinner när
    /// den anropar sin closure. Läget bor i appen och inte i en vy, så att en
    /// återkomst från bakgrunden aldrig visar den igen: processen lever kvar
    /// och värdet står då redan på true (Fredriks beslut, direktiv 69).
    @State private var splashDone = false
    #if CAST_TESTVIEW
    // Cast-prototypen: egen delegat, egen tjänst, ingen koppling till
    // TVConnection. Finns bara när CAST_TESTVIEW är kompilerad in.
    @UIApplicationDelegateAdaptor(CastAppDelegate.self) private var castDelegate
    @State private var castTestViewOpen = false
    #endif

    init() {
        // Startargument flyttas till appens egen domän, annars kan temat
        // aldrig ändras under en UI-testkörning.
        LaunchSeed.apply()
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                #if CAST_TESTVIEW
                // V2-designen är appens gränssnitt i V2-målet. Den stabila
                // appen står kvar på v1 tills den nya designen är verifierad
                // på telefonen, så att det alltid finns en app som fungerar.
                TRV2Root(connection: connection,
                         player: castDelegate.localPlayer,
                         handoff: castDelegate.handoff,
                         browser: castDelegate.browser,
                         cast: castDelegate.cast,
                         onOpenCastTools: { castTestViewOpen = true })
                #else
                RemoteRoot(connection: connection, appearanceRaw: $appearanceRaw)
                #endif
                if !onboarded {
                    #if CAST_TESTVIEW
                    // Första start i V2-design: sex skärmar enligt facit, med
                    // nätverksförklaringen före iPhones egen fråga.
                    TRV2FirstRun(connection: connection) { onboarded = true }
                        .transition(.opacity)
                        .zIndex(1)
                    #else
                    // R01 visas bara vid första start och är alltid mörk.
                    StartView {
                        if UIAccessibility.isReduceMotionEnabled {
                            onboarded = true
                        } else {
                            withAnimation(.easeOut(duration: TRMotion.theme)) { onboarded = true }
                        }
                    }
                    .transition(.opacity)
                    .zIndex(1)
                    #endif
                }
                #if CAST_TESTVIEW
                // Den röda CAST-markeringen är borttagen ur huvudfjärren
                // enligt direktiv 15. Cast-verktygen nås från Inställningar.
                if castTestViewOpen {
                    CastTestView(service: castDelegate.cast,
                                 tests: castDelegate.tests,
                                 player: castDelegate.localPlayer,
                                 handoff: castDelegate.handoff,
                                 browser: castDelegate.browser) { castTestViewOpen = false }
                        .zIndex(3)
                }
                #endif
            }
            // Splashlagret ligger som overlay och inte som syskon i ZStack-en,
            // av samma skäl som kaninlagret gjorde: en overlay mäts mot det
            // den ligger över och kan aldrig ändra dess storlek. Som syskon
            // drog lagret i stället ut roten bredare än skärmen, så att
            // fjärren ritades förstorad och beskuren (bygge 28). Lagret tas
            // bort när splashen är spelad, så att dess tidslinje stannar och
            // ingen väg tillbaka finns.
            .overlay {
                if !splashDone {
                    AIRemoteSplash { splashDone = true }
                }
            }
            .task {
                // Återanslutningen startar direkt, oavsett startskärmen.
                connection.sceneBecameActive()
                #if CAST_TESTVIEW
                // Testmotorn får läsa fjärranslutningens läge, inget annat:
                // protokollet den ser har ingenting att anropa. TVConnection
                // är oförändrad.
                castDelegate.tests.remote = TVConnectionSnapshot(connection: connection)
                #endif
            }
            .onChange(of: scenePhase) { phase in
                switch phase {
                case .active:
                    // Tillbaka på skärmen: anslut om till aktiv TV av sig själv.
                    connection.sceneBecameActive()
                case .background:
                    // Anslutningen behålls den stund iOS ger oss och stängs
                    // sedan snyggt. Inga omförsök medan appen ligger undan.
                    connection.sceneLeftForeground()
                default:
                    break
                }
            }
        }
    }
}
