#if CAST_TESTVIEW
import Foundation

// Cast-sviten: de 48 momenten i direktiv 03E, plus ett guidat
// bakgrundsmoment och en återställning som alltid körs.
//
// Varje moment verifierar ett observerbart tillstånd. Där ett kommando bara
// skickas ligger verifieringen i ett eget moment efteråt, eftersom ett
// skickat kommando inte är ett bevis. Där något inte går att verifiera
// automatiskt är momentet märkt MANUAL_VERIFICATION_REQUIRED eller SKIPPED
// med skälet utskrivet, aldrig PASS.

extension CastTestPlan {

    /// Grupperna, i den ordning direktivet räknar upp dem.
    enum Group {
        static let initialisation = "A. Initialisering"
        static let connection = "B. Cast-anslutning"
        static let mp4 = "C. MP4"
        static let hls = "D. HLS"
        static let volume = "E. Volym"
        static let session = "F. Session"
        static let background = "G1. Bakgrund"
        static let parallel = "G. Parallell funktionalitet"
        static let teardown = "H. Avslutning"
    }

    /// Hur nära positionen måste hamna efter en sökning. Mottagaren söker
    /// till närmaste nyckelbildruta, så den träffar inte exakt.
    static let seekTolerance: Double = 5
    /// Hur mycket positionen måste ha rört sig för att räknas som ökande.
    static let positionStep: Double = 0.5
    /// Hur mycket volymen får avvika från den begärda.
    static let volumeTolerance: Float = 0.06

