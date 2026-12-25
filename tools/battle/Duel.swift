import Foundation
import Metal
import QuartzCore
import Strata
import StrataCore
import simd

// Trials: units scripted here, on ground made for them, with no one in command. Scenes to look at, and the table the staff's own reckoning
// of a battle is made from.

extension Arm {
    /// What fills it in the age asked for.
    var troop: Troop { let era = a.era ?? .powder; return era.troop(self) ?? era.troop(.foot)! }
    var drill: Drill { troop.drill }
}

/// What a trial is made of. `script` runs before every tick, with the seconds since it began.
struct Stage {
    var field: Field, units: [StrataCore.Unit], also: [Int: UInt32] = [:]
    var script: (Command, Float) -> Void = { _, _ in }

    init(_ size: SIMD2<Int>) { (field, units) = (Field(flat: size, a.era ?? .powder), []) }
    /// Its middle stands at `at`.
    @discardableResult mutating func add(_ side: Int, _ arm: Arm, _ shape: Shape, _ at: SIMD2<Float>, _ face: SIMD2<Float>, men: Int? = nil) -> Int { add(side, arm.troop, shape, at, face, men: men) }
    @discardableResult mutating func add(_ side: Int, _ troop: Troop, _ shape: Shape, _ at: SIMD2<Float>, _ face: SIMD2<Float>, men: Int? = nil) -> Int {
        var u = StrataCore.Unit(side: side, corps: 0, troop: troop, men: men ?? Int(troop.drill.men), first: units.last.map { $0.first + $0.men } ?? 0, at: at, face: face)
        u.shape = shape
        u.at = at + face * u.extent.x / 2
        u.report.at = at
        units.append(u)
        return units.count - 1
    }
    /// No one can stand where `solid` says so.
    mutating func block(_ solid: (SIMD2<Float>) -> Bool) {
        for i in field.going.indices {
            let p = (SIMD2<Float>(SIMD2(i % field.grid.x, i / field.grid.x)) + 0.5) * Float(Field.cell)
            if solid(p) { field.going[i] = 0; field.water[i] = 6 }
        }
        field.survey()
    }
    func trial() -> Trial {
        guard let device, let gpu = GPU(device: device, library: "Battle") else { print("no GPU, or no Battle.metallib beside me"); exit(1) }
        let houses = [League().houses[0], League().houses[5]], command = Command(field: field, houses: houses, men: 0, seed: a.seed, units: units)
        command.staffed = false
        let t = Trial(gpu: gpu, seed: a.seed, command: command, overrides: a.set)!
        t.battle.also = also
        return t
    }
}

/// Go for a unit: up to it, and hold the post where the fronts have met. Horse ride on through, and turn for another go.
func assault(_ c: Command, _ i: Int, _ foe: Int, charge: Bool = true, within: Float = 90) {
    let u = c.units[i], f = c.units[foe], far = simd_distance(u.report.at, f.report.at)
    guard u.report.men > 0, f.report.men > 0 else { c.units[i].way = []; c.units[i].charges = false; return }
    c.units[i].charges = charge && far < within + f.extent.x / 2 + u.extent.x / 2
    if u.arm == .horse {
        if u.way.isEmpty || far > 130 { c.units[i].way = [f.report.at + simd_normalize(f.report.at - u.at + 0.01) * 80] }
    } else { c.units[i].way = u.report.engaged > 0.04 ? [] : [f.report.at] }
}

func nearest(_ c: Command, _ i: Int, _ among: [Int]) -> Int? {
    func far(_ k: Int) -> Float { simd_distance_squared(c.units[k].report.at, c.units[i].report.at) }
    return among.min { far($0) < far($1) }
}

let east = SIMD2<Float>(1, 0), west = SIMD2<Float>(-1, 0), south = SIMD2<Float>(0, 1), north = SIMD2<Float>(0, -1)

