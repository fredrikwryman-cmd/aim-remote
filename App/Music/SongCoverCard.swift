import SwiftUI
import UIKit

// ===========================================================================
// Det fristående omslaget som växer fram ur AI-knappens ljudvågor när en låt
// känns igen.
//
// Byggt ur facit design/ai-bubbla/ai-bubbla.html, variant B "Fristående
// omslag" (.card, .card .big, .card b, .card span och .phone.light .card).
// Måtten, färgerna, skuggorna och tiderna nedan är facits.
//
// Pratbubblan (variant A) är borta: den byggdes i direktiv 46 och ersattes
// här i direktiv 49.
// ===========================================================================

/// Lägesmärkning för AI-knappen, så att kortet vet var vågorna ligger.
struct AIButtonAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?,
                       nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// Facits mått, färger och tider. Ligger utanför vyn, så att den som
/// placerar kortet kan läsa dem.
enum TRCover {
    /// Facit: `.card { width:168px }` och `.card .big { width:168px;
    /// height:168px }`.
    static let side: CGFloat = 168
    /// Facit: `.card .big { border-radius:24px }`.
    static let radius: CGFloat = 24
    /// Facit: `.card b { margin-top:12px }`.
    static let titleGap: CGFloat = 12
    /// Facit: `.card .big { box-shadow: … inset 0 0 0 1.5px rgba(255,255,255,.18) }`.
    static let edgeWidth: CGFloat = 1.5
    /// Facit: `transform-origin: 150px -10px`, räknat i kortets egen ruta.
    static let originX: CGFloat = 150
    static let originY: CGFloat = -10
    /// Kortets höjd i facit: omslaget 168, luften 12, titelns radbox 19 ×
    /// 1,2 och artistens 16 × 1,2. Används bara som startvärde innan
    /// kortet mätts, så att skalningen växer ur rätt punkt redan i första
    /// bildrutan. Det uppmätta värdet tar sedan över.
    static let nominalHeight: CGFloat = 168 + 12 + 22.8 + 19.2
    /// Facit: kortets överkant ligger 14 pt under staplarnas mittlinje
    /// (`.card { top:112px }` mot staplarnas mitt på y 98).
    static let topBelowBarsCenter: CGFloat = 14
    /// Facit: kortet ligger kvar i tio sekunder.
    static let seconds: Double = 10
    /// Facit: `.card.hide` tonar bort på 0,4 s.
    static let fadeOut: Double = 0.4

    /// Facit: `.card b { color:#2fe06e }`, i ljust tema `#157535`.
    static func title(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x2FE06E) : Color(hex: 0x157535)
    }

    /// Facit: `.card span { color:var(--txt) }`, alltså `#F2F5F7` i mörkt
    /// tema och `#111417` i ljust.
    static func artist(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xF2F5F7) : Color(hex: 0x111417)
    }
}

@MainActor
struct SongCoverCard: View {
    var song: RecognizedSong
    /// Sätts när något utanför kortet stänger det, till exempel ett tryck
    /// bredvid det. Kortet tonar bort utan att öppna någonting.
    var dismiss: Bool = false
    /// Ett tryck: kortet stängs och Låtigenkänning öppnas i läget Låt hittad.
    var onOpen: () -> Void
    /// Kortet är färdigt och kan tas bort.
    var onDone: () -> Void

    // MARK: - Läget

    private enum Stage {
        case hidden, shown, leaving
    }

    @State private var stage: Stage = .hidden
    @State private var clock: Task<Void, Never>?
    /// Kortets uppmätta höjd. Behövs för att räkna om facits
    /// `transform-origin: 150px -10px` till en UnitPoint, eftersom höjden
    /// beror på hur många rader titeln och artisten tar. Börjar på facits
    /// egen höjd och mäts om när kortet ritats.
    @State private var height: CGFloat = TRCover.nominalHeight

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Kortet växer ur facits punkt (150, −10): strax ovanför omslagets
    /// högra del, där vågorna ligger.
    private var growAnchor: UnitPoint {
        UnitPoint(x: TRCover.originX / TRCover.side,
                  y: TRCover.originY / max(height, 1))
    }

    private var scale: CGFloat {
        switch stage {
        // .card { transform: scale(.15) }
        case .hidden: return 0.15
        case .shown: return 1
        // .card.hide { transform: scale(.6) }
        case .leaving: return 0.6
        }
    }

    /// Facit: in med `cubic-bezier(.2,1.45,.35,1)` på 0,55 s — en lätt studs
    /// — och ut med ease-in på 0,4 s. Minska rörelse: ingen skalning.
    private var scaleAnimation: Animation? {
        guard !reduceMotion else { return nil }
        switch stage {
        case .shown: return .timingCurve(0.2, 1.45, 0.35, 1, duration: 0.55)
        case .hidden, .leaving: return .easeIn(duration: TRCover.fadeOut)
        }
    }

