import XCTest
@testable import AiMRemote

/// Lagringsgrupperna per byggvariant. Testerna körs i den STABILA appen, så
/// de bevisar både att uppslagningen är rätt och att den app Fredrik redan
/// har installerad fortfarande pekar på exakt samma grupper som före V2.
///
/// Motsvarande kontroll från V2:s sida ligger i TestsV2/V2VariantTests.swift.
final class VariantConfigTests: XCTestCase {

    // MARK: - Oförändrade identifierare för stabil variant

    func testStableValuesAreExactlyTheOnesUsedBeforeV2() {
        // Skrivna som bokstäver, inte hämtade ur koden: ändras de någonsin
        // tappar den installerade appen sin parkoppling.
        XCTAssertEqual(SharedConfiguration.stable.appGroup, "group.se.aim.remote")
        XCTAssertEqual(SharedConfiguration.stable.keychainSuffix, "se.aim.remote.shared")
        XCTAssertEqual(SharedConfiguration.stable.variant, "stabil")
    }

    func testV2ValuesAreTheApprovedOnes() {
        XCTAssertEqual(SharedConfiguration.v2.appGroup, "group.se.aim.remote.v2")
        XCTAssertEqual(SharedConfiguration.v2.keychainSuffix, "se.aim.remote.v2.shared")
        XCTAssertEqual(SharedConfiguration.v2.variant, "v2")
    }

    func testRunningHostIsTheStableVariant() {
        // Testvärden är den stabila appen, så den körande konfigurationen
        // måste vara den stabila.
        XCTAssertEqual(Shared.configuration, SharedConfiguration.stable)
        XCTAssertEqual(Shared.variant, "stabil")
        XCTAssertEqual(Shared.appGroup, "group.se.aim.remote")
        XCTAssertEqual(Shared.keychainSuffix, "se.aim.remote.shared")
        XCTAssertTrue(Shared.isConfigured)
    }

    // MARK: - Korrekt gruppkonfiguration per variant

    func testBundleIdentifiersMapToTheirOwnVariant() {
        let cases: [(String, SharedConfiguration)] = [
            ("se.aim.remote", .stable),
            ("se.aim.remote.widget", .stable),
            ("se.aim.remote.v2", .v2),
            ("se.aim.remote.v2.widget", .v2)
        ]
        for (bundle, expected) in cases {
            XCTAssertEqual(SharedConfiguration.resolve(bundleID: bundle, info: nil), expected,
                           "fel variant för \(bundle)")
        }
    }

    func testAppAndWidgetOfTheSameVariantShareTheSameGroups() {
        let app = SharedConfiguration.resolve(bundleID: "se.aim.remote", info: nil)
        let widget = SharedConfiguration.resolve(bundleID: "se.aim.remote.widget", info: nil)
        XCTAssertEqual(app, widget)

        let appV2 = SharedConfiguration.resolve(bundleID: "se.aim.remote.v2", info: nil)
        let widgetV2 = SharedConfiguration.resolve(bundleID: "se.aim.remote.v2.widget", info: nil)
        XCTAssertEqual(appV2, widgetV2)
    }

    func testInfoPlistVariantDecidesTheGroups() {
        XCTAssertEqual(SharedConfiguration.resolve(bundleID: nil, info: ["TR_VARIANT": "v2"]),
                       SharedConfiguration.v2)
        XCTAssertEqual(SharedConfiguration.resolve(bundleID: nil, info: ["TR_VARIANT": "stabil"]),
                       SharedConfiguration.stable)
    }

    // MARK: - Isolering mellan stabil och V2

    func testTheTwoVariantsShareNoGroupAtAll() {
        XCTAssertNotEqual(SharedConfiguration.stable.appGroup, SharedConfiguration.v2.appGroup)
        XCTAssertNotEqual(SharedConfiguration.stable.keychainSuffix,
                          SharedConfiguration.v2.keychainSuffix)
    }