let scenes: [String: () -> Stage] = [
    // Every shape, marching east, then wheeling south, then changing shape.
    "shapes": {
        var s = Stage(SIMD2(1200, 776))
        let men = [300, 200, 500, 500, 500, 300]
        for (i, x) in Shape.allCases.enumerated() { s.add(0, .foot, x, SIMD2(200 + Float(i % 2) * 460, 80 + Float(i / 2) * 150), east, men: men[i]) }
        s.add(0, .horse, .wedge, SIMD2(200, 530), east); s.add(0, .horse, .line, SIMD2(660, 530), east)
        s.add(1, .raiders, .loose, SIMD2(1160, 740), west)
        s.script = { c, t in
            for i in 0..<8 {
                let u = c.units[i]
                if t < 0.05 { c.units[i].way = [u.at + east * 200] }
                if abs(t - 18) < 0.02 { c.units[i].way = [u.at + SIMD2(70, 70), u.at + SIMD2(70, 160)] }
                if abs(t - 34) < 0.02 { c.units[i].shape = Shape.allCases[(i + 1) % 6] }
                if abs(t - 44) < 0.02 { c.units[i].shape = Shape.allCases[(i + 3) % 6] }
            }
        }
        return s
    },
    // A river with one bridge 18 wide, and a wall with a gap; units on both sides of it, in every shape, going through, some against the stream.
    "bridge": {
        var s = Stage(SIMD2(1200, 776))
        s.block { p in
            let river = abs(p.x - 600 - 60 * sin(p.y / 90)) < 16 && abs(p.y - 390) > 9
            let wall = abs(p.x - 900) < 4 && abs(p.y - 250) > 9 && p.y < 700
            return river || wall
        }
        for (i, x) in [Shape.block, .column, .line, .loose].enumerated() { s.add(0, .foot, x, SIMD2(230, 160 + Float(i) * 150), east) }
        s.add(0, .horse, .wedge, SIMD2(420, 640), east)
        s.add(0, .foot, .block, SIMD2(1060, 500), west)
        s.add(1, .raiders, .loose, SIMD2(1180, 750), west)
        s.script = { c, t in
            for i in 0..<6 where c.units[i].way.isEmpty {
                c.units[i].way = Route(c.field.ways.way(from: c.units[i].at, down: c.field.ways.distances(to: [i == 5 ? SIMD2(200, 390) : SIMD2(1040, 120 + Float(i) * 130)])))
            }
        }
        return s
    },
    "melee": {
        var s = Stage(SIMD2(600, 388))
        s.add(0, .foot, .block, SIMD2(200, 110), east); s.add(1, .foot, .block, SIMD2(400, 110), west)
        s.add(0, .foot, .line, SIMD2(200, 280), east, men: 400); s.add(1, .foot, .block, SIMD2(400, 280), west)
        s.script = { c, t in for i in 0..<4 { assault(c, i, i ^ 1) } }
        return s
    },
    // Horse at a line, at a block and at a ring.
    "horse": {
        var s = Stage(SIMD2(1000, 646))
        for (i, x) in [Shape.line, .block, .ring].enumerated() {
            s.add(1, .foot, x, SIMD2(640, 130 + Float(i) * 190), west, men: x == .line ? 300 : 500)
            s.add(0, .horse, .wedge, SIMD2(330, 130 + Float(i) * 190), east)
        }
        s.script = { c, t in for i in 0..<3 { assault(c, i * 2 + 1, i * 2, within: 200) } }
        return s
    },
    // Foot who go up to foot without a charge.
    "walk": {
        var s = Stage(SIMD2(600, 388))
        s.add(0, .foot, .line, SIMD2(200, 194), east); s.add(1, .foot, .line, SIMD2(370, 194), west)
        s.script = { c, t in assault(c, 0, 1, charge: false) }
        return s
    },
    "volley": {
        var s = Stage(SIMD2(600, 388))
        s.add(0, .rifles, .line, SIMD2(240, 194), east); s.add(1, .rifles, .line, SIMD2(350, 194), west)
        s.script = { c, t in (c.units[0].target, c.units[1].target) = (1, 0) }
        return s
    },
    "shells": {
        var s = Stage(SIMD2(1000, 646))
        s.add(0, .guns, .line, SIMD2(80, 200), east); s.add(0, .guns, .line, SIMD2(80, 440), east)
        s.add(1, .foot, .block, SIMD2(560, 200), west); s.add(1, .foot, .loose, SIMD2(560, 460), west)
        s.script = { c, t in (c.units[0].target, c.units[1].target) = (2, 3) }
        return s
    },
    // A rout that starts in the front of a mass, struck in its flank.
    "panic": {
        var s = Stage(SIMD2(1000, 646))
        for i in 0..<6 { s.add(1, .foot, .block, SIMD2(560 + Float(i % 2) * 60, 180 + Float(i / 2) * 100), west) }
        for i in 0..<4 { s.add(0, .foot, .block, SIMD2(330, 130 + Float(i) * 90), east) }
        s.add(0, .horse, .wedge, SIMD2(420, 560), SIMD2(0.8, -0.6)); s.add(0, .horse, .wedge, SIMD2(470, 590), SIMD2(0.7, -0.7))
        s.script = { c, t in
            for i in 6..<12 {
                if let f = nearest(c, i, (0..<6).filter { c.units[$0].report.men > 40 }) { assault(c, i, f, within: 200) } else { c.units[i].way = [] }
            }
        }
        return s
    },
    // Phantoms advance on a line; men in false colours walk up to a block and strike at 20 s.
    "tricks": {
        var s = Stage(SIMD2(1000, 646))
        s.add(1, .foot, .line, SIMD2(560, 200), west); s.add(0, .foot, .block, SIMD2(330, 200), east)
        s.add(1, .foot, .block, SIMD2(560, 480), west)
        s.add(0, .raiders, .loose, SIMD2(720, 420), west, men: 60)
        s.also = [1: Post.phantom]
        s.units[3].colours = 1
        s.script = { c, t in
            c.units[1].way = [SIMD2(620, 200)]
            if t < 20 { c.units[3].way = [SIMD2(600, 470)] } else { c.units[3].colours = 0; assault(c, 3, 2) }
        }
        return s
    },
    "clash": { clash() },
    // The clash with squares in it, over water: everything a soldier does that open ground does not ask of him. Run twice, it must print the same.
    "ford": {
        var s = clash()
        s.block { p in abs(p.x - 420 - 40 * sin(p.y / 70)) < 14 && Int(p.y) % 260 > 40 || abs(p.x - 1300) < 14 && Int(p.y) % 330 > 40 }
        let script = s.script
        s.script = { c, t in
            script(c, t)
            for i in c.units.indices where c.units[i].arm == .foot && i % 3 == 0 && t > 14 { c.units[i].shape = .ring }
        }
        return s
    },
]

