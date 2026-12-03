import AVKit
import SwiftUI

/// Visar den lokala spelaren med Apples egna kontroller.
///
/// `AVPlayerViewController` ger uppspelningsytan, tidslinjen, AirPlay,
/// helskärm och bild-i-bild. Ingen egen spelardesign hittas på: det som
/// läggs till är titeln och knappen som lämnar över till TV:n, i appens
/// befintliga tokens.
struct PlayerScreen: View {
    @ObservedObject var player: LocalPlayer
    @Environment(\.colorScheme) private var scheme

    /// Lämnar över till TV:n. Nil när Cast inte är med i bygget, och då visas
    /// ingen knapp i stället för en som inte gör något.
    var handOff: (() -> Void)?
    /// Varför överlämningen inte går just nu, när den inte gör det.
    var handOffObstacle: String?
    var close: () -> Void

    private var colors: TR.Colors { TR.Colors.of(scheme) }

    var body: some View {
        VStack(spacing: 0) {
            header
            VideoSurface(player: player.player)
                .background(Color.black)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
            footer
            Spacer(minLength: 0)
        }
        .background(colors.background)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(player.media?.title ?? "Inget valt")
                    .font(TR.Font.cardTitle)
                    .foregroundStyle(colors.textPrimary)
                    .lineLimit(2)
                Text(player.nowPlaying.summary)
                    .font(TR.Font.caption)
                    .foregroundStyle(colors.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            Button("Stäng", action: close)
                .font(TR.Font.caption)
                .foregroundStyle(colors.accent)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let failure = player.failure {
                Text(failure)
                    .font(TR.Font.caption)
                    .foregroundStyle(colors.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let handOff {
                Button(action: handOff) {
                    Text("Fortsätt på TV:n")
                        .font(TR.Font.cardTitle)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .disabled(handOffObstacle != nil)
            }
            if let obstacle = handOffObstacle {
                Text(obstacle)
                    .font(TR.Font.caption)
                    .foregroundStyle(colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
    }
}

/// Apples spelare, inlindad för SwiftUI. Kontrollerna är systemets.
private struct VideoSurface: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        // Bild-i-bild när appen lämnas, så att uppspelningen inte dör av att
        // man byter app. Kräver ingen background mode: systemet sköter det.
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
}
