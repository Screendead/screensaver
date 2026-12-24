import Foundation
import Strata
import StrataCore
import simd

/// What the war in the air is worth to an army, on the staff's table: one side flies and the other does not; and beside it one side is a corps short and nobody flies.
func sky() {
    let n = a.count == 200 ? 24 : a.count, era = a.era ?? .worldWar, lock = NSLock()
    var won = [0, 0], margin = [Float(0), 0], seconds: Float = 0
    DispatchQueue.concurrentPerform(iterations: min(a.threads, 4)) { t in
        for i in stride(from: t, to: 2 * n, by: min(a.threads, 4)) {
            let test = i % 2, side = (i / 2) % 2, seed = a.seed &+ UInt32(i / 4) &* 31, e = Engagement(Wish(era: era, action: era == .greatWar ? .trenches : .battle), seed: seed)
            let field = Field(seed: seed, size: SIMD2(1728, 1120), landform: a.landform, for: e), h = League().houses[1]
            let c = Command(field: field, houses: [h, h], men: Command.men(2), seed: seed, wit: .quick)
            for s in 0...1 where test == 1 || s != side { c.skies?.ground(s) }
            if test == 1, let last = c.units.filter({ $0.side != side && $0.arm == .foot && !$0.phantom }).map(\.corps).max() { for k in c.units.indices where c.units[k].side != side && c.units[k].corps == last { c.units[k].report.men = 0 } }
            let r = Reckoning(c)
            func left(_ s: Int) -> Float { c.units.reduce(0) { $0 + ($1.side == s && !$1.phantom ? $1.strength : 0) } }
            let had = SIMD2(left(side), left(1 - side))
            while c.victor == nil, c.time < 260 { r.tick() }
            lock.lock()
            if c.victor == side { won[test] += 1 }
            margin[test] += (left(side) / had.x - left(1 - side) / had.y) / Float(n)
            seconds += c.time / Float(2 * n)
            lock.unlock()
        }
    }
    print("\(era.rawValue): " + String(format: "who alone flies wins %d of %d, margin %+.2f; who has a corps more wins %d of %d, margin %+.2f; %.0f s a battle", won[0], n, margin[0], won[1], n, margin[1], seconds))
}