/// Two armies of 50,000 on open ground, who go straight at each other line by line.
func clash() -> Stage {
    var s = Stage(SIMD2(1728, 1120))
    for side in 0..<2 {
        let face = side == 0 ? east : west, x0: Float = side == 0 ? 620 : 1108
        func row(_ arm: Arm, _ shape: Shape, _ back: Float, _ n: Int, _ from: Float = 40, _ to: Float = 1080) {
            for i in 0..<n { s.add(side, arm, shape, SIMD2(x0 - face.x * back, from + (Float(i) + 0.5) / Float(n) * (to - from)), face) }
        }
        row(.rangers, .loose, 0, 5)
        row(.rifles, .line, 40, 4); row(.rifles, .line, 75, 4); row(.rifles, .line, 110, 4)
        for k in 0..<5 { row(.foot, .block, 170 + Float(k) * 60, 13) }
        for k in 0..<4 { row(.horse, .wedge, 240 + Float(k) * 90, 2, -30, 60); row(.horse, .wedge, 240 + Float(k) * 90, 2, 1060, 1150) }
        row(.guns, .line, 490, 8)
        row(.foot, .block, 540, 13)
    }
    let half = s.units.count / 2
    s.script = { c, t in
        let live = c.units.indices.filter { c.units[$0].report.men > 0.1 * Float(c.units[$0].men) }
        for i in c.units.indices where Int(t * 30) % 15 == i % 15 {
            let u = c.units[i]
            guard let f = nearest(c, i, live.filter { c.units[$0].side != u.side }) else { c.units[i].way = []; c.units[i].target = nil; continue }
            let far = simd_distance(c.units[f].report.at, u.report.at), range = u.drill.range, k = i % half - 17
            // Each line of foot sets off a while after the one before it.
            let hold = u.arm == .foot ? Float(18 * min(k / 13, 5)) : u.arm == .horse ? 25 : 0
            if range > 0 {
                c.units[i].target = far < range ? f : nil
                c.units[i].way = far < range * 0.8 ? [] : [c.units[f].report.at]
            } else if t > hold { assault(c, i, f, within: u.arm == .horse ? 150 : 60) }
        }
    }
    return s
}

/// Plays a scene: into a film, or pictures at the times asked for, or a log, which tells of each unit with --marks 1.
func play(scene name: String) {
    if name == "fair" { return fair() }
    if name == "keeps" { return keeps() }
    if name == "stuck" { return stuck() }
    if name == "cost" { return cost() }
    if name == "foot" || name == "rings" { return table() }
    if name == "cut" { return cutOff() }
    guard let make = scenes[name] ?? worksScenes[name] else { print("scenes: " + (Array(scenes.keys) + worksScenes.keys).sorted().joined(separator: ", ")); exit(2) }
    let stage = make(), t = stage.trial(), out = target(a.size), view = fixed ?? (SIMD2<Double>(stage.field.size) / 2, Double(stage.field.size.x))
    func tick() {
        if let away = a.away, t.battle.n == Int(away * 30) { t.renew() }
        stage.script(t.battle.command, t.battle.command.time)
        t.tick()
    }
    func log() {
        print(measure(t.battle.command), String(format: "%016llx", t.battle.likeness))
        guard a.marks else { return }
        let men = Dictionary(grouping: t.battle.people, by: \.unit)
        func stir(_ i: Int) -> Float { (men[i] ?? []).reduce(0) { $0 + $1.pace } / Float(max(men[i]?.count ?? 0, 1)) }
        for (i, u) in t.battle.command.units.enumerated() {
            print(String(format: "      %2d %@ %@ %3.0f in hand %3.0f run, %.0f from their place, spread %.0f, nerve %.2f, engaged %.2f, stirs %.2f", i, "\(u.arm)", "\(u.shape)", u.report.men, u.report.broken,
                         simd_distance(u.report.at, u.middle), u.report.spread, u.report.nerve, u.report.engaged, stir(i)))
        }
    }
    if a.file.hasSuffix(".mp4") {
        let per = max(a.fps / 30, 1), film = Film(a.file, a.size, fps: 30 * per)
        while t.battle.n < Int(a.from * 30) { autoreleasepool { tick() } }
        for _ in 0..<Int(a.secs * 30) { autoreleasepool {
            tick()
            for k in 1...per { t.draw(Float(k) / Float(per), into: out, fixed: view); film.add(pixels(out)) }
        } }
        film.end()
        log()
    } else if a.file.hasSuffix(".png") {
        for s in a.times.sorted() {
            while t.battle.n < Int(s * 30) { autoreleasepool { tick(); if t.battle.n > Int(s * 30) - 15 { t.draw(1, into: out, fixed: view) } } }
            png(pixels(out), a.size, a.file.replacingOccurrences(of: ".png", with: "_\(Int(s)).png"))
            log()
        }
    } else {
        var s = 0.0
        while s <= a.secs { while t.battle.n < Int(s * 30) { autoreleasepool { tick() } }; log(); s += a.every }
    }
}