    /// Facit: opacitet in på 0,25 s, ut på 0,4 s. Minska rörelse: 0,2 s.
    private var fadeAnimation: Animation {
        guard !reduceMotion else { return .easeInOut(duration: 0.2) }
        switch stage {
        case .shown: return .easeOut(duration: 0.25)
        case .hidden, .leaving: return .easeIn(duration: TRCover.fadeOut)
        }
    }

    var body: some View {
        Button {
            tapped()
        } label: {
            card
        }
        .buttonStyle(.plain)
        .background {
            // Mäter kortet utan att påverka dess storlek.
            GeometryReader { proxy in
                Color.clear
                    .onAppear { set(proxy.size.height) }
                    .onChange(of: proxy.size.height) { set($0) }
            }
        }
        .scaleEffect(scale, anchor: growAnchor)
        .animation(scaleAnimation, value: stage)
        .opacity(stage == .shown ? 1 : 0)
        .animation(fadeAnimation, value: stage)
        .accessibilityLabel(Self.spoken(song))
        .onAppear { appear() }
        .onDisappear { clock?.cancel() }
        .onChange(of: dismiss) { close in
            if close { leave() }
        }
    }

    private func set(_ measured: CGFloat) {
        guard measured > 0, measured != height else { return }
        height = measured
    }

    // MARK: - Kortet

    /// Facit: `.card { width:168px; text-align:center }` med omslaget,
    /// titeln och artisten under varandra.
    private var card: some View {
        VStack(spacing: 0) {
            cover
            Text(song.title)
                .font(.custom("Archivo-ExtraBold", size: 19))
                .foregroundColor(TRCover.title(scheme))
                // .card b { text-shadow: 0 2px 8px rgba(0,0,0,.6) }, borta i
                // ljust tema. CSS-oskärpa är ungefär dubbla SwiftUIs radie.
                .shadow(color: textShadow(0.6), radius: 4, y: 2)
                .padding(.top, TRCover.titleGap)
            Text(song.artist)
                .font(.custom("Archivo-SemiBold", size: 16))
                .foregroundColor(TRCover.artist(scheme))
                // .card span { text-shadow: 0 2px 8px rgba(0,0,0,.5) }
                .shadow(color: textShadow(0.5), radius: 4, y: 2)
        }
        .multilineTextAlignment(.center)
        .frame(width: TRCover.side)
    }

    /// Facits textskuggor finns bara i mörkt tema:
    /// `.phone.light .card b, .phone.light .card span { text-shadow:none }`.
    private func textShadow(_ opacity: Double) -> Color {
        scheme == .dark ? .black.opacity(opacity) : .clear
    }

    /// Omslaget: 168 × 168 med hörnradie 24, facits två skuggor och den
    /// tunna ljusa kanten. Saknas omslag visas samma staplar som
    /// Låtigenkänning visar i ringen.
    private var cover: some View {
        let shape = RoundedRectangle(cornerRadius: TRCover.radius, style: .continuous)
        let colors = TRSongColors.of(scheme)
        return ZStack {
            if let url = song.artworkURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    TRSongBars(height: 56, color: colors.accent)
                }
            } else {
                TRSongBars(height: 56, color: colors.accent)
            }
        }
        .frame(width: TRCover.side, height: TRCover.side)
        .clipShape(shape)
        // box-shadow: 0 26px 30px rgba(0,0,0,.6), 0 8px 10px rgba(0,0,0,.4).
        // Skuggorna faller från omslaget, så de läggs bara när det finns ett.
        .shadow(color: song.artworkURL == nil ? .clear : .black.opacity(0.6),
                radius: 15, y: 26)
        .shadow(color: song.artworkURL == nil ? .clear : .black.opacity(0.4),
                radius: 5, y: 8)
        // inset 0 0 0 1.5px rgba(255,255,255,.18)
        .overlay {
            shape.strokeBorder(.white.opacity(0.18), lineWidth: TRCover.edgeWidth)
        }
    }

    /// Vad VoiceOver säger: titeln och artisten.
    static func spoken(_ song: RecognizedSong) -> String {
        "\(song.title) av \(song.artist)"
    }

    // MARK: - Rörelsen

    private func appear() {
        stage = .shown
        // VoiceOver läser titel och artist när kortet visas.
        UIAccessibility.post(notification: .announcement, argument: Self.spoken(song))
        clock?.cancel()
        clock = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(TRCover.seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            stage = .leaving
            try? await Task.sleep(nanoseconds: UInt64(TRCover.fadeOut * 1_000_000_000))
            guard !Task.isCancelled else { return }
            onDone()
        }
    }

    private func tapped() {
        // Samma lätta tick som appens andra knappar ger.
        TRHaptics.play(.key)
        onOpen()
        leave()
    }

    /// Kortet tonar bort och är sedan färdigt. Används både av trycket på
    /// kortet och av ett tryck bredvid det.
    private func leave() {
        guard stage == .shown else { return }
        clock?.cancel()
        stage = .leaving
        clock = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(TRCover.fadeOut * 1_000_000_000))
            guard !Task.isCancelled else { return }
            onDone()
        }
    }
}
