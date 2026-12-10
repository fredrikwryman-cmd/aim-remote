//
//  AIRemoteSplash.swift
//  TechRabbit AI-Remote – startskärm (splash)
//
//  Översatt från den låsta prototypen "TechRabbit AI-Remote Splash LAST 2026-12-10"
//  och react-native/TechRabbitSplash.tsx (config "airemote"). Inga värden är ändrade.
//
//  Krav: iOS 16+. Typsnitt i appen: BricolageGrotesque-ExtraBold, Archivo-SemiBold, Archivo-Bold.
//  Bild i Assets: "techrabbit-logo".
//
//  Användning:
//      AIRemoteSplash { /* byt till appens första skärm */ }
//
//  Allt ritas som en ren funktion av förfluten tid (TimelineView). Bakgrundens
//  slumpbyten förberäknas vid start, så varje bildruta är deterministisk.
//

import SwiftUI

// MARK: - Låsta värden

private enum K {
    static let W: CGFloat = 390, H: CGFloat = 844
    static let bg    = Color(hex: 0xFAFAFA)
    static let ink   = Color(hex: 0x000000)
    static let grey  = Color(hex: 0xE2E2E2)
    static let green = Color(hex: 0x39E53A)
    static let muted = Color(hex: 0x5F5F5F)

    static let wordFont = "BricolageGrotesque-ExtraBold"
    static let lines: [(text: String, size: CGFloat, green: Bool)] = [("AI", 88, true), ("Remote", 96, false)]
    static let letterSpacing: CGFloat = -0.06   // × teckenstorlek
    static let kern: CGFloat = -2

    // Fall / utgång
    static let pause: Double = 1250, lift: CGFloat = 30, top: Double = 0.30
    static let depth: CGFloat = 300, fallDur: Double = 700, stagger: Double = 70
    static let rise: Double = 620, riseStep: Double = 70

    static let tempo: Double = 0.25
    static let perspectiveDeg: Double = 18, perspectiveD: CGFloat = 900

    static let logoSize: CGFloat = 86, logoX: CGFloat = 261, logoY: CGFloat = 83
    static let trX: CGFloat = 239, trY: CGFloat = 73

    static let commands = ["▶ PLAY", "VOL +", "VOL −", "CH 3", "CH 12", "OFF", "ON", "MUTE", "⏸ PAUS", "REC", "◀◀", "▶▶"]
    // (x, y, grön)
    static let slots: [(CGFloat, CGFloat, Bool)] = [
        (34,38,false),(102,71,true),(222,39,false),(339,38,true),(40,127,false),(341,112,false),(297,163,false),
        (42,207,false),(343,229,false),(34,303,true),(328,320,true),(41,398,false),(341,405,false),(39,460,false),
        (320,487,false),(349,551,false),(318,620,true),(334,720,true),(43,780,false),(167,790,false),(160,135,false),
        (250,110,false),(130,230,false),(215,205,true),(270,280,false),(115,330,false),(190,300,false),(240,380,false),
        (150,430,true),(260,455,false),(95,180,false),(270,790,false),(345,800,false)]
}

// MARK: - Tidslinje

private struct Timeline {
    let n: Int, riseEnd: Double, fall: Double, T: Double, end: Double
    init() {
        n = K.lines.reduce(0) { $0 + $1.text.count }                         // 8
        riseEnd = Double(n - 1) * K.riseStep + K.rise                         // 1110
        fall = riseEnd + K.pause                                              // 2360
        T = fall + Double(n - 1) * K.stagger + K.fallDur + 100                // 3650 (utgång börjar)
        end = T + 1000                                                        // 4650 (onFinish)
    }
}

// MARK: - Easing (cubic-bezier, samma som CSS)

