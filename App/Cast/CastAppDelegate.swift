#if CAST_TESTVIEW
import UIKit

/// Google dokumenterar att Cast-kontexten ska initieras tidigt i appens
/// livscykel, i `application:didFinishLaunchingWithOptions:`, för att
/// återupptagning av en session efter omstart ska fungera. Det finns ingen
/// dokumenterad lat initiering, så den sker här.
///
/// Delegaten äger `CastService` och lever hela appens livstid. Det är
/// avsiktligt: GCKSessionManager håller sina lyssnare svagt, så motorn måste
/// hållas stark någonstans, och SwiftUI-vyns livscykel får inte styra
/// sessionen. Att stänga testvyn avslutar alltså ingen session.
///
/// Delegaten kompileras bara in när CAST_TESTVIEW är satt. Butiksbygget har
/// ingen appdelegat och initierar aldrig Cast.
@MainActor
final class CastAppDelegate: NSObject, UIApplicationDelegate {
    /// Tjänsten testvyn läser. Egen livscykel, helt skild från TVConnection.
    let cast = CastService(engine: GoogleCastEngine())

    /// Den automatiska testmotorn. Ägs här och inte av vyn: bakgrundsmomentet
    /// kräver att körningen lever när produktägaren trycker hem, och att
    /// stänga testvyn får inte avbryta en pågående svit.
    lazy var tests = CastTestController(service: cast, sources: CastTestView.sources)

    /// Den lokala spelaren (etapp 09) och överlämningen mellan telefon och
    /// TV (etapp 12 och 13). Ägs här av samma skäl som Cast-tjänsten: de
    /// måste leva kvar när en vy stängs, och uppspelningen får inte dö av att
    /// man byter skärm.
    let localPlayer = LocalPlayer()
    lazy var handoff = CastHandoff(player: localPlayer, cast: cast)

    /// Webbläsaren med flikar (etapp 11). Ägs här så att flikarna och deras
    /// historik överlever att vyn stängs.
    let browser = WebBrowser()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        cast.start()
        return true
    }

    // Livscykeln loggas, eftersom den är själva orsaken till
    // suspensionsskäl 1: SDK:t vilar sessionen när appen bakgrundas och
    // försöker ansluta till mottagarappen igen när appen kommer fram. Utan de
    // här raderna gick det inte att se i loggen varför sessionen vilade.
    // Ingenting styrs härifrån: återupptagningen sköter SDK:t självt.

    func applicationDidEnterBackground(_ application: UIApplication) {
        cast.applicationDidEnterBackground()
        // Testmotorn kan inte lägga appen i bakgrunden själv. Det här är
        // enda sättet den får veta att produktägaren verkligen gjorde det.
        tests.applicationDidEnterBackground()
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        cast.applicationWillEnterForeground()
        tests.applicationWillEnterForeground()
    }

    func applicationWillTerminate(_ application: UIApplication) {
        cast.applicationWillTerminate()
    }
}

/// Om den tekniska ingången till testvyn ska visas. Den göms när appen körs
/// av UI-tester, som startar den med `-tr.remote.onboarded`, så att knappen
/// aldrig hamnar i en skärmbild. De befintliga UI-testerna kör mot det
/// stabila målet, som inte har knappen alls; vakten står kvar för den dag
/// V2 får egna skärmtester.
enum CastTestEntry {
    static func visible(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        !arguments.contains("-tr.remote.onboarded")
    }
}
#endif