    /// `se.aim.remote.v2` börjar med `se.aim.remote`. Hade uppslagningen
    /// gjorts på prefix hade V2 fått den stabila appens identitet.
    func testV2BundleIsNotTreatedAsAPrefixOfTheStableBundle() {
        XCTAssertEqual(SharedConfiguration.resolve(bundleID: "se.aim.remote.v2", info: nil),
                       SharedConfiguration.v2)
        XCTAssertNotEqual(SharedConfiguration.resolve(bundleID: "se.aim.remote.v2", info: nil),
                          SharedConfiguration.stable)
    }

    // MARK: - Avsaknad av fallback

    func testV2NeverFallsBackToStableWhenTheVariantIsUnknown() {
        // Okänt variantnamn i Info.plist: ingen konfiguration alls, aldrig
        // den stabila.
        for bad in ["", "V2", "stable", "prod", "v3", "  "] {
            let resolved = SharedConfiguration.resolve(bundleID: "se.aim.remote.v2",
                                                       info: ["TR_VARIANT": bad])
            XCTAssertNil(resolved, "\(bad) borde inte ge någon konfiguration")
        }
    }

    func testMismatchBetweenBundleAndPlistGivesNoConfiguration() {
        // Felkonfigurerat bygge: plisten säger stabil, bundle-id säger V2.
        XCTAssertNil(SharedConfiguration.resolve(bundleID: "se.aim.remote.v2",
                                                 info: ["TR_VARIANT": "stabil"]))
        XCTAssertNil(SharedConfiguration.resolve(bundleID: "se.aim.remote",
                                                 info: ["TR_VARIANT": "v2"]))
    }

    func testUnknownBundleWithoutPlistKeyGivesNoConfiguration() {
        XCTAssertNil(SharedConfiguration.resolve(bundleID: "se.aim.remote.v3", info: nil))
        XCTAssertNil(SharedConfiguration.resolve(bundleID: nil, info: nil))
        XCTAssertNil(SharedConfiguration.resolve(bundleID: nil, info: [:]))
    }

    func testNonStringVariantKeyIsRefused() {
        XCTAssertNil(SharedConfiguration.resolve(bundleID: "se.aim.remote.v2",
                                                 info: ["TR_VARIANT": 2]))
    }

    // MARK: - Saknad eller ogiltig konfiguration hanteras säkert

    func testMissingConfigurationNamesNoRealGroup() {
        // Sentinelvärdena får inte vara någon riktig grupp: de finns i ingen
        // entitlements-fil, så varje fråga faller på behörighet i stället för
        // att träffa den stabila appens lagring.
        let unconfiguredAppGroup = "group.se.aim.remote.unconfigured"
        let unconfiguredSuffix = "se.aim.remote.unconfigured"
        for known in SharedConfiguration.all {
            XCTAssertNotEqual(known.appGroup, unconfiguredAppGroup)
            XCTAssertNotEqual(known.keychainSuffix, unconfiguredSuffix)
        }
    }

    func testNamedOnlyAcceptsTheTwoApprovedVariants() {
        XCTAssertEqual(SharedConfiguration.named("stabil"), SharedConfiguration.stable)
        XCTAssertEqual(SharedConfiguration.named("v2"), SharedConfiguration.v2)
        XCTAssertNil(SharedConfiguration.named(nil))
        XCTAssertNil(SharedConfiguration.named(""))
        XCTAssertNil(SharedConfiguration.named("Stabil"))
    }

    // MARK: - Nyckelringsgruppen hör ihop med varianten

    func testKeychainGroupBelongsToTheRunningVariant() {
        XCTAssertTrue(Shared.keychainGroup.hasSuffix(SharedConfiguration.stable.keychainSuffix))
        XCTAssertFalse(Shared.keychainGroup.hasSuffix(SharedConfiguration.v2.keychainSuffix))
        XCTAssertNotEqual(Shared.ownGroup, Shared.keychainGroup)
    }
}
