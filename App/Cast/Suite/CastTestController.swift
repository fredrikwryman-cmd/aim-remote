#if CAST_TESTVIEW
import Combine
import Foundation
import UIKit

/// En sparad körning, med de filer den gav.
struct CastRunArtifacts: Identifiable, Equatable {
    var id: String
    var mode: String
    var finishedAt: Date
    var summary: String
    var failed: Int
    var markdown: URL
    var json: URL

    var label: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "sv_SE")
        formatter.dateFormat = "HH:mm:ss"
        return "\(formatter.string(from: finishedAt)) · \(mode)"
    }
}

/// Håller ihop testmotorn, sviten, nätverksmätningen, bakgrundscoachen och
/// rapportfilerna.
///
/// Ägs av appdelegaten och inte av vyn. Det är med avsikt: bakgrundsmomentet
/// kräver att körningen lever när produktägaren trycker hem, och att stänga
/// testvyn får inte avbryta en pågående svit.
@MainActor
final class CastTestController: ObservableObject {
    let service: CastService
    let context = CastSuiteContext()

    @Published private(set) var runner: CastTestRunner?
    /// Räknas upp vid varje tillståndsändring, så att vyn ritas om.
    @Published private(set) var revision = 0
    /// Vilket läge som kördes senast.
    @Published private(set) var mode: CastTestMode = .full
    /// Körningar som gett filer, nyast först. Den första är förvald i vyn.
    @Published private(set) var history: [CastRunArtifacts] = []

    /// Sätts av appen när den vet om fjärranslutningen. Testmotorn kan bara
    /// läsa den: protokollet har ingenting att anropa.
    var remote: CastRemoteSnapshot?

    private(set) lazy var coach = CastBackgroundCoach(onChange: { [weak self] in
        self?.pulse()
    })

    private lazy var probe: CastPathProbe = CastPathProbe { [weak self] in
        self?.pulse()
    }
    private var observerID: UUID?
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var exported = false
    private let sources: [CastMediaSource]
    let build: CastBuildInfo

    /// Behövs för att moment 48 ska kunna verifiera rapporten som byggs ur
    /// den motor som ännu inte finns när sviten byggs.
    private final class RunnerBox {
        weak var runner: CastTestRunner?
    }

    init(service: CastService,
         sources: [CastMediaSource],
         build: CastBuildInfo = .current()) {
        self.service = service
        self.sources = sources
        self.build = build
        observeLifecycle()
    }

    // MARK: - Livscykeln