    @MainActor
    static func cast(service: CastService,
                     context: CastSuiteContext,
                     network: CastNetworkProbe,
                     remote: CastRemoteSnapshot,
                     sources: [CastMediaSource],
                     build: CastBuildInfo,
                     validateReport: @MainActor @escaping () -> (ok: Bool, detail: String)) -> CastTestPlan {

        let mp4 = sources.first { $0.id == "mp4" }
        let hls = sources.first { $0.id == "hls" }

        /// Felkod och begäran-id som de ser ut just nu.
        let evidence: @MainActor () -> (code: Int?, requestID: Int?) = {
            (service.failure?.code, service.lastResult?.id)
        }

        /// Sant när den senaste begäran av ett visst slag bekräftades.
        let confirmed: @MainActor (String) -> Bool = { prefix in
            guard let last = service.lastResult else { return false }
            return last.kind.hasPrefix(prefix) && last.outcome == .completed
        }

        let requestSummary: @MainActor () -> String = {
            service.lastResult?.summary ?? "inget svar"
        }

        var checks: [CastCheck] = []

        // ---------------------------------------------------------- A

        checks.append(CastCheck(
            id: "01",
            group: Group.initialisation,
            title: "Appversion och buildnummer",
            expected: "version och build ska gå att läsa ur bundlet",
            kind: .expect,
            timeout: 2,
            satisfied: { build.version != "okänd" && build.build != "okänd" },
            observe: { "\(build.versionLine) · commit \(build.commit) · iOS \(build.iosVersion)" }
        ))

        checks.append(CastCheck(
            id: "02",
            group: Group.initialisation,
            title: "SDK-initialisering",
            expected: "Cast-kontexten initierad",
            kind: .expect,
            timeout: 5,
            start: { service.start() },
            satisfied: { service.initialized },
            observe: { service.initialized ? "initierad · SDK \(service.sdkVersion)" : "inte initierad" },
            evidence: evidence
        ))

        checks.append(CastCheck(
            id: "03",
            group: Group.initialisation,
            title: "Nätverksförutsättningar",
            expected: "telefonen på wifi eller trådbundet nät",
            kind: .expect,
            timeout: 8,
            start: { network.start() },
            satisfied: { network.status.suitableForCast },
            observe: { network.status.label }
        ))

        // Läser bara av. Ett moment som kräver att fjärranslutningen är
        // uppe skulle falla för fel sak: sviten testar Cast.
        checks.append(CastCheck(
            id: "04",
            group: Group.initialisation,
            title: "Befintlig fjärranslutning",
            expected: "läsa av fjärranslutningens läge utan att röra det",
            kind: .expect,
            timeout: 2,
            start: { context.remoteWasReady = remote.isReady },
            satisfied: { true },
            observe: {
                let state = context.remoteWasReady ? "ansluten" : "inte ansluten"
                return "\(remote.tvName): \(state) · \(remote.statusText)"
            }
        ))

        // ---------------------------------------------------------- B

        checks.append(CastCheck(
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
            evidence: evidence
        ))

        checks.append(CastCheck(
            id: "06",
            group: Group.connection,
            title: "Identifiera tidigare vald TV",
            expected: "en entydig mottagare: sparad sedan förra körningen, eller den enda som hittades",
            dependsOn: ["05"],
            timeout: 5,
            satisfied: {
                guard let found = context.receiver(among: service.devices) else {
                    context.choiceRequested = true
                    return false
                }
                context.chosenDevice = found
                return true
            },
            observe: {
                if let chosen = context.chosenDevice {
                    return "\(chosen.name) · \(chosen.model ?? "okänd modell")"
                }
                return "\(service.devices.count) mottagare, ingen tidigare vald"
            }
        ))

        checks.append(CastCheck(
            id: "07",
            group: Group.connection,
            title: "Anslut till mottagaren",
            expected: "anslutningen tas emot av SDK:t",
            kind: .act,
            dependsOn: ["06"],
            timeout: 5,
            start: {
                guard let chosen = context.chosenDevice else { return }
                context.rememberReceiver(chosen)
                service.connect(to: chosen)
            },
            satisfied: { service.connection == .connecting || service.connection == .connected },
            observe: { service.connection.rawValue },
            evidence: evidence
        ))

        checks.append(CastCheck(
            id: "08",
            group: Group.connection,
            title: "Aktiv session",
            expected: "anslutningsläget connected med ett sessions-id",
            dependsOn: ["07"],
            timeout: 25,
            satisfied: { service.connection == .connected },
            observe: { "\(service.connection.rawValue) · session \(service.sessionID ?? "utan id") · "
                + (service.sessionOrigin?.label ?? "okänt ursprung") },
            evidence: evidence
        ))

        checks.append(CastCheck(
            id: "09",
            group: Group.connection,
            title: "Mottagarberedskap",
            expected: "beredskapen ready",
            dependsOn: ["08"],
            timeout: 20,
            satisfied: { service.readiness == .ready },
            observe: { "\(service.readiness.rawValue) · \(service.readiness.label)" },
            evidence: evidence
        ))

        checks.append(CastCheck(
            id: "10",
            group: Group.connection,
            title: "Tillgänglig mediekanal",
            expected: "media går att ladda: session och mediekanal, inte bara anslutning",
            dependsOn: ["09"],
            timeout: 5,
            satisfied: { service.canLoadMedia },
            observe: { service.canLoadMedia ? "mediekanal tillgänglig" : "ingen mediekanal" },
            evidence: evidence
        ))

        // ---------------------------------------------------------- C

        if let mp4 {
            checks.append(CastCheck(
                id: "11",
                group: Group.mp4,
                title: "Ladda MP4-testkällan",
                expected: "laddningen skickas till mottagaren",
                kind: .act,
                dependsOn: ["10"],
                timeout: 5,
                start: { service.load(mp4) },
                satisfied: { service.lastCommand == "load mp4" },
                observe: { "\(mp4.title) · \(mp4.contentType)" },
                evidence: evidence
            ))

            checks.append(CastCheck(
                id: "12",
                group: Group.mp4,
                title: "Request-resultat för MP4-laddningen",
                expected: "mottagaren bekräftar begäran",
                dependsOn: ["11"],
                timeout: 30,
                satisfied: { confirmed("load") },
                observe: requestSummary,
                evidence: evidence
            ))

            checks.append(CastCheck(
                id: "13",
                group: Group.mp4,
                title: "Uppspelningsläge PLAYING",
                expected: "playback.state playing",
                dependsOn: ["12"],
                timeout: 30,
                satisfied: { service.playback.state == .playing },
                observe: { service.playback.state.rawValue },
                evidence: evidence
            ))

            checks.append(CastCheck(
                id: "14",
                group: Group.mp4,
                title: "Positionen ökar faktiskt",
                expected: "positionen ökar minst \(positionStep) s från baslinjen",
                dependsOn: ["13"],
                timeout: 20,
                start: { context.positionBaseline = service.playback.position },
                satisfied: { service.playback.position >= context.positionBaseline + positionStep },
                observe: { String(format: "%.1f s → %.1f s",
                                  context.positionBaseline, service.playback.position) },
                poll: { service.refreshStatus() }
            ))

            checks.append(CastCheck(
                id: "15",
                group: Group.mp4,
                title: "Duration",
                expected: "en duration större än noll",
                dependsOn: ["13"],
                timeout: 15,
                satisfied: {
                    guard service.playback.duration > 0 else { return false }
                    context.mp4Duration = service.playback.duration
                    return true
                },
                observe: { String(format: "%.1f s", service.playback.duration) },
                poll: { service.refreshStatus() }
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
                    context.pausedPosition = service.playback.position
                    service.pause()
                },
                satisfied: { service.lastCommand == "pause" },
                observe: { "pause skickad vid " + String(format: "%.1f s", context.pausedPosition) },
                evidence: evidence
            ))

            checks.append(CastCheck(
                id: "17",
                group: Group.mp4,
                title: "Uppspelningsläge PAUSED",
                expected: "playback.state paused",
                dependsOn: ["16"],
                timeout: 20,
                satisfied: { service.playback.state == .paused },
                observe: { service.playback.state.rawValue },
                evidence: evidence
            ))

            // Frånvaron av en ändring går inte att vänta in händelsedrivet,
            // så det här är det enda momentet med en avsiktlig väntetid.
            checks.append(CastCheck(
                id: "18",
                group: Group.mp4,
                title: "Positionen står stabilt under pausen",
                expected: "positionen rör sig mindre än \(positionStep) s under 3 s",
                kind: .hold(3),
                dependsOn: ["17"],
                timeout: 12,
                start: { context.pausedPosition = service.playback.position },
                satisfied: {
                    abs(service.playback.position - context.pausedPosition) < positionStep
                },
                observe: { String(format: "%.1f s → %.1f s",
                                  context.pausedPosition, service.playback.position) },
                poll: { service.refreshStatus() }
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
                evidence: evidence
            ))

            checks.append(CastCheck(
                id: "20",
                group: Group.mp4,
                title: "Positionen ökar igen",
                expected: "positionen ökar minst \(positionStep) s efter återupptagning",
                dependsOn: ["19"],
                timeout: 20,
                start: { context.positionBaseline = service.playback.position },
                satisfied: {
                    service.playback.state == .playing
                        && service.playback.position >= context.positionBaseline + positionStep
                },
                observe: { String(format: "%@ · %.1f s → %.1f s",
                                  service.playback.state.rawValue,
                                  context.positionBaseline, service.playback.position) },
                poll: { service.refreshStatus() }
            ))

            checks.append(CastCheck(
                id: "21",
                group: Group.mp4,
                title: "Sök till en giltig position",
                expected: "sökningen skickas till en position inom strömmen",
                kind: .act,
                dependsOn: ["15", "20"],
                timeout: 5,
                start: {
                    // Halvvägs in, men aldrig så nära slutet att strömmen tar
                    // slut medan momentet verifieras.
                    let safe = max(min(context.mp4Duration * 0.5, context.mp4Duration - 15), 5)
                    context.seekTarget = safe
                    service.seek(to: safe)
                },
                satisfied: { service.lastCommand == "seek" },
                observe: { String(format: "söker till %.1f s av %.1f s",
                                  context.seekTarget, context.mp4Duration) },
                evidence: evidence
            ))

            checks.append(CastCheck(
                id: "22",
                group: Group.mp4,
                title: "Ny position inom tolerans",
                expected: "positionen inom \(seekTolerance) s från den begärda",
                dependsOn: ["21"],
                timeout: 25,
                satisfied: {
                    abs(service.playback.position - context.seekTarget) <= seekTolerance
                },
                observe: { String(format: "begärd %.1f s, observerad %.1f s, avvikelse %.1f s",
                                  context.seekTarget, service.playback.position,
                                  abs(service.playback.position - context.seekTarget)) },
                poll: { service.refreshStatus() }
            ))

            checks.append(CastCheck(
                id: "23",
                group: Group.mp4,
                title: "Stoppa MP4 och verifiera resultat",
                expected: "uppspelningen går till idle",
                dependsOn: ["13"],
                timeout: 20,
                start: { service.stop() },
                satisfied: { service.playback.state == .idle },
                observe: { "\(service.playback.state.rawValue) · \(requestSummary())" },
                evidence: evidence
            ))
        }