// The table.

/// How each arm stands when it fights.
let habit: [Arm: Shape] = [.foot: .line, .rifles: .line, .horse: .wedge, .guns: .line, .rangers: .loose, .raiders: .loose]
let short: [Arm: String] = [.foot: "foot", .rifles: "rifles", .horse: "horse", .guns: "guns", .rangers: "rangers", .raiders: "raiders"]

/// Lanes one above another, each with a fight of its own, too far apart to disturb each other.
final class Lanes {
    private(set) var stage: Stage
    private var next: Float = 0
    private let high: Float, wide: Float, times = 3
    private var bouts: [(name: String, units: [Int], act: (Command, [Int], Float) -> Void)] = []
    init(_ bouts: Int, wide: Int, high: Int) {
        stage = Stage(SIMD2(wide, bouts * times * high / 16 * 16))
        (self.high, self.wide) = (Float(high), Float(wide))
    }
    /// Each bout is fought three times over. `set` places its units about the middle of a lane.
    func add(_ name: String, set: (inout Stage, SIMD2<Float>) -> [Int], act: @escaping (Command, [Int], Float) -> Void) {
        for _ in 0..<times {
            let units = set(&stage, SIMD2(wide / 2, next + high / 2))
            next += high
            bouts.append((name, units, act))
        }
    }
    /// Runs them all for so long; `watch` sees each bout after every tick, and its name.
    func run(_ secs: Float, watch: (Int, String, [StrataCore.Unit], Float) -> Void) {
        let bouts = bouts
        stage.script = { c, t in for b in bouts { b.act(c, b.units, t) } }
        let t = stage.trial(), c = t.battle.command
        while c.time < secs, c.victor == nil { autoreleasepool {
            stage.script(c, c.time)
            t.tick()
            if let v = c.victor { print("a verdict for side \(v) at \(c.time) s: what follows in these lanes is no trial"); return }
            for (i, b) in bouts.enumerated() { watch(i, b.name, b.units.map { c.units[$0] }, c.time) }
        } }
    }
}

/// What a unit does in a duel: those who shoot stand and shoot, the others go for their foe.
func engage(_ c: Command, _ i: Int, _ foe: Int) {
    if c.units[i].drill.range > 0 {
        c.units[i].target = c.units[foe].report.men > 0 && simd_distance(c.units[i].report.at, c.units[foe].report.at) < c.units[i].drill.range ? foe : nil
    } else { assault(c, i, foe, within: c.units[i].arm == .horse ? 200 : 90) }
}

enum Way: String { case walk = "at a walk, at a halt", head = "head-on", stand = "at a halt", flank = "flank", rear = "rear", uphill = "uphill" }

