import AiMCore
import SwiftUI

// Fjärren ur SPEC §4, sidan "TR Remote V2 Fjarr", med anpassningen ur
// sidan "TR Remote V2 Storlekar".
//
// Ordningen uppifrån, 390-referens:
//  1. Rubrik 48
//  2. TV-kort, 10 under
//  3. Meny · Hem · Tillbaka, 3 x 52, gap 10, 12 under
//  4. Styrring 350 x 250, 16 under
//  5. Kanal och Volym sida vid sida, gap 10, 16 under
//  6. Verktygsrad 5 x 50, gap 8, 12 under
//  7. Mediarad 4 x 50, gap 8
//  8. Flikrad, 30 från underkant
//
// Borttaget från fjärren enligt facit: Koppla från, temaknapp, Appar,
// Ingång och Cast-knappen.

/// Vilken bladmeny som är öppen.
enum TRV2Sheet: String, Identifiable {
    case numbers, keyboard, voice, more, help, log
    var id: String { rawValue }
}

struct TRV2RemoteScreen: View {
    @ObservedObject var connection: TVConnection
    /// Öppnar Välj TV.
    var onSelectTV: () -> Void
    @Binding var sheet: TRV2Sheet?

    @Environment(\.verticalSizeClass) private var verticalSize

    var body: some View {
        GeometryReader { proxy in
            let plan = Plan(height: proxy.size.height, width: proxy.size.width)
            VStack(spacing: 0) {
                if !plan.titleInCard {
                    TRV2Header(title: TRV2Tab.remote.screenTitle)
                    Spacer().frame(height: 10)
                }

                TRTVCard(name: connection.tvName.isEmpty ? "Ingen TV vald" : connection.tvName,
                         status: status,
                         statusText: connection.status,
                         inlineTitle: plan.titleInCard ? TRV2Tab.remote.screenTitle : nil,
                         powerEnabled: live,
                         onPower: { press(.power) },
                         onSelect: onSelectTV)

                Spacer().frame(height: plan.gap(12))

                navigationRow
                    .frame(height: TRV2.Size.navKey)

                Spacer().frame(height: plan.gap(16))

                TROvalPad(size: plan.pad,
                          enabled: live,
                          onUp: { press(.up) },
                          onDown: { press(.down) },
                          onLeft: { press(.left) },
                          onRight: { press(.right) },
                          onOK: { press(.ok) })

                Spacer().frame(height: plan.gap(16))

                rockers
                    .frame(height: TRV2.Size.rocker)

                Spacer().frame(height: plan.gap(12))

                utilityRow(showMedia: plan.mediaBehindKey)
                    .frame(height: TRV2.Size.utilKey)

                if !plan.mediaBehindKey {
                    Spacer().frame(height: plan.gap(12))
                    mediaRow
                        .frame(height: TRV2.Size.mediaKey)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, TRV2.Space.margin)
            // Fjärren dämpas men försvinner inte, och tar inga tryck.
            .opacity(live ? 1 : 0.32)
            .animation(TRV2.Motion.status, value: live)
        }
    }

    // MARK: - Tillstånd

    /// Fjärren är levande bara när anslutningen är uppe. Dämpad i övrigt,
    /// enligt tillståndsmatrisen: den försvinner aldrig.
    private var live: Bool { connection.ready }

    private var status: TRV2.Status {
        if connection.ready { return .ok }
        if connection.notice != nil { return .error }
        if connection.busy || connection.needsCode { return .waiting }
        return .off
    }

    /// Kommandot går direkt. Spärren sitter i TVConnection, som förut.
    private func press(_ key: TVKey) {
        connection.press(key)
    }

    // MARK: - Rader

    private var navigationRow: some View {
        HStack(spacing: 10) {
            TRV2Key(symbol: "line.3.horizontal", height: TRV2.Size.navKey,
                  enabled: live) { press(.menu) }
                .accessibilityLabel("Meny")
            TRV2Key(symbol: "house", height: TRV2.Size.navKey,
                  enabled: live) { press(.home) }
                .accessibilityLabel("Hem")
            TRV2Key(symbol: "chevron.backward", height: TRV2.Size.navKey,
                  enabled: live) { press(.back) }
                .accessibilityLabel("Tillbaka")
        }
    }

    private var rockers: some View {
        HStack(spacing: 10) {
            // Kanal: ned vänster, upp höger.
            TRV2Rocker(label: "Kanal",
                     leftSymbol: "chevron.down",
                     rightSymbol: "chevron.up",
                     enabled: live,
                     onLeft: { press(.channelDown) },
                     onRight: { press(.channelUp) })
            // Volym: minus vänster, plus höger.
            TRV2Rocker(label: "Volym",
                     leftSymbol: "minus",
                     rightSymbol: "plus",
                     enabled: live,
                     onLeft: { press(.volumeDown) },
                     onRight: { press(.volumeUp) })
        }
    }

    /// Ljud av · Tangentbord · Röst · 123 · Mer. På de minsta skärmarna
    /// tillkommer Media, som öppnar mediaraden i en bladmeny.
    private func utilityRow(showMedia: Bool) -> some View {
        HStack(spacing: 8) {
            TRV2Key(symbol: "speaker.slash", height: TRV2.Size.utilKey,
                  enabled: live) { press(.mute) }
                .accessibilityLabel("Ljud av")
            TRV2Key(symbol: "keyboard", height: TRV2.Size.utilKey,
                  enabled: live) { sheet = .keyboard }
                .accessibilityLabel("Tangentbord")
            TRV2Key(symbol: "mic", height: TRV2.Size.utilKey,
                  enabled: live) { sheet = .voice }
                .accessibilityLabel("Röst")
            TRV2Key(symbol: "textformat.123", height: TRV2.Size.utilKey,
                  enabled: live) { sheet = .numbers }
                .accessibilityLabel("Sifferpanel")
            if showMedia {
                TRV2Key(symbol: "playpause", height: TRV2.Size.utilKey,
                      enabled: live) { sheet = .more }
                    .accessibilityLabel("Media och mer")
            } else {
                TRV2Key(symbol: "ellipsis", height: TRV2.Size.utilKey,
                      enabled: live) { sheet = .more }
                    .accessibilityLabel("Mer")
            }
        }
    }

    private var mediaRow: some View {
        HStack(spacing: 8) {
            TRV2Key(symbol: "backward", height: TRV2.Size.mediaKey, pill: true,
                  enabled: live) { press(.rewind) }
                .accessibilityLabel("Spola bakåt")
            TRV2Key(symbol: "play", height: TRV2.Size.mediaKey, pill: true,
                  enabled: live) { press(.play) }
                .accessibilityLabel("Spela")
            TRV2Key(symbol: "pause", height: TRV2.Size.mediaKey, pill: true,
                  enabled: live) { press(.pause) }
                .accessibilityLabel("Pausa")
            TRV2Key(symbol: "forward", height: TRV2.Size.mediaKey, pill: true,
                  enabled: live) { press(.fastForward) }
                .accessibilityLabel("Spola framåt")
        }
    }

    // MARK: - Anpassning

    /// Anpassningen ur facit, i den ordning den ska ske: rubriken flyttar in
    /// i TV-kortet, ringen blir lägre men aldrig smalare, mediaraden flyttar
    /// bakom en knapp i verktygsraden. Först därefter krymper avstånden.
    /// Ingen scroll på fjärren, och träffytor aldrig under 44.
    private struct Plan {
        let titleInCard: Bool
        let pad: CGSize
        let mediaBehindKey: Bool
        private let squeeze: CGFloat

        init(height: CGFloat, width: CGFloat) {
            // Höjden fjärren vill ha vid 390 x 844, utan flikraden.
            let wanted: CGFloat = 48 + 10 + TRV2.Size.tvCard + 12 + TRV2.Size.navKey
                + 16 + TRV2.Size.ovalPad.height + 16 + TRV2.Size.rocker
                + 12 + TRV2.Size.utilKey + 12 + TRV2.Size.mediaKey
            var short = wanted - height

            // 1. Rubriken in i kortet.
            let titleInCard = short > 0
            if titleInCard { short -= 48 + 10 }

            // 2. Ringen lägre, aldrig smalare.
            let padWidth = min(TRV2.Size.ovalPad.width, width - TRV2.Space.margin * 2)
            var padHeight = TRV2.Size.ovalPad.height
            if short > 0 {
                padHeight = max(TRV2.Size.ovalPad.height - short, TRV2.Size.ovalPadMin.height)
                short -= TRV2.Size.ovalPad.height - padHeight
            }

            // 3. Mediaraden bakom en knapp.
            let mediaBehindKey = short > 0
            if mediaBehindKey { short -= TRV2.Size.mediaKey + 12 }

            // 4. Först nu krymper avstånden, och bara så långt som behövs.
            self.titleInCard = titleInCard
            self.pad = CGSize(width: max(padWidth, TRV2.Size.ovalPadMin.width),
                              height: padHeight)
            self.mediaBehindKey = mediaBehindKey
            self.squeeze = max(short, 0)
        }

        /// Avståndet, krympt bara om det fortfarande inte räcker.
        func gap(_ wanted: CGFloat) -> CGFloat {
            guard squeeze > 0 else { return wanted }
            // Fem avstånd delar på bristen, men inget går under 6.
            return max(wanted - squeeze / 5, 6)
        }
    }
}
