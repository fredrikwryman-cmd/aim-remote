#if CAST_TESTVIEW
import SwiftUI

/// Teknisk testvy för Google Cast. Opolerad med avsikt: den finns för att
/// mäta om SDK:t fungerar, inte för att visas för någon kund. Den kompileras
/// bara in när CAST_TESTVIEW är satt, alltså i målet AiMRemoteV2 och ingen
/// annanstans. Det stabila målet kompilerar inte ens den här mappen, så
/// butiksbygget kan inte innehålla vyn.
///
/// Inget innehållsskydd kringgås här: vyn spelar två öppna testadresser och
/// kan inte mata in några andra.
struct CastTestView: View {
    @ObservedObject var service: CastService
    var close: () -> Void

    @State private var seekTarget: Double = 0
    @State private var volume: Double = 0.5

    /// Markör som CI letar efter i den byggda binären. Den finns bara i den
    /// här filen, som bara kompileras när CAST_TESTVIEW är satt, så ett
    /// Release-bygge utan flaggan kan bevisas sakna testvyn.
    static let marker = "CAST-TESTVIEW-INBYGGD"

    /// Öppna testkällor. Källa och licens står i rapporten.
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
            title: "Apple BipBop (HLS)",
            url: URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8")!,
            contentType: "application/x-mpegURL",
            isLive: false
        )
    ]

    var body: some View {
        NavigationView {
            List {
                statusSection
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

    // MARK: - Status

    private var statusSection: some View {
        Section("Status") {
            row("flagga", Self.marker)
            row("kompilerad", CastFeature.testViewCompiledIn ? "ja" : "nej")
            row("initierad", service.initialized ? "ja" : "nej")
            row("anslutning", service.connection.rawValue)
            row("mottagare", service.device.map { "\($0.name) · \($0.id)" } ?? "-")
            row("uppspelning", service.playback.state.rawValue)
            row("position", String(format: "%.1f s", service.playback.position))
            row("duration", service.playback.duration > 0
                ? String(format: "%.1f s", service.playback.duration)
                : "- (direkt eller okänd)")
            row("volym", String(format: "%.2f%@", service.playback.volume,
                                service.playback.muted ? " (tystad)" : ""))
            if let failure = service.failure {
                row("fel", "[\(failure.code)] \(failure.message)")
            }
            Button("Hämta status") { service.refreshStatus() }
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
            Button("Avsluta session") { service.endSession() }
        }
    }

    // MARK: - Media

    private var mediaSection: some View {
        Section("Ladda") {
            ForEach(Self.sources) { source in
                Button("Spela \(source.title)") { service.load(source) }
            }
        }
    }

    // MARK: - Transport

    private var transportSection: some View {
        Section("Styr") {
            Button("Spela") { service.play() }
            Button("Pausa") { service.pause() }
            Button("Stoppa") { service.stop() }
            VStack(alignment: .leading) {
                Text(String(format: "Sök till %.0f s", seekTarget))
                Slider(value: $seekTarget,
                       in: 0...max(service.playback.duration, 120))
                Button("Sök") { service.seek(to: seekTarget) }
            }
            VStack(alignment: .leading) {
                Text(String(format: "Volym %.2f", volume))
                Slider(value: $volume, in: 0...1)
                Button("Sätt volym") { service.setVolume(Float(volume)) }
            }
        }
    }

    // MARK: - Logg

    private var logSection: some View {
        Section("Logg (\(service.log.count))") {
            Button("Töm loggen") { service.clearLog() }
            ForEach(service.log.reversed()) { line in
                Text(line.line)
                    .textSelection(.enabled)
            }
        }
    }

    private func row(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(key)
                .frame(width: 96, alignment: .leading)
            Text(value)
                .textSelection(.enabled)
        }
    }
}
#endif