    /// Appens bakgrundsövergångar, lästa från notiscentralen.
    ///
    /// Direktiv 03G: det här är grundorsaken till att bakgrundsmomentet föll.
    /// Appen har ett `UIApplicationSceneManifest`, och i en scenbaserad app
    /// anropas inte appdelegatens `applicationDidEnterBackground(_:)` —
    /// scenens motsvarigheter används i stället. Delegaten fick alltså aldrig
    /// veta något, och sviten såg det som att appen aldrig lämnades.
    ///
    /// `UIApplication.didEnterBackgroundNotification` postas oavsett om appen
    /// använder scener, så den vägen är den som håller. Appdelegatens anrop
    /// står kvar som en andra väg och är ofarligt: coachen och sviten tar
    /// bara emot den första övergången.
    private func observeLifecycle() {
        let center = NotificationCenter.default
        // Notiserna levereras på huvudkön. `Task { @MainActor in }` är det
        // som behövs för att säga det till kompilatorn utan
        // `MainActor.assumeIsolated`, som finns först i iOS 17 medan appen
        // går ned till 16.4.
        lifecycleObservers.append(
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                               object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.applicationDidEnterBackground() }
            })
        lifecycleObservers.append(
            center.addObserver(forName: UIApplication.willEnterForegroundNotification,
                               object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.applicationWillEnterForeground() }
            })
    }

    // Ingen deinit: styrenheten lever hela appens livstid, och blocken
    // fångar `self` svagt, så ingenting hänger kvar om den ändå försvinner.
    // En deinit är dessutom inte isolerad till huvudtråden och får därför
    // inte läsa klassens egna fält.

    // MARK: - Körning

    var isRunning: Bool { runner?.isRunning ?? false }

    /// Instruktionen som väntar på produktägaren, om någon.
    var pendingPrompt: CastTestRunner.Prompt? { runner?.pendingPrompt }

    func run(_ mode: CastTestMode = .full) {
        guard !isRunning else { return }
        self.mode = mode
        context.reset()
        coach.reset()
        exported = false
        probe.start()
        // Behörigheten frågas när ett läge som faktiskt behöver den startas,
        // inte vid appstart. Nekas den fungerar momentet ändå.
        if mode == .full || mode == .background {
            coach.requestAuthorization()
        }

        let box = RunnerBox()
        let remote = self.remote ?? CastNoRemote()
        let input = CastTestPlan.Inputs(service: service,
                                        suite: context,
                                        network: probe,
                                        remote: remote,
                                        coach: coach,
                                        sources: sources,
                                        build: build,
                                        validateReport: { [weak self] in
            guard let self, let runner = box.runner else {
                return (false, "ingen körning att rapportera")
            }
            let data = CastTestReport.data(runner: runner,
                                           service: self.service,
                                           build: self.build,
                                           network: self.probe,
                                           remote: remote,
                                           coach: self.coach)
            let markdown = CastTestReport.markdown(data)
            guard !markdown.isEmpty, CastTestReport.jsonRoundTrips(data) else {
                return (false, "rapporten gick inte att bygga")
            }
            return (true, "Markdown \(markdown.count) tecken · JSON kodar och avkodar")
        })

        let runner = CastTestRunner(plan: CastTestPlan.plan(mode, input))
        runner.onChange = { [weak self] in
            self?.runnerChanged()
        }
        box.runner = runner
        self.runner = runner

        // Verifieringarna drivs av tjänstens tillståndsändringar, inte av
        // väntetider.
        if let observerID { service.removeObserver(observerID) }
        observerID = service.addObserver { [weak self] in
            self?.pulse()
        }
        runner.run()
        pulse()
    }

    func cancel() {
        runner?.cancel()
        pulse()
    }

    /// Motorn ändrade något. När körningen just blev klar: slutsignal och
    /// skriv filerna en gång.
    private func runnerChanged() {
        revision += 1
        guard let runner, !runner.isRunning, runner.state != .idle, !exported else { return }
        exported = true
        coach.signalFinish(failed: runner.failed > 0)
        writeArtifacts(for: runner)
    }

    /// Motorn tickar och vyn ritas om. Motorn har en egen vakt mot
    /// återinträde, så det är ofarligt att det här anropas mitt i ett tick.
    private func pulse() {
        runner?.tick()
        revision += 1
    }

    // MARK: - Livscykelhändelser

    func applicationDidEnterBackground() {
        coach.didEnterBackground()
        service.applicationDidEnterBackground()
        guard isRunning else { return }
        context.backgroundVisited = true
        // Positionen fångas här och inte när instruktionen visades.
        // Produktägaren läser instruktionen, bestämmer sig och trycker hem —
        // och under den tiden rullar filmen vidare.
        if context.backgroundPosition <= 0 {
            context.backgroundPosition = service.playback.position
        }
        pulse()
    }

    func applicationWillEnterForeground() {
        coach.willEnterForeground()
        service.applicationWillEnterForeground()
        guard isRunning else { return }
        service.refreshStatus()
        pulse()
    }

    /// Produktägaren har läst instruktionen.
    func acknowledgePrompt() {
        runner?.acknowledgePrompt()
        pulse()
    }

    /// Produktägaren hoppar över momentet.
    func skipPrompt() {
        runner?.skipPrompt()
        pulse()
    }

    /// Produktägaren väljer mottagare när flera hittats och ingen är sparad.
    func chooseReceiver(_ device: CastDevice) {
        context.rememberReceiver(device)
        pulse()
    }

    /// Sant när sviten stannade för att den inte vågade välja mottagare.
    var needsReceiverChoice: Bool {
        guard let runner else { return false }
        guard let result = runner.result(for: "06") else { return false }
        return result.status == .fail
    }

    // MARK: - Rapport

    var reportData: CastTestReportData? {
        guard let runner else { return nil }
        return CastTestReport.data(runner: runner,
                                   service: service,
                                   build: build,
                                   network: probe,
                                   remote: remote ?? CastNoRemote(),
                                   coach: coach)
    }

    /// Texten, för den som bara vill klistra in den någonstans.
    var shareText: String {
        guard let data = reportData else { return "Ingen testkörning ännu." }
        return CastTestReport.combined(data)
    }

    /// Den senaste körningens filer, förvalda i vyn.
    var latest: CastRunArtifacts? { history.first }

    /// Skriver riktiga filer, så att delningsarket och Spara i Filer får
    /// något att arbeta med. Namnet bär buildnummer och körnings-ID, så två
    /// körningar aldrig skriver över varandra.
    private func writeArtifacts(for runner: CastTestRunner) {
        guard let data = reportData else { return }
        let stem = Self.artifactStem(build: build.build, runID: runner.runID)
        let folder = Self.folder()
        let markdown = folder.appendingPathComponent("\(stem).md")
        let json = folder.appendingPathComponent("\(stem).json")
        do {
            try FileManager.default.createDirectory(at: folder,
                                                    withIntermediateDirectories: true)
            try CastTestReport.markdown(data).write(to: markdown, atomically: true, encoding: .utf8)
            try (CastTestReport.json(data) ?? "{}").write(to: json, atomically: true, encoding: .utf8)
        } catch {
            service.note("Rapportfilerna gick inte att skriva: \(error.localizedDescription)")
            return
        }
        history.insert(CastRunArtifacts(id: runner.runID,
                                        mode: mode.title,
                                        finishedAt: runner.finishedAt ?? Date(),
                                        summary: runner.summary,
                                        failed: runner.failed,
                                        markdown: markdown,
                                        json: json),
                       at: 0)
        if history.count > 8 { history.removeLast(history.count - 8) }
        revision += 1
    }

    /// Filnamnets stam. Bär buildnummer och körnings-ID, så två körningar
    /// aldrig skriver över varandra och en fil går att knyta till en bestämd
    /// app och en bestämd körning.
    static func artifactStem(build: String, runID: String) -> String {
        "TechRabbitRemoteV2-b\(build)-\(runID)"
    }

    private static func folder() -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("CastTestrapporter", isDirectory: true)
    }
}

/// När appen inte kopplat in fjärranslutningen. Säger uttryckligen att den
/// inte är läst, i stället för att låta som att den är frånkopplad.
@MainActor
final class CastNoRemote: CastRemoteSnapshot {
    var isReady: Bool { false }
    var statusText: String { "fjärranslutningen är inte kopplad till testmotorn" }
    var tvName: String { "-" }
}
#endif