        // ---------------------------------------------------------- D

        if let hls {
            checks.append(CastCheck(
                id: "24",
                group: Group.hls,
                title: "Ladda HLS-testkällan",
                expected: "laddningen skickas till mottagaren",
                kind: .act,
                dependsOn: ["10"],
                timeout: 5,
                start: { service.load(hls) },
                satisfied: { service.lastCommand == "load hls" },
                observe: { "\(hls.title) · \(hls.contentType) · segment \(hls.hlsSegment.rawValue)" },
                evidence: evidence
            ))

            checks.append(CastCheck(
                id: "25",
                group: Group.hls,
                title: "Request-resultat för HLS-laddningen",
                expected: "mottagaren bekräftar begäran",
                dependsOn: ["24"],
                timeout: 30,
                satisfied: { confirmed("load") },
                observe: requestSummary,
                evidence: evidence
            ))

            checks.append(CastCheck(
                id: "26",
                group: Group.hls,
                title: "Uppspelningsläge PLAYING",
                expected: "playback.state playing",
                dependsOn: ["25"],
                timeout: 35,
                satisfied: {
                    guard service.playback.state == .playing else { return false }
                    // Ingen duration betyder direktström. Då finns ingen
                    // seek och ingen längd att kräva.
                    context.hlsIsLive = service.playback.duration <= 0
                    return true
                },
                observe: { service.playback.state.rawValue },
                evidence: evidence
            ))

            checks.append(CastCheck(
                id: "27",
                group: Group.hls,
                title: "Positionen ökar faktiskt",
                expected: "positionen ökar minst \(positionStep) s från baslinjen",
                dependsOn: ["26"],
                timeout: 20,
                start: { context.positionBaseline = service.playback.position },
                satisfied: { service.playback.position >= context.positionBaseline + positionStep },
                observe: { String(format: "%@ · %.1f s → %.1f s",
                                  context.hlsIsLive ? "direktström" : "VOD",
                                  context.positionBaseline, service.playback.position) },
                poll: { service.refreshStatus() }
            ))

            checks.append(CastCheck(
                id: "28a",
                group: Group.hls,
                title: "Pausa HLS och verifiera PAUSED",
                expected: "playback.state paused",
                dependsOn: ["26"],
                timeout: 20,
                skipWhen: {
                    context.hlsIsLive
                        ? "Direktström: paus är inte en tillämplig kontroll för den här källan."
                        : nil
                },
                start: { service.pause() },
                satisfied: { service.playback.state == .paused },
                observe: { service.playback.state.rawValue },
                evidence: evidence
            ))

            checks.append(CastCheck(
                id: "28b",
                group: Group.hls,
                title: "Återuppta HLS och verifiera PLAYING",
                expected: "playback.state playing",
                dependsOn: ["28a"],
                timeout: 20,
                start: { service.play() },
                satisfied: { service.playback.state == .playing },
                observe: { service.playback.state.rawValue },
                evidence: evidence
            ))

            checks.append(CastCheck(
                id: "28c",
                group: Group.hls,
                title: "Seek i HLS",
                expected: "positionen inom \(seekTolerance) s från den begärda",
                dependsOn: ["26"],
                timeout: 25,
                skipWhen: {
                    if context.hlsIsLive {
                        return "Direktström: seek stöds inte och krävs inte."
                    }
                    if service.playback.duration <= 30 {
                        return "Strömmen är kortare än 30 s: ingen säker sökposition."
                    }
                    return nil
                },
                start: {
                    let safe = max(min(service.playback.duration * 0.5,
                                       service.playback.duration - 15), 5)
                    context.seekTarget = safe
                    service.seek(to: safe)
                },
                satisfied: {
                    abs(service.playback.position - context.seekTarget) <= seekTolerance
                },
                observe: { String(format: "begärd %.1f s, observerad %.1f s",
                                  context.seekTarget, service.playback.position) },
                poll: { service.refreshStatus() }
            ))

            checks.append(CastCheck(
                id: "29",
                group: Group.hls,
                title: "Stoppa HLS och verifiera resultat",
                expected: "uppspelningen går till idle",
                dependsOn: ["26"],
                timeout: 20,
                start: { service.stop() },
                satisfied: { service.playback.state == .idle },
                observe: { "\(service.playback.state.rawValue) · \(requestSummary())" },
                evidence: evidence
            ))
        }

