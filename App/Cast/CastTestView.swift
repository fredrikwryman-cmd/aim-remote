#if CAST_TESTVIEW
import SwiftUI
import UIKit

/// Teknisk testvy för Google Cast. Opolerad med avsikt: den finns för att
/// mäta om SDK:t fungerar, inte för att visas för någon kund. Den kompileras
/// bara in när CAST_TESTVIEW är satt, alltså i målet AiMRemoteV2 och ingen
/// annanstans. Det stabila målet kompilerar inte ens den här mappen, så
/// butiksbygget kan inte innehålla vyn.
///
/// Ingen permanent produktdesign finns här: layouten är en lista med
/// monospace-text, och den ska bytas ut när Cast en gång blir en riktig
/// funktion.
///
/// Sedan direktiv 03E är den automatiska testkörningen det första man ser.
/// De manuella knapparna finns kvar bakom "Avancerat", eftersom de behövs när
/// något ska provas för hand.
///
/// Inget innehållsskydd kringgås här: vyn spelar två öppna testadresser och
/// kan inte mata in några andra.
struct CastTestView: View {
    @ObservedObject var service: CastService
    @ObservedObject var tests: CastTestController
    /// Etapp 09: den lokala spelaren.
    @ObservedObject var player: LocalPlayer
    /// Etapp 12 och 13: vad som spelas var, och överlämningen.
    @ObservedObject var handoff: CastHandoff
    /// Etapp 11: webbläsaren med flikar.
    @ObservedObject var browser: WebBrowser
    var close: () -> Void

    @State private var seekTarget: Double = 0
    @State private var volume: Double = 0.5
    @State private var copied = false
    @State private var showAdvanced = false
    @State private var showDiagnostics = false
    @State private var showPlayer = false
    @State private var showBrowser = false

    /// Markör som CI letar efter i den byggda binären. Den finns bara i den
    /// här filen, som bara kompileras när CAST_TESTVIEW är satt, så ett
    /// Release-bygge utan flaggan kan bevisas sakna testvyn.
    static let marker = "CAST-TESTVIEW-INBYGGD"

    /// Öppna testkällor. Källa, licens och de uppmätta HTTP-svaren står i
    /// rapporten för direktiv 03D.
    ///
    /// MP4:en är uppmätt H.264 High profile level 3.1, 1280x720, AAC, alltså
    /// `avc1.64001f` — inom vad Default Media Receiver stöder. Dess `moov`
    /// ligger sist i filen, så mottagaren måste använda byte-range, vilket
    /// servern svarar att den stöder (206 Partial Content).
    ///
    /// HLS-källan har fragmenterade MP4-segment. Google dokumenterar inte vad
    /// mottagaren gör när segmentformatet lämnas odefinierat, så det anges
    /// uttryckligen. Adaptiva strömmar kräver CORS enligt Googles
    /// dokumentation, och källan svarar med `Access-Control-Allow-Origin: *`.
    static let sources: [CastMediaSource] = [
        CastMediaSource(
            id: "mp4",
            title: "Sintel trailer (MP4)",
            url: URL(string: "https://download.blender.org/durian/trailer/sintel_trailer-720p.mp4")!,
            contentType: "video/mp4",
            isLive: false
        ),
        CastMediaSource(
            id: "hls",
            title: "Apple BipBop (HLS, fMP4)",
            url: URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8")!,
            contentType: "application/x-mpegURL",
            isLive: false,
            hlsSegment: .fragmentedMP4
        )
    ]

    private var canLoad: Bool { service.canLoadMedia }
    private var step: CastTestStep { service.step }
    private var runner: CastTestRunner? { tests.runner }

