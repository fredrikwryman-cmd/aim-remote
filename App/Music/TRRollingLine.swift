import SwiftUI

// ===========================================================================
// En rad text som rullar i sidled när den inte får plats, och turordningen
// mellan två sådana rader. Används av omslagskortet och av titeln och
// artisten under ringen i Låtigenkänning.
// ===========================================================================

/// Måtten för rullningen. Samma överallt där en rad rullar.
enum TRRoll {
    /// Pausen innan rullningen börjar, och efter att raden nått slutet.
    static let pause: Double = 1
    static let endPause: Double = 0.8
    /// Hur fort raden rullar, i punkter per sekund, och hur länge den som
    /// mest får rulla. Taket håller ett varv inom kortets tio sekunder.
    static let speed: Double = 30
    static let longest: Double = 5
    /// Den del av radens bredd som tonas ut i kanten medan den rullar.
    static let fade: Double = 0.12
}

/// Vems tur det är att rulla. Raderna anmäler sig med `register` och lämnar
/// turen vidare med `done` när varvet är kört. Är bara en rad anmäld får den
/// turen igen och rullar om; är båda anmälda turas de om, titeln först.
@MainActor
final class TRRollTurn: ObservableObject {
    struct Cue: Equatable {
        /// Raden som får rulla.
        var turn: Int
        /// Räknas upp vid varje byte, så att samma rad kan få turen igen.
        var lap: Int
    }

    @Published private(set) var cue = Cue(turn: 0, lap: 0)

    private var queue: Set<Int> = []
    private var started = false

    func register(_ index: Int, rolling: Bool) {
        let before = queue
        if rolling { queue.insert(index) } else { queue.remove(index) }
        guard queue != before, let first = queue.min() else { return }
        // Innan något varv lämnats vidare börjar alltid den översta raden,
        // oavsett i vilken ordning raderna hinner anmäla sig.
        guard !started || !queue.contains(cue.turn) else { return }
        cue = Cue(turn: first, lap: cue.lap + 1)
    }

    func mine(_ index: Int) -> Bool { cue.turn == index }

    /// Varvet är kört. Nästa anmälda rad tar över; är den här raden den enda
    /// får den turen igen.
    func done(_ index: Int) {
        guard cue.turn == index else { return }
        started = true
        let order = queue.sorted()
        let next = order.first(where: { $0 > index }) ?? order.first ?? index
        cue = Cue(turn: next, lap: cue.lap + 1)
    }
}

/// En rad text på en rad. Får den plats står den still. Får den inte plats
/// rullar den sakta i sidled när det är dess tur: en stunds paus, rulla till
/// slutet, kort paus, lämna över. Med Minska rörelse rullar ingenting, och
/// raden klipps med … i stället.
@MainActor
struct TRRollingLine<Content: View>: View {
    /// Radens plats i turordningen: 0 för titeln, 1 för artisten.
    var index: Int
    @ObservedObject var turn: TRRollTurn
    /// Var raden står när den får plats. Rullar den börjar den alltid från
    /// vänster.
    var alignment: HorizontalAlignment = .leading
    @ViewBuilder var content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Hela radens bredd, uppmätt utan att den visas.
    @State private var full: CGFloat = 0
    /// Bredden raden har att visas inom.
    @State private var slot: CGFloat = 0
    @State private var shift: CGFloat = 0
    @State private var clock: Task<Void, Never>?

    private var distance: CGFloat { max(0, full - slot) }

    /// Rullar bara när raden faktiskt inte får plats, och aldrig med Minska
    /// rörelse påslaget.
    private var rolls: Bool { !reduceMotion && slot > 0 && distance > 1 }

    var body: some View {
        line
            .frame(maxWidth: .infinity,
                   alignment: rolls ? .leading
                                    : Alignment(horizontal: alignment, vertical: .center))
            .clipped()
            // Toningen läggs på den klippta rutan, så att den ligger vid
            // kanten och inte någonstans i den rullande texten.
            .mask { edge }
            // Båda måtten mäts i bakgrunder, som inte påverkar layouten:
            // den här rutan är bredden raden har.
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { slot = proxy.size.width }
                        .onChange(of: proxy.size.width) { slot = $0 }
                }
            }
            // Och den här kopian, som aldrig syns, är radens hela bredd.
            .background(alignment: .leading) {
                content()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .background {
                        GeometryReader { proxy in
                            Color.clear
                                .onAppear { full = proxy.size.width }
                                .onChange(of: proxy.size.width) { full = $0 }
                        }
                    }
            }
            .onAppear { enter() }
            .onChange(of: rolls) { _ in enter() }
            .onChange(of: distance) { _ in lap() }
            .onChange(of: turn.cue) { _ in lap() }
            .onDisappear {
                clock?.cancel()
                turn.register(index, rolling: false)
            }
    }

    @ViewBuilder private var line: some View {
        if rolls {
            content()
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .offset(x: shift)
        } else {
            content()
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    /// Rullar raden tonas den mjukt ut mot kanten i stället för att kapas
    /// tvärt. Rullar den inte står … där, och då tonas ingenting bort.
    private var edge: LinearGradient {
        let stops: [Gradient.Stop] = rolls
            ? [.init(color: .black, location: 0),
               .init(color: .black, location: 1 - TRRoll.fade),
               .init(color: .clear, location: 1)]
            : [.init(color: .black, location: 0),
               .init(color: .black, location: 1)]
        return LinearGradient(stops: stops,
                              startPoint: .leading,
                              endPoint: .trailing)
    }

    /// Anmäler raden till turordningen och startar ett varv om det är dess
    /// tur.
    private func enter() {
        turn.register(index, rolling: rolls)
        lap()
    }

    /// Ett varv: paus, rulla till slutet, kort paus, lämna turen vidare.
    private func lap() {
        clock?.cancel()
        guard rolls, turn.mine(index) else {
            if shift != 0 { shift = 0 }
            return
        }
        let far = distance
        let travel = min(TRRoll.longest, max(0.8, Double(far) / TRRoll.speed))
        clock = Task { @MainActor in
            shift = 0
            try? await Task.sleep(nanoseconds: UInt64(TRRoll.pause * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.linear(duration: travel)) { shift = -far }
            let wait = travel + TRRoll.endPause
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            shift = 0
            turn.done(index)
        }
    }
}
