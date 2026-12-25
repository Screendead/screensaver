import Foundation
import simd

/// How a battle on the table came out.
package struct Outcome {
    /// What will to fight each side has left.
    package var will: [Float], victor: Int?, seconds: Float
    /// How it ended: a seat taken, or an army broken.
    package var how = ""
    /// What side `s` made of it.
    package func score(_ s: Int) -> Float {
        will[s] - (will.indices.filter { $0 != s }.map { will[$0] }.max() ?? 0) + (victor.map { $0 == s ? 0.35 : -0.35 } ?? 0)
    }
}

/// Fields for the table: smaller than the saver's, and each used for a few battles before it is thrown away.
package struct Table {
    let field: Field, lie: Lie, atlas: Atlas
    package init(_ seed: UInt32, size: SIMD2<Int> = SIMD2(864, 560), era: Era = .powder, action: Action = .battle) {
        field = Field(seed: seed, size: size, for: Engagement(Wish(era: era, action: action), seed: seed))
        lie = Lie(field)
        atlas = Atlas(field, sides: 2, router: Router(field.ways))
    }
    /// Fights a battle through between these minds, the first in the first camp, for at most `limit` seconds, while `watch` looks on.
    package func play(_ minds: [Minds], men: Int = 11000, seed: UInt32, limit: Float = 240, wits: [Wit]? = nil, watch: ((Command) -> Void)? = nil) -> Outcome {
        let c = command(minds, men: men, seed: seed, wits: wits ?? minds.map { _ in .rash }), r = Reckoning(c)
        while c.time < limit, c.victor == nil { r.tick(); watch?(c) }
        return Outcome(will: c.will, victor: c.victor, seconds: c.time, how: c.victor == nil ? "open" : c.seats.contains { $0.fell != nil } ? "seat" : "army")
    }
    package func command(_ minds: [Minds], men: Int = 11000, seed: UInt32, wits: [Wit]) -> Command {
        let c = Command(field: field, houses: minds.map { _ in House(name: "", hue: 0, genome: []) }, minds: minds, men: men, seed: seed, units: nil, lie: lie, router: Router(field.ways), wits: wits, atlas: minds.count == 2 ? atlas : nil)
        c.unseen = true
        return c
    }
}

