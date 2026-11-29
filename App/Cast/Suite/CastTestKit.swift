#if CAST_TESTVIEW
import Foundation

// Testmotorn. Generell: den vet ingenting om Cast, bara om testmoment,
// beroenden, tidsgränser och resultat. Cast-sviten ligger i
// CastTestPlan+Cast.swift, och senare direktiv kan lägga till egna sviter
// utan att röra den här filen.
//
// Motorn är en tillståndsmaskin och inte asynkron kod med väntetider. Den
// drivs av `tick()`, som anropas när tjänstens tillstånd ändras och av ett
// hjärtslag för klockan. Därför går varje övergång att provköra i ett
// enhetstest utan att vänta i verklig tid.
//
// Hela filen kompileras bara när CAST_TESTVIEW är satt, alltså bara i
// V2-målet. Det stabila målet har dessutom hela App/Cast uteslutet ur sin
// källista, så testmotorn kan inte hamna i butiksbygget.

/// Utfallet för ett testmoment. Strängarna är de direktiv 03E anger och de
/// som hamnar i JSON-rapporten.
enum CastCheckStatus: String, Codable, Equatable, CaseIterable {
    case pass = "PASS"
    case fail = "FAIL"
    case blocked = "BLOCKED"
    case skipped = "SKIPPED"
    case manual = "MANUAL_VERIFICATION_REQUIRED"

    /// Om ett efterföljande moment får köras när det här är utfallet.
    var unlocksDependents: Bool { self == .pass }

    var label: String {
        switch self {
        case .pass: return "godkänd"
        case .fail: return "misslyckad"
        case .blocked: return "blockerad"
        case .skipped: return "hoppad"
        case .manual: return "kräver manuell verifiering"
        }
    }
}

/// Resultatet av ett testmoment. `Codable` eftersom rapporten ska gå att
/// läsa som JSON.
struct CastCheckResult: Codable, Equatable, Identifiable {
    var id: String
    var group: String
    var title: String
    var status: CastCheckStatus
    var expected: String
    var observed: String
    var note: String?
    var errorCode: Int?
    var requestID: Int?
    var attempts: Int
    var seconds: Double

    init(id: String,
         group: String,
         title: String,
         status: CastCheckStatus,
         expected: String,
         observed: String,
         note: String? = nil,
         errorCode: Int? = nil,
         requestID: Int? = nil,
         attempts: Int = 1,
         seconds: Double = 0) {
        self.id = id
        self.group = group
        self.title = title
        self.status = status
        self.expected = expected
        self.observed = observed
        self.note = note
        self.errorCode = errorCode
        self.requestID = requestID
        self.attempts = attempts
        self.seconds = seconds
    }
}

/// Ett testmoment.
struct CastCheck {
    enum Kind {
        /// Skickar ett kommando och går vidare. Verifieringen ligger i ett
        /// eget moment efteråt: ett skickat kommando är inte ett bevis.
        case act
        /// Väntar på ett observerbart tillstånd, till dess tidsgränsen går ut.
        case expect
        /// Kräver att tillståndet HÅLLER under hela tiden. Behövs bara när
        /// det som ska bevisas är att ingenting ändras, till exempel att
        /// positionen står still när uppspelningen är pausad. Frånvaron av en
        /// händelse går inte att vänta in händelsedrivet.
        case hold(Double)
        /// Går inte att verifiera automatiskt. Produktägaren får läsa av.
        case manual(String)
        /// Hoppas över, med skälet utskrivet.
        case skip(String)
        /// Stannar och visar en instruktion mitt på skärmen. Sviten går inte
        /// vidare förrän produktägaren uttryckligen bekräftar att han läst
        /// den, eller hoppar över momentet.
        ///
        /// Direktiv 03F: bakgrundsmomentet bestod av en loggrad som gled förbi
        /// obemärkt, varpå verifieringen föll och redovisades som ett
        /// funktionsfel. Ett moment som kräver en människa måste stanna och
        /// vänta på henne.
        case prompt(title: String, body: String)
    }

    var id: String
    var group: String
    var title: String
    var expected: String
    var kind: Kind = .expect
    var dependsOn: [String] = []
    var timeout: Double = 10
    var retries: Int = 0