typealias Pair = (a: Arm, stands: Shape, b: Arm, as: Shape, way: Way)
func table() {
    var list: [Pair] = [(.foot, .line, .foot, .line, .head), (.foot, .line, .foot, .line, .flank), (.foot, .line, .foot, .line, .rear), (.foot, .line, .foot, .line, .uphill),
                        (.foot, .line, .foot, .line, .stand), (.foot, .line, .foot, .line, .walk), (.horse, .wedge, .foot, .line, .walk),
                        (.foot, .block, .foot, .line, .head), (.foot, .block, .foot, .block, .head), (.foot, .block, .foot, .block, .flank), (.foot, .block, .foot, .ring, .stand),
                        (.horse, .wedge, .foot, .line, .stand), (.horse, .wedge, .foot, .line, .flank), (.horse, .wedge, .foot, .line, .rear), (.horse, .wedge, .foot, .block, .stand),
                        (.horse, .wedge, .foot, .ring, .stand), (.horse, .wedge, .foot, .line, .uphill)]
    let arms: [Arm] = [.foot, .rifles, .horse, .rangers, .raiders]
    for (i, x) in arms.enumerated() { for y in arms[i...] where !(x == .foot && y == .foot) { list.append((x, habit[x]!, y, habit[y]!, .head)) } }
    for x in [Arm.foot, .horse, .raiders] { list.append((x, habit[x]!, .guns, .line, .stand)) }
    for x in [Arm.foot, .horse] { list.append((x, habit[x]!, .rifles, .line, .flank)) }
    for w in [Way.stand, .rear] { list.append((.raiders, .loose, .foot, .line, w)) }
    print("A on B                                breaks: A  B  neither   after s   fallen then, % A   B   15 s on A   B")
    if a.scene == "rings" { return duels(list.filter { $0.as == .ring }) }
    if a.scene == "foot" { return duels(Array(list[..<17])) }
    for from in stride(from: 0, to: list.count, by: 14) { duels(Array(list[from..<min(from + 14, list.count)])) }
    fire()
    nerve()
    mines()
    cutOff()
}
/// Fights each pair out, and prints how it went.
private func duels(_ list: [Pair]) {
    let lanes = Lanes(list.count, wide: 1000, high: 560)
    for (x, p, y, q, w) in list {
        lanes.add("\(short[x]!) \(p) on \(short[y]!) \(q), \(w.rawValue)") { s, at in
            let gun = x.drill.range > 0 && y.drill.range > 0, a = s.add(0, x, p, at - SIMD2(gun ? 35 : 110, 0), east)
            let b = s.add(1, y, q, at + SIMD2(gun ? 35 : 60, 0), w == .flank ? north : w == .rear ? east : west)
            if w == .uphill {
                for i in s.field.height.indices {
                    let p = SIMD2<Float>(SIMD2(i % s.field.grid.x, i / s.field.grid.x)) * Float(Field.cell)
                    if abs(p.y - at.y) < 150 { s.field.height[i] = min(max(p.x - at.x + 70, 0), 160) * 0.3 }
                }
            }
            return [a, b]
        } act: { c, u, t in
            if w == .walk { assault(c, u[0], u[1], charge: false) } else { engage(c, u[0], u[1]) }
            if w == .head || y.drill.range > 0 { engage(c, u[1], u[0]) }
        }
    }
    struct Bout { var name = "", met: Float?, broke: Float?, loser = 0, lost = SIMD2<Float>(), after = SIMD2<Float>() }
    var bouts = [Bout](repeating: Bout(), count: list.count * 3)
    func fallen(_ u: StrataCore.Unit) -> Float { 100 * (1 - (u.report.men + u.report.broken) / Float(u.men)) }
    lanes.run(150) { i, name, u, t in
        bouts[i].name = name
        let lost = SIMD2(fallen(u[0]), fallen(u[1]))
        if bouts[i].met == nil, max(u[0].report.engaged, u[1].report.engaged) > 0.02 || max(lost.x, lost.y) > 1 { bouts[i].met = t }
        if bouts[i].broke == nil, let k = (0..<2).first(where: { u[$0].report.broken > u[$0].report.men || u[$0].report.men < 0.1 * Float(u[$0].men) }) {
            (bouts[i].broke, bouts[i].loser, bouts[i].lost) = (t, k, lost)
        }
        if let b = bouts[i].broke, t < b + 15 { bouts[i].after = lost }
    }
    for i in stride(from: 0, to: bouts.count, by: 3) {
        let b = bouts[i..<(i + 3)], done = b.filter { $0.broke != nil }, n = Float(max(done.count, 1))
        func mean(_ f: (Bout) -> Float) -> Float { done.reduce(0) { $0 + f($1) } / n }
        print(String(format: "%@ %6d %2d %6d %11.0f %15.0f %5.0f %9.0f %5.0f", b.first!.name.padding(toLength: 40, withPad: " ", startingAt: 0), done.filter { $0.loser == 0 }.count,
                     done.filter { $0.loser == 1 }.count, 3 - done.count, mean { $0.broke! - ($0.met ?? $0.broke!) }, mean { $0.lost.x }, mean { $0.lost.y }, mean { $0.after.x }, mean { $0.after.y }))
    }
}

/// GPU ms of each kernel of a tick, in the thick of the clash.
func cost() {
    let stage = clash(), t = stage.trial()
    func tick() { stage.script(t.battle.command, t.battle.command.time); t.tick() }
    for at in a.times {
        while t.battle.n < Int(at * 30) { autoreleasepool { tick() } }
        var each: [String: [Double]] = [:], names: [String] = [], cbs: [(String, MTLCommandBuffer)] = []
        for _ in 0..<40 { autoreleasepool {
            cbs = []
            Pass.each = { cbs.append(($0, $1)) }
            tick()
            Pass.each = nil
            cbs.last!.1.waitUntilCompleted()
            for (k, b) in cbs { if each[k] == nil { names.append(k) }; each[k, default: []].append((b.gpuEndTime - b.gpuStartTime) * 1000) }
        } }
        print("at \(at) s: " + names.map { k in let v = each[k]!.sorted(); return String(format: "\(k) %.3f", v[v.count / 4]) }.joined(separator: "  "))
    }
}

