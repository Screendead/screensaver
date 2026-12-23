import Foundation
import simd

/// The armies on a field as their commanders see them, by units. Someone else counts the men: the soldiers on the GPU, or the staff's
/// own reckoning when it only plays the battle through. What it returns are posts for the men to keep to.
package final class Command {
    /// The places each unit's post was last at, newest first, `apart` units from each to the next: a column marches along them.
    package static let trail = 32, apart: Float = 6
    package static let most = 512

    package let field: Field, sides: Int, seed: UInt32
    package let units: UnsafeMutableBufferPointer<Unit>
    package private(set) var posts: [Post], trails: [SIMD2<Float>]
    /// Whether anyone commands. If not, units do as whoever set them up tells them, for trials.
    package var staffed = true
    package private(set) var time: Float = 0
    /// Which sides have lost, and who has won.
    package private(set) var beaten: [Bool], victor: Int?
    /// Since the last advance.
    package internal(set) var signals: [Signal] = [], strikes: [Strike] = []
    package internal(set) var officers: [Officer] = []
    package let houses: [House]
    /// Where each side's broken men run.
    package let homes: [SIMD2<Float>]
    private var began: [Float]
    var dice: Dice
    let staffs: [Staff], lie: Lie, router: Router

    /// `men`: about how many a side brings. Or the `units` given, for trials. `lie` and `router` may be shared by battles on one field, one
    /// after another.
    package convenience init(field: Field, houses: [House], men: Int, seed: UInt32, units: [Unit]? = nil) {
        self.init(field: field, houses: houses, minds: houses.map { Minds($0.genome) }, men: men, seed: seed, units: units, lie: Lie(field), router: Router(field.ways))
    }
    init(field: Field, houses: [House], minds: [Minds], men: Int, seed: UInt32, units given: [Unit]?, lie: Lie, router: Router) {
        self.field = field
        self.houses = houses
        self.lie = lie
        self.router = router
        self.seed = seed
        sides = minds.count
        dice = Dice(seed, 7)
        beaten = Array(repeating: false, count: sides)
        homes = (0..<minds.count).map { let c = field.camps[$0]; return simd_clamp(c.at - c.face * 900, SIMD2(8, 8), SIMD2<Float>(field.size) - 8) }
        let armies = given.map { [($0, [])] } ?? minds.enumerated().map { Command.army($0, $1, men: men) }
        var all: [Unit] = [], staffs: [Staff] = []
        let count = armies.reduce(0) { $0 + $1.0.count }
        for (s, (units, corps)) in armies.enumerated() where given == nil {
            let staff = Staff(side: s, minds: minds[s], field: field, units: count)
            officers.append(Officer(at: field.camps[s].at, side: s, rank: 0, corps: -1))
            for c in corps {
                staff.raise(Corps(units: (c.units.lowerBound + all.count)..<(c.units.upperBound + all.count), horse: c.horse, phantom: c.phantom, marshal: officers.count))
                officers.append(Officer(at: field.camps[s].at, side: s, rank: 1, corps: staffs.reduce(staff.corps.count - 1) { $0 + $1.corps.count }))
            }
            staffs.append(staff)
            all += units
        }
        if let given { all = given }
        self.staffs = staffs
        var first = 0
        units = .allocate(capacity: all.count)
        for (i, u) in all.enumerated() {
            var v = Unit(side: u.side, corps: u.corps, arm: u.arm, men: u.men, first: first, at: u.at, face: u.face, shape: u.shape)
            v.phantom = u.phantom
            (units.baseAddress! + i).initialize(to: v)
            first += u.men
        }
        soldiers = first
        began = Array(repeating: 0, count: minds.count)
        posts = Array(repeating: Post(), count: all.count)
        trails = Array(repeating: .zero, count: all.count * Command.trail)
        for u in all where !u.phantom { began[u.side] += Float(u.men) * u.arm.worth }
        for s in staffs { deploy(s) }
        settle()
    }
    deinit { units.deallocate() }
    package let soldiers: Int

    /// Posts and trails for units that have just been put where they are.
    private func settle() {
        for i in units.indices {
            for k in 0..<Command.trail { trails[i * Command.trail + k] = units[i].at - units[i].face * Float(k) * Command.apart }
            post(i)
        }
    }

    /// All that its next tick depends on beside the field, to be put away and taken up again.
    private struct Kept: Codable {
        var units: [Unit], trails: [SIMD2<Float>], time: Float, beaten: [Bool], victor: Int?, officers: [Officer], houses: [House], began: [Float], dice: Dice, seed: UInt32, staffs: [Staff.Kept]
    }
    package var kept: Data? {
        let e = PropertyListEncoder()
        e.outputFormat = .binary
        return try? e.encode(Kept(units: Array(units), trails: trails, time: time, beaten: beaten, victor: victor, officers: officers, houses: houses, began: began, dice: dice, seed: seed,
                                  staffs: staffs.map(\.kept)))
    }
    package convenience init?(field: Field, kept: Data) {
        guard let k = try? PropertyListDecoder().decode(Kept.self, from: kept) else { return nil }
        self.init(field: field, kept: k)
    }
    private init(field: Field, kept k: Kept) {
        (self.field, houses, seed, dice) = (field, k.houses, k.seed, k.dice)
        (lie, router, sides) = (Lie(field), Router(field.ways), k.houses.count)
        (time, beaten, victor, officers, began, trails) = (k.time, k.beaten, k.victor, k.officers, k.began, k.trails)
        homes = (0..<k.houses.count).map { let c = field.camps[$0]; return simd_clamp(c.at - c.face * 900, SIMD2(8, 8), SIMD2<Float>(field.size) - 8) }
        units = .allocate(capacity: k.units.count)
        _ = units.initialize(from: k.units)
        soldiers = k.units.last.map { $0.first + $0.men } ?? 0
        posts = Array(repeating: Post(), count: k.units.count)
        staffs = zip(k.houses, k.staffs).enumerated().map { s, h in
            let staff = Staff(side: s, minds: Minds(h.0.genome), field: field, units: k.units.count)
            staff.kept = h.1
            return staff
        }
        for s in staffs { for c in s.corps.indices { router.distances(to: s.corps[c].objective, into: s.far[c]) } }
        for s in staffs { gather(s); chart(s) }
        for i in units.indices { post(i) }
    }

    /// `dt` seconds of command, on what the units last reported.
    package func advance(by dt: Float, _ reports: [Report]) {
        let was = time
        time += dt
        signals.removeAll(keepingCapacity: true)
        strikes.removeAll(keepingCapacity: true)
        for i in units.indices { units[i].report = reports[i] }
        count()
        // Everyone in command thinks every so often, and no two at once.
        func due(_ every: Float, _ phase: Int) -> Bool { let p = Float(phase) * 0.618; return ((time / every + p).rounded(.down)) != ((was / every + p).rounded(.down)) }
        if victor == nil {
            for s in staffs where !beaten[s.side] {
                if due(0.5, s.side) || was == 0 { look(s); gather(s); chart(s) }
                lead(s, dt)
                for c in s.corps.indices where !s.corps[c].units.isEmpty {
                    if due(9, c + 7 * s.side) || was == 0 { general(s, c) }
                    if due(6, c + 5 * s.side) || was == 0 { marshal(s, c) }
                    for i in s.corps[c].units where units[i].report.men >= 1 {
                        if due(1.6, i) || was == 0 { captain(s, c, i) }
                        if units[i].drill.range > 0, due(0.5, i) { aim(s, i) }
                    }
                }
                cunning(s, dt)
            }
        }
        for i in units.indices {
            if units[i].report.men > 0 { march(i, dt) }
            post(i)
        }
    }

    /// A side is beaten when little of it is left, or when it is clearly the smaller part of what there was.
    private func count() {
        var left = Array(repeating: Float(0), count: sides)
        for u in units where !u.phantom { left[u.side] += u.report.men * u.arm.worth }
        let most = left.max() ?? 0
        for s in 0..<sides where !beaten[s] {
            let part = left[s] / max(began[s], 1)
            if part < 0.12 || part < 0.33 && left[s] < 0.4 * most { beaten[s] = true }
        }
        let standing = (0..<sides).filter { !beaten[$0] }
        if standing.count == 1 { victor = standing[0] }
    }

    /// The post goes on along its way, no faster than its men can follow, and at the end of it turns the way it is to look.
    private func march(_ i: Int, _ dt: Float) {
        let u = units.baseAddress! + i
        let lag = simd_distance(u.pointee.report.at, u.pointee.middle)
        func turn(_ to: SIMD2<Float>, _ rate: Float) {
            let t = simd_mix(u.pointee.face, to, SIMD2(repeating: min(dt * rate, 1)))
            u.pointee.face = simd_length(t) > 0.05 ? simd_normalize(t) : to
        }
        var left = pace(u.pointee) * max(field.going[field.index(u.pointee.at)], 0.35) * min(max(1.4 - lag / 40, 0), 1) * dt
        let nimble: Float = u.pointee.shape == .column ? 4 : u.pointee.arm == .horse ? 2 : 1.6
        if u.pointee.way.isEmpty { turn(u.pointee.look, 1.6) }
        while left > 0, let next = u.pointee.way.first {
            let go = next - u.pointee.at, far = simd_length(go)
            if far > 0.01 { turn(go / far, nimble) }
            if far <= left { u.pointee.at = next; u.pointee.way.removeFirst(); left -= far } else { u.pointee.at += go / far * left; left = 0 }
        }
        let at = u.pointee.at, first = i * Command.trail
        trails.withUnsafeMutableBufferPointer { t in
            while simd_distance(t[first], at) >= Command.apart {
                let next = t[first] + simd_normalize(at - t[first]) * Command.apart
                for k in stride(from: Command.trail - 1, to: 0, by: -1) { t[first + k] = t[first + k - 1] }
                t[first] = next
            }
        }
    }
    func pace(_ u: Unit) -> Float { u.charges ? u.drill.rush : u.drill.pace * (u.shape == .column ? 1.25 : u.shape == .ring ? 0.6 : 1) }

    private func post(_ i: Int) {
        let u = units[i], o = u.order(max(u.report.men, 1))
        var p = Post()
        (p.at, p.face, p.files, p.gap) = (u.at, u.face, o.files, o.gap)
        p.pace = pace(u) * 1.25
        if let t = u.target { (p.aim, p.around) = (units[t].report.at, units[t].report.spread) }
        (p.side, p.arm, p.shape, p.men, p.first, p.colours) = (UInt32(u.side), u.arm.rawValue, u.shape.rawValue, UInt32(u.men), UInt32(u.first), UInt32(u.colours))
        p.flags = (u.charges ? Post.charge : 0) | (u.holdsFire ? Post.holdFire : 0) | (u.phantom ? Post.phantom : 0) | (u.seen || !staffed ? 0 : Post.hidden)
            | (beaten[u.side] ? Post.beaten : 0) | (victor == u.side ? Post.victor : 0)
        posts[i] = p
    }
}
