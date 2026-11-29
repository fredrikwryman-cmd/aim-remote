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
/// Inget innehållsskydd kringgås här: vyn spelar två öppna testadresser och
/// kan inte mata in några andra.
struct CastTestView: View {
    @ObservedObject var service: CastService
    var close: () -> Void

    @State private var seekTarget: Double = 0
    @State private var volume: Double = 0.5
    @State private var copied = false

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

    var body: some View {
        NavigationView {
            List {
                stepSection
                statusSection
                sessionSection
                playbackSection
                deviceSection
                mediaSection
                transportSection
                logSection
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
    }

    // MARK: - Nästa steg

    /// Det sekventiella flödet. Visar var testet står och vad som ska göras
    /// härnäst, så att ingenting behöver gissas.
    private var stepSection: some View {
        Section("Nästa steg") {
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
            row("SDK", service.initialized ? "initierat" : "inte initierat")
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
        Section("Logg (\(service.log.count) av \(CastService.logLimit))") {
            Button(copied ? "Kopierat" : "Kopiera allt") {
                UIPasteboard.general.string = service.report
                copied = true
            }
            ShareLink(item: service.report) {
                Text("Dela som text")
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