/// How near the units are to a fight: how many there are, how many are at blows, how many charge, and how far the others are from the nearest enemy.
func contact(_ c: Command) -> String {
    let live = c.units.indices.filter { c.units[$0].report.men > 20 && !c.units[$0].phantom && c.units[$0].arm != .guns }
    let gaps = live.map { i -> Float in
        let u = c.units[i]
        return live.filter { c.units[$0].side != u.side }.map { let v = c.units[$0]; return simd_distance(u.report.at, v.report.at) - (u.extent.x + v.extent.x) / 2 }.min() ?? 999
    }
    let blows = live.filter { c.units[$0].report.engaged > 0.02 }
    let share = blows.reduce(Float(0)) { $0 + c.units[$1].report.engaged } / Float(max(blows.count, 1))
    return "\(live.count) units, \(blows.count) at blows with \(Int(100 * share))% of their men, \(live.filter { c.units[$0].charges }.count) charge; an enemy within 30: \(gaps.filter { $0 < 30 }.count), 60: \(gaps.filter { $0 < 60 }.count), 120: \(gaps.filter { $0 < 120 }.count)"
}

/// Of the men in hand, how many tremble: they go back and forth, and get nowhere by it.
func trembling(_ t: Theatre) -> String {
    var way: [Int: (SIMD2<Float>, SIMD2<Float>, Float)] = [:]
    let from = t.battle.n
    for k in 0..<7 {
        t.run(to: Double(from + k) / 30)
        for m in t.battle.people where !m.broken {
            let id = m.unit << 10 | m.rank
            if let w = way[id] { way[id] = (w.0, m.at, w.2 + simd_distance(w.1, m.at)) } else if k == 0 { way[id] = (m.at, m.at, 0) }
        }
    }
    let ids = way.filter { $0.value.2 > 0.5 && $0.value.2 < 12 && simd_distance($0.value.0, $0.value.1) < 0.3 * $0.value.2 }, shaky = Array(ids.values)
    let most = Dictionary(grouping: ids.keys) { $0 >> 10 }.max { $0.value.count < $1.value.count }
    return "\(way.count) men, \(shaky.count) tremble" + (most.map { ", \($0.value.count) of them in unit \($0.key)" } ?? "")
}

/// Of the men who were astray before, how many are so still, by where they stood.
var strays: Set<Int> = []
func still(_ b: Battle) -> Int {
    let now = lost(b), key = { (m: Battle.Man, o: SIMD2<Int>) -> Int in let q = SIMD2<Int>(m.at / 4) &+ o; return m.unit << 24 | q.y << 12 | q.x }
    let same = now.filter { m in (-1...1).contains { y in (-1...1).contains { strays.contains(key(m, SIMD2($0, y))) } } }.count
    strays = Set(now.map { key($0, .zero) })
    return same
}

/// How many men stand on a square of the staff's map that burns, and how many vehicles have another within a man's length of their hull, wrecks apart.
func jostling(_ b: Battle) -> String {
    let c = b.command, all = b.people.filter { !$0.broken && !c.units[$0.unit].phantom }, driven = all.filter { c.units[$0.unit].drill.long > 0 }
    let close = driven.indices.filter { i in driven.indices.contains { $0 != i && simd_distance(driven[$0].at, driven[i].at) < c.units[driven[i].unit].drill.wide + c.units[driven[$0].unit].drill.wide + 3 } }.count
    let hot = Dictionary(grouping: all.filter { c.burns($0.at) }, by: \.unit).mapValues(\.count).sorted { ($1.value, $0.key) < ($0.value, $1.key) }
    return "\(hot.reduce(0) { $0 + $1.value }) in the fire" + (hot.isEmpty ? "" : ", " + hot.prefix(4).map { "\($0.value) of unit \($0.key), \(c.era.troops[c.units[$0.key].troop.slot].name)" + c.plight($0.key) }.joined(separator: ", ")) + "; \(close) of \(driven.count) vehicles hull to hull"
}
/// Men in hand who stand about far from their unit: how many, and where most of them are.
func lost(_ b: Battle) -> [Battle.Man] {
    b.people.filter { m in
        let u = b.command.units[m.unit]
        return !m.broken && m.pace < 1.5 && simd_distance(m.at, u.middle) > u.extent.x + u.extent.y + 40
    }
}
func astray(_ b: Battle) -> String {
    let lost = lost(b)
    let most = Dictionary(grouping: lost) { SIMD2<Int>($0.at / 32) }.max { $0.value.count < $1.value.count }
    return "\(lost.count) astray, \(still(b)) where some were before" + (most.map { ", \($0.value.count) of them, unit \($0.value[0].unit), at \(Int($0.value[0].at.x)),\(Int($0.value[0].at.y))" } ?? "")
}

