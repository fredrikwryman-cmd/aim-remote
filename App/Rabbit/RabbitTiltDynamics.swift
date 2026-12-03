import Foundation

/// Pure motion math with no dependency on Core Motion or the renderer.
struct RabbitTiltDynamics {
    private var neutral: SIMD2<Double>?
    private var head = SIMD2<Double>.zero
    private var lag = SIMD2<Double>.zero
    private var orientation: Int?

    mutating func recenter() { neutral = nil }

    mutating func ingest(gravity g: SIMD3<Double>, screenOrientation: Int, delta: Double)
        -> (head: SIMD2<Double>, ears: SIMD2<Double>) {
        guard g.x.isFinite, g.y.isFinite, g.z.isFinite,
              (g.x*g.x + g.y*g.y + g.z*g.z) > 0.1 else { return (head, lag-head) }
        if orientation != screenOrientation { orientation = screenOrientation; recenter() }
        // atan2 preserves pitch direction near upright; the wrapped difference handles ±π.
        let angle = SIMD2(atan2(g.x, sqrt(g.y*g.y + g.z*g.z)), atan2(g.z, -g.y))
        if neutral == nil { neutral = angle }
        let zero = neutral ?? angle
        // Samma svar som testsidan: sign(x) * max(0, (|x| - 1,5) / 30,5),
        // alltså dödband 1,5 grader och fullt utslag vid 32 grader. `cap`
        // kapar vinkeln innan den räknas om, utan att flytta nämnaren.
        func response(_ value: Double, span: Double, cap: Double = .pi) -> Double {
            let wrapped = atan2(sin(value), cos(value))
            let limited = min(cap, max(-cap, wrapped))
            let dead = 1.5 * Double.pi / 180
            let length = min(1, max(0, (abs(limited) - dead) / (span - dead)))
            return (limited < 0 ? -1 : 1) * length
        }
        // Sidled: reglaget på testsidan går till +-20 grader, men svaret
        // räknas mot 32. Därför kapas vinkeln vid 20 grader medan nämnaren
        // förblir 30,5, vilket ger högst (20 - 1,5) / 30,5 = 0,6066 av fullt
        // utslag. Före det här gav 20 grader fullt utslag, alltså för starkt
        // och för snabbt.
        let x = response(angle.x - zero.x, span: 32 * .pi / 180,
                         cap: 20 * .pi / 180)
        // Near a vertical sideways grip, projected pitch becomes unreliable. Fade it out.
        let yz = sqrt(g.y*g.y + g.z*g.z)
        let confidence = min(1, max(0, (yz - 0.20) / 0.35))
        let y = response(angle.y - zero.y, span: 32 * .pi / 180) * confidence
        let dt = delta.isFinite ? min(0.06, max(0.001, delta)) : 1.0/60
        head += (SIMD2(x, y) - head) * (1 - exp(-dt / 0.105))
        lag += (head - lag) * (1 - exp(-dt / 0.145))
        return (head, lag - head)
    }
}