/// What a house is known for: how it leans among the arms, foot, rifles, horse, guns and light troops.
package struct Bent {
    package let arms: [Float]
    package static let of: [String: Bent] = [
        "Rosalind": Bent(arms: [-0.4, -0.5, 1.4, -0.4, 0.2]), "Vesper": Bent(arms: [0, 0, 0, 0, 0]), "Indigo": Bent(arms: [-0.4, 1.4, -0.4, 0, 0.3]), "Cobalt": Bent(arms: [1.4, -0.3, -0.6, 0, -0.4]),
        "Cyane": Bent(arms: [0, -0.4, -0.5, 1.4, 0]), "Viridian": Bent(arms: [-0.3, 0.5, -0.2, -0.6, 1.8]), "Citrine": Bent(arms: [-0.8, -0.2, 1, 0.9, 0.2]), "Ember": Bent(arms: [0.9, -0.7, -0.6, 1, -0.5]),
    ]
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

    /// Someone to learn to beat: every pair then tries itself against him.
    private let master: [Float]?
    /// The weights that may change, and the arms a house may bring.
    private let free: [Int], arms: [ClosedRange<Float>]?

    /// A house keeps to its `bent`, give or take `leeway`. `only`: the weights this is about, if not all.
    package init(_ genome: [Float], seed: UInt32, master: [Float]? = nil, bent: Bent? = nil, leeway: Float = 0, only: [Int]? = nil) {
        (self.genome, self.seed, self.master) = (genome, seed, master)
        free = (only ?? Array(genome.indices)).filter { bent == nil || leeway > 0 || !Minds.arms.contains($0) }
        arms = bent?.arms.map { $0 - leeway...$0 + leeway }
        m = Array(repeating: 0, count: genome.count)
        v = m
        muster()
    }
    private func muster() {
        for (i, r) in zip(Minds.arms, arms ?? []) { genome[i] = min(max(genome[i], r.lowerBound), r.upperBound) }
    }

    package struct Term { package var margin: Float, seconds: Float, decided: Float, step: Float }

    /// `pairs` of opposite changes to the genome, each tried in two battles with the camps exchanged.
    package func term(pairs: Int, fields: Int, threads: Int) -> Term {
        let count = genome.count, base = seed &+ UInt32(truncatingIfNeeded: generation &* 7919)
        let tables = School.tables(fields, base &* 31, threads)
        var change = [Float](repeating: 0, count: count), sum: Float = 0, seconds: Float = 0, decided: Float = 0
        let lock = NSLock(), now = genome, old = past, master = master
        DispatchQueue.concurrentPerform(iterations: threads) { t in
            var mine = [Float](repeating: 0, count: count), total: Float = 0, time: Float = 0, done: Float = 0
            for p in stride(from: t, to: pairs, by: threads) {
                var d = Dice(base, UInt32(p) &+ 1000)
                var e = [Float](repeating: 0, count: count)
                for i in self.free { e[i] = d.normal() }
                let more = Minds(zip(now, e).map { $0 + self.spread * $1 }), less = Minds(zip(now, e).map { $0 - self.spread * $1 })
                let table = tables[p % fields], s = d.bits32()
                var margin: Float = 0
                func note(_ o: Outcome) { time += o.seconds; done += o.victor == nil ? 0 : 1 }
                if let other = master ?? (p % 4 == 3 && !old.isEmpty ? old[Int(s % UInt32(old.count))] : nil) {
                    // Against someone else, or a former self: the two in turn, and from the same camp.
                    let rival = Minds(other), side = Int(s >> 16) & 1
                    let a = table.play(side == 0 ? [more, rival] : [rival, more], seed: s), b = table.play(side == 0 ? [less, rival] : [rival, less], seed: s)
                    margin = (a.score(side) - b.score(side)) / 2
                    note(a); note(b)
                } else if p % 8 == 5 {
                    // Four armies on one field, two of each.
                    let a = table.play([more, less, more, less], men: 7000, seed: s), b = table.play([less, more, less, more], men: 7000, seed: s)
                    margin = (a.score(0) + a.score(2) - a.score(1) - a.score(3) + b.score(1) + b.score(3) - b.score(0) - b.score(2)) / 8
                    note(a); note(b)
                } else {
                    let a = table.play([more, less], seed: s), b = table.play([less, more], seed: s)
                    margin = (a.score(0) + b.score(1)) / 2
                    note(a); note(b)
                }
                total += abs(margin)
                for i in self.free { mine[i] += margin * e[i] }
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
        for i in free {
            let g = change[i] / (Float(pairs) * spread)
            m[i] = b1 * m[i] + (1 - b1) * g
            v[i] = b2 * v[i] + (1 - b2) * g * g
            let step = pace * (m[i] / c1) / ((v[i] / c2).squareRoot() + 1e-6) - pace * 0.002 * genome[i]
            genome[i] += step
            moved += step * step
        }
        muster()
        if generation % 10 == 1 { past.append(genome); if past.count > 24 { past.remove(at: 1 + Int(base) % (past.count - 2)) } }
        return Term(margin: sum / Float(pairs), seconds: seconds / Float(2 * pairs), decided: decided / Float(2 * pairs), step: moved.squareRoot())
    }

    private static func tables(_ count: Int, _ seed: UInt32, _ threads: Int) -> [Table] {
        var made = [Table?](repeating: nil, count: count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: threads) { t in
            for i in stride(from: t, to: count, by: threads) { let new = Table(seed &+ UInt32(i) &* 104_729 &+ 1); lock.lock(); made[i] = new; lock.unlock() }
        }
        return made.map { $0! }
    }

    /// Sets two genomes against each other on `battles` fresh fields, from either camp in turn: how many of them the first wins, how many end
    /// undecided, and its mean margin.
    package static func trial(_ a: [Float], _ b: [Float], battles: Int, seed: UInt32, threads: Int, era: Era = .powder, whole: Bool = false) -> (won: Int, open: Int, margin: Float, seconds: Float) {
        let lock = NSLock(), one = Minds(a), two = Minds(b)
        var won = 0, open = 0, margin: Float = 0, seconds: Float = 0
        DispatchQueue.concurrentPerform(iterations: threads) { t in
            for i in stride(from: t, to: battles, by: threads) {
                let side = i % 2, o = Table(seed &+ UInt32(i / 2) &* 7717, size: whole ? SIMD2(1728, 1120) : SIMD2(864, 560), era: era).play(side == 0 ? [one, two] : [two, one], men: whole ? 50000 : 11000, seed: seed &+ UInt32(i))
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