        // ---------------------------------------------------------- E

        checks.append(CastCheck(
            id: "30",
            group: Group.volume,
            title: "Läs och spara ursprunglig volym",
            expected: "mottagarens volym och mute-läge lästa och sparade",
            dependsOn: ["10"],
            timeout: 10,
            start: { service.refreshStatus() },
            satisfied: {
                guard service.readiness == .ready else { return false }
                if context.originalVolume == nil {
                    context.originalVolume = service.playback.volume
                    context.originalMuted = service.playback.muted
                }
                return context.originalVolume != nil
            },
            observe: {
                String(format: "volym %.2f · %@",
                       context.originalVolume ?? -1,
                       (context.originalMuted ?? false) ? "tystad" : "inte tystad")
            },
            poll: { service.refreshStatus() }
        ))

        checks.append(CastCheck(
            id: "31",
            group: Group.volume,
            title: "Liten, säker volymförändring",
            expected: "en ändring på 0,05 som aldrig höjer över 0,30",
            kind: .act,
            dependsOn: ["30"],
            timeout: 5,
            start: {
                guard let original = context.originalVolume else { return }
                // Sänk när volymen redan är uppe, höj bara från en låg nivå
                // och aldrig över 0,30. Ingen får en obehaglig överraskning.
                let target: Float = original > 0.10
                    ? max(original - 0.05, 0)
                    : min(original + 0.05, 0.30)
                context.volumeTarget = target
                service.setVolume(target)
            },
            satisfied: { service.lastCommand == "volume" },
            observe: {
                String(format: "%.2f → %.2f",
                       context.originalVolume ?? -1, context.volumeTarget ?? -1)
            },
            evidence: evidence
        ))

