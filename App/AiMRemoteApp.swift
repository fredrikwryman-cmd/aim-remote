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
    /// Kaninskärmen möter användaren vid varje kallstart och varje gång appen
    /// kommer tillbaka från bakgrunden. UI-testerna startar appen med
    /// `-tr.remote.onboarded` och hoppar då över den.
    @State private var rabbitLocked = !RabbitLock.isSuppressed()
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
        // Delegaten för notiser måste vara satt innan appen är klar med
        // starten, annars kan ett tryck på notisen som väckte appen tappas.
        // Inget tillstånd begärs här: frågan ställs först när Lyssningsläge
        // slås på (Fredriks beslut, direktiv 65).
        SongNotifier.shared.install()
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
            // Kaninlagret ligger som overlay och inte som syskon i ZStack-en.
            // En overlay mäts mot det den ligger över och kan aldrig ändra
            // dess storlek; som syskon drog lagret i stället ut roten bredare
            // än skärmen, så att fjärren ritades förstorad och beskuren.
            // Lagret ligger kvar även när det är dolt, så att webbvyn inuti
            // kaninen inte laddas om vid varje återkomst.
            .overlay {
                RabbitLockScreen(isLocked: rabbitLocked) {
                    let motion = UIAccessibility.isReduceMotionEnabled
                    withAnimation(.easeOut(duration: motion ? TRMotion.swap : TRMotion.push)) {
                        rabbitLocked = false
                    }
                }
                .opacity(rabbitLocked ? 1 : 0)
                .allowsHitTesting(rabbitLocked)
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
                    // Kaninen läggs tillbaka medan skärmen är borta, så att
                    // den möter användaren vid återkomsten. Låsningen sker
                    // här och inte vid .active, så att ett kort .inactive
                    // (Kontrollcenter, en systemruta) inte låser fjärren.
                    if !RabbitLock.isSuppressed() { rabbitLocked = true }
                default:
                    break
                }
            }
        }
    }
}
