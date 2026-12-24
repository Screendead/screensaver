import Foundation
import simd

/// Whether the generals' exercise tells the truth: battles fought on the staff's table under plans drawn at random, beside what the exercise made
/// of the same plans; and what odds would have made it tell more of it.
package final class Foresight {
    private struct Case { let game: Wargame, all: [Counter], legs: [[[Leg]]], came: Float }
    private var cases: [Case] = []
    package init() {}

    package func fight(_ battles: Int, genome: [Float], seed: UInt32, threads: Int) {
        let lock = NSLock(), minds = Minds(genome)
        DispatchQueue.concurrentPerform(iterations: threads) { t in
            for i in stride(from: t, to: battles, by: threads) {
                let table = Table(seed &+ UInt32(i) &* 7717), c = table.command([minds, minds], seed: seed &+ UInt32(i), wits: [.rash, .rash]), r = Reckoning(c)
                guard let opening = c.opening else { continue }
                while c.time < 150, c.victor == nil { r.tick() }
                let came = c.margin
                lock.lock()
                cases.append(Case(game: c.strategist!.game, all: opening.all, legs: opening.legs, came: came))
                lock.unlock()
            }
        }
    }
    /// How far what it foretold and what came go together, -1 to 1.
    package func truth() -> Float {
        let told = UnsafeMutablePointer<Float>.allocate(capacity: cases.count), list = cases
        defer { told.deallocate() }
        DispatchQueue.concurrentPerform(iterations: list.count) { i in
            let k = list[i], book = Wargame.Book(corps: k.legs.map(\.count).max()!, most: k.legs.count)
            for l in k.legs { _ = book.add(l) }
            told[i] = k.game.play(k.all, book, SIMD4(0, 1, 2, 3), from: 0, seconds: 150)[0]
        }
        let x = (0..<list.count).map { told[$0] }, y = list.map(\.came), n = Float(list.count), mx = x.reduce(0, +) / n, my = y.reduce(0, +) / n
        var xy: Float = 0, xx: Float = 1e-6, yy: Float = 1e-6
        for (a, b) in zip(x, y) { xy += (a - mx) * (b - my); xx += (a - mx) * (a - mx); yy += (b - my) * (b - my) }
        return xy / (xx * yy).squareRoot()
    }
    /// Looks for better odds, a step at a time from the ones it has.
    package func fit(_ tries: Int, seed: UInt32) -> String {
        var dice = Dice(seed, 77), best = truth()
        for _ in 0..<tries {
            let was = Wargame.odds
            var o = was
            for path in [\Wargame.Odds.kill, \.fire, \.flank, \.shake, \.fright, \.lost, \.held, \.pace, \.horse, \.crowd] where dice.uniform() < 0.35 { o[keyPath: path] *= exp(0.3 * dice.normal()) }
            Wargame.odds = o
            let now = truth()
            if now > best { best = now } else { Wargame.odds = was }
        }
        return "\(Wargame.odds)"
    }
}
