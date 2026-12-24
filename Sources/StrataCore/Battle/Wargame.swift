import Foundation
import simd

/// One thing a corps is told: to go to a spot of the atlas, in this manner, and not to set out for it before `wait`, in seconds of the battle.
struct Leg: Codable, Equatable { var spot: Int32, kind: Scheme.Kind, wait: Float = 0 }

/// A corps as a counter on the general's map.
struct Counter {
    let side: Int, corps: Int
    /// The square it is in, and how far it has gone from there towards the next.
    var square: Int32, at: SIMD2<Float>, carry: Float = 0
    /// In battalions; batteries; units a second.
    var strength: Float, whole: Float, guns: Float, pace: Float
    /// `show`: nobody is there, and the first to touch it knows.
    var horse: Bool, show: Bool
    var nerve: Float = 1, face = SIMD2<Float>(), leg: Int32 = 0, busy: Float = 0, cut = false
}

/// A battle played through by corps on the general's map, in a fraction of a millisecond: enough to tell a good plan from a bad one, against whatever the
/// enemy may be up to. What a corps does to another here is fitted to what the staff's table says of the same armies (`foresee` in the workbench).
final class Wargame {
    /// How fast corps wear each other down, and how much worse it is to be struck from two sides, or to be cut off.
    struct Odds { var kill: Float = 0.030, fire: Float = 0.030, flank: Float = 1.0, shake: Float = 1.5, fright: Float = 0.016, lost: Float = 0.024, held: Float = 0.95, pace: Float = 0.72
        /// Horse against foot that looks at it, and how many battalions fight for every 70 units of front.
        var horse: Float = 0.8, crowd: Float = 1
    }
    nonisolated(unsafe) static var odds = Odds()

    static let legs = 5
    let atlas: Atlas, sides: Int
    init(_ atlas: Atlas) { (self.atlas, sides) = (atlas, atlas.sides) }

    /// Every plan there is to try, by number: for each corps of its side, `Wargame.legs` places, of which the first `count` are used.
    final class Book {
        let corps: Int
        private(set) var count = 0
        fileprivate let legs: UnsafeMutablePointer<Leg>, used: UnsafeMutablePointer<Int32>
        private let most: Int
        /// `corps`: the most that any side has.
        init(corps: Int, most: Int) {
            (self.corps, self.most) = (corps, most)
            legs = .allocate(capacity: most * corps * Wargame.legs)
            used = .allocate(capacity: most * corps)
            used.initialize(repeating: 0, count: most * corps)
        }
        deinit { legs.deallocate(); used.deallocate() }
        func add(_ plan: [[Leg]]) -> Int {
            precondition(count < most)
            for (c, l) in plan.enumerated() {
                used[count * corps + c] = Int32(min(l.count, Wargame.legs))
                for (k, leg) in l.prefix(Wargame.legs).enumerated() { legs[(count * corps + c) * Wargame.legs + k] = leg }
            }
            count += 1
            return count - 1
        }
    }

