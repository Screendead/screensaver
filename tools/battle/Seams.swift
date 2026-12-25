import Foundation
import Metal
import Strata
import StrataCore
import simd

/// Whether the picture runs on from tick to tick. What is seen as a tick ends has to be what is seen as the next one begins: whatever differs between the two jumps, eight times a second
/// in a battle. Beside it stands how much the picture changes in the next frame of a hundred and twenty a second, which is honest motion. The camera is without its grain, which is new
/// thirty times a second.
func seams() {
    guard let device, let gpu = GPU(device: device, library: "Battle") else { print("no GPU, or no Battle.metallib beside me"); exit(1) }
    let out = target(a.size), views = a.whole ? Optic.allCases : [a.optic]
    for action in Action.allCases where (a.action ?? action) == action { for era in action.ready where (a.era ?? era) == era {
        guard let t = Theatre(gpu: gpu, seed: a.seed, aspect: Double(a.size.x) / Double(a.size.y), wish: Wish(era: era, action: action, armies: action == .battle ? a.armies : nil), league: a.league, overrides: a.set.merging(["grain": 0]) { $1 }, curtain: true) else { continue }
        func seen(_ view: Optic, at ticks: Double) -> [UInt8] {
            t.run(to: ticks / Double(Battle.rate))
            t.optic = view
            let cb = t.queue.makeCommandBuffer()!
            t.draw(cb, display: Int(view.number), into: out, headroom: a.headroom, fixed: fixed)
            cb.commit()
            cb.waitUntilCompleted()
            return pixels(out)
        }
        for from in a.times == [30] ? [busy(action)] : a.times.sorted() {
            t.run(to: from)
            var jumps: [Optic: [Double]] = [:], goes: [Optic: [Double]] = [:], worst: (Double, [UInt8], [UInt8])?
            for n in t.fight.n..<t.fight.n + a.count { autoreleasepool {
                guard t.fight.victor == nil else { return }
                let before = views.map { seen($0, at: Double(n)) }, after = views.map { seen($0, at: Double(n) + 1e-3) }
                for (k, view) in views.enumerated() {
                    let jump = apart(before[k], after[k])
                    jumps[view, default: []].append(jump)
                    goes[view, default: []].append(apart(after[k], seen(view, at: Double(n) + Double(t.fight.pace) / 120)))
                    if jump > worst?.0 ?? 0 { worst = (jump, before[k], after[k]) }
                }
            } }
            for view in views {
                guard let s = jumps[view]?.sorted(), let g = goes[view]?.sorted() else { print("\(action.rawValue) \(era.rawValue): over before \(Int(from)) s"); break }
                print("\(action.rawValue) \(era.rawValue) \(view.rawValue)".padding(toLength: 30, withPad: " ", startingAt: 0)
                    + String(format: "at %3.0f s  a tick jumps by %.3f, the worst of %d by %.3f; a frame goes %.3f", from, s[s.count / 2], s.count, s.last!, g[g.count / 2]))
            }
            guard !a.file.isEmpty, let (_, before, after) = worst else { continue }
            var by = before
            for i in 0..<by.count { by[i] = i & 3 == 3 ? 255 : UInt8(min(abs(Int(before[i]) - Int(after[i])) * 4, 255)) }
            for (px, which) in [(before, "before"), (after, "after"), (by, "by")] { png(px, a.size, a.file.replacingOccurrences(of: ".png", with: "_\(which).png")) }
        }
    } }
}
/// When there is most going on, in seconds of the fight.
private func busy(_ action: Action) -> Double {
    switch action { case .battle: 186; case .siege: 118; case .trenches: 40; case .streets: 22; case .sea: 65; case .raid, .rescue: 122 }
}
/// The mean difference of two pictures, in steps of 255.
private func apart(_ a: [UInt8], _ b: [UInt8]) -> Double {
    var sum = 0
    a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in for i in 0..<a.count where i & 3 != 3 { sum += abs(Int(a[i]) - Int(b[i])) } } }
    return Double(sum) / Double(a.count / 4 * 3)
}
