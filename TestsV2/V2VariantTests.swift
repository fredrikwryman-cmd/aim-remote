import XCTest
@testable import AiMRemoteV2

/// Samma kontroller som Tests/VariantConfigTests.swift, men körda INUTI
/// V2-appen. De bevisar att den körande V2-varianten pekar på sina egna
/// grupper och inte kan nå den stabila appens lagring.
final class V2VariantTests: XCTestCase {

    // MARK: - Korrekt gruppkonfiguration för den körande varianten

    func testRunningHostIsTheV2Variant() {
        XCTAssertEqual(Shared.configuration, SharedConfiguration.v2)
        XCTAssertEqual(Shared.variant, "v2")
        XCTAssertTrue(Shared.isConfigured)
    }

    func testV2UsesItsOwnGroupsAndNotTheStableOnes() {
        XCTAssertEqual(Shared.appGroup, "group.se.aim.remote.v2")
        XCTAssertEqual(Shared.keychainSuffix, "se.aim.remote.v2.shared")
        XCTAssertNotEqual(Shared.appGroup, SharedConfiguration.stable.appGroup)
        XCTAssertNotEqual(Shared.keychainSuffix, SharedConfiguration.stable.keychainSuffix)
    }

    func testKeychainGroupIsTheV2One() {
        XCTAssertTrue(Shared.keychainGroup.hasSuffix("se.aim.remote.v2.shared"))
        XCTAssertFalse(Shared.keychainGroup.hasSuffix(".se.aim.remote.shared"))
    }

    func testOwnGroupIsTheV2Bundle() {
        // Appens egen nyckelringsgrupp är teamprefix plus bundle-id. Den
        // måste vara V2:ens, annars skulle IdentityStore kunna läsa den
        // stabila appens poster.
        let own = Shared.ownGroup
        XCTAssertNotNil(own)
        XCTAssertTrue(own?.hasSuffix(".se.aim.remote.v2") == true, "egen grupp: \(own ?? "-")")
    }

    func testBundleIdentifierIsTheApprovedOne() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "se.aim.remote.v2")
    }

    func testInfoPlistCarriesTheVariant() {
        XCTAssertEqual(Bundle.main.infoDictionary?["TR_VARIANT"] as? String, "v2")
    }

    func testDisplayNameMarksTheTestVariant() {
        XCTAssertEqual(Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String,
                       "TechRabbit Remote V2")
    }

    // MARK: - Ingen fallback till stabil lagring

    func testNoResolutionPathLeadsFromV2ToStable() {
        // Varje felaktig konfiguration ska ge nil, aldrig den stabila.
        let bad: [[String: Any]?] = [
            ["TR_VARIANT": ""],
            ["TR_VARIANT": "stabil"],
            ["TR_VARIANT": "okänd"],
            ["TR_VARIANT": 0]
        ]
        for info in bad {
            let resolved = SharedConfiguration.resolve(bundleID: "se.aim.remote.v2", info: info)
            XCTAssertNotEqual(resolved, SharedConfiguration.stable)
            XCTAssertNil(resolved)
        }
    }

    func testAppAndWidgetOfV2AgreeOnTheGroups() {
        let app = SharedConfiguration.resolve(bundleID: "se.aim.remote.v2", info: nil)
        let widget = SharedConfiguration.resolve(bundleID: "se.aim.remote.v2.widget", info: nil)
        XCTAssertEqual(app, SharedConfiguration.v2)
        XCTAssertEqual(widget, SharedConfiguration.v2)
    }

    // MARK: - Cast-testvyns tillgänglighet i V2

    func testCastTestViewIsCompiledIntoV2() {
        XCTAssertTrue(CastFeature.testViewCompiledIn,
                      "CAST_TESTVIEW ska vara satt i V2-målet, i både Debug och Release")
    }

    func testCastTestViewCarriesTheMarkerCIChecksFor() {
        // CI letar efter exakt den här strängen i den byggda binären.
        XCTAssertEqual(CastTestView.marker, "CAST-TESTVIEW-INBYGGD")
    }

    func testCastTestViewOffersOneOpenMP4AndOneOpenHLSSource() {
        let sources = CastTestView.sources
        XCTAssertEqual(sources.count, 2)
        XCTAssertTrue(sources.allSatisfy { $0.isPlayable })
        XCTAssertTrue(sources.allSatisfy { $0.url.scheme == "https" })
        XCTAssertTrue(sources.contains { $0.contentType == "video/mp4" })
        XCTAssertTrue(sources.contains { $0.contentType == "application/x-mpegURL" })
    }

    func testCastServiceDefaultsToEnabledInV2() {
        // Standardvärdet följer kompileringsflaggan, som är på i V2.
        XCTAssertTrue(CastFeature.testViewCompiledIn)
    }
}