    /// What each side has made of it `seconds` after `now`, if each goes by the plan picked for it: 0 if they are even, above it for whoever is ahead.
    func play(_ start: [Counter], _ book: Book, _ pick: SIMD4<Int32>, from now: Float, seconds: Float, _ look: ((UnsafeMutableBufferPointer<Counter>) -> Void)? = nil) -> SIMD4<Float> {
        let n = start.count, o = Wargame.odds, seats = atlas.spots
        return withUnsafeTemporaryAllocation(of: Counter.self, capacity: n) { all in withUnsafeTemporaryAllocation(of: SIMD4<Float>.self, capacity: 2 * n) { sums in
            let u = all.baseAddress!, hurt = sums.baseAddress!, press = hurt + n
            _ = all.initialize(from: start)
            var threat = SIMD4<Float>(), out = SIMD4<Float>(), t = now, beat = 0
            let dt: Float = 1
            func reach(_ i: Int) -> Float { 34 + 17 * u[i].strength.squareRoot() }
            while t < now + seconds {
                for i in 0..<n { hurt[i] = .zero; press[i] = .zero; u[i].cut = beat % 4 == 0 ? false : u[i].cut }
                for i in 0..<n where u[i].strength > 0 {
                    for j in (i + 1)..<n where u[j].side != u[i].side && u[j].strength > 0 {
                        let d = u[j].at - u[i].at, square = simd_length_squared(d), r = reach(i) + reach(j)
                        if beat % 4 == 0 {
                            // Whoever stands on another's way home has cut him off.
                            let gap = square.squareRoot()
                            func cuts(_ a: Int, _ b: Int) { let home = atlas.far[u[b].side]; if !u[a].show, u[a].strength > 1.5, home[Int(u[b].square)] > 260, home[Int(u[a].square)] + gap < home[Int(u[b].square)] + 90 { u[b].cut = true } }
                            cuts(i, j)
                            cuts(j, i)
                        }
                        guard square < r * r else { continue }
                        if u[i].show || u[j].show { if u[i].show { u[i].strength = 0 }; if u[j].show { u[j].strength = 0 }; continue }
                        let gap = max(square.squareRoot(), 1), close = min((r - gap) / (0.45 * r), 1), way = d / gap
                        // No more of either can fight than there is room for between them.
                        let front = min(2 * min(reach(i), reach(j)), min(atlas.room[Int(u[i].square)], atlas.room[Int(u[j].square)]) + 40) / 70 * o.crowd
                        let a = min(u[i].strength, front) * close, b = min(u[j].strength, front) * close
                        hurt[j].x += o.kill * a * (u[i].horse && !u[j].horse ? o.horse : 1)
                        hurt[i].x += o.kill * b * (u[j].horse && !u[i].horse ? o.horse : 1)
                        press[i] += SIMD4(way.x * b, way.y * b, b, a)
                        press[j] += SIMD4(-way.x * a, -way.y * a, a, b)
                    }
                }
                for i in 0..<n where u[i].guns > 0 && u[i].strength > 0 && press[i].z == 0 {
                    var near = Float(560 * 560), best = -1
                    for j in 0..<n where u[j].side != u[i].side && u[j].strength > 0 { let d = simd_distance_squared(u[i].at, u[j].at); if d < near { near = d; best = j } }
                    if best >= 0 { hurt[best].x += o.fire * u[i].guns * exp2(-(near.squareRoot() - 200) / 180) }
                }
                for i in 0..<n where u[i].strength > 0 {
                    let book = (Int(pick[u[i].side]) * book.corps + u[i].corps, book), count = Int(book.1.used[book.0]), legs = book.1.legs + book.0 * Wargame.legs
                    let leg = legs[min(Int(u[i].leg), max(count - 1, 0))], p = press[i], fights = p.z > 0
                    // Struck from more than one side, or from behind.
                    var flank: Float = 0
                    if fights {
                        let from = SIMD2(p.x, p.y), whole = simd_length(from), way = whole > 0.01 ? from / whole : u[i].face
                        flank = min(1 - whole / p.z + 0.7 * max(-simd_dot(way, u[i].face), 0), 1.4)
                        let turned = u[i].face + (way - u[i].face) * 0.08
                        u[i].face = simd_length(turned) > 0.05 ? simd_normalize(turned) : way
                        u[i].busy += dt
                    } else { u[i].busy = 0 }
                    if !u[i].show {
                        let lost = min(hurt[i].x * (1 + o.flank * flank) * (leg.kind == .hold && u[i].leg == count - 1 ? o.held : 1) * dt, u[i].strength)
                        u[i].strength -= lost
                        u[i].nerve -= lost / u[i].whole * o.shake + (o.fright * flank + (u[i].cut ? o.lost : 0) - (fights || u[i].cut ? 0 : 0.012)) * dt
                        u[i].nerve = min(u[i].nerve, 1)
                        if u[i].nerve < 0.3 || u[i].strength < 0.2 * u[i].whole { u[i].strength = 0; continue }
                    }
                    guard count > 0 else { continue }

                    var pace = u[i].pace * o.pace, to = Int(leg.spot)
                    switch leg.kind {
                    case .lure where u[i].busy > 5 && u[i].leg + 1 < count, .feint where u[i].busy > 3 && u[i].leg + 1 < count: u[i].leg += 1; to = Int(legs[Int(u[i].leg)].spot)
                    case .reserve where !fights:
                        // To whoever is hardest pressed; if nobody is, he waits.
                        var worst: Float = 0.95, call = -1
                        for j in 0..<n where u[j].side == u[i].side && press[j].z > 0 { let even = press[j].w / press[j].z * u[j].nerve; if even < worst { worst = even; call = j } }
                        for j in 0..<n where u[j].side != u[i].side && !u[j].show && u[j].strength > 1 && simd_distance_squared(u[j].at, seats[u[i].side]) < 300 * 300 { call = -2 }
                        if call >= 0 {
                            let theirs = Int(pick[u[i].side]) * book.1.corps + u[call].corps
                            to = Int(book.1.legs[theirs * Wargame.legs + min(Int(u[call].leg), max(Int(book.1.used[theirs]) - 1, 0))].spot)
                        } else if call == -2 { to = u[i].side }
                    default: break
                    }
                    if fights { pace *= p.w > 2.4 * p.z ? 0.4 : leg.kind == .lure || leg.kind == .feint ? 0.7 : 0 }
                    guard t >= leg.wait, pace > 0 else { continue }
                    let far = atlas.far[to], next = atlas.next[to]
                    var left = pace * dt + u[i].carry, s = Int(u[i].square)
                    let was = u[i].at
                    while far[s] > 0 { let q = Int(next[s]), step = far[s] - far[q]; if step > left || q == s { break }; left -= step; s = q }
                    u[i].carry = far[s] > 0 ? min(left, 40) : 0
                    if s != Int(u[i].square) {
                        (u[i].square, u[i].at) = (Int32(s), atlas.stand[s])
                        let go = u[i].at - was
                        if !fights, simd_length(go) > 1 { u[i].face = simd_normalize(go) }
                    }
                    if far[s] < 50, u[i].leg + 1 < count, leg.kind != .lure, leg.kind != .feint { u[i].leg += 1 }
                }
                for s in 0..<sides where out[s] == 0 {
                    var foes: Float = 0, own: Float = 0
                    for i in 0..<n where u[i].strength > 0 && !u[i].show {
                        let d = simd_distance_squared(u[i].at, seats[s])
                        if u[i].side == s { if d < 150 * 150 { own += u[i].strength } } else if d < 110 * 110 { foes += u[i].strength }
                    }
                    threat[s] = foes > 0.8 && foes > 1.2 * own ? threat[s] + dt / 8 : max(threat[s] - dt / 12, 0)
                    if threat[s] >= 1 { out[s] = 1; for i in 0..<n where u[i].side == s { u[i].strength = 0 } }
                }
                t += dt
                beat += 1
                if out.sum() > Float(sides) - 1.5 { break }
            }
            look?(all)
            // What is left of each, how near it is to its enemies' seats and they to its own, and who holds the gates.
            var left = SIMD4<Float>(), whole = SIMD4<Float>(repeating: 1e-3), ground = SIMD4<Float>()
            for i in 0..<n where !u[i].show { left[u[i].side] += u[i].strength * (0.4 + 0.6 * u[i].nerve); whole[u[i].side] += u[i].whole }
            left /= whole
            for a in atlas.avenues {
                var there = SIMD4<Float>()
                for i in 0..<n where u[i].strength > 0 && !u[i].show { let d = simd_distance_squared(u[i].at, seats[a.gate]); if d < 260 * 260 { there[u[i].side] += u[i].strength } }
                if there.sum() > 0.5 { ground += there / there.sum() / Float(atlas.avenues.count) }
            }
            var worth = SIMD4<Float>()
            for s in 0..<sides {
                var best: Float = -1, hold: Float = 0, peril: Float = 0
                for k in 0..<sides where k != s { best = max(best, left[k]); hold = max(hold, ground[k]); peril = max(peril, out[k] == 1 ? 1 : threat[k]) }
                worth[s] = left[s] - best + 0.25 * (ground[s] - hold) + 0.6 * (peril - max(out[s], threat[s]))
            }
            return worth
        } }
    }
}
