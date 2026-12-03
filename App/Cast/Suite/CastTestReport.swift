#if CAST_TESTVIEW
import Foundation

// Rapporten. Samma data ger både den läsbara Markdown-texten och den
// strukturerade JSON-filen, så de kan aldrig säga olika saker.
//
// Produktägaren ska inte behöva sammanställa någonting själv eller spela in
// skärmen: han trycker Dela och skickar filen.

/// Mottagaren, så långt SDK:t lämnar ut något om den.
struct CastReportReceiver: Codable, Equatable {
    var name: String
    var model: String?
    var deviceID: String
    var sessionID: String?
    var sessionOrigin: String?
}

/// Antalen, för sammanfattningen.
struct CastReportCounts: Codable, Equatable {
    var total: Int
    var executed: Int
    var passed: Int
    var failed: Int
    var blocked: Int
    var skipped: Int
    var manual: Int
}

/// Allt rapporten innehåller. `Codable`, så JSON-filen är den här strukturen
/// rakt av.
struct CastTestReportData: Codable, Equatable {
    var runID: String
    var plan: String
    var state: String
    var startedAt: Date?
    var finishedAt: Date?
    var seconds: Double

    var appVersion: String
    var appBuild: String
    var commit: String
    var iosVersion: String
    var sdkVersion: String

    var network: String
    var remoteReady: Bool
    var remoteStatus: String
    var receiver: CastReportReceiver?

    var counts: CastReportCounts
    var results: [CastCheckResult]

    /// Bakgrundsmomentet, uppmätt av appen och inte uppskattat.
    var backgroundLeftAt: Date?
    var backgroundReturnedAt: Date?
    var backgroundSeconds: Double?
    var backgroundAccepted: Bool
    var notificationAuthorization: String
    var notificationScheduled: Bool
    /// Var paminnelsen stod nar rapporten byggdes. Skild fran behorigheten:
    /// "inte lagd an" ar inte samma sak som "misslyckades".
    var reminderState: String

    /// Varför uppspelningen är idle, när den är det.
    var playbackState: String
    var idleReason: String

    var firstFailure: String?
    var manualPoints: [String]
    var restoration: [String]
    var transitions: [String]
    var reconnectAttempts: Int
    var diagnostics: [String]
}

@MainActor
enum CastTestReport {

    /// Ord som aldrig ska lämna telefonen. Raden tas bort i sin helhet
    /// hellre än att en hemlighet råkar följa med. Cast-loggen skriver
    /// ingenting av det slaget, men rapporten ska vara säker även om någon
    /// senare lägger till en rad som gör det.
    static let sensitive = ["token", "secret", "password", "authorization",
                            "bearer", "credential", "apikey", "api-key",
                            "private key", "p8"]

    static func scrub(_ text: String) -> String {
        let lower = text.lowercased()
        guard sensitive.contains(where: { lower.contains($0) }) else { return text }
        return "[rad borttagen: kunde innehålla en hemlighet]"
    }

    static func scrub(_ lines: [CastLogLine]) -> [String] {
        lines.map { scrub($0.line) }
    }

    // MARK: - Data

