#if CAST_TESTVIEW
import Foundation

// Cast-sviterna. Momenten byggs i grupper och sätts ihop till olika
// testlägen, så att ett riktat test använder exakt samma verifieringslogik
// som den fullständiga körningen. Ingenting dupliceras.
//
// Varje moment verifieras mot något mottagaren själv har rapporterat EFTER
// att kommandot gick, och mot svaret på just det kommandots begäran. Direktiv
// 03F: volymtestet godkändes på en oförändrad volym och seek-momenten på en
// position som inte hade uppdaterats. Båda berodde på att ett moment kunde
// nöja sig med ett cachat värde eller någon annans begäran.

/// Vilket testläge produktägaren valt.
enum CastTestMode: String, CaseIterable, Identifiable, Equatable {
    case full
    case media
    case volume
    case background
    case session
    case guided

    var id: String { rawValue }

    var title: String {
        switch self {
        case .full: return "KÖR ALLA TESTER"
        case .media: return "Testa MP4, HLS och seek"
        case .volume: return "Testa volym"
        case .background: return "Testa bakgrundsuppspelning"
        case .session: return "Testa sessionsåteranslutning"
        case .guided: return "Guidat manuellt test"
        }
    }

    var detail: String {
        switch self {
        case .full: return "Hela sekvensen, inklusive det guidade bakgrundsmomentet."
        case .media: return "Laddning, uppspelning, paus, återupptagning och sökning."
        case .volume: return "Volymändring, mottagarens svar och återställning."
        case .background: return "Spelar MP4 och ber dig lämna appen en stund."
        case .session: return "Avslutar sessionen, ansluter igen och laddar om."
        case .guided: return "Sex moment du bekräftar själv. Redovisas som manuella."
        }
    }
}

extension CastTestPlan {

    enum Group {
        static let initialisation = "A. Initialisering"
        static let connection = "B. Cast-anslutning"
        static let mp4 = "C. MP4"
        static let hls = "D. HLS"
        static let volume = "E. Volym"
        static let session = "F. Session"
        static let background = "G1. Bakgrund"
        static let parallel = "G. Parallell funktionalitet"
        static let guided = "G2. Guidad manuell verifiering"
        static let teardown = "H. Avslutning"
    }

    // MARK: - Gränsvärden

    /// Hur nära den begärda positionen sökningen måste hamna. Mottagaren
    /// söker till närmaste nyckelbildruta, så den träffar inte exakt.
    static let seekTolerance: Double = 3
    /// Hur långt positionen minst måste ha FLYTTAT SIG. Utan det här kunde
    /// momentet godkännas på att positionen redan råkade ligga nära målet.
    static let seekMinimumMove: Double = 8
    /// Hur mycket positionen måste röra sig för att räknas som ökande.
    static let positionStep: Double = 0.5

    /// Hur mycket volymen ändras. Måste vara klart större än toleransen,
    /// annars godkänns en oförändrad volym.
    static let volumeStep: Float = 0.10
    /// Minsta skillnad mot baslinjen som räknas som en verklig förändring.
    static let volumeMinimumChange: Float = 0.04
    /// Hur nära den begärda volymen mottagaren måste hamna. Mottagare
    /// kvantiserar ofta volymen i steg, så den träffar inte exakt.
    static let volumeTolerance: Float = 0.06
    /// Volymen höjs aldrig över detta.
    static let volumeCeiling: Float = 0.30

    // MARK: - Allt en svit behöver

    @MainActor
    struct Inputs {
        let service: CastService
        let suite: CastSuiteContext
        let network: CastNetworkProbe
        let remote: CastRemoteSnapshot
        let coach: CastBackgroundCoach
        let sources: [CastMediaSource]
        let build: CastBuildInfo
        let validateReport: @MainActor () -> (ok: Bool, detail: String)

        var mp4: CastMediaSource? { sources.first { $0.id == "mp4" } }
        var hls: CastMediaSource? { sources.first { $0.id == "hls" } }

        /// Den längsta verifierade testkällan. HLS-strömmen är uppmätt 600
        /// sekunder VOD, mot MP4:ans 52, och bakgrundsmomentet behöver
        /// speltid kvar medan produktägaren är borta.
        var longSource: CastMediaSource? { hls ?? mp4 }

        /// Felkoden just nu. Inget begäran-id: ett moment utan korrelerad
        /// begäran ska inte redovisa någon annans id. Det var så fel id:n
        /// hamnade i den fysiska rapporten.
        var evidence: @MainActor () -> (code: Int?, requestID: Int?) {
            { (service.failure?.code, nil) }
        }

        /// Felkod och id för momentets EGEN begäran.
        func correlatedEvidence(_ id: @MainActor @escaping () -> Int?)
        -> @MainActor () -> (code: Int?, requestID: Int?) {
            {
                let requestID = id()
                return (service.requestFailureCode(requestID), requestID)
            }
        }
    }

    // MARK: - A. Initialisering

    @MainActor
    static func initialisation(_ input: Inputs) -> [CastCheck] {
        let service = input.service
        let build = input.build
        let network = input.network
        let remote = input.remote
        let suite = input.suite

        return [
            CastCheck(
                id: "01",
                group: Group.initialisation,
                title: "Appversion och buildnummer",
                expected: "version och build ska gå att läsa ur bundlet",
                timeout: 2,
                satisfied: { build.version != "okänd" && build.build != "okänd" },
                observe: { "\(build.versionLine) · commit \(build.commit) · iOS \(build.iosVersion)" }
            ),
            CastCheck(
                id: "02",
                group: Group.initialisation,
                title: "SDK-initialisering",
                expected: "Cast-kontexten initierad",
                timeout: 5,
                start: { service.start() },
                satisfied: { service.initialized },
                observe: { service.initialized ? "initierad · SDK \(service.sdkVersion)" : "inte initierad" },
                evidence: input.evidence
            ),
            CastCheck(
                id: "03",
                group: Group.initialisation,
                title: "Nätverksförutsättningar",
                expected: "telefonen på wifi eller trådbundet nät",
                timeout: 8,
                start: { network.start() },
                satisfied: { network.status.suitableForCast },
                observe: { network.status.label }
            ),
            // Läser bara av. Ett moment som KRÄVER att fjärranslutningen är
            // uppe skulle falla för fel sak: sviten testar Cast.
            CastCheck(
                id: "04",
                group: Group.initialisation,
                title: "Befintlig fjärranslutning",
                expected: "läsa av fjärranslutningens läge utan att röra det",
                timeout: 2,
                start: { suite.remoteWasReady = remote.isReady },
                satisfied: { true },
                observe: {
                    let state = suite.remoteWasReady ? "ansluten" : "inte ansluten"
                    return "\(remote.tvName): \(state) · \(remote.statusText)"
                }
            )
        ]
    }

    // MARK: - B. Cast-anslutning

