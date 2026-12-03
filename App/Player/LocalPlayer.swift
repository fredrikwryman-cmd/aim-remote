import AVFoundation
import Combine
import Foundation

/// Spelar media i appen med AVPlayer.
///
/// Håller bara det som behövs för att veta vad som spelas och var det står:
/// resten sköter `AVPlayerViewController`, som ger Apples egna kontroller.
/// Ingen egen spelardesign hittas på.
@MainActor
final class LocalPlayer: ObservableObject {

    /// Hur ofta positionen läses av. Bara för att visa och för att kunna
    /// lämna över på rätt ställe; uppspelningen drivs av AVPlayer.
    static let tick: Double = 0.5

    @Published private(set) var media: PlayerMedia?
    @Published private(set) var state: PlayerState = .idle
    @Published private(set) var position: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var failure: String?

    /// Den som visar spelaren behöver objektet självt.
    let player = AVPlayer()

    private var timeObserver: Any?
    private var statusObserver: AnyCancellable?
    private var endObserver: NSObjectProtocol?

    init() {
        observe()
    }

    /// Vad som spelas just nu, i den form överlämningen och identifieringen
    /// läser.
    var nowPlaying: NowPlaying {
        NowPlaying(media: media,
                   location: .phone,
                   state: state,
                   position: position,
                   duration: duration)
    }

    // MARK: - Spela

    /// Börjar spela, från en valfri position. Positionen används när något
    /// lämnas tillbaka från TV:n: då ska det fortsätta där det var.
    func play(_ item: PlayerMedia, from start: TimeInterval = 0) {
        failure = nil
        media = item
        state = .loading
        position = start
        duration = 0

        // Ljud ska höras även när telefonen är i tyst läge, som i vilken
        // videospelare som helst.
        configureAudioSession()

        let asset = AVURLAsset(url: item.url)
        let playerItem = AVPlayerItem(asset: asset)
        player.replaceCurrentItem(with: playerItem)
        if start > 0 {
            player.seek(to: CMTime(seconds: start, preferredTimescale: 600),
                        toleranceBefore: .zero,
                        toleranceAfter: .zero)
        }
        player.play()
    }

    func pause() {
        player.pause()
    }

    func resume() {
        guard media != nil else { return }
        configureAudioSession()
        player.play()
    }

    func seek(to seconds: TimeInterval) {
        guard media != nil else { return }
        let target = max(0, duration > 0 ? min(seconds, duration) : seconds)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero,
                    toleranceAfter: .zero)
        position = target
    }

    /// Stoppar och släpper mediet.
    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        media = nil
        state = .idle
        position = 0
        duration = 0
    }

    // MARK: - Observation

    private func observe() {
        let interval = CMTime(seconds: Self.tick, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval,
                                                      queue: .main) { [weak self] time in
            // Observatören levererar på huvudkön, som vi bad om.
            Task { @MainActor in self?.update(time) }
        }

        statusObserver = player.publisher(for: \.timeControlStatus)
            .sink { [weak self] status in
                Task { @MainActor in self?.apply(status) }
            }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                // Slutet är inte ett fel: mediet ligger kvar så att det går
                // att spela om eller lämna över.
                self.state = .paused
                if self.duration > 0 { self.position = self.duration }
            }
        }
    }

    private func update(_ time: CMTime) {
        guard media != nil else { return }
        if time.isNumeric { position = max(0, time.seconds) }
        if let item = player.currentItem {
            let length = item.duration
            // En direktström har ingen numerisk längd. Då står duration på 0,
            // precis som på Cast-sidan, i stället för att visa något påhittat.
            duration = length.isNumeric && length.seconds > 0 ? length.seconds : 0
            if let error = item.error {
                failure = error.localizedDescription
                state = .idle
            }
        }
    }

    private func apply(_ status: AVPlayer.TimeControlStatus) {
        guard media != nil else {
            state = .idle
            return
        }
        switch status {
        case .playing: state = .playing
        case .paused: state = .paused
        case .waitingToPlayAtSpecifiedRate: state = .loading
        @unknown default: state = .loading
        }
    }

    /// Spelkategorin sätts bara när något faktiskt ska spelas, så att appen
    /// inte tar över ljudet i onödan.
    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)
        } catch {
            // Inte ett skäl att inte spela: bilden fungerar ändå.
            failure = "Ljudsessionen gick inte att sätta: \(error.localizedDescription)"
        }
    }
}