/// Whether anyone is stuck for good, on every kind of ground: men astray at 90 and 120 s, and those who had not moved in between.
func stuck() {
    let gpu = GPU(device: device!, library: "Battle")!
    for l in Landform.allCases { autoreleasepool {
        guard let t = Theatre(gpu: gpu, seed: a.seed, aspect: 1.55, wish: Wish(era: .powder, action: .battle, terrain: l, armies: 2)) else { return }
        t.run(to: 90)
        let then = lost(t.battle)
        _ = still(t.battle)
        t.run(to: 120)
        let men = t.battle.command.units.reduce(0) { $0 + $1.report.men }
        print("\(l): \(then.count) astray at 90 s, \(lost(t.battle).count) of \(Int(men)) at \(Int(t.battle.command.time)) s, \(still(t.battle)) of them where they were")
    } }
}

/// Whether command, put away and taken up, goes on as it would have: both hear the same reports, and the first tick they part at is told.
func keeps() {
    for at in a.times {
        let t = theatre()
        t.run(to: at)
        let c = t.battle.command, r = t.battle.reports
        guard let kept = c.kept, let d = Command(field: c.field, kept: kept) else { print("command could not be put away"); return }
        var parted: String?
        for k in 0..<1200 where parted == nil {
            c.advance(by: 1 / 30, r)
            d.advance(by: 1 / 30, r)
            let off = c.posts.indices.filter { c.posts[$0].at != d.posts[$0].at || c.posts[$0].face != d.posts[$0].face || c.posts[$0].aim != d.posts[$0].aim || c.posts[$0].shape != d.posts[$0].shape || c.posts[$0].flags != d.posts[$0].flags }
            if let i = off.first { parted = "they part at tick \(k + 1): \(off.count) posts, the first unit \(i), a \(c.units[i].arm) of side \(c.units[i].side)" }
        }
        print("put away at \(at) s: " + (parted ?? "no difference in 40 s"))
    }
}

func fair() {
    for kind in 0..<4 {
        let lanes = Lanes(6, wide: 700, high: 320)
        for _ in 0..<6 { lanes.add("") { s, at in
            let left = kind & 1, first = kind >> 1
            var u = [0, 0]
            for k in 0..<2 { let e = k ^ first; u[e] = s.add(e == 0 ? left : 1 - left, .foot, .block, at + SIMD2(e == 0 ? -85 : 85, 0), e == 0 ? east : west) }
            return u
        } act: { c, u, t in assault(c, u[0], u[1]); assault(c, u[1], u[0]) } }
        var broke = [Int](repeating: -1, count: 18), when = [Float](repeating: 0, count: 18), lost = SIMD2<Float>()
        lanes.run(60) { i, _, u, t in
            if broke[i] < 0, let k = (0..<2).first(where: { u[$0].report.broken > u[$0].report.men }) { broke[i] = k; when[i] = t; lost += SIMD2(u[0].report.men + u[0].report.broken, u[1].report.men + u[1].report.broken) / 18 }
        }
        print("left is side \(kind & 1), \(kind >> 1 == 0 ? "left" : "right") first: left broke \(broke.filter { $0 == 0 }.count), right \(broke.filter { $0 == 1 }.count), at \(when.reduce(0, +) / 18) s, left on \(lost)")
    }
}

/// What fire does to each shape, at each distance.
func fire() {
    let shapes = Shape.allCases, far: [(Arm, [Float])] = [(.rifles, [60, 90, 120]), (.rangers, [60, 90]), (.guns, [200, 400, 600])]
    print("\nfoot who fall a minute to 100 men shooting (to a shell, for guns), standing / on the move across")
    print("              " + shapes.map { "\($0)".padding(toLength: 11, withPad: " ", startingAt: 0) }.joined())
    for (arm, distances) in far {
        for d in distances {
        let lanes = Lanes(shapes.count * 2, wide: 1400, high: 640)
        for x in shapes { for moves in [false, true] {
            lanes.add("") { s, at in
                let a = s.add(0, arm, arm == .rangers ? .loose : .line, at - SIMD2(d / 2, 0), east)
                return [a, s.add(1, .foot, x, at + SIMD2(d / 2, moves ? 100 : 0), moves ? north : west, men: x == .loose ? 120 : nil)]
            } act: { c, u, t in
                c.units[u[0]].target = u[1]
                if moves { c.units[u[1]].way = [c.units[u[1]].at + north * 200] }
            }
        } }
        var sum = [Float](repeating: 0, count: shapes.count * 2)
        let secs: Float = arm == .guns ? 27 : 14
        lanes.run(secs) { i, _, u, t in if t > secs - 0.02 { sum[i / 3] += (Float(u[1].men) - u[1].report.men - u[1].report.broken) / 3 } }
            print(String(format: "%@ at %3.0f  ", short[arm]!.padding(toLength: 7, withPad: " ", startingAt: 0), d) + shapes.indices.map { x in
                let each = (0..<2).map { m -> Float in
                    let fell = sum[x * 2 + m]
                    return arm == .guns ? fell / (secs - 2) * arm.drill.load / 30 / arm.drill.men / 0.9 : fell * 60 / secs * 100 / arm.drill.men
                }
                return String(format: "%4.1f /%4.1f ", each[0], each[1])
            }.joined())
        }
    }
}

