import Foundation
import simd

/// Whether the generals' exercise tells the truth: battles fought on the staff's table under plans drawn at random, beside what the exercise made
/// of the same plans; and what odds would have made it tell more of it.
package final class Foresight {
    private struct Case { let game: Wargame, all: [Counter], legs: [[[Leg]]]; var came: Float = 0
        /// What each corps had left after so many seconds, as part of what it began with.
        var left: [[Float]] = [] }
    private static let looks: [Float] = [20, 45, 80]
    private var cases: [Case] = []
    package init() {}

    package func fight(_ battles: Int, genome: [Float], seed: UInt32, whole: Bool = false, threads: Int) {
        let lock = NSLock(), minds = Minds(genome)
        DispatchQueue.concurrentPerform(iterations: threads) { t in
            for i in stride(from: t, to: battles, by: threads) {
                let table = whole ? Table(seed &+ UInt32(i) &* 7717, size: SIMD2(1728, 1120)) : Table(seed &+ UInt32(i) &* 7717)
                let c = table.command([minds, minds], men: whole ? 50000 : 11000, seed: seed &+ UInt32(i), wits: [.rash, .rash]), r = Reckoning(c)
                guard let opening = c.opening else { continue }
                var one = Case(game: c.strategist!.game, all: opening.all, legs: opening.legs)
                for t in Foresight.looks {
                    while c.time < t, c.victor == nil { r.tick() }
                    one.left.append(opening.all.map { k in c.staffs[k.side].corps[k.corps].units.reduce(Float(0)) { $0 + (c.units[$1].phantom ? 0 : r.reports[$1].men * c.units[$1].arm.worth / 500) } / k.whole })
                }
                while c.time < 150, c.victor == nil { r.tick() }
                one.came = c.margin
                lock.lock()
                cases.append(one)
                lock.unlock()
            }
        }
    }
    /// The same plans on the same ground fought twice, with other luck: how far the two go together is as far as any foresight can go.
    package static func ceiling(_ battles: Int, genome: [Float], seed: UInt32, whole: Bool, threads: Int) -> Float {
        let minds = Minds(genome), came = UnsafeMutablePointer<SIMD2<Float>>.allocate(capacity: battles)
        defer { came.deallocate() }
        DispatchQueue.concurrentPerform(iterations: threads) { t in for i in stride(from: t, to: battles, by: threads) {
            let table = Table(seed &+ UInt32(i) &* 7717, size: whole ? SIMD2(1728, 1120) : SIMD2(864, 560))
            for k in 0..<2 {
                let c = table.command([minds, minds], men: whole ? 50000 : 11000, seed: seed &+ UInt32(i), wits: [.rash, .rash]), r = Reckoning(c)
                c.dice = Dice(seed &+ UInt32(i), 90 + UInt32(k))
                for s in c.staffs { s.mood = SIMD2(c.dice.uniform(-1, 1), c.dice.uniform(-1, 1)) }
                while c.time < 150, c.victor == nil { r.tick() }
                came[i][k] = c.margin
            }
        } }
        let x = (0..<battles).map { came[$0].x }, y = (0..<battles).map { came[$0].y }
        return together(x, y)
    }
    static func together(_ x: [Float], _ y: [Float]) -> Float {
        let n = Float(x.count), mx = x.reduce(0, +) / n, my = y.reduce(0, +) / n
        var xy: Float = 0, xx: Float = 1e-6, yy: Float = 1e-6
        for (a, b) in zip(x, y) { xy += (a - mx) * (b - my); xx += (a - mx) * (a - mx); yy += (b - my) * (b - my) }
        return xy / (xx * yy).squareRoot()
    }
    /// How far what it foretold and what came go together, -1 to 1; and how far off it was about what each corps had left, on average.
    package func truth() -> (sees: Float, off: Float) {
        let told = UnsafeMutablePointer<Float>.allocate(capacity: cases.count), off = UnsafeMutablePointer<Float>.allocate(capacity: cases.count), list = cases
        defer { told.deallocate(); off.deallocate() }
        DispatchQueue.concurrentPerform(iterations: list.count) { i in
            let k = list[i], book = Wargame.Book(corps: k.legs.map(\.count).max()!, most: k.legs.count)
            for l in k.legs { _ = book.add(l) }
            told[i] = k.game.play(k.all, book, SIMD4(0, 1, 2, 3), from: 0, seconds: 150)[0]
            var sum: Float = 0, n: Float = 0
            for (t, real) in zip(Foresight.looks, k.left) {
                _ = k.game.play(k.all, book, SIMD4(0, 1, 2, 3), from: 0, seconds: t) { u in for (c, x) in u.enumerated() where !x.show { sum += abs(x.strength / x.whole - real[c]); n += 1 } }
            }
            off[i] = sum / max(n, 1)
        }
        return (Foresight.together((0..<list.count).map { told[$0] }, list.map(\.came)), (0..<list.count).reduce(Float(0)) { $0 + off[$1] } / Float(list.count))
    }
    /// One battle beside its forecast: where each corps was to be, and was; how strong it was to be, and was.
    package static func beside(_ seed: UInt32, genome: [Float], whole: Bool = false) {
        let minds = Minds(genome), c = Table(seed, size: whole ? SIMD2(1728, 1120) : SIMD2(864, 560)).command([minds, minds], men: whole ? 50000 : 11000, seed: seed, wits: [.rash, .rash]), r = Reckoning(c)
        guard let o = c.opening else { return }
        for s in 0..<c.sides { print(c.intent(s)) }
        let book = Wargame.Book(corps: o.legs.map(\.count).max()!, most: 4)
        for l in o.legs { _ = book.add(l) }
        for t in stride(from: Float(0), through: 100, by: 20) {
            while c.time < t, c.victor == nil { r.tick() }
            var then: [Counter] = []
            _ = c.strategist!.game.play(o.all, book, SIMD4(0, 1, 2, 3), from: 0, seconds: t) { then = Array($0) }
            print(String(format: "%3.0f s", t))
            for k in then.isEmpty ? o.all : then {
                let real = c.staffs[k.side].corps[k.corps], leg = real.legs.isEmpty ? "-" : "\(real.legs[real.leg].kind)"
                print(String(format: "   %d.%d %@ %@ leg %d of %d  foretold (%4.0f,%4.0f) %4.1f nerve %.2f leg %d   came (%4.0f,%4.0f) %4.1f nerve %.2f engaged %.2f, standard (%4.0f,%4.0f)", k.side, k.corps, k.horse ? "horse" : k.show ? "show " : "foot ",
                             leg, real.leg, real.legs.count, k.at.x, k.at.y, k.strength, k.nerve, k.leg, real.at.x, real.at.y, real.strength, real.nerve, real.engaged, real.standard.x, real.standard.y))
            }
        }
    }
    /// Looks for better odds, a step at a time from the ones it has.
    package func fit(_ tries: Int, seed: UInt32) -> String {
        func worth() -> Float { let t = truth(); return t.sees - 2 * t.off }
        var dice = Dice(seed, 77), best = worth()
        for i in 0..<tries {
            let was = Wargame.odds
            var o = was
            for path in [\Wargame.Odds.kill, \.fire, \.flank, \.shake, \.fright, \.lost, \.held, \.pace, \.horse, \.crowd] where dice.uniform() < 0.35 { o[keyPath: path] *= exp((i < tries / 3 ? 0.7 : 0.25) * dice.normal()) }
            Wargame.odds = o
            let now = worth()
            if now > best { best = now } else { Wargame.odds = was }
        }
        return "\(Wargame.odds)"
    }
}