    @MainActor
    static func connection(_ input: Inputs) -> [CastCheck] {
        let service = input.service
        let suite = input.suite

        return [
            CastCheck(
                id: "05",
                group: Group.connection,
                title: "Starta mottagarupptäckt",
                expected: "minst en mottagare i listan",
                dependsOn: ["03"],
                timeout: 25,
                retries: 1,
                start: { service.startDiscovery() },
                satisfied: { !service.devices.isEmpty },
                observe: { "\(service.devices.count) mottagare: "
                    + service.devices.map(\.name).joined(separator: ", ") },
                evidence: input.evidence
            ),
            CastCheck(
                id: "06",
                group: Group.connection,
                title: "Identifiera tidigare vald TV",
                expected: "en entydig mottagare: sparad sedan förra körningen, eller den enda som hittades",
                dependsOn: ["05"],
                timeout: 5,
                satisfied: {
                    guard let found = suite.receiver(among: service.devices) else {
                        suite.choiceRequested = true
                        return false
                    }
                    suite.chosenDevice = found
                    return true
                },
                observe: {
                    if let chosen = suite.chosenDevice {
                        return "\(chosen.name) · \(chosen.model ?? "okänd modell")"
                    }
                    return "\(service.devices.count) mottagare, ingen tidigare vald"
                }
            ),
            CastCheck(
                id: "07",
                group: Group.connection,
                title: "Anslut till mottagaren",
                expected: "anslutningen tas emot av SDK:t",
                kind: .act,
                dependsOn: ["06"],
                timeout: 5,
                start: {
                    guard let chosen = suite.chosenDevice else { return }
                    suite.rememberReceiver(chosen)
                    service.connect(to: chosen)
                },
                satisfied: { service.connection == .connecting || service.connection == .connected },
                observe: { service.connection.rawValue },
                evidence: input.evidence
            ),
            CastCheck(
                id: "08",
                group: Group.connection,
                title: "Aktiv session",
                expected: "anslutningsläget connected med ett sessions-id",
                dependsOn: ["07"],
                timeout: 25,
                satisfied: { service.connection == .connected },
                observe: { "\(service.connection.rawValue) · session \(service.sessionID ?? "utan id") · "
                    + (service.sessionOrigin?.label ?? "okänt ursprung") },
                evidence: input.evidence
            ),
            CastCheck(
                id: "09",
                group: Group.connection,
                title: "Mottagarberedskap",
                expected: "beredskapen ready",
                dependsOn: ["08"],
                timeout: 20,
                satisfied: { service.readiness == .ready },
                observe: { "\(service.readiness.rawValue) · \(service.readiness.label)" },
                evidence: input.evidence
            ),
            CastCheck(
                id: "10",
                group: Group.connection,
                title: "Tillgänglig mediekanal",
                expected: "media går att ladda: session och mediekanal, inte bara anslutning",
                dependsOn: ["09"],
                timeout: 5,
                satisfied: { service.canLoadMedia },
                observe: { service.canLoadMedia ? "mediekanal tillgänglig" : "ingen mediekanal" },
                evidence: input.evidence
            )
        ]
    }

    // MARK: - Byggstenar som MP4 och HLS delar

    /// Laddar en källa och fångar begäran-id:t, så att nästa moment kan vänta
    /// på just det svaret.
    @MainActor
    private static func loadChecks(_ input: Inputs,
                                   source: CastMediaSource,
                                   ids: (load: String, request: String, playing: String),
                                   group: String,
                                   dependsOn: String) -> [CastCheck] {
        let service = input.service
        let suite = input.suite

        return [
            CastCheck(
                id: ids.load,
                group: group,
                title: "Ladda \(source.title)",
                expected: "laddningen skickas och begäran-id:t fångas",
                kind: .act,
                dependsOn: [dependsOn],
                timeout: 5,
                start: {
                    service.load(source)
                    suite.loadRequestID = service.lastSent?.id
                },
                satisfied: { suite.loadRequestID != nil },
                observe: {
                    "\(source.contentType) · begäran \(suite.loadRequestID.map(String.init) ?? "-")"
                },
                evidence: input.evidence
            ),
            CastCheck(
                id: ids.request,
                group: group,
                title: "Request-resultat för laddningen",
                expected: "mottagaren bekräftar just denna begäran, i nuvarande session",
                dependsOn: [ids.load],
                timeout: 30,
                failWhen: {
                    service.requestFailed(suite.loadRequestID)
                        ? "Laddningsbegäran \(suite.loadRequestID.map(String.init) ?? "-") "
                            + "föll eller avbröts: \(service.requestSummary(suite.loadRequestID))"
                        : nil
                },
                satisfied: { service.requestConfirmed(suite.loadRequestID) },
                observe: { service.requestSummary(suite.loadRequestID) },
                evidence: input.correlatedEvidence { suite.loadRequestID }
            ),
            CastCheck(
                id: ids.playing,
                group: group,
                title: "Uppspelningsläge PLAYING",
                expected: "mottagaren rapporterar playing och sessionen är kvar",
                dependsOn: [ids.request],
                timeout: 35,
                satisfied: { service.playback.state == .playing && service.canLoadMedia },
                observe: { "\(service.playback.state.rawValue) · beredskap \(service.readiness.rawValue)" },
                evidence: input.evidence,
                pollInterval: 4
            )
        ]
    }

    /// Stoppar och verifierar. `unknown` duger inte som bevis för stoppad
    /// uppspelning: det betyder att mottagaren inte sagt något.
    @MainActor
    private static func stopCheck(_ input: Inputs,
                                  id: String,
                                  group: String,
                                  dependsOn: [String]) -> CastCheck {
        let service = input.service
        let suite = input.suite

        return CastCheck(
            id: id,
            group: group,
            title: "Stoppa och verifiera resultat",
            expected: "bekräftad stop-begäran, ny mediestatus, och läget idle",
            dependsOn: dependsOn,
            timeout: 25,
            skipWhen: {
                // En ström som tagit slut av sig själv behöver inte stoppas,
                // och ett stoppkommando mot den blir en begäran utan mening.
                // Direktiv 03G: det ska redovisas som sin egen sak.
                service.playback.endedOnItsOwn
                    ? "Strömmen tog slut av sig själv (GCKMediaIdleReason "
                        + "\(service.playback.idleReason.rawValue), "
                        + "\(service.playback.idleReason.label)). Inget stoppkommando behövdes."
                    : nil
            },
            failWhen: {
                service.requestFailed(suite.stopRequestID)
                    ? "Stop-begäran föll eller avbröts: \(service.requestSummary(suite.stopRequestID))"
                    : nil
            },
            start: {
                suite.mediaReportsAtStop = service.mediaStatusReports
                service.stop()
                suite.stopRequestID = service.lastSent?.id
            },
            satisfied: {
                guard service.requestConfirmed(suite.stopRequestID) else { return false }
                guard service.mediaStatusReports > suite.mediaReportsAtStop else { return false }
                // Uttryckligen bara idle. unknown betyder att mottagaren
                // inte har rapporterat något, inte att den har stoppat.
                return service.playback.state == .idle
            },
            observe: {
                "\(service.playback.state.rawValue) · \(service.requestSummary(suite.stopRequestID)) · "
                    + "nya statusrapporter \(service.mediaStatusReports - suite.mediaReportsAtStop)"
            },
            evidence: input.correlatedEvidence { suite.stopRequestID },
            pollInterval: 3
        )
    }