    /// Tidsstämplarna skärs till hela sekunder. ISO 8601 bär inga
    /// bråkdelssekunder, så en otrimmad tid hade kodats och avkodats till
    /// olika värden — och moment 48, som kräver att JSON:en går att läsa
    /// tillbaka oförändrad, hade fallit på en verklig telefon.
    private static func whole(_ date: Date?) -> Date? {
        guard let date else { return nil }
        return Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    static func data(runner: CastTestRunner,
                     service: CastService,
                     build: CastBuildInfo,
                     network: CastNetworkProbe,
                     remote: CastRemoteSnapshot,
                     coach: CastBackgroundCoach) -> CastTestReportData {
        let results = runner.results
        let counts = CastReportCounts(total: runner.total,
                                      executed: results.count,
                                      passed: runner.passed,
                                      failed: runner.failed,
                                      blocked: runner.blocked,
                                      skipped: runner.skipped,
                                      manual: runner.manual)

        let receiver = service.device.map {
            CastReportReceiver(name: $0.name,
                               model: $0.model,
                               deviceID: $0.deviceID,
                               sessionID: service.sessionID,
                               sessionOrigin: service.sessionOrigin?.rawValue)
        }

        let failure = runner.firstFailure.map {
            "\($0.id) \($0.title): förväntat \($0.expected); observerat \($0.observed)"
                + ($0.note.map { note in " (\(note))" } ?? "")
        }

        // Återställningens utfall, de moment som faktiskt rör något.
        let restoration = results
            .filter { ["33", "34", "44", "45", "46", "47"].contains($0.id) }
            .map { "\($0.id) \($0.title): \($0.status.rawValue) · \($0.observed)" }

        let manualPoints = results
            .filter { $0.status == .manual || $0.status == .skipped }
            .map { "\($0.id) \($0.title): \($0.status.rawValue) · \($0.note ?? $0.observed)" }

        return CastTestReportData(
            runID: runner.runID,
            plan: runner.plan.name,
            state: runner.state.rawValue,
            startedAt: whole(runner.startedAt),
            finishedAt: whole(runner.finishedAt),
            seconds: (runner.elapsed * 1000).rounded() / 1000,
            appVersion: build.version,
            appBuild: build.build,
            commit: build.commit,
            iosVersion: build.iosVersion,
            sdkVersion: service.sdkVersion,
            network: network.status.rawValue,
            remoteReady: remote.isReady,
            remoteStatus: scrub(remote.statusText),
            receiver: receiver,
            counts: counts,
            results: results,
            backgroundLeftAt: whole(coach.leftAt),
            backgroundReturnedAt: whole(coach.returnedAt),
            backgroundSeconds: coach.elapsed.map { ($0 * 10).rounded() / 10 },
            backgroundAccepted: coach.elapsedAccepted,
            notificationAuthorization: coach.authorization.label,
            notificationScheduled: coach.notificationScheduled,
            reminderState: coach.reminderNote,
            playbackState: service.playback.state.rawValue,
            idleReason: service.playback.state == .idle
                ? "\(service.playback.idleReason.rawValue) · \(service.playback.idleReason.label)"
                : "-",
            firstFailure: failure,
            manualPoints: manualPoints,
            restoration: restoration,
            // Bara den här körningens rader. Loggen rymmer 400 och kan bära
            // flera körningar; en exporterad rapport ska handla om en.
            transitions: scrub(service.transitions(since: runner.startedAt)),
            reconnectAttempts: service.reconnectAttempts,
            diagnostics: scrub(service.log(since: runner.startedAt))
        )
    }

    // MARK: - JSON

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// JSON-texten, eller nil om den inte går att koda. Att den går att
    /// avkoda igen är det moment 48 verifierar.
    static func json(_ data: CastTestReportData) -> String? {
        guard let encoded = try? encoder().encode(data) else { return nil }
        return String(data: encoded, encoding: .utf8)
    }

    /// Sant när JSON:en både kodar och avkodar till samma data.
    static func jsonRoundTrips(_ data: CastTestReportData) -> Bool {
        guard let encoded = try? encoder().encode(data) else { return false }
        guard let back = try? decoder().decode(CastTestReportData.self, from: encoded) else {
            return false
        }
        return back == data
    }

    // MARK: - Markdown

    private static func stamp(_ date: Date?) -> String {
        guard let date else { return "-" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "sv_SE")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    private static func mark(_ status: CastCheckStatus) -> String {
        switch status {
        case .pass: return "PASS"
        case .fail: return "**FAIL**"
        case .blocked: return "BLOCKED"
        case .skipped: return "SKIPPED"
        case .manual: return "MANUAL"
        }
    }

    static func markdown(_ data: CastTestReportData) -> String {
        var out: [String] = []

        out.append("# Cast-testkörning \(data.runID)")
        out.append("")
        out.append("TechRabbit Remote V2 · \(data.plan)")
        out.append("")
        out.append("| | |")
        out.append("|---|---|")
        out.append("| Körningens id | `\(data.runID)` |")
        out.append("| Utfall | \(data.state) |")
        out.append("| Startad | \(stamp(data.startedAt)) |")
        out.append("| Avslutad | \(stamp(data.finishedAt)) |")
        out.append("| Total tid | \(String(format: "%.1f s", data.seconds)) |")
        out.append("| App | \(data.appVersion) (\(data.appBuild)) |")
        out.append("| Commit | `\(data.commit)` |")
        out.append("| iOS | \(data.iosVersion) |")
        out.append("| Cast SDK | \(data.sdkVersion) |")
        out.append("| Nätverk | \(data.network) |")
        out.append("| Fjärranslutning | \(data.remoteReady ? "ansluten" : "inte ansluten") · \(data.remoteStatus) |")
        if let receiver = data.receiver {
            out.append("| Mottagare | \(receiver.name) · \(receiver.model ?? "okänd modell") |")
            out.append("| Session | `\(receiver.sessionID ?? "-")` · \(receiver.sessionOrigin ?? "-") |")
        } else {
            out.append("| Mottagare | ingen |")
        }
        out.append("| Anslutningsförsök i rad | \(data.reconnectAttempts) |")
        out.append("| Uppspelningsläge | \(data.playbackState) |")
        if data.idleReason != "-" {
            out.append("| Idle-skäl | \(data.idleReason) |")
        }
        out.append("")

        out.append("## Bakgrundsmomentet")
        out.append("")
        out.append("| | |")
        out.append("|---|---|")
        out.append("| Lämnade appen | \(stamp(data.backgroundLeftAt)) |")
        out.append("| Kom tillbaka | \(stamp(data.backgroundReturnedAt)) |")
        out.append("| Tid borta | "
            + (data.backgroundSeconds.map { String(format: "%.1f s", $0) } ?? "inte uppmätt")
            + " |")
        out.append("| Inom 15–35 s | \(data.backgroundAccepted ? "ja" : "nej") |")
        out.append("| Notisbehörighet | \(data.notificationAuthorization) |")
        out.append("| Påminnelse | \(data.reminderState) |")
        out.append("")

        let c = data.counts
        out.append("## Sammanfattning")
        out.append("")
        out.append("\(c.passed) godkända · \(c.failed) misslyckade · \(c.blocked) blockerade · "
            + "\(c.skipped) hoppade · \(c.manual) kräver avläsning. "
            + "\(c.executed) av \(c.total) moment kördes.")
        out.append("")

        if let failure = data.firstFailure {
            out.append("### Första felet")
            out.append("")
            out.append(failure)
            out.append("")
        } else if c.failed == 0 {
            out.append("Inget moment föll.")
            out.append("")
        }

        out.append("## Testresultat")
        out.append("")
        var group = ""
        for result in data.results {
            if result.group != group {
                group = result.group
                out.append("")
                out.append("### \(group)")
                out.append("")
                out.append("| # | Moment | Utfall | Förväntat | Observerat | Tid |")
                out.append("|---|---|---|---|---|---|")
            }
            var cells = [
                result.id,
                result.title,
                mark(result.status),
                result.expected,
                result.observed.replacingOccurrences(of: "|", with: "\\|"),
                String(format: "%.1f s", result.seconds)
            ]
            if result.attempts > 1 {
                cells[1] += " (försök \(result.attempts))"
            }
            out.append("| " + cells.joined(separator: " | ") + " |")
            var extras: [String] = []
            if let note = result.note { extras.append(note) }
            if let code = result.errorCode { extras.append("felkod \(code)") }
            if let request = result.requestID { extras.append("begäran \(request)") }
            if !extras.isEmpty {
                out.append("| | | | | \(extras.joined(separator: " · ")) | |")
            }
        }
        out.append("")

        if !data.restoration.isEmpty {
            out.append("## Återställning")
            out.append("")
            for line in data.restoration { out.append("- \(line)") }
            out.append("")
        }

        if !data.manualPoints.isEmpty {
            out.append("## Kvarvarande manuella verifieringspunkter")
            out.append("")
            for line in data.manualPoints { out.append("- \(line)") }
            out.append("")
        }

        if !data.transitions.isEmpty {
            out.append("## Sessionsövergångar")
            out.append("")
            out.append("```")
            for line in data.transitions { out.append(line) }
            out.append("```")
            out.append("")
        }

        out.append("## Fullständig diagnostik")
        out.append("")
        out.append("```")
        for line in data.diagnostics { out.append(line) }
        out.append("```")
        out.append("")
        out.append("---")
        out.append("")
        out.append("Simulerade kodtester bevisar ingenting om fysisk uppspelning. "
            + "Den här rapporten gäller en körning på en verklig iPhone mot en verklig "
            + "mottagare; moment märkta SKIPPED eller MANUAL är inte verifierade.")

        return out.joined(separator: "\n")
    }

    /// Markdown och JSON i en enda text, för delning som en fil.
    static func combined(_ data: CastTestReportData) -> String {
        var out = markdown(data)
        out += "\n\n## JSON\n\n```json\n"
        out += json(data) ?? "{}"
        out += "\n```\n"
        return out
    }
}
#endif
