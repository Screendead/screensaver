import Foundation
import simd

/// How a battle on the table came out.
package struct Outcome {
    /// Of each side: what part of its strength is left, and what part of the places worth holding it holds.
    package var left: [Float], held: [Float], victor: Int?, seconds: Float
    /// What side `s` made of it: what it kept, less what its enemies kept, and the ground.
    package func score(_ s: Int) -> Float {
        let others = left.indices.filter { $0 != s }, n = Float(others.count)
        return left[s] - others.reduce(0) { $0 + left[$1] } / n + 0.3 * (held[s] - others.reduce(0) { $0 + held[$1] } / n) + (victor.map { $0 == s ? 0.35 : -0.35 } ?? 0)
    }
}

/// Fields for the table: smaller than the saver's, and each used for a few battles before it is thrown away.
package struct Table {
    let field: Field, lie: Lie
    package init(_ seed: UInt32) {
        field = Field(seed: seed, size: SIMD2(864, 560))
        lie = Lie(field)
    }
    /// Fights a battle through between these minds, the first in the first camp, for at most `limit` seconds.
    package func play(_ minds: [Minds], men: Int = 11000, seed: UInt32, limit: Float = 240) -> Outcome {
        let c = Command(field: field, houses: minds.map { _ in House(name: "", hue: 0, genome: []) }, minds: minds, men: men, seed: seed, units: nil, lie: lie, router: Router(field.ways))
        let r = Reckoning(c), whole = c.staffs.map(\.strength)
        while c.time < limit, c.victor == nil { r.tick() }
        for s in c.staffs { c.gather(s); c.chart(s) }
        return Outcome(left: zip(c.staffs, whole).map { c.beaten[$0.0.side] ? 0 : $0.0.strength / $0.1 }, held: c.staffs.map { c.beaten[$0.side] ? 0 : $0.held }, victor: c.victor, seconds: c.time)
    }
}

/// Schools minds by setting them against themselves: the same genome a little more one way against a little more the other, battle after
/// battle, each on ground neither has seen, and a step towards whatever won.
package final class School {
    package private(set) var genome: [Float]
    package private(set) var generation = 0
    /// Minds as they were, which a pupil must not forget how to beat.
    private var past: [[Float]] = []
    private var m: [Float], v: [Float]
    private let seed: UInt32
    package var spread: Float = 0.08, pace: Float = 0.02

    package init(_ genome: [Float], seed: UInt32) {
        self.genome = genome
        self.seed = seed
        m = Array(repeating: 0, count: genome.count)
        v = m
    }

    package struct Term { package var margin: Float, seconds: Float, decided: Float, step: Float }

    /// `pairs` of opposite changes to the genome, each tried in two battles with the camps exchanged.
    package func term(pairs: Int, fields: Int, threads: Int) -> Term {
        let count = genome.count, base = seed &+ UInt32(truncatingIfNeeded: generation &* 7919)
        var tables = [Table?](repeating: nil, count: fields)
        School.spread(fields, threads) { i, store in store { tables[i] = $0 } (Table(base &* 31 &+ UInt32(i) &* 104_729 &+ 1)) }
        var change = [Float](repeating: 0, count: count), sum: Float = 0, seconds: Float = 0, decided: Float = 0
        let lock = NSLock(), now = genome, old = past
        DispatchQueue.concurrentPerform(iterations: threads) { t in
            var mine = [Float](repeating: 0, count: count), total: Float = 0, time: Float = 0, done: Float = 0
            for p in stride(from: t, to: pairs, by: threads) {
                var d = Dice(base, UInt32(p) &+ 1000)
                let e = (0..<count).map { _ in d.normal() }
                let more = Minds(zip(now, e).map { $0 + self.spread * $1 }), less = Minds(zip(now, e).map { $0 - self.spread * $1 })
                let table = tables[p % fields]!, s = d.bits32()
                var margin: Float = 0
                func note(_ o: Outcome) { time += o.seconds; done += o.victor == nil ? 0 : 1 }
                if p % 4 == 3, !old.isEmpty {
                    // Against a former self, the two in turn and from the same camp.
                    let rival = Minds(old[Int(s % UInt32(old.count))]), side = Int(s >> 16) & 1
                    let a = table.play(side == 0 ? [more, rival] : [rival, more], seed: s), b = table.play(side == 0 ? [less, rival] : [rival, less], seed: s)
                    margin = (a.score(side) - b.score(side)) / 2
                    note(a); note(b)
                } else {
                    let a = table.play([more, less], seed: s), b = table.play([less, more], seed: s)
                    margin = (a.score(0) + b.score(1)) / 2
                    note(a); note(b)
                }
                total += abs(margin)
                for i in 0..<count { mine[i] += margin * e[i] }
            }
            lock.lock()
            for i in 0..<count { change[i] += mine[i] }
            (sum, seconds, decided) = (sum + total, seconds + time, decided + done)
            lock.unlock()
        }
        // Adam's step, on the slope the pairs point out.
        generation += 1
        let b1: Float = 0.9, b2: Float = 0.99, c1 = 1 - pow(b1, Float(generation)), c2 = 1 - pow(b2, Float(generation))
        var moved: Float = 0
        for i in 0..<count {
            let g = change[i] / (Float(pairs) * spread)
            m[i] = b1 * m[i] + (1 - b1) * g
            v[i] = b2 * v[i] + (1 - b2) * g * g
            let step = pace * (m[i] / c1) / ((v[i] / c2).squareRoot() + 1e-6) - pace * 0.002 * genome[i]
            genome[i] += step
            moved += step * step
        }
        if generation % 10 == 1 { past.append(genome); if past.count > 24 { past.remove(at: 1 + Int(base) % (past.count - 2)) } }
        return Term(margin: sum / Float(pairs), seconds: seconds / Float(2 * pairs), decided: decided / Float(2 * pairs), step: moved.squareRoot())
    }

    /// `count` jobs on `threads` threads, each handing in what it made under a lock.
    private static func spread(_ count: Int, _ threads: Int, _ job: @escaping (Int, (@escaping (Table) -> Void) -> (Table) -> Void) -> Void) {
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: threads) { t in
            for i in stride(from: t, to: count, by: threads) { job(i) { keep in { made in lock.lock(); keep(made); lock.unlock() } } }
        }
    }

    /// Sets two genomes against each other on `battles` fresh fields, from either camp in turn: how many of them the first wins, how many end
    /// undecided, and its mean margin.
    package static func trial(_ a: [Float], _ b: [Float], battles: Int, seed: UInt32, threads: Int) -> (won: Int, open: Int, margin: Float, seconds: Float) {
        let lock = NSLock(), one = Minds(a), two = Minds(b)
        var won = 0, open = 0, margin: Float = 0, seconds: Float = 0
        DispatchQueue.concurrentPerform(iterations: threads) { t in
            for i in stride(from: t, to: battles, by: threads) {
                let side = i % 2, o = Table(seed &+ UInt32(i / 2) &* 7717).play(side == 0 ? [one, two] : [two, one], seed: seed &+ UInt32(i))
                lock.lock()
                if o.victor == side { won += 1 } else if o.victor == nil { open += 1 }
                margin += o.score(side) / Float(battles)
                seconds += o.seconds / Float(battles)
                lock.unlock()
            }
        }
        return (won, open, margin, seconds)
    }
}

extension Dice {
    mutating func bits32() -> UInt32 { UInt32(truncatingIfNeeded: bits() >> 16) }
}