    /// Sökning med verifiering som går att lita på: rätt begäran bekräftad,
    /// ny mediestatus från mottagaren, positionen nära målet OCH bevisligen
    /// flyttad från där den var.
    @MainActor
    private static func seekChecks(_ input: Inputs,
                                   ids: (seek: String, verify: String),
                                   group: String,
                                   dependsOn: [String],
                                   skipWhen: (@MainActor () -> String?)?) -> [CastCheck] {
        let service = input.service
        let suite = input.suite

        return [
            CastCheck(
                id: ids.seek,
                group: group,
                title: "Sök till en giltig position",
                expected: "en målposition minst \(seekMinimumMove) s från den nuvarande",
                kind: .act,
                dependsOn: dependsOn,
                timeout: 5,
                skipWhen: skipWhen,
                start: {
                    let duration = service.playback.duration
                    let current = service.playback.position
                    // Flytta långt nog för att flytten ska gå att mäta, men
                    // aldrig så nära slutet att strömmen tar slut medan
                    // verifieringen pågår.
                    let forward = min(current + 20, duration - 10)
                    let target = (forward - current) >= seekMinimumMove + 2
                        ? forward
                        : max(current - 20, 2)
                    suite.seekFromPosition = current
                    suite.seekTarget = target
                    suite.mediaReportsAtSeek = service.mediaStatusReports
                    service.seek(to: target)
                    suite.seekRequestID = service.lastSent?.id
                },
                satisfied: { suite.seekRequestID != nil },
                observe: {
                    String(format: "från %.1f s till %.1f s av %.1f s · begäran %@",
                           suite.seekFromPosition, suite.seekTarget,
                           service.playback.duration,
                           suite.seekRequestID.map(String.init) ?? "-")
                },
                evidence: input.evidence
            ),
            CastCheck(
                id: ids.verify,
                group: group,
                title: "Ny position inom tolerans",
                expected: "bekräftad seek-begäran, ny mediestatus, positionen inom "
                    + "\(seekTolerance) s från målet och minst \(seekMinimumMove) s flyttad",
                dependsOn: [ids.seek],
                timeout: 30,
                failWhen: {
                    service.requestFailed(suite.seekRequestID)
                        ? "Seek-begäran föll eller avbröts: "
                            + service.requestSummary(suite.seekRequestID)
                        : nil
                },
                satisfied: {
                    // Rätt begäran, i den session som fortfarande gäller.
                    guard service.requestConfirmed(suite.seekRequestID) else { return false }
                    // Mottagaren måste ha rapporterat NY status efteråt.
                    guard service.mediaStatusReports > suite.mediaReportsAtSeek else { return false }
                    // Mediet och sessionen måste vara de aktuella.
                    guard service.canLoadMedia else { return false }
                    let position = service.playback.position
                    // Positionen ska ligga vid målet.
                    guard abs(position - suite.seekTarget) <= seekTolerance else { return false }
                    // Och bevisligen ha flyttat sig. Utan detta godkändes
                    // momentet på en position som redan råkade ligga nära.
                    return abs(position - suite.seekFromPosition) >= seekMinimumMove
                },
                observe: {
                    String(format: "begärd %.1f s, observerad %.1f s, avvikelse %.1f s, "
                        + "flyttad %.1f s · %@ · nya statusrapporter %d",
                           suite.seekTarget, service.playback.position,
                           abs(service.playback.position - suite.seekTarget),
                           abs(service.playback.position - suite.seekFromPosition),
                           service.requestSummary(suite.seekRequestID),
                           service.mediaStatusReports - suite.mediaReportsAtSeek)
                },
                evidence: input.correlatedEvidence { suite.seekRequestID },
                pollInterval: 1.5
            )
        ]
    }

    // MARK: - C. MP4

    @MainActor
    static func mp4Group(_ input: Inputs) -> [CastCheck] {
        guard let mp4 = input.mp4 else { return [] }
        let service = input.service
        let suite = input.suite
        var checks = loadChecks(input, source: mp4,
                                ids: (load: "11", request: "12", playing: "13"),
                                group: Group.mp4, dependsOn: "10")

        checks.append(CastCheck(
            id: "14",
            group: Group.mp4,
            title: "Positionen ökar faktiskt",
            expected: "positionen ökar minst \(positionStep) s från baslinjen",
            dependsOn: ["13"],
            timeout: 25,
            start: { suite.positionBaseline = service.playback.position },
            satisfied: { service.playback.position >= suite.positionBaseline + positionStep },
            observe: { String(format: "%.1f s → %.1f s",
                              suite.positionBaseline, service.playback.position) },
            poll: { service.refreshStatus() },
            pollInterval: 2
        ))

        checks.append(CastCheck(
            id: "15",
            group: Group.mp4,
            title: "Duration",
            expected: "en duration större än noll",
            dependsOn: ["13"],
            timeout: 20,
            satisfied: {
                guard service.playback.duration > 0 else { return false }
                suite.mp4Duration = service.playback.duration
                return true
            },
            observe: { String(format: "%.1f s", service.playback.duration) },
            poll: { service.refreshStatus() },
            pollInterval: 2
        ))

        checks.append(CastCheck(
            id: "16",
            group: Group.mp4,
            title: "Pausa",
            expected: "pauskommandot tas emot",
            kind: .act,
            dependsOn: ["13"],
            timeout: 5,
            start: {
                suite.pausedPosition = service.playback.position
                service.pause()
            },
            satisfied: { service.lastCommand == "pause" },
            observe: { "pause skickad vid " + String(format: "%.1f s", suite.pausedPosition) },
            evidence: input.evidence
        ))

        checks.append(CastCheck(
            id: "17",
            group: Group.mp4,
            title: "Uppspelningsläge PAUSED",
            expected: "mottagaren rapporterar paused",
            dependsOn: ["16"],
            timeout: 25,
            satisfied: { service.playback.state == .paused },
            observe: { service.playback.state.rawValue },
            evidence: input.evidence,
            pollInterval: 4
        ))

        // Frånvaron av en ändring går inte att vänta in händelsedrivet, så
        // det här är det enda momentet med en avsiktlig väntetid.
        checks.append(CastCheck(
            id: "18",
            group: Group.mp4,
            title: "Positionen står stabilt under pausen",
            expected: "positionen rör sig mindre än \(positionStep) s under 3 s",
            kind: .hold(3),
            dependsOn: ["17"],
            timeout: 15,
            start: { suite.pausedPosition = service.playback.position },
            satisfied: {
                abs(service.playback.position - suite.pausedPosition) < positionStep
            },
            observe: { String(format: "%.1f s → %.1f s",
                              suite.pausedPosition, service.playback.position) },
            poll: { service.refreshStatus() },
            pollInterval: 1.5
        ))

        checks.append(CastCheck(
            id: "19",
            group: Group.mp4,
            title: "Återuppta",
            expected: "play-kommandot tas emot",
            kind: .act,
            dependsOn: ["17"],
            timeout: 5,
            start: { service.play() },
            satisfied: { service.lastCommand == "play" },
            observe: { service.playback.state.rawValue },
            evidence: input.evidence
        ))

        checks.append(CastCheck(
            id: "20",
            group: Group.mp4,
            title: "Positionen ökar igen",
            expected: "läget playing och positionen ökar minst \(positionStep) s",
            dependsOn: ["19"],
            timeout: 25,
            start: { suite.positionBaseline = service.playback.position },
            satisfied: {
                service.playback.state == .playing
                    && service.playback.position >= suite.positionBaseline + positionStep
            },
            observe: { String(format: "%@ · %.1f s → %.1f s",
                              service.playback.state.rawValue,
                              suite.positionBaseline, service.playback.position) },
            poll: { service.refreshStatus() },
            pollInterval: 2
        ))

        checks.append(contentsOf: seekChecks(
            input,
            ids: (seek: "21", verify: "22"),
            group: Group.mp4,
            dependsOn: ["15", "20"],
            skipWhen: {
                service.playback.duration <= 30
                    ? "Strömmen är kortare än 30 s: ingen säker sökposition."
                    : nil
            }))

        // Momenten körs i ordning, så stop kan inte längre skickas innan
        // sökningen är verifierad — i den fysiska körningen gick stop iväg en
        // millisekund efter seek. Beroendet pekar på uppspelningen och inte
        // på seek-verifieringen, så ett fel i sökningen inte också blockerar
        // stoppet och lämnar filmen rullande.
        checks.append(stopCheck(input, id: "23", group: Group.mp4, dependsOn: ["13"]))
        return checks
    }