    /// Avgör vid körning om momentet ska hoppas över, och med vilket skäl.
    /// Behövs för det som bara går att veta då: att HLS-källan är en
    /// direktström och därför saknar duration och seek, att volymen aldrig
    /// ändrades och inte behöver återställas, att fjärranslutningen inte var
    /// ansluten när sviten startade.
    /// Stängningarna är uttryckligen @MainActor: de läser och skriver
    /// CastService, som är huvudtrådsbunden, och motorn kör på huvudtråden.
    /// Att skriva ut isoleringen i stället för att förlita sig på att den
    /// ärvs gör filen oberoende av vilket Swift-språkläge projektet står i.
    var skipWhen: (@MainActor () -> String?)?

    /// Avgör vid körning om momentet ska falla omedelbart, med skälet. En
    /// avbruten eller fallen begäran är inte "ännu inte klar": den blev
    /// aldrig av, och att sitta kvar till tidsgränsen döljer bara varför.
    var failWhen: (@MainActor () -> String?)?

    /// Körs när momentet börjar, och om igen vid ett återförsök. Här skickas
    /// kommandon och sparas utgångsvärden.
    var start: (@MainActor () -> Void)?
    /// Sant när momentet är godkänt. Läses vid varje tick.
    var satisfied: @MainActor () -> Bool = { true }
    /// Det observerade värdet, för rapporten.
    var observe: @MainActor () -> String = { "-" }
    /// Felkod och begäran-id när momentet har med ett sådant att göra.
    var evidence: @MainActor () -> (code: Int?, requestID: Int?) = { (nil, nil) }
    /// Anropas av hjärtslaget för att be mottagaren om färsk status. Ingen
    /// verifiering sker här.
    var poll: (@MainActor () -> Void)?

    /// Hur ofta `poll` får anropas. Standard är sällan: en förfrågan per
    /// sekund avbröt föregående i den fysiska körningen. Moment som väntar
    /// på en position sätter ned den; moment som väntar på en människa har
    /// ingen `poll` alls.
    var pollInterval: Double = 3

    /// Vad en överskriden tidsgräns ska redovisas som. Standard är FAIL.
    /// Ett moment som bygger på att produktägaren gör något får inte
    /// redovisas som ett funktionsfel när han inte gjorde det — då är det
    /// MANUAL eller SKIPPED. Stängningen avgör vid körning, eftersom
    /// skillnaden beror på om momentet faktiskt utfördes.
    var timeoutStatus: (@MainActor () -> CastCheckStatus)?

    /// Vad en bekräftad instruktion ska redovisas som. För bakgrundstestet
    /// är bekräftelsen bara "jag har läst", och verifieringen ligger i
    /// momenten efter — då är PASS rätt. För ett guidat moment ÄR
    /// bekräftelsen beviset, och då är det produktägarens iakttagelse och
    /// inte något maskinen har mätt: MANUAL_VERIFICATION_REQUIRED.
    var acknowledgedStatus: CastCheckStatus = .pass
}

/// En svit: momenten i ordning plus de moment som alltid körs sist.
///
/// Återställningen ligger separat eftersom den måste köras även när sviten
/// avbryts eller faller. Den har inga beroenden, av samma skäl.
struct CastTestPlan {
    var name: String
    var checks: [CastCheck]
    var teardown: [CastCheck]

    var allIDs: [String] { (checks + teardown).map(\.id) }
}

/// Kör en svit. Äger resultaten, klockan och avbrytningen.
@MainActor
final class CastTestRunner: ObservableObject {
    enum State: String, Codable, Equatable {
        /// Inte startad.
        case idle
        /// Kör sviten.
        case running
        /// Kör återställningen efter fel eller avbrytning.
        case cleaningUp
        /// Klar.
        case finished
        /// Avbruten av användaren. Återställningen är körd.
        case cancelled
    }

    typealias Schedule = (Double, @escaping () -> Void) -> Void

    /// Hur ofta klockan slår. Bara för förfluten tid och tidsgränser:
    /// verifieringarna drivs av tjänstens tillståndsändringar.
    static let heartbeat: Double = 0.5
    /// Högst en statusförfrågan per sekund under ett moment som pollar.
    static let pollInterval: Double = 1