private struct Bezier {
    let x1, y1, x2, y2: Double
    func callAsFunction(_ t: Double) -> Double {
        let t = min(max(t, 0), 1)
        var u = t
        for _ in 0..<8 {
            let x = bx(u) - t, d = dbx(u)
            if abs(x) < 1e-5 || d == 0 { break }
            u -= x / d
        }
        return by(min(max(u, 0), 1))
    }
    private func bx(_ u: Double) -> Double { 3*(1-u)*(1-u)*u*x1 + 3*(1-u)*u*u*x2 + u*u*u }
    private func by(_ u: Double) -> Double { 3*(1-u)*(1-u)*u*y1 + 3*(1-u)*u*u*y2 + u*u*u }
    private func dbx(_ u: Double) -> Double { 3*(1-u)*(1-u)*x1 + 6*(1-u)*u*(x2-x1) + 3*u*u*(1-x2) }
}
private let eRise   = Bezier(x1: 0.3,  y1: 1.3, x2: 0.5,  y2: 1)   // uppåt, med överslag
private let eFall   = Bezier(x1: 0.45, y1: 0,   x2: 0.55, y2: 1)
private let eImpl   = Bezier(x1: 0.5,  y1: 0,   x2: 0.75, y2: 0)
private let eRoll   = Bezier(x1: 0.3,  y1: 0.7, x2: 0.3,  y2: 1)
private let eOut    = Bezier(x1: 0,    y1: 0,   x2: 0.58, y2: 1)   // ease-out
private let eIn     = Bezier(x1: 0.42, y1: 0,   x2: 1,    y2: 1)   // ease-in
private let eInOut  = Bezier(x1: 0.42, y1: 0,   x2: 0.58, y2: 1)
private let eLinear = Bezier(x1: 0,    y1: 0,   x2: 1,    y2: 1)

/// Andel 0…1 av ett segment som börjar vid `start` och varar `dur` ms.
private func seg(_ t: Double, _ start: Double, _ dur: Double, _ e: Bezier = eLinear) -> Double {
    e((t - start) / dur)
}
private func mix(_ a: CGFloat, _ b: CGFloat, _ p: Double) -> CGFloat { a + (b - a) * CGFloat(p) }

// MARK: - Bakgrund (förberäknad)

private struct SlotPlan {
    let i: Int, x: CGFloat, y: CGFloat
    var events: [(t: Double, v: String)]          // värdebyten
    var greenEvents: [(t: Double, g: Bool)]       // grön på/av
    let floatDur: Double, xDur: Double, dx: CGFloat, fyPhase: Double, fxPhase: Double

    func value(at t: Double) -> (v: String, prev: String, changedAt: Double) {
        var cur = events[0], prev = events[0]
        for e in events where e.t <= t { prev = cur; cur = e }
        return (cur.v, prev.v, cur.t)
    }
    func isGreen(at t: Double) -> Bool {
        var g = greenEvents[0].g
        for e in greenEvents where e.t <= t { g = e.g }
        return g
    }
}

private func pick(_ a: [String], not: String? = nil) -> String {
    var v = a.randomElement()!, g = 0
    while v == not && g < 20 { v = a.randomElement()!; g += 1 }
    return v
}

private func planBackground(T: Double) -> [SlotPlan] {
    var plans: [SlotPlan] = K.slots.enumerated().map { i, s in
        let v = pick(K.commands)
        let dx = CGFloat(4 + Int((Double.random(in: 0...1) * 9).rounded()))
        return SlotPlan(i: i, x: s.0, y: s.1, events: [(-1e9, v)], greenEvents: [(-1e9, s.2)],
                        floatDur: 2800 + .random(in: 0...4500), xDur: 3500 + .random(in: 0...7000), dx: dx,
                        fyPhase: .random(in: 0...1), fxPhase: .random(in: 0...1))
    }
    var green = K.slots.map { $0.2 }
    var k = 0
    var tick: Double = 200
    while tick <= T + 200 {
        k += 1
        func change(_ j: Int) { let last = plans[j].events.last!.v; plans[j].events.append((tick, pick(K.commands, not: last))) }
        for _ in 0..<max(1, Int((3 * K.tempo).rounded())) { change(Int.random(in: 0..<plans.count)) }
        for j in plans.indices where green[j] && Double.random(in: 0...1) < 0.35 * K.tempo { change(j) }
        if k % 7 == 0 {
            let g = plans.indices.filter { green[$0] }, w = plans.indices.filter { !green[$0] }
            if let a = g.randomElement(), let b = w.randomElement() {
                green[a] = false; green[b] = true
                plans[a].greenEvents.append((tick, false)); plans[b].greenEvents.append((tick, true))
            }
        }
        tick += 200
    }
    return plans
}