    // MARK: - D. HLS

    @MainActor
    static func hlsGroup(_ input: Inputs) -> [CastCheck] {
        guard let hls = input.hls else { return [] }
        let service = input.service
        let suite = input.suite
        var checks = loadChecks(input, source: hls,
                                ids: (load: "24", request: "25", playing: "26"),
                                group: Group.hls, dependsOn: "10")

        checks.append(CastCheck(
            id: "27",
            group: Group.hls,
            title: "Positionen ökar faktiskt",
            expected: "positionen ökar minst \(positionStep) s från baslinjen",
            dependsOn: ["26"],
            timeout: 25,
            start: {
                suite.positionBaseline = service.playback.position
                // Ingen duration betyder direktström: då finns ingen längd
                // och ingen seek att kräva.
                suite.hlsIsLive = service.playback.duration <= 0
            },
            satisfied: { service.playback.position >= suite.positionBaseline + positionStep },
            observe: { String(format: "%@ · %.1f s → %.1f s",
                              suite.hlsIsLive ? "direktström" : "VOD",
                              suite.positionBaseline, service.playback.position) },
            poll: { service.refreshStatus() },
            pollInterval: 2
        ))

        checks.append(CastCheck(
            id: "28a",
            group: Group.hls,
            title: "Pausa HLS och verifiera PAUSED",
            expected: "mottagaren rapporterar paused",
            dependsOn: ["26"],
            timeout: 25,
            skipWhen: {
                suite.hlsIsLive
                    ? "Direktström: paus är inte en tillämplig kontroll för den här källan."
                    : nil
            },
            start: { service.pause() },
            satisfied: { service.playback.state == .paused },
            observe: { service.playback.state.rawValue },
            evidence: input.evidence,
            pollInterval: 4
        ))

        checks.append(CastCheck(
            id: "28b",
            group: Group.hls,
            title: "Återuppta HLS och verifiera PLAYING",
            expected: "mottagaren rapporterar playing",
            dependsOn: ["28a"],
            timeout: 25,
            start: { service.play() },
            satisfied: { service.playback.state == .playing },
            observe: { service.playback.state.rawValue },
            evidence: input.evidence,
            pollInterval: 4
        ))

        checks.append(contentsOf: seekChecks(
            input,
            ids: (seek: "28c", verify: "28d"),
            group: Group.hls,
            dependsOn: ["26"],
            skipWhen: {
                if suite.hlsIsLive { return "Direktström: seek stöds inte och krävs inte." }
                if service.playback.duration <= 30 {
                    return "Strömmen är kortare än 30 s: ingen säker sökposition."
                }
                return nil
            }))

        checks.append(stopCheck(input, id: "29", group: Group.hls, dependsOn: ["26"]))
        return checks
    }

    // MARK: - E. Volym