    @Published private(set) var state: State = .idle
    @Published private(set) var results: [CastCheckResult] = []
    @Published private(set) var currentID: String?
    @Published private(set) var currentTitle: String = ""
    @Published private(set) var message: String = "Inte startad."
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var runID: String = ""
    @Published private(set) var startedAt: Date?
    @Published private(set) var finishedAt: Date?

    /// Instruktionen som väntar på produktägaren. Vyn visar den mitt på
    /// skärmen och sviten står still till dess han svarat.
    @Published private(set) var pendingPrompt: Prompt?

    struct Prompt: Equatable {
        var id: String
        var title: String
        var body: String
    }

    let plan: CastTestPlan
    private let now: () -> Date
    private let schedule: Schedule

    private var queue: [CastCheck] = []
    private var teardownQueue: [CastCheck] = []
    private var current: CastCheck?
    private var checkStartedAt: Date?
    private var holdSince: Date?
    private var lastPoll: Date?
    private var attempt = 1
    private var heartbeatArmed = false
    private var cancelled = false
    private var ticking = false
    private var tickAgain = false
    /// Produktägarens svar på instruktionen: sant bekräftat, falskt hoppat
    /// över, nil ännu inget svar.
    private var promptAnswer: Bool?

    /// Anropas när något i motorn ändrats, så att vyn ritas om. Motorns
    /// hjärtslag går inte genom tjänsten, så den som visar resultatet kan
    /// inte lyssna på tjänsten ensam.
    var onChange: (@MainActor () -> Void)?