        checks.append(CastCheck(
            id: "32",
            group: Group.volume,
            title: "Mottagarens rapporterade volym",
            expected: "rapporterad volym inom \(volumeTolerance) av den begärda",
            dependsOn: ["31"],
            timeout: 20,
            satisfied: {
                guard let target = context.volumeTarget else { return false }
                return abs(service.playback.volume - target) <= volumeTolerance
            },
            observe: {
                String(format: "begärd %.2f, rapporterad %.2f",
                       context.volumeTarget ?? -1, service.playback.volume)
            },
            poll: { service.refreshStatus() }
        ))

        checks.append(CastCheck(
            id: "33",
            group: Group.volume,
            title: "Återställ ursprunglig volym",
            expected: "den sparade volymen skickas tillbaka",
            kind: .act,
            dependsOn: ["31"],
            timeout: 5,
            start: {
                guard let original = context.originalVolume else { return }
                service.setVolume(original)
            },
            satisfied: { service.lastCommand == "volume" },
            observe: { String(format: "återställer till %.2f", context.originalVolume ?? -1) },
            evidence: evidence
        ))

        checks.append(CastCheck(
            id: "34",
            group: Group.volume,
            title: "Verifiera återställningen",
            expected: "volymen tillbaka på utgångsvärdet och mute-läget oförändrat",
            dependsOn: ["33"],
            timeout: 20,
            satisfied: {
                guard let original = context.originalVolume else { return false }
                let sameVolume = abs(service.playback.volume - original) <= volumeTolerance
                let sameMute = service.playback.muted == (context.originalMuted ?? service.playback.muted)
                if sameVolume && sameMute { context.volumeRestored = true }
                return sameVolume && sameMute
            },
            observe: {
                String(format: "volym %.2f (utgång %.2f) · %@",
                       service.playback.volume, context.originalVolume ?? -1,
                       service.playback.muted ? "tystad" : "inte tystad")
            },
            poll: { service.refreshStatus() }
        ))