    @MainActor
    static func volumeGroup(_ input: Inputs) -> [CastCheck] {
        let service = input.service
        let suite = input.suite

        var checks: [CastCheck] = []

        // Volymgruppen måste ha en mediesession.
        //
        // Direktiv 03H, grundorsaken till att moment 34 föll: i den
        // fullständiga sekvensen kommer volymgruppen efter både MP4- och
        // HLS-stoppet. Utan mediesession är en statusförfrågan ogiltig och
        // avstängd, mediestatusräknaren står still, och enda beviset för att
        // mottagaren ändrade volymen är en enda oombedd callback — som inte
        // går att be om igen om den uteblir.
        //
        // Med något som spelar finns båda kanalerna, och sviten kan fråga.
        if let long = input.longSource {
            checks.append(CastCheck(
                id: "V0",
                group: Group.volume,
                title: "Mediesession för volymtestet",
                expected: "något spelar, så att mottagaren går att fråga om sin volym",
                dependsOn: ["10"],
                timeout: 45,
                skipWhen: {
                    service.mediaLoaded && service.playback.state == .playing
                        ? "Något spelar redan."
                        : nil
                },
                failWhen: {
                    service.requestFailed(suite.loadRequestID)
                        ? "Laddningen föll: \(service.requestSummary(suite.loadRequestID))"
                        : nil
                },
                start: {
                    service.load(long)
                    suite.loadRequestID = service.lastSent?.id
                },
                satisfied: {
                    service.requestConfirmed(suite.loadRequestID)
                        && service.playback.state == .playing
                },
                observe: {
                    "\(service.playback.state.rawValue) · mediesession: "
                        + (service.mediaLoaded ? "ja" : "nej")
                },
                evidence: input.correlatedEvidence { suite.loadRequestID },
                pollInterval: 4
            ))
        }

        checks.append(contentsOf: [
            CastCheck(
                id: "30",
                group: Group.volume,
                title: "Läs och spara ursprunglig volym",
                expected: "mottagarens volym och mute-läge lästa och sparade",
                dependsOn: ["10"],
                timeout: 15,
                start: { service.refreshStatus() },
                satisfied: {
                    guard service.readiness == .ready else { return false }
                    if suite.originalVolume == nil {
                        // Mottagarens egen rapport om den finns, annars det
                        // värde SDK:t har om sessionen.
                        suite.originalVolume = service.reportedVolume ?? service.playback.volume
                        suite.originalMuted = service.reportedMuted ?? service.playback.muted
                    }
                    return suite.originalVolume != nil
                },
                observe: {
                    String(format: "volym %.2f · %@ · källa: %@",
                           suite.originalVolume ?? -1,
                           (suite.originalMuted ?? false) ? "tystad" : "inte tystad",
                           service.reportedVolume == nil ? "sessionens värde" : "mottagarens rapport")
                },
                poll: { service.refreshStatus() },
                pollInterval: 3
            ),
            CastCheck(
                id: "31",
                group: Group.volume,
                title: "Liten, säker volymförändring",
                expected: "en ändring på \(volumeStep) som aldrig höjer över \(volumeCeiling)",
                kind: .act,
                dependsOn: ["30"],
                timeout: 5,
                start: {
                    guard let original = suite.originalVolume else { return }
                    // Sänk när volymen redan hörs, höj bara från en låg nivå,
                    // och aldrig över taket.
                    let target: Float = original > 0.15
                        ? max(original - volumeStep, 0)
                        : min(original + volumeStep, volumeCeiling)
                    suite.volumeTarget = target
                    suite.volumeReportsAtSend = service.volumeReports
                    suite.mediaReportsAtVolume = service.mediaStatusReports
                    service.setVolume(target)
                    suite.volumeRequestID = service.lastSent?.id
                },
                satisfied: { suite.volumeRequestID != nil },
                observe: {
                    String(format: "%.2f → %.2f · begäran %@",
                           suite.originalVolume ?? -1, suite.volumeTarget ?? -1,
                           suite.volumeRequestID.map(String.init) ?? "-")
                },
                evidence: input.evidence
            ),
            CastCheck(
                id: "32",
                group: Group.volume,
                title: "Mottagarens rapporterade volym",
                expected: "bekräftad begäran, NY volymrapport från mottagaren, minst "
                    + "\(volumeMinimumChange) från utgångsvärdet, i rätt riktning, och inom "
                    + "\(volumeTolerance) av den begärda",
                dependsOn: ["31"],
                timeout: 30,
                failWhen: {
                    service.requestFailed(suite.volumeRequestID)
                        ? "Volymbegäran föll eller avbröts: "
                            + service.requestSummary(suite.volumeRequestID)
                        : nil
                },
                satisfied: {
                    guard let baseline = suite.originalVolume,
                          let target = suite.volumeTarget else { return false }
                    // Rätt begäran, i nuvarande session.
                    guard service.requestConfirmed(suite.volumeRequestID) else { return false }
                    // Ett NYTT besked från mottagaren, inte det förra. Antingen
                    // dess egen volymrapport eller en ny mediestatus.
                    guard let fresh = service.freshVolume(
                        sinceVolumeReports: suite.volumeReportsAtSend,
                        sinceMediaReports: suite.mediaReportsAtVolume) else { return false }
                    let reported = fresh.volume
                    // Måste gå att skilja från utgångsvärdet. Det var exakt
                    // det här som saknades: en oförändrad volym godkändes.
                    guard abs(reported - baseline) >= volumeMinimumChange else { return false }
                    // Och åt rätt håll.
                    guard (target > baseline) == (reported > baseline) else { return false }
                    // Och nära det begärda, med utrymme för kvantisering.
                    return abs(reported - target) <= volumeTolerance
                },
                observe: {
                    let baseline = suite.originalVolume ?? -1
                    let reported = service.reportedVolume
                    return String(format: "utgång %.2f, begärd %.2f, rapporterad %@ · "
                        + "ändring %@ · nya rapporter %d · %@",
                                  baseline, suite.volumeTarget ?? -1,
                                  reported.map { String(format: "%.2f", $0) } ?? "ingen rapport",
                                  reported.map { String(format: "%.2f", abs($0 - baseline)) } ?? "-",
                                  service.volumeReports - suite.volumeReportsAtSend,
                                  service.requestSummary(suite.volumeRequestID))
                },
                evidence: input.correlatedEvidence { suite.volumeRequestID },
                // Med mediesession går det att BE om status i stället för att
                // hoppas på en oombedd callback. Det är hela poängen med V0.
                poll: { service.refreshStatus() },
                pollInterval: 4
            ),
            // Beroendet på 32 är avgörande: i den fysiska körningen skickades
            // återställningen innan verifieringen var klar, och avbröt då
            // själva volymbegäran den skulle verifiera.
            CastCheck(
                id: "33",
                group: Group.volume,
                title: "Återställ ursprunglig volym",
                expected: "den sparade volymen skickas tillbaka, efter avslutad verifiering",
                kind: .act,
                dependsOn: ["32"],
                timeout: 5,
                start: {
                    guard let original = suite.originalVolume else { return }
                    suite.restoreReportsAtSend = service.volumeReports
                    suite.mediaReportsAtRestore = service.mediaStatusReports
                    service.setVolume(original)
                    suite.restoreRequestID = service.lastSent?.id
                },
                satisfied: { suite.restoreRequestID != nil },
                observe: {
                    String(format: "återställer till %.2f · begäran %@",
                           suite.originalVolume ?? -1,
                           suite.restoreRequestID.map(String.init) ?? "-")
                },
                evidence: input.evidence
            ),
            CastCheck(
                id: "34",
                group: Group.volume,
                title: "Verifiera återställningen",
                expected: "bekräftad begäran, ny volymrapport, volymen tillbaka och mute oförändrat",
                dependsOn: ["33"],
                timeout: 30,
                failWhen: {
                    service.requestFailed(suite.restoreRequestID)
                        ? "Återställningsbegäran föll eller avbröts: "
                            + service.requestSummary(suite.restoreRequestID)
                        : nil
                },
                satisfied: {
                    guard let original = suite.originalVolume else { return false }
                    guard service.requestConfirmed(suite.restoreRequestID) else { return false }
                    guard let fresh = service.freshVolume(
                        sinceVolumeReports: suite.restoreReportsAtSend,
                        sinceMediaReports: suite.mediaReportsAtRestore) else { return false }
                    guard abs(fresh.volume - original) <= volumeTolerance else { return false }
                    guard fresh.muted == (suite.originalMuted ?? fresh.muted) else { return false }
                    suite.volumeRestored = true
                    return true
                },
                observe: {
                    String(format: "rapporterad %@ (utgång %.2f) · %@ · %@",
                           service.reportedVolume.map { String(format: "%.2f", $0) } ?? "ingen rapport",
                           suite.originalVolume ?? -1,
                           (service.reportedMuted ?? service.playback.muted) ? "tystad" : "inte tystad",
                           service.requestSummary(suite.restoreRequestID))
                },
                evidence: input.correlatedEvidence { suite.restoreRequestID },
                poll: { service.refreshStatus() },
                pollInterval: 4
            )
        ])

        return checks
    }

    // MARK: - F. Session

