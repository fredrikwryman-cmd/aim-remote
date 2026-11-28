#if CAST_TESTVIEW
import UIKit

/// Google dokumenterar att Cast-kontexten ska initieras tidigt i appens
/// livscykel, i `application:didFinishLaunchingWithOptions:`, för att
/// återupptagning av en session efter omstart ska fungera. Det finns ingen
/// dokumenterad lat initiering, så den sker här.
///
/// Delegaten kompileras bara in när CAST_TESTVIEW är satt. Butiksbygget har
/// ingen appdelegat och initierar aldrig Cast.
@MainActor
final class CastAppDelegate: NSObject, UIApplicationDelegate {
    /// Tjänsten testvyn läser. Egen livscykel, helt skild från TVConnection.
    let cast = CastService(engine: GoogleCastEngine())

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        cast.start()
        return true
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
