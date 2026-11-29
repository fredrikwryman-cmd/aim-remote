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
                }
                #if CAST_TESTVIEW
                if CastTestEntry.visible() {
                    VStack {
                        HStack {
                            Button("CAST") { castTestViewOpen = true }
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .padding(6)
                                .background(.red)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        Spacer()
                    }
                    .padding(.leading, 8)
                    .zIndex(2)
                }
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