    @MainActor
    static func sessionGroup(_ input: Inputs) -> [CastCheck] {
        let service = input.service
        let suite = input.suite
        var checks: [CastCheck] = [
            CastCheck(
                id: "35",
                group: Group.session,
                title: "Avsluta egen testsession",
                expected: "sessionen avslutas kontrollerat",
                kind: .act,
                dependsOn: ["08"],
                timeout: 5,
                start: {
                    suite.sessionIDBeforeEnd = service.sessionID
                    service.endSession()
                },
                satisfied: { service.connection == .disconnecting || service.connection == .idle },
                observe: { "tidigare session \(suite.sessionIDBeforeEnd ?? "utan id")" },
                evidence: input.evidence
            ),
            CastCheck(
                id: "36",
                group: Group.session,
                title: "Sessionen är avslutad",
                expected: "anslutningsläget idle och ingen mediekanal",
                dependsOn: ["35"],
                timeout: 25,
                satisfied: { service.connection == .idle && !service.canLoadMedia },
                observe: { "\(service.connection.rawValue) · beredskap \(service.readiness.rawValue)" },
                evidence: input.evidence
            ),
            CastCheck(
                id: "37",
                group: Group.session,
                title: "Återanslut",
                expected: "en ny anslutning begärs mot samma mottagare",
                kind: .act,
                dependsOn: ["36"],
                timeout: 8,
                start: {
                    guard let chosen = suite.receiver(among: service.devices)
                        ?? suite.chosenDevice else { return }
                    service.connect(to: chosen)
                },
                satisfied: { service.connection == .connecting || service.connection == .connected },
                observe: { service.connection.rawValue },
                evidence: input.evidence
            ),
            CastCheck(
                id: "38",
                group: Group.session,
                title: "Ny användbar session",
                expected: "connected och media går att ladda",
                dependsOn: ["37"],
                timeout: 35,
                satisfied: {
                    guard service.canLoadMedia else { return false }
                    suite.sessionOriginAfterReconnect = service.sessionOrigin
                    return true
                },
                observe: { "\(service.connection.rawValue) · beredskap \(service.readiness.rawValue) · "
                    + "session \(service.sessionID ?? "utan id")" },
                evidence: input.evidence
            )
        ]

        if let mp4 = input.mp4 {
            checks.append(CastCheck(
                id: "39",
                group: Group.session,
                title: "Förnyad medieladdning",
                expected: "bekräftad laddning och playing i den NYA sessionen",
                dependsOn: ["38"],
                timeout: 40,
                failWhen: {
                    service.requestFailed(suite.loadRequestID)
                        ? "Laddningen i den nya sessionen föll: "
                            + service.requestSummary(suite.loadRequestID)
                        : nil
                },
                start: {
                    service.load(mp4)
                    suite.loadRequestID = service.lastSent?.id
                },
                satisfied: {
                    service.requestConfirmed(suite.loadRequestID)
                        && service.playback.state == .playing
                },
                observe: { "\(service.playback.state.rawValue) · "
                    + service.requestSummary(suite.loadRequestID) },
                evidence: input.evidence,
                pollInterval: 4
            ))
        }

        checks.append(CastCheck(
            id: "40",
            group: Group.session,
            title: "Gamla sessionsreferenser används inte",
            expected: "nytt sessions-id, ursprung ny session, ingen dödförklarad session kvar",
            dependsOn: ["38"],
            timeout: 5,
            satisfied: {
                guard let now = service.sessionID else { return false }
                guard now != suite.sessionIDBeforeEnd else { return false }
                guard !service.needsNewSession else { return false }
                return service.sessionOrigin == .started
            },
            observe: {
                "före \(suite.sessionIDBeforeEnd ?? "utan id") · "
                    + "efter \(service.sessionID ?? "utan id") · "
                    + (service.sessionOrigin?.label ?? "okänt ursprung")
            },
            evidence: input.evidence
        ))
        return checks
    }

    // MARK: - G1. Bakgrund
    //
    // Testmotorn kan inte lägga appen i bakgrunden: det finns inget stött API
    // för det, och vi påstår inte att vi kan styra iOS systemgränssnitt.
    // Produktägaren gör det, efter att ha bekräftat en instruktion som
    // stannar sviten tills han svarat. Gör han det inte blir utfallet MANUAL
    // eller SKIPPED — aldrig ett konstaterat funktionsfel.

    @MainActor
    static func backgroundGroup(_ input: Inputs) -> [CastCheck] {
        let service = input.service
        let suite = input.suite
        let coach = input.coach

        var checks: [CastCheck] = []

        // Egen laddning av den längsta verifierade källan. MP4:an är 52
        // sekunder, vilket inte räcker för att vara borta i 20 och sedan mäta
        // att uppspelningen fortsatte. HLS-strömmen är uppmätt 600 sekunder.
        if let long = input.longSource {
            checks.append(CastCheck(
                id: "B1",
                group: Group.background,
                title: "Ladda tillräckligt långt testmedia",
                expected: "bekräftad laddning av \(long.title) och läget playing",
                dependsOn: ["10"],
                timeout: 45,
                failWhen: {
                    service.requestFailed(suite.loadRequestID)
                        ? "Laddningen föll: \(service.requestSummary(suite.loadRequestID))"
                        : nil
                },
                start: {
                    service.load(long)
                    suite.loadRequestID = service.lastSent?.id
                },
                satisfied: {
                    service.requestConfirmed(suite.loadRequestID)
                        && service.playback.state == .playing
                },
                observe: {
                    String(format: "%@ · %.1f s speltid · %@",
                           service.playback.state.rawValue,
                           service.playback.duration,
                           service.requestSummary(suite.loadRequestID))
                },
                evidence: input.correlatedEvidence { suite.loadRequestID },
                pollInterval: 4
            ))
        }

        checks.append(CastCheck(
            id: "B2",
            group: Group.background,
            title: "Instruktion: lämna appen medan uppspelningen pågår",
            expected: "produktägaren bekräftar instruktionen",
            kind: .prompt(
                title: "Gå till hemskärmen i 20 sekunder",
                body: "1. Tryck Jag har läst.\n"
                    + "2. Gå till hemskärmen.\n"
                    + "3. Titta på TV:n — bilden ska fortsätta spela.\n"
                    + "4. Kom tillbaka när du får notisen ÅTERVÄND NU.\n\n"
                    + "Appen tar tiden själv från att du lämnar den. "
                    + "Mellan 15 och 35 sekunder godtas.\n\n"
                    + "Vill du inte göra det nu kan du hoppa över och prova "
                    + "senare med Testa bakgrundsuppspelning."),
            dependsOn: ["10"],
            // Fem minuter att läsa och bestämma sig. Ingen pollning: sviten
            // väntar på en människa, inte på mottagaren.
            timeout: 300,
            // Ljud och haptik när instruktionen visas. Förra gången gled
            // momentet förbi obemärkt.
            start: {
                coach.signalStart()
                service.note("Bakgrundsmomentet väntar på bekräftelse. "
                    + coach.authorizationNote)
            },
            observe: { coach.authorizationNote },
            timeoutStatus: { .manual }
        ))

        checks.append(CastCheck(
            id: "B3",
            group: Group.background,
            title: "Appen lämnades och sessionen lever",
            expected: "en uppmätt bakgrundsövergång, och en användbar session efter återkomsten",
            dependsOn: ["B2"],
            timeout: 150,
            satisfied: {
                guard coach.leftAt != nil, coach.returnedAt != nil else { return false }
                return suite.backgroundVisited && service.canLoadMedia
            },
            observe: {
                let left = coach.leftAt == nil ? "nej" : "ja"
                return "lämnade appen: \(left) · \(coach.elapsedDescription) · "
                    + "\(service.connection.rawValue) · beredskap \(service.readiness.rawValue)"
            },
            evidence: input.evidence,
            pollInterval: 6,
            // Lämnade han aldrig appen är det inget funktionsfel, bara ett
            // moment som inte utfördes.
            timeoutStatus: { coach.leftAt == nil ? .manual : .fail }
        ))

        checks.append(CastCheck(
            id: "B4",
            group: Group.background,
            title: "Uppspelningen fortsatte på mottagaren",
            expected: "positionen har gått framåt sedan appen lämnades",
            dependsOn: ["B3"],
            timeout: 30,
            skipWhen: {
                suite.backgroundPosition <= 0
                    ? "Positionen vid hemtrycket kunde inte läsas, så jämförelsen går inte att göra."
                    : nil
            },
            satisfied: {
                service.playback.position >= suite.backgroundPosition + positionStep
            },
            observe: {
                String(format: "%.1f s vid hemtryck → %.1f s nu",
                       suite.backgroundPosition, service.playback.position)
            },
            poll: { service.refreshStatus() },
            pollInterval: 2
        ))

        checks.append(CastCheck(
            id: "B5",
            group: Group.background,
            title: "Tiden borta inom det accepterade intervallet",
            expected: "mellan \(Int(CastBackgroundCoach.minimumAway)) och "
                + "\(Int(CastBackgroundCoach.maximumAway)) sekunder",
            dependsOn: ["B3"],
            timeout: 10,
            satisfied: { coach.elapsedAccepted },
            observe: { coach.elapsedDescription },
            // Fel tid är inte ett funktionsfel i Cast, bara ett moment som
            // inte utfördes som det var tänkt. Uppspelningen bedöms i B4.
            timeoutStatus: { .manual }
        ))

        return checks
    }