        // ---------------------------------------------------------- F

        checks.append(CastCheck(
            id: "35",
            group: Group.session,
            title: "Avsluta egen testsession",
            expected: "sessionen avslutas kontrollerat",
            kind: .act,
            dependsOn: ["08"],
            timeout: 5,
            start: {
                context.sessionIDBeforeEnd = service.sessionID
                service.endSession()
            },
            satisfied: { service.connection == .disconnecting || service.connection == .idle },
            observe: { "tidigare session \(context.sessionIDBeforeEnd ?? "utan id")" },
            evidence: evidence
        ))

        checks.append(CastCheck(
            id: "36",
            group: Group.session,
            title: "Sessionen är avslutad",
            expected: "anslutningsläget idle och ingen mediekanal",
            dependsOn: ["35"],
            timeout: 25,
            satisfied: { service.connection == .idle && !service.canLoadMedia },
            observe: { "\(service.connection.rawValue) · beredskap \(service.readiness.rawValue)" },
            evidence: evidence
        ))

        checks.append(CastCheck(
            id: "37",
            group: Group.session,
            title: "Återanslut",
            expected: "en ny anslutning begärs mot samma mottagare",
            kind: .act,
            dependsOn: ["36"],
            timeout: 8,
            start: {
                guard let chosen = context.receiver(among: service.devices)
                    ?? context.chosenDevice else { return }
                service.connect(to: chosen)
            },
            satisfied: { service.connection == .connecting || service.connection == .connected },
            observe: { service.connection.rawValue },
            evidence: evidence
        ))

        checks.append(CastCheck(
            id: "38",
            group: Group.session,
            title: "Ny användbar session",
            expected: "connected och media går att ladda",
            dependsOn: ["37"],
            timeout: 30,
            satisfied: {
                guard service.canLoadMedia else { return false }
                context.sessionOriginAfterReconnect = service.sessionOrigin
                return true
            },
            observe: { "\(service.connection.rawValue) · beredskap \(service.readiness.rawValue) · "
                + "session \(service.sessionID ?? "utan id")" },
            evidence: evidence
        ))

