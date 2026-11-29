#if CAST_TESTVIEW
import Foundation
import Combine

/// Håller ihop testmotorn, sviten, nätverksmätningen och rapporten.
///
/// Ägs av appdelegaten och inte av vyn. Det är med avsikt: bakgrundsmomentet
/// kräver att körningen lever när produktägaren trycker hem, och att stänga
/// testvyn får inte avbryta en pågående svit.
@MainActor
final class CastTestController: ObservableObject {
    let service: CastService
    let context = CastSuiteContext()

    @Published private(set) var runner: CastTestRunner?
    /// Räknas upp vid varje tillståndsändring i motorn, så att vyn ritas om.
    @Published private(set) var revision = 0

    /// Sätts av appen när den vet om fjärranslutningen. Testmotorn kan bara
    /// läsa den: protokollet har ingenting att anropa.
    var remote: CastRemoteSnapshot?

    private lazy var probe: CastPathProbe = CastPathProbe { [weak self] in
        self?.pulse()
    }
    private var observerID: UUID?
    private let sources: [CastMediaSource]
    private let build: CastBuildInfo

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
    }

    // MARK: - Körning

    var isRunning: Bool { runner?.isRunning ?? false }

    /// Vilket läge som kördes senast.
    @Published private(set) var mode: CastTestMode = .full

    /// Instruktionen som väntar på produktägaren, om någon.
    var pendingPrompt: CastTestRunner.Prompt? { runner?.pendingPrompt }

    func run(_ mode: CastTestMode = .full) {
        guard !isRunning else { return }
        self.mode = mode
        context.reset()
        probe.start()

        let box = RunnerBox()
        let remote = self.remote ?? CastNoRemote()
        let input = CastTestPlan.Inputs(service: service,
                                        suite: context,
                                        network: probe,
                                        remote: remote,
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
                                           remote: remote)
            let markdown = CastTestReport.markdown(data)
            guard !markdown.isEmpty, CastTestReport.jsonRoundTrips(data) else {
                return (false, "rapporten gick inte att bygga")
            }
            return (true, "Markdown \(markdown.count) tecken · JSON kodar och avkodar")
        })

        let runner = CastTestRunner(plan: CastTestPlan.plan(mode, input))
        runner.onChange = { [weak self] in
            self?.revision += 1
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

    /// Motorn tickar och vyn ritas om. Motorn har en egen vakt mot
    /// återinträde, så det är ofarligt att det här anropas mitt i ett tick.
    private func pulse() {
        runner?.tick()
        revision += 1
    }

    // MARK: - Livscykel

    /// Appen gick i bakgrunden. Bakgrundsmomentet behöver veta att det
    /// faktiskt hände: motorn kan inte lägga appen i bakgrunden själv.
    func applicationDidEnterBackground() {
        guard isRunning else { return }
        context.backgroundVisited = true
        // Positionen fångas här och inte när instruktionen visades.
        // Produktägaren läser instruktionen, bestämmer sig och trycker hem —
        // och under den tiden rullar filmen vidare. Jämförelsen ska göras
        // mot läget i det ögonblick han faktiskt lämnade appen.
        if context.backgroundPosition <= 0 {
            context.backgroundPosition = service.playback.position
        }
    }

    func applicationWillEnterForeground() {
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

    // MARK: - Rapport

    var reportData: CastTestReportData? {
        guard let runner else { return nil }
        return CastTestReport.data(runner: runner,
                                   service: service,
                                   build: build,
                                   network: probe,
                                   remote: remote ?? CastNoRemote())
    }

    /// Den delbara texten: Markdown med JSON i slutet, så att en enda delning
    /// räcker.
    var shareText: String {
        guard let data = reportData else { return "Ingen testkörning ännu." }
        return CastTestReport.combined(data)
    }

    var jsonText: String {
        guard let data = reportData else { return "{}" }
        return CastTestReport.json(data) ?? "{}"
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