    // MARK: - G. Parallell funktionalitet

    @MainActor
    static func parallelGroup(_ input: Inputs) -> [CastCheck] {
        let service = input.service
        let suite = input.suite
        let remote = input.remote

        return [
            CastCheck(
                id: "41",
                group: Group.parallel,
                title: "Fjärranslutning samtidigt med Cast",
                expected: "fjärranslutningen är kvar medan Cast-sessionen lever",
                dependsOn: ["10"],
                timeout: 15,
                skipWhen: {
                    suite.remoteWasReady
                        ? nil
                        : "Fjärranslutningen var inte ansluten när sviten startade (moment 04), "
                            + "så det finns ingenting att jämföra mot."
                },
                satisfied: { remote.isReady && service.canLoadMedia },
                observe: {
                    "fjärr: \(remote.isReady ? "ansluten" : "inte ansluten") · "
                        + "cast: \(service.connection.rawValue)/\(service.readiness.rawValue)"
                }
            ),
            // Fjärrprotokollet kvitterar inte ett lyckat kommando: `press` är
            // enkelriktad, och det enda svaret som finns är ett avslag. Ett
            // godkänt här hade alltså vilat på frånvaron av ett fel. Dessutom
            // skulle varje knapp som syns på TV:n kunna störa uppspelningen.
            // Momentet finns i stället som guidat test G1.
            CastCheck(
                id: "42",
                group: Group.parallel,
                title: "Ofarligt fjärrkommando",
                expected: "ett kommando med observerbart resultat",
                kind: .skip("Fjärrprotokollet kvitterar inte ett lyckat kommando, bara ett "
                    + "avslag, så resultatet går inte att observera tillförlitligt. Prövas "
                    + "i stället som guidat moment G1."),
                dependsOn: ["41"],
                observe: { "fjärr: \(remote.statusText)" }
            ),
            CastCheck(
                id: "43",
                group: Group.parallel,
                title: "Cast-sessionen består",
                expected: "sessionen fortfarande användbar efter kontrollen av fjärranslutningen",
                dependsOn: ["10"],
                timeout: 10,
                satisfied: { service.canLoadMedia && !service.needsNewSession },
                observe: { "\(service.connection.rawValue) · beredskap \(service.readiness.rawValue) · "
                    + "session \(service.sessionID ?? "utan id")" },
                evidence: input.evidence
            )
        ]
    }

    // MARK: - G2. Guidad manuell verifiering
    //
    // Produktägarens iakttagelser. De redovisas som
    // MANUAL_VERIFICATION_REQUIRED, aldrig som PASS: beviset är en människa
    // som tittar, inte något maskinen har mätt.

    @MainActor
    static func guidedGroup(_ input: Inputs) -> [CastCheck] {
        let service = input.service
        let remote = input.remote

        func guided(_ id: String, _ title: String, _ promptTitle: String,
                    _ body: String, observe: @MainActor @escaping () -> String) -> CastCheck {
            CastCheck(
                id: id,
                group: Group.guided,
                title: title,
                expected: "produktägaren bekräftar sin iakttagelse",
                kind: .prompt(title: promptTitle, body: body),
                timeout: 600,
                observe: observe,
                timeoutStatus: { .manual },
                acknowledgedStatus: .manual
            )
        }

        return [
            guided("G1", "Bild och ljud på TV:n",
                   "Syns bilden och hörs ljudet?",
                   "Titta på TV:n. Spelar testfilmen med både bild och ljud?\n\n"
                    + "Bekräfta om den gör det. Hoppa över om något saknas, och skriv "
                    + "vad du såg när du skickar rapporten.",
                   observe: { "uppspelning: \(service.playback.state.rawValue)" }),
            guided("G2", "Fjärrkommando medan Cast är aktivt",
                   "Prova fjärren nu",
                   "Stäng den här vyn, tryck en pilknapp eller OK på fjärrskärmen, och se "
                    + "om TV:n reagerar.\n\nKom tillbaka hit och bekräfta om den gjorde det. "
                    + "Cast-uppspelningen ska fortsätta.",
                   observe: { "fjärr: \(remote.statusText) · cast: \(service.connection.rawValue)" }),
            guided("G3", "Cast-start medan fjärranslutning är aktiv",
                   "Fjärren var ansluten när Cast startade",
                   "Var fjärranslutningen uppe mot TV:n när den här körningen började, och "
                    + "fortsatte den fungera?\n\nBekräfta om båda var i gång samtidigt.",
                   observe: { "fjärr vid start: \(input.suite.remoteWasReady ? "ansluten" : "inte ansluten")" }),
            guided("G4", "Fjärranslutning medan Cast redan är aktivt",
                   "Anslut fjärren nu",
                   "Med Cast i gång: stäng vyn, koppla från fjärren och anslut den igen från "
                    + "fjärrskärmen.\n\nKom tillbaka och bekräfta om den gick att ansluta "
                    + "medan Cast spelade.",
                   observe: { "fjärr: \(remote.isReady ? "ansluten" : "inte ansluten")" }),
            guided("G5", "Fortsatt uppspelning i bakgrunden",
                   "Fortsatte bilden när du lämnade appen?",
                   "Om du körde bakgrundsmomentet: fortsatte TV:n spela medan telefonen låg "
                    + "på hemskärmen?\n\nBekräfta om den gjorde det.",
                   observe: { String(format: "position %.1f s", service.playback.position) }),
            guided("G6", "Stabil originalapp efter V2-testningen",
                   "Kontrollera den vanliga appen",
                   "Öppna din vanliga TechRabbit Remote — inte V2. Har den kvar sin "
                    + "parkoppling, och ansluter den till TV:n?\n\nKom tillbaka hit och "
                    + "bekräfta. Avinstallera den inte.",
                   observe: { "V2 och den stabila appen har egna identifierare och grupper" })
        ]
    }

