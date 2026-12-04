import SwiftUI
import UIKit

// ===========================================================================
// Pratbubblan som växer ut ur AI-knappens ljudvågor när en låt känns igen.
//
// Byggd ur facit design/ai-bubbla/ai-bubbla.html. Måtten är facits, räknade
// i bubblans kropp: facits ruta är 236 × 142 med kroppen på x 2…226 och
// y 32…128, så koordinaterna här är facits minus (2, 32). Spetsen ligger då
// i (190, −31) och kroppen börjar i (0, 0).
//
// Bubblan ser likadan ut i mörkt och ljust tema: vit kropp, grön kant och
// ett grönt lager under och till höger. Färgerna är facits egna
// (--bb #FFFFFF, --bt #111417, --bh #1E9E46, --bl #2BE36F) och är samma
// värden som appens tokens har för vitt, textPrimary ljust, accentText
// ljust och accent mörkt.
// ===========================================================================

/// Lägesmärkning för AI-knappen, så att bubblan vet var vågorna ligger.
struct AIButtonAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?,
                       nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// Facits mått, färger och tider. Ligger utanför vyn, så att formerna
/// nedan kan läsa dem.
enum TRBubble {
    /// Kroppens bredd: facits 2…226.
    static let bodyWidth: CGFloat = 224
    /// Textens spalt: facits `left:26px; right:14px` i en ruta på 236.
    static let textWidth: CGFloat = 196
    /// Luften runt texten: facits `top:48px` mot kroppens 32 ger 16 upptill,
    /// 26 − 2 ger 24 till vänster, 226 − 222 ger 4 till höger, och kroppens
    /// 96 höjd minus 16 minus tre rader på 22,44 ger 12,7 nedtill.
    static let padTop: CGFloat = 16
    static let padBottom: CGFloat = 12.7
    static let padLeading: CGFloat = 24
    static let padTrailing: CGFloat = 4
    /// Hörnens radie: facits `Q226 32 226 72`.
    static let radius: CGFloat = 40
    /// Spetsen i kroppens koordinater: facits (192, 1).
    static let tipX: CGFloat = 190
    static let tipHeight: CGFloat = 31
    /// Facit: spetsen ligger 5 pt över staplarnas mitt.
    static let tipLift: CGFloat = 5
    /// Facit: bubblan ligger kvar i tio sekunder.
    static let seconds: Double = 10
    /// Facit: `.bub.hide` tonar bort på 0,4 s.
    static let fadeOut: Double = 0.4

    static let bubbleColor = Color(hex: 0xFFFFFF)
    static let textColor = Color(hex: 0x111417)
    static let highlight = Color(hex: 0x1E9E46)
    static let edge = Color(hex: 0x2BE36F)
}

@MainActor
struct SongBubble: View {
    var song: RecognizedSong
    /// Sätts när något utanför bubblan stänger den, till exempel ett tryck
    /// bredvid den. Bubblan tonar bort utan att öppna någonting.
    var dismiss: Bool = false
    /// Ett tryck: bubblan stängs och Låtigenkänning öppnas i läget Låt hittad.
    var onOpen: () -> Void
    /// Bubblan är färdig och kan tas bort.
    var onDone: () -> Void

    // MARK: - Läget

    private enum Stage {
        case hidden, shown, leaving
    }

    @State private var stage: Stage = .hidden
    @State private var clock: Task<Void, Never>?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Rutan växer ur spetsen: facits `transform-origin:192px 2px`. Spetsen
    /// ligger i rutans överkant, så ankaret behöver ingen höjd.
    private var growAnchor: UnitPoint {
        UnitPoint(x: TRBubble.tipX / TRBubble.bodyWidth, y: 0)
    }

    private var scale: CGFloat {
        switch stage {
        // .bub { transform: scale(.15) }
        case .hidden: return 0.15
        case .shown: return 1
        // .bub.hide { transform: scale(.6) }
        case .leaving: return 0.6
        }
    }

    /// Facit: in med `cubic-bezier(.2,1.45,.35,1)` på 0,55 s — en lätt studs
    /// — och ut med ease-in på 0,4 s. Minska rörelse: ingen skalning.
    private var scaleAnimation: Animation? {
        guard !reduceMotion else { return nil }
        switch stage {
        case .shown: return .timingCurve(0.2, 1.45, 0.35, 1, duration: 0.55)
        case .hidden, .leaving: return .easeIn(duration: TRBubble.fadeOut)
        }
    }

    /// Facit: opacitet in på 0,25 s, ut på 0,4 s. Minska rörelse: 0,2 s.
    private var fadeAnimation: Animation {
        guard !reduceMotion else { return .easeInOut(duration: 0.2) }
        switch stage {
        case .shown: return .easeOut(duration: 0.25)
        case .hidden, .leaving: return .easeIn(duration: TRBubble.fadeOut)
        }
    }