    init(plan: CastTestPlan,
         now: @escaping () -> Date = Date.init,
         schedule: Schedule? = nil) {
        self.plan = plan
        self.now = now
        self.schedule = schedule ?? { delay, work in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    // MARK: - Räkneverk

    var total: Int { plan.checks.count + plan.teardown.count }
    var done: Int { results.count }
    var passed: Int { count(.pass) }
    var failed: Int { count(.fail) }
    var blocked: Int { count(.blocked) }
    var skipped: Int { count(.skipped) }
    var manual: Int { count(.manual) }

    private func count(_ status: CastCheckStatus) -> Int {
        results.filter { $0.status == status }.count
    }

    /// Första momentet som föll. Det är det som brukar förklara resten.
    var firstFailure: CastCheckResult? {
        results.first { $0.status == .fail }
    }

    var isRunning: Bool { state == .running || state == .cleaningUp }

    /// Moment som produktägaren måste läsa av själv.
    var manualPoints: [CastCheckResult] {
        results.filter { $0.status == .manual }
    }

    func result(for id: String) -> CastCheckResult? {
        results.first { $0.id == id }
    }

    // MARK: - Körning

    func run() {
        guard !isRunning else { return }
        runID = Self.newRunID(now())
        results = []
        queue = plan.checks
        teardownQueue = plan.teardown
        current = nil
        attempt = 1
        cancelled = false
        pendingPrompt = nil
        promptAnswer = nil
        startedAt = now()
        finishedAt = nil
        elapsed = 0
        state = .running
        message = "Startar \(plan.name)."
        armHeartbeat()
        advance()
    }

    /// Produktägaren har läst instruktionen och är klar att fortsätta.
    func acknowledgePrompt() {
        guard pendingPrompt != nil else { return }
        promptAnswer = true
        tick()
    }

    /// Produktägaren vill hoppa över momentet och prova senare. Utfallet blir
    /// SKIPPED, aldrig ett fel.
    func skipPrompt() {
        guard pendingPrompt != nil else { return }
        promptAnswer = false
        tick()
    }

    /// Avbryter. Resterande moment hoppas över och återställningen körs ändå:
    /// volymen och sessionen får inte lämnas i ett ändrat läge.
    func cancel() {
        guard state == .running else { return }
        cancelled = true
        pendingPrompt = nil
        promptAnswer = nil
        message = "Avbryter. Återställer."
        if let current {
            record(current, status: .skipped, note: "Avbruten av användaren.")
        }
        current = nil
        for check in queue {
            record(check, status: .skipped, note: "Avbruten av användaren.")
        }
        queue = []
        state = .cleaningUp
        advance()
    }

    /// Anropas när tjänstens tillstånd ändras, och av hjärtslaget.
    ///
    /// Återinträde är regel och inte undantag: ett moment som skickar ett
    /// kommando får tjänsten att logga, loggen väcker observatören och
    /// observatören tickar igen — mitt i det tick som skickade kommandot.
    /// Vakten gör om varvet i stället för att gå ned i ett nytt anrop.
    func tick() {
        if ticking {
            tickAgain = true
            return
        }
        ticking = true
        repeat {
            tickAgain = false
            step()
        } while tickAgain && isRunning
        ticking = false
        onChange?()
    }

    private func step() {
        guard isRunning else { return }
        if let startedAt { elapsed = now().timeIntervalSince(startedAt) }
        guard let check = current, let began = checkStartedAt else { return }

        // Ett instruktionsmoment står still till dess produktägaren svarat.
        // Ingen pollning, ingen verifiering, inget som gissar.
        if case let .prompt(title, _) = check.kind {
            if promptAnswer == true {
                pendingPrompt = nil
                complete(check, status: check.acknowledgedStatus,
                         note: check.acknowledgedStatus == .pass
                            ? "Instruktionen bekräftad."
                            : "Bekräftat av produktägaren. Iakttagelse, inte maskinmätt.")
                return
            }
            if promptAnswer == false {
                pendingPrompt = nil
                complete(check, status: .skipped, note: "Hoppades över av användaren.")
                return
            }
            guard now().timeIntervalSince(began) >= check.timeout else { return }
            pendingPrompt = nil
            complete(check, status: check.timeoutStatus?() ?? .manual,
                     note: "\(title): instruktionen bekräftades inte inom "
                        + "\(Int(check.timeout)) s.")
            return
        }

        // Ett känt misslyckande rapporteras direkt, inte efter tidsgränsen.
        if let reason = check.failWhen?() {
            complete(check, status: .fail, note: reason)
            return
        }

        if check.satisfied() {
            switch check.kind {
            case let .hold(duration):
                let since = holdSince ?? began
                if holdSince == nil { holdSince = since }
                if now().timeIntervalSince(since) >= duration {
                    complete(check, status: .pass)
                }
            default:
                complete(check, status: .pass)
            }
            return
        }

        // Villkoret brast under ett hold: det är ett fel, inte en väntan.
        if case .hold = check.kind, holdSince != nil {
            complete(check, status: .fail, note: "Tillståndet höll inte hela tiden.")
            return
        }

        if let poll = check.poll {
            let last = lastPoll ?? .distantPast
            if now().timeIntervalSince(last) >= check.pollInterval {
                lastPoll = now()
                poll()
            }
        }

        guard now().timeIntervalSince(began) >= check.timeout else { return }
        if attempt <= check.retries {
            attempt += 1
            message = "\(check.title): försök \(attempt) av \(check.retries + 1)."
            beginCurrent()
            // Omvärdera direkt. Ett återförsök vars villkor redan är uppfyllt
            // ska inte behöva vänta på nästa hjärtslag.
            tickAgain = true
            return
        }
        // Standard är FAIL, men ett moment som bygger på att produktägaren
        // gör något får avgöra själv: uteblivet manuellt moment är inte ett
        // konstaterat funktionsfel.
        complete(check, status: check.timeoutStatus?() ?? .fail,
                 note: "Tidsgränsen \(Int(check.timeout)) s gick ut.")
    }

    // MARK: - Internt

    private func complete(_ check: CastCheck, status: CastCheckStatus, note: String? = nil) {
        record(check, status: status, note: note)
        current = nil
        advance()
    }

    private func advance() {
        // Ett fel i sviten ska inte hoppa över återställningen.
        if state == .running, queue.isEmpty {
            state = .cleaningUp
        }
        let next: CastCheck
        if state == .cleaningUp {
            guard !teardownQueue.isEmpty else {
                conclude()
                return
            }
            next = teardownQueue.removeFirst()
        } else {
            guard !queue.isEmpty else {
                conclude()
                return
            }
            next = queue.removeFirst()
        }

        // Beroenden. Ett blockerat eller fallet beroende får aldrig ge ett
        // falskt godkänt: momentet körs inte alls.
        if let blocker = blockingDependency(of: next) {
            let status: CastCheckStatus = blocker.status.isSoftStop ? .skipped : .blocked
            record(next, status: status,
                   note: "Beroendet \(blocker.id) \(blocker.status.label).")
            advance()
            return
        }

        // Villkorad överhoppning, avgjord först nu när tillståndet är känt.
        if let reason = next.skipWhen?() {
            record(next, status: .skipped, note: reason)
            advance()
            return
        }

        switch next.kind {
        case let .skip(reason):
            record(next, status: .skipped, note: reason)
            advance()
        case let .manual(instruction):
            // Startas ändå: ett guidat moment kan behöva skicka något först.
            next.start?()
            record(next, status: .manual, note: instruction)
            advance()
        case let .prompt(title, body):
            current = next
            attempt = 1
            currentID = next.id
            currentTitle = next.title
            message = "\(next.id) \(next.title)"
            promptAnswer = nil
            pendingPrompt = Prompt(id: next.id, title: title, body: body)
            beginCurrent()
            tick()
        case .act, .expect, .hold:
            current = next
            attempt = 1
            currentID = next.id
            currentTitle = next.title
            message = "\(next.id) \(next.title)"
            beginCurrent()
            // Ett act-moment och ett villkor som redan är uppfyllt ska inte
            // behöva vänta på nästa hjärtslag.
            tick()
        }
    }

    private func beginCurrent() {
        checkStartedAt = now()
        holdSince = nil
        lastPoll = nil
        current?.start?()
    }

    private func blockingDependency(of check: CastCheck) -> CastCheckResult? {
        for id in check.dependsOn {
            guard let found = result(for: id) else { continue }
            if !found.status.unlocksDependents { return found }
        }
        return nil
    }

    private func record(_ check: CastCheck, status: CastCheckStatus, note: String? = nil) {
        let evidence = check.evidence()
        // Avrundad till millisekunder. Rapportens JSON måste gå att läsa
        // tillbaka exakt oförändrad, och ett avkortat decimaltal är
        // dessutom lättare att läsa.
        let raw = checkStartedAt.map { now().timeIntervalSince($0) } ?? 0
        let seconds = (raw * 1000).rounded() / 1000
        results.append(CastCheckResult(id: check.id,
                                       group: check.group,
                                       title: check.title,
                                       status: status,
                                       expected: check.expected,
                                       observed: check.observe(),
                                       note: note,
                                       errorCode: evidence.code,
                                       requestID: evidence.requestID,
                                       attempts: attempt,
                                       seconds: status == .pass || status == .fail ? seconds : 0))
    }

    private func conclude() {
        state = cancelled ? .cancelled : .finished
        pendingPrompt = nil
        promptAnswer = nil
        finishedAt = now()
        if let startedAt { elapsed = now().timeIntervalSince(startedAt) }
        currentID = nil
        currentTitle = ""
        message = summary
    }

    var summary: String {
        switch state {
        case .idle: return "Inte startad."
        case .running, .cleaningUp: return message
        case .cancelled:
            return "Avbruten. \(passed) godkända, \(failed) misslyckade, "
                + "\(blocked) blockerade, \(skipped) hoppade."
        case .finished:
            if failed == 0 && blocked == 0 {
                return "Alla körda moment godkända: \(passed) av \(total). "
                    + "\(manual) kräver din avläsning, \(skipped) hoppades."
            }
            return "\(passed) godkända, \(failed) misslyckade, \(blocked) blockerade, "
                + "\(skipped) hoppade, \(manual) kräver din avläsning."
        }
    }

    private func armHeartbeat() {
        guard !heartbeatArmed else { return }
        heartbeatArmed = true
        beat()
    }

    private func beat() {
        schedule(Self.heartbeat) { [weak self] in
            guard let self else { return }
            guard self.isRunning else {
                self.heartbeatArmed = false
                return
            }
            self.tick()
            self.beat()
        }
    }

    /// Ett id som går att hänvisa till i en rapport och som sorterar i
    /// tidsordning.
    static func newRunID(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "sv_SE")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "CAST-\(formatter.string(from: date))"
    }
}

private extension CastCheckStatus {
    /// Ett beroende som hoppats över eller kräver avläsning stoppar inte
    /// sviten på samma sätt som ett fel: då hoppas momentet över i stället
    /// för att redovisas som blockerat.
    var isSoftStop: Bool { self == .skipped || self == .manual }
}
#endif