// MARK: - Vy

public struct AIRemoteSplash: View {
    public var onFinish: () -> Void
    public init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var plans: [SlotPlan] = []
    @State private var finished = false
    private let tl = Timeline()

    private var wordH: CGFloat { K.lines.reduce(0) { $0 + $1.size * 0.9 } }
    private var freeTop: CGFloat { K.H - 150 - wordH - 92 - 24 }

    public var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / K.W
            ZStack {
                K.bg.ignoresSafeArea()
                if reduceMotion {
                    // [SAKNAS: beslut om beteende vid minskad rörelse] – ordet visas stilla i 1 s.
                    stage { staticWord }
                        .scaleEffect(s).frame(width: geo.size.width, height: geo.size.height)
                } else {
                    TimelineView(.animation) { ctx in
                        let t = ctx.date.timeIntervalSince(start) * 1000
                        stage {
                            ZStack(alignment: .topLeading) {
                                background(t)
                                centerDot(t)
                                foreground(t)
                            }
                        }
                        .scaleEffect(s).frame(width: geo.size.width, height: geo.size.height)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("AI Remote")
        .onAppear {
            start = Date()
            plans = planBackground(T: tl.T)
            DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 1.0 : tl.end / 1000)) {
                guard !finished else { return }
                finished = true
                onFinish()
            }
        }
    }