    var body: some View {
        Button {
            tapped()
        } label: {
            bubble
        }
        .buttonStyle(.plain)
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

    // MARK: - Bubblan

    private var bubble: some View {
        Self.text(song)
            // Facits line-height 1,32 på 17 pt. Archivos egen radhöjd är
            // lägre, så två punkter läggs till.
            .lineSpacing(2)
            .lineLimit(4)
            .multilineTextAlignment(.leading)
            .frame(width: TRBubble.textWidth, alignment: .topLeading)
            .padding(.top, TRBubble.padTop)
            .padding(.bottom, TRBubble.padBottom)
            .padding(.leading, TRBubble.padLeading)
            .padding(.trailing, TRBubble.padTrailing)
            .background {
                ZStack {
                    // Det gröna lagret under och till höger.
                    BubbleUnderlay().fill(TRBubble.edge)
                    BubbleShape().fill(TRBubble.bubbleColor)
                    BubbleShape().stroke(TRBubble.edge,
                                         style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
                }
                // filter: drop-shadow(0 22px 20px rgba(0,0,0,.75))
                //         drop-shadow(0 8px 8px rgba(0,0,0,.55))
                .shadow(color: .black.opacity(0.75), radius: 10, y: 22)
                .shadow(color: .black.opacity(0.55), radius: 4, y: 8)
            }
            // Plats för spetsen ovanför kroppen, så att rutans överkant
            // ligger i spetsen.
            .padding(.top, TRBubble.tipHeight)
    }

    /// Texten: "Psst! Låten heter {titel} av {artist}....." med Psst!,
    /// titeln och artisten i grönt, och fem punkter sist.
    static func text(_ song: RecognizedSong) -> Text {
        let plain = Font.custom("Archivo-Bold", size: 17)
        let strong = Font.custom("Archivo-ExtraBold", size: 17)
        return Text("Psst!").font(strong).foregroundColor(TRBubble.highlight)
            + Text(" Låten heter ").font(plain).foregroundColor(TRBubble.textColor)
            + Text(song.title).font(strong).foregroundColor(TRBubble.highlight)
            + Text(" av ").font(plain).foregroundColor(TRBubble.textColor)
            + Text(song.artist).font(strong).foregroundColor(TRBubble.highlight)
            + Text(".....").font(plain).foregroundColor(TRBubble.textColor)
    }

    static func spoken(_ song: RecognizedSong) -> String {
        "Psst! Låten heter \(song.title) av \(song.artist)....."
    }

    // MARK: - Rörelsen

    private func appear() {
        stage = .shown
        // VoiceOver läser upp texten när bubblan visas.
        UIAccessibility.post(notification: .announcement, argument: Self.spoken(song))
        clock?.cancel()
        clock = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(TRBubble.seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            stage = .leaving
            try? await Task.sleep(nanoseconds: UInt64(TRBubble.fadeOut * 1_000_000_000))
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

    /// Bubblan tonar bort och är sedan färdig. Används både av trycket på
    /// bubblan och av ett tryck bredvid den.
    private func leave() {
        guard stage == .shown else { return }
        clock?.cancel()
        stage = .leaving
        clock = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(TRBubble.fadeOut * 1_000_000_000))
            guard !Task.isCancelled else { return }
            onDone()
        }
    }
}

// MARK: - Formerna ur facits SVG

/// Facits vita kropp med spetsen:
/// `M40 32 H158 L192 1 L184 32 H186 Q226 32 226 72 V88 Q226 128 186 128
///  H40 Q2 128 2 88 V72 Q2 32 40 32 Z`, flyttad till kroppens koordinater.
private struct BubbleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let width = rect.width
        let height = rect.height
        // Hörnets höjd. Kortare text ger lägre kropp, och då krymper radien
        // med den, så formen förblir kapselrundad.
        let corner = min(TRBubble.radius, height / 2)
        // Hörnets bredd: facits 2…40 ger 38.
        let side: CGFloat = 38

        var path = Path()
        path.move(to: CGPoint(x: side, y: 0))
        path.addLine(to: CGPoint(x: 156, y: 0))
        path.addLine(to: CGPoint(x: TRBubble.tipX, y: -TRBubble.tipHeight))
        path.addLine(to: CGPoint(x: 182, y: 0))
        path.addLine(to: CGPoint(x: 184, y: 0))
        path.addQuadCurve(to: CGPoint(x: width, y: corner),
                          control: CGPoint(x: width, y: 0))
        path.addLine(to: CGPoint(x: width, y: height - corner))
        path.addQuadCurve(to: CGPoint(x: 184, y: height),
                          control: CGPoint(x: width, y: height))
        path.addLine(to: CGPoint(x: side, y: height))
        path.addQuadCurve(to: CGPoint(x: 0, y: height - corner),
                          control: CGPoint(x: 0, y: height))
        path.addLine(to: CGPoint(x: 0, y: corner))
        path.addQuadCurve(to: CGPoint(x: side, y: 0),
                          control: CGPoint(x: 0, y: 0))
        path.closeSubpath()
        return path
    }
}

/// Facits gröna lager: `rect x=6 y=42 width=228 height=98 rx=41`, flyttat
/// till kroppens koordinater. Det sticker ut till höger och under kroppen.
private struct BubbleUnderlay: Shape {
    func path(in rect: CGRect) -> Path {
        let box = CGRect(x: 4, y: 10, width: 228, height: rect.height + 2)
        let radius = min(41, box.height / 2)
        return Path(roundedRect: box, cornerRadius: radius)
    }
}