        if let mp4 {
            checks.append(CastCheck(
                id: "39",
                group: Group.session,
                title: "Förnyad medieladdning",
                expected: "MP4 spelas igen i den nya sessionen",
                dependsOn: ["38"],
                timeout: 35,
                start: { service.load(mp4) },
                satisfied: { service.playback.state == .playing },
                observe: { "\(service.playback.state.rawValue) · \(requestSummary())" },
                evidence: evidence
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
                guard now != context.sessionIDBeforeEnd else { return false }
                guard !service.needsNewSession else { return false }
                return service.sessionOrigin == .started
            },
            observe: {
                "före \(context.sessionIDBeforeEnd ?? "utan id") · "
                    + "efter \(service.sessionID ?? "utan id") · "
                    + (service.sessionOrigin?.label ?? "okänt ursprung")
            },
            evidence: evidence
        ))

        // ---------------------------------------------------- G1 bakgrund
        //
        // Ett enda guidat moment, som direktivet kräver. Testmotorn kan inte
        // lägga appen i bakgrunden: det finns inget stött API för att göra
        // det, och vi påstår inte att vi kan styra iOS systemgränssnitt.
        // Produktägaren gör det, och motorn verifierar utfallet när han
        // kommer tillbaka.

        checks.append(CastCheck(
            id: "B1",
            group: Group.background,
            title: "Lämna appen medan uppspelningen pågår",
            expected: "produktägaren trycker hem, väntar 20 s och kommer tillbaka",
            kind: .manual("Tryck hem nu, vänta omkring 20 sekunder, och kom sedan tillbaka "
                + "till appen. Titta på TV:n medan du väntar: bilden ska fortsätta spela. "
                + "Nästa moment läser av vad som hände."),
            dependsOn: ["39"],
            start: { context.backgroundPosition = service.playback.position }
        ))

        checks.append(CastCheck(
            id: "B2",
            group: Group.background,
            title: "Sessionen lever efter återkomst",
            expected: "appen har varit i bakgrunden och sessionen är användbar igen",
            dependsOn: ["38"],
            timeout: 90,
            skipWhen: {
                context.backgroundPosition <= 0
                    ? "Ingen uppspelning pågick, så bakgrundsmomentet gick inte att mäta."
                    : nil
            },
            satisfied: {
                // Produktägaren måste ha lämnat appen, och sessionen ska vara
                // användbar när han är tillbaka.
                guard context.backgroundVisited else { return false }
                return service.canLoadMedia
            },
            observe: {
                let visited = context.backgroundVisited ? "ja" : "nej, appen lämnades inte"
                return "lämnade appen: \(visited) · \(service.connection.rawValue) · "
                    + "beredskap \(service.readiness.rawValue)"
            },
            evidence: evidence,
            poll: { service.refreshStatus() }
        ))

        checks.append(CastCheck(
            id: "B3",
            group: Group.background,
            title: "Uppspelningen fortsatte på mottagaren",
            expected: "positionen har gått framåt medan appen låg i bakgrunden",
            dependsOn: ["B2"],
            timeout: 20,
            satisfied: {
                service.playback.position >= context.backgroundPosition + positionStep
            },
            observe: {
                String(format: "%.1f s vid hemtryck → %.1f s nu",
                       context.backgroundPosition, service.playback.position)
            },
            poll: { service.refreshStatus() }
        ))

        // ---------------------------------------------------------- G

        checks.append(CastCheck(
            id: "41",
            group: Group.parallel,
            title: "Fjärranslutning samtidigt med Cast",
            expected: "fjärranslutningen är kvar medan Cast-sessionen lever",
            dependsOn: ["38"],
            timeout: 15,
            skipWhen: {
                context.remoteWasReady
                    ? nil
                    : "Fjärranslutningen var inte ansluten när sviten startade (moment 04), "
                        + "så det finns ingenting att jämföra mot."
            },
            satisfied: { remote.isReady && service.canLoadMedia },
            observe: {
                "fjärr: \(remote.isReady ? "ansluten" : "inte ansluten") · "
                    + "cast: \(service.connection.rawValue)/\(service.readiness.rawValue)"
            }
        ))

