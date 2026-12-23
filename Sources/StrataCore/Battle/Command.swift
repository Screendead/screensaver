import Foundation
import simd

/// The armies on a field as their commanders see them, by units. Someone else counts the men: the soldiers on the GPU, or the staff's
/// own reckoning when it only plays the battle through. What it returns are posts for the men to keep to.
package final class Command {
    /// The places each unit's post was last at, newest first, `apart` units from each to the next: a column marches along them.
    package static let trail = 32, apart: Float = 6
    package static let most = 512

    package let field: Field, sides: Int, seed: UInt32
    package var units: [Unit] = []
    package private(set) var posts: [Post] = [], trails: [SIMD2<Float>] = []
    /// Whether anyone commands. If not, units do as whoever set them up tells them, for trials.
    package var staffed = true
    package private(set) var time: Float = 0
    /// Which sides have lost, and who has won.
    package private(set) var beaten: [Bool], victor: Int?
    /// Since the last advance.
    package private(set) var signals: [Signal] = [], strikes: [Strike] = []
    package private(set) var officers: [Officer] = []
    package let houses: [House]
    /// Where each side's broken men run.
    package let homes: [SIMD2<Float>]
    private var began: [Float]
    private var dice: Dice

    /// `men`: how many a side brings. Or the `units` given, for trials.
    package init(field: Field, houses: [House], men: Int, seed: UInt32, units: [Unit]? = nil) {
        self.field = field
        self.houses = houses
        sides = houses.count
        self.seed = seed
        dice = Dice(seed, 7)
        beaten = Array(repeating: false, count: sides)
        began = Array(repeating: 0, count: sides)
        homes = (0..<sides).map { let c = field.camps[$0]; return simd_clamp(c.at - c.face * 900, SIMD2(8, 8), SIMD2<Float>(field.size) - 8) }
        if let units {
            self.units = units
            for u in units { began[u.side] += Float(u.men) }
        } else {
            for s in 0..<sides { draw(up: s, men: men) }
        }
        posts = self.units.map { _ in Post() }
        trails = self.units.flatMap { u in (0..<Command.trail).map { u.at - u.face * Float($0) * Command.apart } }
        for i in self.units.indices { post(i) }
    }

    /// All that its next tick depends on beside the field, to be put away and taken up again.
    private struct Kept: Codable {
        var units: [Unit], trails: [SIMD2<Float>], time: Float, beaten: [Bool], victor: Int?, officers: [Officer], houses: [House], began: [Float], dice: Dice, seed: UInt32
    }
    package var kept: Data? {
        let e = PropertyListEncoder()
        e.outputFormat = .binary
        return try? e.encode(Kept(units: units, trails: trails, time: time, beaten: beaten, victor: victor, officers: officers, houses: houses, began: began, dice: dice, seed: seed))
    }
    package convenience init?(field: Field, kept: Data) {
        guard let k = try? PropertyListDecoder().decode(Kept.self, from: kept) else { return nil }
        self.init(field: field, houses: k.houses, men: 0, seed: k.seed, units: k.units)
        (trails, time, beaten, victor, officers, began, dice) = (k.trails, k.time, k.beaten, k.victor, k.officers, k.began, k.dice)
        for i in units.indices { post(i) }
    }

    package var soldiers: Int { units.last.map { $0.first + $0.men } ?? 0 }

    /// A side's order of battle, in its camp: corps side by side; in each riflemen before foot before guns, with horse on the wings.
    private func draw(up side: Int, men: Int) {
        let camp = field.camps[side], share: [(Arm, Float)] = [(.rifles, 0.22), (.foot, 0.60), (.horse, 0.14), (.guns, 0.003), (.rangers, 0.035)]
        let corps = max(2, min(6, men / 5000)), right = SIMD2(-camp.face.y, camp.face.x)
        for c in 0..<corps {
            let x = (Float(c) + 0.5) / Float(corps) - 0.5, wide = camp.width / Float(corps)
            var back: Float = 0
            for (arm, part) in share {
                let d = arm.drill, n = max(1, Int((part * Float(men) / Float(corps) / d.men).rounded()))
                let each = Unit(side: side, corps: c, arm: arm, men: Int(d.men), first: 0, at: .zero, face: camp.face).extent
                let abreast = max(1, Int(wide / (each.y * 2 + 8)))
                for i in 0..<n {
                    let row = i / abreast, in_row = min(abreast, n - row * abreast), file = (Float(i % abreast) - Float(in_row - 1) / 2) * (each.y * 2 + 8)
                    let at = camp.at + right * (x * camp.width + file) + camp.face * (camp.depth / 2 - back - Float(row) * (each.x + 8))
                    let s = field.ways.footing(simd_clamp(at, SIMD2(8, 8), SIMD2<Float>(field.size) - 8))
                    let there = field.going[field.index(at)] > 0 ? at : field.ways.stand[s]
                    units.append(Unit(side: side, corps: c, arm: arm, men: Int(d.men), first: soldiers, at: there, face: camp.face))
                    began[side] += d.men
                }
                back += Float((n + abreast - 1) / abreast) * (each.x + 8)
            }
        }
    }

    /// `dt` seconds of command, on what the units last reported.
    package func advance(by dt: Float, _ reports: [Report]) {
        time += dt
        signals.removeAll(keepingCapacity: true)
        strikes.removeAll(keepingCapacity: true)
        for i in units.indices { units[i].report = reports[i] }
        for s in 0..<sides where !beaten[s] {
            let left = units.reduce(Float(0)) { $0 + ($1.side == s && !$1.phantom ? $1.report.men : 0) }
            if left < 0.15 * began[s] { beaten[s] = true }
        }
        let standing = (0..<sides).filter { !beaten[$0] }
        if standing.count == 1 { victor = standing[0] }
        for i in units.indices where units[i].report.men > 0 {
            if staffed, Int(time * 2 + Float(i) * 0.37) != Int((time - dt) * 2 + Float(i) * 0.37) { decide(i) }
            march(i, dt)
        }
        for i in units.indices { post(i) }
    }

    /// Until there is a staff: go for the nearest enemy.
    private func decide(_ i: Int) {
        let u = units[i]
        let foes = units.indices.filter { units[$0].side != u.side && units[$0].report.men > 0 && !beaten[units[$0].side] }
        guard let foe = foes.min(by: { simd_distance_squared(units[$0].report.at, u.report.at) < simd_distance_squared(units[$1].report.at, u.report.at) }) else { units[i].way = []; return }
        let there = units[foe].report.at, d = simd_distance(there, u.report.at), range = u.drill.range
        units[i].target = range > 0 && d < range ? foe : nil
        units[i].charges = range == 0 && d < 90
        units[i].shape = d < 170 ? (u.arm == .horse ? .wedge : u.arm == .rangers ? .loose : u.arm == .rifles || u.arm == .guns ? .line : .block) : .column
        if range > 0, d < range * 0.85 {
            units[i].way = []
            units[i].face = simd_normalize(there - u.report.at)
        } else {
            units[i].way = d < 60 ? [there] : field.ways.way(from: u.at, down: field.ways.distances(to: [there]), most: 24)
        }
    }

    /// The post goes on along its way, no faster than its men can follow.
    private func march(_ i: Int, _ dt: Float) {
        var u = units[i]
        let lag = simd_distance(u.report.at, u.middle), d = u.drill
        var left = (u.charges ? d.rush : d.pace * (u.shape == .column ? 1.25 : 1)) * max(field.going[field.index(u.at)], 0.35) * min(max(1.3 - lag / 40, 0), 1) * dt
        while left > 0, let next = u.way.first {
            let go = next - u.at, far = simd_length(go)
            if far > 0.01 {
                let turn = simd_mix(u.face, go / far, SIMD2(repeating: min(dt * 4, 1)))
                if simd_length(turn) > 0.05 { u.face = simd_normalize(turn) } else { u.face = go / far }
            }
            if far <= left { u.at = next; u.way.removeFirst(); left -= far } else { u.at += go / far * left; left = 0 }
        }
        let first = i * Command.trail
        while simd_distance(trails[first], u.at) >= Command.apart {
            let next = trails[first] + simd_normalize(u.at - trails[first]) * Command.apart
            for k in stride(from: Command.trail - 1, to: 0, by: -1) { trails[first + k] = trails[first + k - 1] }
            trails[first] = next
        }
        units[i] = u
    }

    private func post(_ i: Int) {
        let u = units[i], d = u.drill, o = u.order(max(u.report.men, 1))
        var p = Post()
        (p.at, p.face, p.files, p.gap) = (u.at, u.face, o.files, o.gap)
        p.pace = (u.charges ? d.rush : d.pace * (u.shape == .column ? 1.25 : 1)) * 1.25
        if let t = u.target { (p.aim, p.around) = (units[t].report.at, units[t].report.spread) }
        (p.side, p.arm, p.shape, p.men, p.first, p.colours) = (UInt32(u.side), u.arm.rawValue, u.shape.rawValue, UInt32(u.men), UInt32(u.first), UInt32(u.colours))
        p.flags = (u.charges ? Post.charge : 0) | (u.holdsFire ? Post.holdFire : 0) | (u.phantom ? Post.phantom : 0)
            | (beaten[u.side] ? Post.beaten : 0) | (victor == u.side ? Post.victor : 0)
        posts[i] = p
    }
}