    private func stage<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c().frame(width: K.W, height: K.H, alignment: .topLeading).clipped()
    }

    // MARK: Bakgrund – sedd snett från vänster, förstorad så att högerkanten aldrig blir tom

    private func background(_ t: Double) -> some View {
        let th = K.perspectiveDeg * .pi / 180
        let fill = (1 + K.W * CGFloat(sin(th)) / K.perspectiveD) / CGFloat(cos(th))   // ≈ 1.1923
        return ZStack(alignment: .topLeading) {
            ForEach(plans.filter { !($0.x < 310 && $0.y > freeTop && $0.y < 724) }, id: \.i) { p in
                slot(p, t)
            }
        }
        .frame(width: K.W, height: K.H, alignment: .topLeading)
        .scaleEffect(fill, anchor: .leading)
        // KONTROLLPUNKT: högerkanten ska luta bort från betraktaren, som i prototypen.
        .rotation3DEffect(.degrees(K.perspectiveDeg), axis: (x: 0, y: 1, z: 0),
                          anchor: .leading, perspective: K.H / K.perspectiveD)
        .allowsHitTesting(false)
    }

    private func slot(_ p: SlotPlan, _ t: Double) -> some View {
        let val = p.value(at: t), green = p.isGreen(at: t)
        // Svävande rörelse
        let fy = CGFloat(-7 + 14 * eInOut(pingPong(t / p.floatDur + p.fyPhase * 2)))
        let fx = -p.dx + 2 * p.dx * CGFloat(eInOut(pingPong(t / p.xDur + p.fxPhase * 2)))
        // Inrullning vid byte: 240 ms från y −16, opacitet .15
        let r = seg(t, val.changedAt, 240, eRoll)
        let rollY = mix(-16, 0, r), rollO = 0.15 + 0.85 * seg(t, val.changedAt, 240)
        // Utgång (implode) mot mitten
        let d = tl.T + Double((p.i * 23) % 150)
        let q = seg(t, d, 550, eImpl)
        let ox = mix(0, 195 - p.x, q), oy = mix(0, 422 - p.y, q)
        let sc = mix(1, 0.15, q), oo = 1 - q
        let color = green ? K.green : K.grey
        return ZStack(alignment: .topLeading) {
            if green { CommandChip(text: val.prev, color: K.green).opacity(0.22).offset(x: 12) }
            CommandChip(text: val.v, color: color)
                .opacity((green ? 0.9 : 1) * rollO)
                .offset(y: rollY)
                .shadow(color: green ? K.green.opacity(0.55) : .clear, radius: 5)
        }
        .fixedSize()
        .scaleEffect(sc)
        .offset(x: ox, y: oy)
        .opacity(oo)
        .offset(x: p.x - 14 + fx, y: p.y - 20 + fy)
    }

    /// 0→1→0 över två perioder (motsvarar withRepeat + withSequence fram och tillbaka).
    private func pingPong(_ x: Double) -> Double {
        let m = x.truncatingRemainder(dividingBy: 2)
        return m < 1 ? m : 2 - m
    }

    private func centerDot(_ t: Double) -> some View {
        let a = tl.T + 380
        let sc = t < a + 240 ? mix(0, 1, seg(t, a, 240, eInOut)) : mix(1, 0.6, seg(t, a + 240, 360, eInOut))
        let op = t < a + 240 ? seg(t, a, 240, eInOut) : 1 - seg(t, a + 240, 360, eInOut)
        return Circle().fill(K.green).frame(width: 14, height: 14)
            .shadow(color: K.green.opacity(0.7), radius: 14)
            .scaleEffect(sc).opacity(op)
            .offset(x: 188, y: 415)
    }

    // MARK: Förgrund – logo, TechRabbit, ordet. Ordet visas rakt framifrån.

    private func foreground(_ t: Double) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            fade(t, delay: 380, outAt: tl.fall + 60) {
                Image("techrabbit-logo").resizable().scaledToFit()
                    .frame(width: K.logoSize, height: K.logoSize)
            }
            .offset(x: K.logoX, y: K.logoY)
            .padding(.bottom, 8)
            fade(t, delay: 320, outAt: tl.fall) {
                Text("TechRabbit").font(.custom("Archivo-SemiBold", size: 18)).foregroundColor(K.muted)
            }
            .offset(x: K.trX, y: K.trY)
            word(t)
        }
        .fixedSize()
        .frame(width: K.W, height: K.H - 150, alignment: .bottomLeading)
        .padding(.leading, 32)
        .frame(width: K.W, height: K.H, alignment: .topLeading)
    }

    private func fade<C: View>(_ t: Double, delay: Double, outAt: Double, @ViewBuilder _ c: () -> C) -> some View {
        let inP = seg(t, delay, 400, eOut), outP = seg(t, outAt, 400, eIn)
        let op = t < outAt ? inP : 1 - outP
        let ty: CGFloat = t < outAt ? mix(6, 0, inP) : mix(0, 6, outP)
        return c().opacity(op).offset(y: ty)
    }

    private func word(_ t: Double) -> some View {
        let lines = wordLines(t)
        return VStack(alignment: .leading, spacing: 4) {
            lines
            // Spegling: 4 px under, tonad från 58 % till 16 % svärta
            lines
                .scaleEffect(x: 1, y: -1)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0.58),
                                             .init(color: .black.opacity(0.16), location: 1)],
                                     startPoint: .top, endPoint: .bottom))
        }
        .shadow(color: .black.opacity(0.16), radius: 9, x: 0, y: 16)   // CSS blur 18 ≈ radius 9
        .shadow(color: .black.opacity(0.10), radius: 2, x: 0, y: 3)
    }

    private func wordLines(_ t: Double) -> some View {
        var k = 0
        let rows: [[(ch: String, k: Int)]] = K.lines.map { line in
            line.text.map { ch in defer { k += 1 }; return (String(ch), k) }
        }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<K.lines.count, id: \.self) { li in
                let line = K.lines[li]
                HStack(alignment: .bottom, spacing: line.size * K.letterSpacing + K.kern) {
                    ForEach(rows[li], id: \.k) { item in
                        letter(item.ch, k: item.k, size: line.size, green: line.green, t: t)
                    }
                }
                .frame(height: line.size * 0.9)
            }
        }
    }

    private func letter(_ ch: String, k: Int, size: CGFloat, green: Bool, t: Double) -> some View {
        let riseAt = Double(k) * K.riseStep
        let fallAt = tl.fall + Double(k) * K.stagger
        let upEnd = fallAt + K.fallDur * K.top
        // Position
        let ty: CGFloat
        if t < riseAt + K.rise { ty = mix(70, 0, seg(t, riseAt, K.rise, eRise)) }
        else if t < fallAt { ty = 0 }
        else if t < upEnd { ty = mix(0, -K.lift, seg(t, fallAt, K.fallDur * K.top, eFall)) }
        else { ty = mix(-K.lift, K.depth, seg(t, upEnd, K.fallDur * (1 - K.top), eFall)) }
        // Opacitet
        let fadeOutAt = fallAt + K.fallDur * (K.top + 0.15)
        let op = t < fadeOutAt ? seg(t, riseAt, 372, eInOut)
                               : 1 - seg(t, fadeOutAt, K.fallDur * (0.85 - K.top), eInOut)
        // Rörelseoskärpa ersatt av vertikal sträckning
        let stretchAt = fallAt + K.fallDur * 0.25
        let sy: CGFloat = t < stretchAt ? mix(1.12, 1, seg(t, riseAt, 434, eInOut))
                                        : mix(1, 1.15, seg(t, stretchAt, K.fallDur * 0.75, eInOut))
        return Text(ch)
            .font(.custom(K.wordFont, size: size))
            .foregroundColor(green ? K.green : K.ink)
            .shadow(color: green ? K.green.opacity(0.55) : .clear, radius: 7)   // CSS text-shadow 14 ≈ radius 7
            .fixedSize()
            .frame(height: size * 0.9)
            .scaleEffect(x: 1, y: sy, anchor: .center)
            .offset(y: ty)
            .opacity(op)
    }

    private var staticWord: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image("techrabbit-logo").resizable().scaledToFit()
                .frame(width: K.logoSize, height: K.logoSize)
                .offset(x: K.logoX, y: K.logoY).padding(.bottom, 8)
            Text("TechRabbit").font(.custom("Archivo-SemiBold", size: 18)).foregroundColor(K.muted)
                .offset(x: K.trX, y: K.trY)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<K.lines.count, id: \.self) { i in
                    Text(K.lines[i].text)
                        .font(.custom(K.wordFont, size: K.lines[i].size))
                        .tracking(K.lines[i].size * K.letterSpacing + K.kern)
                        .foregroundColor(K.lines[i].green ? K.green : K.ink)
                        .frame(height: K.lines[i].size * 0.9)
                }
            }
        }
        .fixedSize()
        .frame(width: K.W, height: K.H - 150, alignment: .bottomLeading)
        .padding(.leading, 32)
        .frame(width: K.W, height: K.H, alignment: .topLeading)
    }
}

// MARK: - Kommandobricka i bakgrunden

private struct CommandChip: View {
    let text: String, color: Color
    var body: some View {
        Text(text)
            .font(.custom("Archivo-Bold", size: 12))
            .tracking(1)
            .foregroundColor(color)
            .lineLimit(1)
            .padding(.vertical, 5).padding(.horizontal, 8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(color, lineWidth: 1.6))
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

#Preview { AIRemoteSplash { } }