/// What one strike of each kind does to a battalion, and what fire does to one that is hidden.
func mines() {
    var s = Stage(SIMD2(1400, 1800))
    let shapes: [Shape] = [.line, .block, .column], sizes: [(Float, Strike.Kind)] = [(46, .mine), (38, .magazine), (10, .rocket)]
    for (i, _) in sizes.enumerated() { for (j, x) in shapes.enumerated() { s.add(1, .foot, x, SIMD2(200 + Float(j) * 400, 200 + Float(i) * 400), west) } }
    for i in 0..<2 { s.add(0, .rifles, .line, SIMD2(200 + Float(i) * 600, 1500), east); s.add(1, .foot, .block, SIMD2(280 + Float(i) * 600, 1500), west) }
    s.also = [12: Post.hidden]
    s.script = { c, _ in c.units[9].target = 10; c.units[11].target = 12 }
    let t = s.trial(), c = t.battle.command
    func tick() { s.script(c, c.time); t.tick() }
    for _ in 0..<30 { tick() }
    for (i, k) in sizes.enumerated() { for j in 0..<3 { let at = c.units[i * 3 + j].report.at; t.battle.bolts.append((at, k.0, k.1)) } }
    for _ in 0..<60 { tick() }
    print("\none strike in the middle of a battalion, 2 s on: men dead + running in a line, a block, a column")
    for (i, k) in sizes.enumerated() {
        print("\(k.1), \(Int(k.0)) wide:  " + (0..<3).map { let r = c.units[i * 3 + $0].report; return "\(Int(500 - r.men - r.broken)) + \(Int(r.broken))" }.joined(separator: ",  "))
    }
    for _ in 0..<360 { tick() }
    print("rifles 80 away for 15 s kill \(Int(500 - c.units[10].report.men - c.units[10].report.broken)) of a block, and \(Int(500 - c.units[12].report.men - c.units[12].report.broken)) of one that is hidden")
}

/// What it is to be cut off: how long a battalion at rest stands it, and how fast riflemen fire.
func cutOff() {
    var s = Stage(SIMD2(1400, 900))
    for (i, x) in [Arm.foot, .rifles, .horse].enumerated() { s.add(1, x, habit[x]!, SIMD2(300 + Float(i) * 400, 200), west); s.also[i] = Post.cut }
    for i in 0..<2 { s.add(0, .rifles, .line, SIMD2(200 + Float(i) * 700, 600), east); s.add(1, .foot, .block, SIMD2(280 + Float(i) * 700, 600), west) }
    s.also[5] = Post.cut
    s.script = { c, _ in c.units[3].target = 4; c.units[5].target = 6 }
    let t = s.trial(), c = t.battle.command
    var broke = [Float](repeating: 0, count: 3), log = ""
    while c.time < 60 { autoreleasepool {
        s.script(c, c.time)
        t.tick()
        for i in 0..<3 where broke[i] == 0 && c.units[i].report.broken > c.units[i].report.men { broke[i] = c.time }
        if t.battle.n % 150 == 0, c.time < 41 { let r = c.units[0].report; log += String(format: "%4.2f %3.0f+%-3.0f ", r.nerve, r.men, r.broken) }
        if t.battle.n == 420 { log += "\nrifles in 14 s kill \(Int(500 - c.units[4].report.men - c.units[4].report.broken)), cut off \(Int(500 - c.units[6].report.men - c.units[6].report.broken))\n" }
    } }
    print("\ncut off and at rest: foot, rifles and horse break after \(broke.map { "\(Int($0))" }.joined(separator: ", ")) s; foot every 5 s: " + log)
}

/// How a unit's nerve goes under two batteries for half a minute, and comes back after.
func nerve() {
    let lanes = Lanes(2, wide: 1000, high: 320)
    for x in [Shape.block, .loose] {
        lanes.add("\(x)") { s, at in [s.add(0, .guns, .line, at - SIMD2(300, 80), east), s.add(0, .guns, .line, at - SIMD2(300, -80), east), s.add(1, .foot, x, at + SIMD2(150, 0), west)] }
        act: { c, u, t in for k in 0..<2 { c.units[u[k]].target = t < 30 ? u[2] : nil } }
    }
    var log = [String](repeating: "", count: 2), due = [Float](repeating: 0, count: 6)
    lanes.run(75) { i, _, u, t in
        guard t >= due[i] else { return }
        due[i] += 5
        if i % 3 == 0 { log[i / 3] += String(format: "%4.2f %3.0f+%-3.0f ", u[2].report.nerve, u[2].report.men, u[2].report.broken) }
    }
    print("\na battalion under two batteries for 30 s, then left alone, every 5 s: nerve, in hand + running\nblock  " + log[0] + "\nloose  " + log[1])
}