        // Fjärrprotokollet bekräftar inte ett lyckat kommando: `press` är
        // enkelriktad, och det enda svaret som finns är ett avslag. Ett
        // "godkänt" här hade alltså vilat på frånvaron av ett fel, vilket
        // inte är ett bevis. Dessutom skulle varje knapp som gör något
        // synligt på TV:n riskera att störa Cast-uppspelningen, och
        // direktivet förbjuder det.
        checks.append(CastCheck(
            id: "42",
            group: Group.parallel,
            title: "Ofarligt fjärrkommando",
            expected: "ett kommando med observerbart resultat",
            kind: .skip("Fjärrprotokollet kvitterar inte ett lyckat kommando, bara ett avslag, "
                + "så resultatet går inte att observera tillförlitligt. Varje knapp som syns "
                + "på TV:n skulle dessutom kunna störa Cast-uppspelningen. Kvarstår som "
                + "manuell punkt."),
            dependsOn: ["41"],
            observe: { "fjärr: \(remote.statusText)" }
        ))

        checks.append(CastCheck(
            id: "43",
            group: Group.parallel,
            title: "Cast-sessionen består",
            expected: "sessionen fortfarande användbar efter kontrollen av fjärranslutningen",
            dependsOn: ["38"],
            timeout: 10,
            satisfied: { service.canLoadMedia && !service.needsNewSession },
            observe: { "\(service.connection.rawValue) · beredskap \(service.readiness.rawValue) · "
                + "session \(service.sessionID ?? "utan id")" },
            evidence: evidence
        ))

        // ---------------------------------------------------------- H
        //
        // Återställningen. Körs alltid, även när sviten faller eller
        // avbryts, och har därför inga beroenden.

        var teardown: [CastCheck] = []

        teardown.append(CastCheck(
            id: "44",
            group: Group.teardown,
            title: "Stoppa testmedia",
            expected: "ingen uppspelning kvar på mottagaren",
            timeout: 20,
            skipWhen: {
                service.canLoadMedia ? nil : "Ingen användbar session: ingenting att stoppa."
            },
            start: { service.stop() },
            satisfied: {
                service.playback.state == .idle || service.playback.state == .unknown
            },
            observe: { service.playback.state.rawValue },
            evidence: evidence
        ))

        teardown.append(CastCheck(
            id: "45",
            group: Group.teardown,
            title: "Återställ ändrade inställningar",
            expected: "volymen tillbaka på utgångsvärdet",
            timeout: 20,
            skipWhen: {
                guard let original = context.originalVolume else {
                    return "Volymen lästes aldrig, så ingenting ändrades."
                }
                if context.volumeRestored {
                    return "Volymen återställdes redan i moment 34."
                }
                if !service.canLoadMedia {
                    return String(format: "Ingen användbar session: volymen %.2f kunde inte "
                        + "skickas tillbaka. Kontrollera den på TV:n.", original)
                }
                return nil
            },
            start: {
                guard let original = context.originalVolume else { return }
                service.setVolume(original)
            },
            satisfied: {
                guard let original = context.originalVolume else { return true }
                if abs(service.playback.volume - original) <= volumeTolerance {
                    context.volumeRestored = true
                    return true
                }
                return false
            },
            observe: {
                String(format: "volym %.2f (utgång %.2f)",
                       service.playback.volume, context.originalVolume ?? -1)
            },
            poll: { service.refreshStatus() }
        ))

        teardown.append(CastCheck(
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
            evidence: evidence
        ))

        teardown.append(CastCheck(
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
            evidence: evidence
        ))

        teardown.append(CastCheck(
            id: "48",
            group: Group.teardown,
            title: "Generera komplett rapport",
            expected: "Markdown och giltig JSON går att bygga ur resultaten",
            timeout: 5,
            satisfied: { validateReport().ok },
            observe: { validateReport().detail }
        ))

        return CastTestPlan(name: "Cast fysisk testsekvens",
                            checks: checks,
                            teardown: teardown)
    }
}
#endif