    var body: some View {
        NavigationView {
            List {
                versionSection
                playbackSectionLocal
                runSection
                if runner?.isRunning != true {
                    modeSection
                }
                if let runner, !runner.results.isEmpty {
                    summarySection(runner)
                    resultsSection(runner)
                    exportSection
                }
                if tests.needsReceiverChoice {
                    chooserSection
                }
                advancedToggle
                if showAdvanced {
                    stepSection
                    statusSection
                    sessionSection
                    playbackSection
                    deviceSection
                    mediaSection
                    transportSection
                }
                if showAdvanced || showDiagnostics {
                    logSection
                }
            }
            .listStyle(.plain)
            .navigationTitle("Cast-test")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Stäng", action: close)
                }
            }
        }
        .font(.system(.footnote, design: .monospaced))
        // Vyn ligger överst i appens ZStack, så den behöver en egen täckande
        // bakgrund.
        .background(Color(uiColor: .systemBackground))
        .sheet(isPresented: $showBrowser) {
            BrowserScreen(browser: browser,
                          play: { media in
                              player.play(media)
                              showBrowser = false
                              showPlayer = true
                          },
                          close: { showBrowser = false })
        }
        .sheet(isPresented: $showPlayer) {
            PlayerScreen(player: player,
                         handOff: { handoff.handOffToReceiver() },
                         handOffObstacle: handoff.obstacleToReceiver,
                         close: { showPlayer = false })
        }
        // Instruktionen ligger mitt på skärmen och går inte att missa.
        // Sviten står still till dess produktägaren svarat.
        .overlay {
            if let prompt = tests.pendingPrompt {
                promptOverlay(prompt)
            }
        }
    }

    // MARK: - Instruktion mitt på skärmen

    private func promptOverlay(_ prompt: CastTestRunner.Prompt) -> some View {
        ZStack {
            Color.black.opacity(0.75)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                Text("Moment \(prompt.id)")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(prompt.title)
                    .font(.system(size: 19, weight: .black, design: .monospaced))
                Text(prompt.body)
                    .font(.system(.footnote, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    tests.acknowledgePrompt()
                } label: {
                    Text("Jag har läst")
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                Button("Hoppa över det här momentet") {
                    tests.skipPrompt()
                }
                .frame(maxWidth: .infinity)
            }
            .padding(20)
            .background(Color(uiColor: .secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 16))
            .padding(20)
        }
    }

    // MARK: - Riktade testlägen

    /// Samma testmotor och samma verifieringar som den fullständiga
    /// körningen, bara färre moment. Så kan en enskild rättelse provas utan
    /// att hela sviten körs.
    private var modeSection: some View {
        Section("Riktade tester") {
            ForEach(CastTestMode.allCases.filter { $0 != .full }) { mode in
                Button {
                    copied = false
                    tests.run(mode)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mode.title).bold()
                        Text(mode.detail).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - Etapp 09, 12 och 13: lokal spelare och överlämning

    /// Spelar i appen, säger vad som spelas var, och lämnar över till TV:n.
    ///
    /// Ligger i den tekniska vyn och inte i fjärrskärmen: fjärrens design är
    /// ett låst beslut, och var de här funktionerna ska bo i produkten är
    /// designarbete som inte har någon spec än.
    private var playbackSectionLocal: some View {
        Section("Uppspelning och överlämning") {
            row("spelar", handoff.summary)
            row("telefonen", handoff.onPhone.state.label)
            row("TV:n", handoff.onReceiver.state.label)
            row("senaste överlämning", handoff.outcome.label)

            Button("Öppna webbläsaren") { showBrowser = true }

            ForEach(Self.sources) { source in
                Button("Spela \(source.title) i appen") {
                    player.play(PlayerMedia(id: source.id,
                                            title: source.title,
                                            url: source.url,
                                            contentType: source.contentType,
                                            isLive: source.isLive))
                    showPlayer = true
                }
            }

            if player.media != nil {
                Button("Öppna spelaren") { showPlayer = true }
                Button("Fortsätt på TV:n") { handoff.handOffToReceiver() }
                    .disabled(!handoff.canHandOffToReceiver)
                if let obstacle = handoff.obstacleToReceiver {
                    Text(obstacle).foregroundStyle(.secondary)
                }
            }

            Button("Ta tillbaka till telefonen") { handoff.handOffToPhone() }
                .disabled(!handoff.canHandOffToPhone)
            if let obstacle = handoff.obstacleToPhone {
                Text(obstacle).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Version

    /// Alltid först, alltid synlig. Utan den går en testrapport inte att
    /// knyta till en bestämd app, och en gammal installation ser ut som en
    /// ny.
    private var versionSection: some View {
        Section("Den här appen") {
            row("version", tests.build.versionLine)
            row("commit", String(tests.build.commit.prefix(12)))
            row("iOS", tests.build.iosVersion)
            row("Cast SDK", service.sdkVersion)
        }
    }

    // MARK: - Automatisk körning

    private var runSection: some View {
        Section("Automatisk testkörning") {
            if let runner, runner.isRunning {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(runner.done) av \(runner.total) moment")
                        .bold()
                    ProgressView(value: Double(runner.done), total: Double(max(runner.total, 1)))
                    Text(runner.message)
                    Text("\(runner.passed) godkända · \(runner.failed) misslyckade · "
                        + "\(runner.blocked) blockerade")
                    Text(String(format: "förfluten tid %.0f s", runner.elapsed))
                        .foregroundStyle(.secondary)
                }
                Button("Avbryt") { tests.cancel() }
                    .foregroundStyle(.red)
            } else {
                // Slutsignalen. Syns direkt, utan att behöva bläddras fram.
                if let runner, !runner.results.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(runner.failed > 0 ? "KÖRNINGEN KLAR · MED FEL" : "KÖRNINGEN KLAR")
                            .font(.system(size: 15, weight: .black, design: .monospaced))
                            .foregroundStyle(runner.failed > 0 ? .red : .green)
                        Text(runner.summary)
                    }
                    if let latest = tests.latest {
                        ShareLink(items: [latest.markdown, latest.json]) {
                            Text("EXPORTERA RAPPORT (MD + JSON)")
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                Button {
                    copied = false
                    tests.run(.full)
                } label: {
                    Text(runner == nil ? "KÖR ALLA TESTER" : "KÖR ALLA TESTER IGEN")
                        .font(.system(size: 15, weight: .black, design: .monospaced))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                Text("Ha TV:n påslagen och telefonen på samma wifi. Ett moment ber dig "
                    + "trycka hem en stund; allt annat sköter sig själv.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func summarySection(_ runner: CastTestRunner) -> some View {
        Section("Resultat · \(runner.runID)") {
            Text(runner.summary)
                .bold()
            row("läge", tests.mode.title)
            row("utfall", runner.state.rawValue)
            row("tid", String(format: "%.1f s", runner.elapsed))
            row("godkända", "\(runner.passed)")
            row("misslyckade", "\(runner.failed)")
            row("blockerade", "\(runner.blocked)")
            row("hoppade", "\(runner.skipped)")
            row("manuella", "\(runner.manual)")
            if let failure = runner.firstFailure {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Första felet: \(failure.id) \(failure.title)").bold()
                    Text("förväntat: \(failure.expected)")
                    Text("observerat: \(failure.observed)")
                    if let note = failure.note {
                        Text(note).foregroundStyle(.secondary)
                    }
                }
                .textSelection(.enabled)
            }
        }
    }

    private func resultsSection(_ runner: CastTestRunner) -> some View {
        Section("Samtliga moment") {
            ForEach(runner.results) { result in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(result.id)  \(mark(result.status))  \(result.title)")
                        .bold()
                    Text("förväntat: \(result.expected)")
                        .foregroundStyle(.secondary)
                    Text("observerat: \(result.observed)")
                    if let note = result.note {
                        Text(note).foregroundStyle(.secondary)
                    }
                    Text(String(format: "%.1f s%@", result.seconds,
                                result.attempts > 1 ? " · försök \(result.attempts)" : ""))
                        .foregroundStyle(.secondary)
                }
                .textSelection(.enabled)
            }
        }
    }

    /// Riktiga filer, inte bara text: delningsarket kan då både skicka dem
    /// och spara dem i Filer. Namnet bär buildnummer och körnings-ID, så två
    /// körningar aldrig skriver över varandra.
    private var exportSection: some View {
        Section("Rapportfiler") {
            if let latest = tests.latest {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Senaste körningen").bold()
                    Text(latest.markdown.lastPathComponent)
                    Text(latest.json.lastPathComponent)
                    Text(latest.summary).foregroundStyle(.secondary)
                }
                .textSelection(.enabled)
                ShareLink(items: [latest.markdown, latest.json]) {
                    Text("Dela eller spara i Filer")
                }
            } else {
                Text("Filerna skrivs när körningen är klar.")
                    .foregroundStyle(.secondary)
            }
            Button(copied ? "Kopierat" : "Kopiera rapporten som text") {
                UIPasteboard.general.string = tests.shareText
                copied = true
            }
            Button(showDiagnostics ? "Göm diagnostikloggen" : "Visa diagnostikloggen") {
                showDiagnostics.toggle()
            }
            if tests.history.count > 1 {
                ForEach(tests.history.dropFirst()) { run in
                    ShareLink(items: [run.markdown, run.json]) {
                        Text("Tidigare: \(run.label)")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    /// Visas bara när sviten stannade för att den inte vågade välja mottagare.
    private var chooserSection: some View {
        Section("Välj testmottagare") {
            Text("Flera mottagare hittades och ingen är sparad. Testmotorn ansluter "
                + "aldrig till en mottagare den inte fått pekat ut. Välj TV och kör igen.")
                .foregroundStyle(.secondary)
            ForEach(service.devices) { device in
                Button("Välj \(device.name)") {
                    tests.chooseReceiver(device)
                }
            }
        }
    }

    private var advancedToggle: some View {
        Section {
            Button(showAdvanced ? "Göm avancerat" : "Avancerat: manuell diagnostik") {
                showAdvanced.toggle()
            }
        }
    }

    private func mark(_ status: CastCheckStatus) -> String {
        switch status {
        case .pass: return "[PASS]"
        case .fail: return "[FAIL]"
        case .blocked: return "[BLOCKERAD]"
        case .skipped: return "[HOPPAD]"
        case .manual: return "[MANUELL]"
        }
    }

    // MARK: - Nästa steg (manuellt läge)

    /// Det sekventiella flödet för handpåläggning. Visar var ett manuellt test
    /// står och vad som ska göras härnäst.
    private var stepSection: some View {
        Section("Nästa steg (manuellt)") {
            VStack(alignment: .leading, spacing: 6) {
                Text(step.number.map { "Steg \($0) av 7 · \(step.title)" } ?? step.title)
                    .bold()
                Text(step.instruction)
                    .foregroundStyle(.secondary)
            }
            if service.needsNewSession {
                Button("Anslut igen (ny session)") { service.reconnect() }
            }
        }
    }

    // MARK: - Status

    private var statusSection: some View {
        Section("SDK och sökning") {
            row("flagga", Self.marker)
            row("kompilerad", CastFeature.testViewCompiledIn ? "ja" : "nej")
            row("SDK", service.initialized ? "initierat \(service.sdkVersion)" : "inte initierat")
            row("söker", service.connection == .discovering ? "ja" : "nej")
            row("vald mottagare", service.device.map { "\($0.name) · \($0.id)" } ?? "-")
        }
    }

    /// Sessionen och mottagarberedskapen, åtskilda med avsikt: det var
    /// sammanblandningen av dem som gjorde att vyn visade ansluten medan
    /// sessionen vilade.
    private var sessionSection: some View {
        Section("Session") {
            row("session", service.connection.rawValue)
            row("sessions-id", service.sessionID ?? "-")
            row("ursprung", service.sessionOrigin?.label ?? "-")
            row("beredskap", "\(service.readiness.rawValue) · \(service.readiness.label)")
            row("mediekanal", service.readiness == .ready ? "tillgänglig" : "inte tillgänglig")
            row("media går att ladda", canLoad ? "ja" : "nej")
            if let reason = service.suspendReason {
                row("vilar", "skäl \(reason.rawValue) \(reason.name) · \(reason.label)")
            }
            if service.needsNewSession {
                row("session död", "ja, en ny måste startas för hand")
            }
            row("senaste kommando", service.lastCommand ?? "-")
            row("senaste resultat", service.lastResult?.summary ?? "-")
        }
    }

    private var playbackSection: some View {
        Section("Uppspelning") {
            row("läge", service.playback.state.rawValue)
            row("position", String(format: "%.1f s", service.playback.position))
            row("duration", service.playback.duration > 0
                ? String(format: "%.1f s", service.playback.duration)
                : "- (direkt eller okänd)")
            row("volym", String(format: "%.2f%@", service.playback.volume,
                                service.playback.muted ? " (tystad)" : ""))
            if let failure = service.failure {
                VStack(alignment: .leading, spacing: 4) {
                    Text("fel [\(failure.code)]").bold()
                    Text(failure.message)
                    if let meaning = CastErrorCode.meaning(failure.code) {
                        Text(meaning).foregroundStyle(.secondary)
                    }
                }
                .textSelection(.enabled)
            }
            Button("Hämta status") { service.refreshStatus() }
                .disabled(!canLoad)
        }
    }

    // MARK: - Enheter

    private var deviceSection: some View {
        Section("Mottagare (\(service.devices.count))") {
            Button("Leta") { service.startDiscovery() }
            Button("Sluta leta") { service.stopDiscovery() }
            ForEach(service.devices) { device in
                VStack(alignment: .leading, spacing: 4) {
                    Button {
                        service.connect(to: device)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.name)
                            Text("modell: \(device.model ?? "-")")
                            Text("id: \(device.id)")
                            Text("deviceID: \(device.deviceID)")
                            Text("adress: \(device.address ?? "ger SDK:t inte")")
                        }
                    }
                    Button("Välj som testmottagare") {
                        tests.chooseReceiver(device)
                    }
                    .foregroundStyle(.secondary)
                }
            }
            Button("Koppla från") { service.disconnect() }
                .disabled(service.connection == .idle || service.connection == .failed)
            Button("Avsluta session") { service.endSession() }
                .disabled(service.connection != .connected && service.connection != .suspended)
        }
    }

    // MARK: - Media

    private var mediaSection: some View {
        Section("Ladda") {
            ForEach(Self.sources) { source in
                Button("Spela \(source.title)") { service.load(source) }
                    .disabled(!canLoad)
            }
            if !canLoad {
                Text("Knapparna är släckta: \(service.readiness.label). "
                    + "Media kräver både en session och en redo mottagare.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Transport

    private var transportSection: some View {
        Section("Styr") {
            Button("Spela") { service.play() }
                .disabled(!canLoad)
            Button("Pausa") { service.pause() }
                .disabled(!canLoad)
            Button("Stoppa") { service.stop() }
                .disabled(!canLoad)
            VStack(alignment: .leading) {
                Text(String(format: "Sök till %.0f s", seekTarget))
                Slider(value: $seekTarget,
                       in: 0...max(service.playback.duration, 120))
                Button("Sök") { service.seek(to: seekTarget) }
                    .disabled(!canLoad)
            }
            VStack(alignment: .leading) {
                Text(String(format: "Volym %.2f", volume))
                Slider(value: $volume, in: 0...1)
                Button("Sätt volym") { service.setVolume(Float(volume)) }
                    .disabled(!canLoad)
            }
        }
    }

    // MARK: - Logg

    private var logSection: some View {
        Section("Diagnostiklogg (\(service.log.count) av \(CastService.logLimit))") {
            Button("Kopiera loggen") {
                UIPasteboard.general.string = service.report
            }
            ShareLink(item: service.report) {
                Text("Dela loggen")
            }
            Button("Töm loggen") {
                service.clearLog()
                copied = false
            }
            ForEach(service.log.reversed()) { line in
                Text(line.line)
                    .textSelection(.enabled)
            }
        }
    }

    private func row(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(key)
                .frame(width: 128, alignment: .leading)
            Text(value)
                .textSelection(.enabled)
        }
    }
}
#endif