    // MARK: - H. Avslutning
    //
    // Körs alltid, även när sviten faller eller avbryts, och har därför inga
    // beroenden.

    @MainActor
    static func teardownGroup(_ input: Inputs) -> [CastCheck] {
        let service = input.service
        let suite = input.suite

        return [
            CastCheck(
                id: "44",
                group: Group.teardown,
                title: "Stoppa testmedia",
                expected: "bekräftad stop-begäran och läget idle",
                timeout: 25,
                skipWhen: {
                    guard service.canLoadMedia else {
                        return "Ingen användbar session: ingenting att stoppa."
                    }
                    if service.playback.endedOnItsOwn {
                        return "Strömmen tog slut av sig själv (GCKMediaIdleReason "
                            + "\(service.playback.idleReason.rawValue)). Inget att stoppa."
                    }
                    if service.playback.state == .idle {
                        return "Uppspelningen är redan stoppad "
                            + "(\(service.playback.idleReason.label))."
                    }
                    // unknown betyder att mottagaren inte sagt något. Då vet
                    // vi inte om något spelar, så vi skickar stop och kräver
                    // ett svar — vi godkänner aldrig på unknown ensamt.
                    return nil
                },
                start: {
                    suite.mediaReportsAtStop = service.mediaStatusReports
                    service.stop()
                    suite.stopRequestID = service.lastSent?.id
                },
                satisfied: {
                    // Samma regel som i sekvensen: unknown duger inte.
                    service.requestConfirmed(suite.stopRequestID)
                        && service.playback.state == .idle
                },
                observe: {
                    "\(service.playback.state.rawValue) · "
                        + service.requestSummary(suite.stopRequestID)
                },
                evidence: input.evidence,
                pollInterval: 3
            ),
            CastCheck(
                id: "45",
                group: Group.teardown,
                title: "Återställ ändrade inställningar",
                expected: "volymen tillbaka på utgångsvärdet, bekräftat av mottagaren",
                timeout: 30,
                skipWhen: {
                    guard let original = suite.originalVolume else {
                        return "Volymen lästes aldrig, så ingenting ändrades."
                    }
                    if suite.volumeRestored {
                        return "Volymen återställdes redan i moment 34."
                    }
                    if !service.canLoadMedia {
                        return String(format: "Ingen användbar session: volymen %.2f kunde inte "
                            + "skickas tillbaka. Kontrollera den på TV:n.", original)
                    }
                    return nil
                },
                start: {
                    guard let original = suite.originalVolume else { return }
                    suite.restoreReportsAtSend = service.volumeReports
                    suite.mediaReportsAtRestore = service.mediaStatusReports
                    service.setVolume(original)
                    suite.restoreRequestID = service.lastSent?.id
                },
                satisfied: {
                    guard let original = suite.originalVolume else { return true }
                    guard service.requestConfirmed(suite.restoreRequestID) else { return false }
                    guard let fresh = service.freshVolume(
                        sinceVolumeReports: suite.restoreReportsAtSend,
                        sinceMediaReports: suite.mediaReportsAtRestore) else { return false }
                    if abs(fresh.volume - original) <= volumeTolerance {
                        suite.volumeRestored = true
                        return true
                    }
                    return false
                },
                observe: {
                    String(format: "rapporterad %@ (utgång %.2f)",
                           service.reportedVolume.map { String(format: "%.2f", $0) } ?? "ingen rapport",
                           suite.originalVolume ?? -1)
                },
                poll: { service.refreshStatus() },
                pollInterval: 4
            ),
            CastCheck(
                id: "46",
                group: Group.teardown,
                title: "Avsluta sessionen testmotorn äger",
                expected: "sessionen avslutad och mottagarappen stoppad",
                timeout: 25,
                skipWhen: {
                    (service.connection == .idle || service.connection == .failed)
                        ? "Ingen session kvar att avsluta."
                        : nil
                },
                start: { service.endSession() },
                satisfied: { service.connection == .idle },
                observe: { service.connection.rawValue },
                evidence: input.evidence
            ),
            CastCheck(
                id: "47",
                group: Group.teardown,
                title: "Slutstatus",
                expected: "ingen session, ingen mediekanal, ingen dödförklarad session kvar",
                timeout: 10,
                satisfied: {
                    (service.connection == .idle || service.connection == .failed)
                        && !service.canLoadMedia
                },
                observe: {
                    "\(service.connection.rawValue) · beredskap \(service.readiness.rawValue) · "
                        + "död session: \(service.needsNewSession ? "ja" : "nej") · "
                        + "anslutningsförsök i rad: \(service.reconnectAttempts)"
                },
                evidence: input.evidence
            ),
            CastCheck(
                id: "48",
                group: Group.teardown,
                title: "Generera komplett rapport",
                expected: "Markdown och giltig JSON går att bygga ur resultaten",
                timeout: 5,
                satisfied: { input.validateReport().ok },
                observe: { input.validateReport().detail }
            )
        ]
    }

    // MARK: - Testlägen
    //
    // Samma moment, satta ihop olika. Ett riktat läge använder exakt samma
    // verifieringslogik som den fullständiga körningen.

    @MainActor
    static func plan(_ mode: CastTestMode, _ input: Inputs) -> CastTestPlan {
        let teardown = teardownGroup(input)
        switch mode {
        case .full:
            return CastTestPlan(
                name: "Cast fysisk testsekvens",
                checks: initialisation(input) + connection(input) + mp4Group(input)
                    + hlsGroup(input) + volumeGroup(input) + sessionGroup(input)
                    + backgroundGroup(input) + parallelGroup(input),
                teardown: teardown)
        case .media:
            return CastTestPlan(
                name: "MP4, HLS och sökning",
                checks: initialisation(input) + connection(input)
                    + mp4Group(input) + hlsGroup(input),
                teardown: teardown)
        case .volume:
            // Volymgruppen laddar sin egen mediesession i V0, sa inga
            // MP4-moment behövs här.
            return CastTestPlan(
                name: "Volym",
                checks: initialisation(input) + connection(input) + volumeGroup(input),
                teardown: teardown)
        case .background:
            // Bakgrundsgruppen laddar sin egen långa källa, så inga
            // MP4-moment behövs här.
            return CastTestPlan(
                name: "Bakgrundsuppspelning",
                checks: initialisation(input) + connection(input) + backgroundGroup(input),
                teardown: teardown)
        case .session:
            return CastTestPlan(
                name: "Sessionsåteranslutning",
                checks: initialisation(input) + connection(input)
                    + mp4Group(input).filter { ["11", "12", "13"].contains($0.id) }
                    + sessionGroup(input),
                teardown: teardown)
        case .guided:
            return CastTestPlan(
                name: "Guidad manuell verifiering",
                checks: guidedGroup(input),
                teardown: [])
        }
    }
}
#endif
