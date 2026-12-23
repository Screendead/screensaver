import Foundation
import Metal
import QuartzCore
import Strata
import StrataCore
import simd

// Trials: units scripted here, on ground made for them, with no one in command. Scenes to look at, and the table the staff's own reckoning
// of a battle is made from.

/// What a trial is made of. `script` runs before every tick, with the seconds since it began.
struct Stage {
    var field: Field, units: [StrataCore.Unit], also: [Int: UInt32] = [:]
    var script: (Command, Float) -> Void = { _, _ in }

    init(_ size: SIMD2<Int>) { (field, units) = (Field(flat: size), []) }
    /// Its middle stands at `at`.
    @discardableResult mutating func add(_ side: Int, _ arm: Arm, _ shape: Shape, _ at: SIMD2<Float>, _ face: SIMD2<Float>, men: Int? = nil) -> Int {
        var u = StrataCore.Unit(side: side, corps: 0, arm: arm, men: men ?? Int(arm.drill.men), first: units.last.map { $0.first + $0.men } ?? 0, at: at, face: face)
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

let east = SIMD2<Float>(1, 0), west = SIMD2<Float>(-1, 0), south = SIMD2<Float>(0, 1), north = SIMD2<Float>(0, -1)

let scenes: [String: () -> Stage] = [
    // Every shape, marching east, then wheeling south, then changing shape.
    "shapes": {
        var s = Stage(SIMD2(1200, 776))
        let men = [300, 200, 500, 500, 500, 300]
        for (i, x) in Shape.allCases.enumerated() { s.add(0, .foot, x, SIMD2(200 + Float(i % 2) * 460, 110 + Float(i / 2) * 200), east, men: men[i]) }
        s.add(0, .horse, .wedge, SIMD2(200, 650), east); s.add(0, .horse, .line, SIMD2(660, 650), east)
        s.script = { c, t in
            for i in c.units.indices {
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
        s.script = { c, t in
            guard t < 0.05 else { return }
            for i in 0..<6 { c.units[i].way = c.field.ways.way(from: c.units[i].at, down: c.field.ways.distances(to: [i == 5 ? SIMD2(200, 390) : SIMD2(1040, 120 + Float(i) * 130)])) }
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
                let foes = (0..<6).filter { c.units[$0].report.men > 40 }
                if let f = foes.min(by: { simd_distance(c.units[$0].report.at, c.units[i].report.at) < simd_distance(c.units[$1].report.at, c.units[i].report.at) }) { assault(c, i, f, within: 200) } else { c.units[i].way = [] }
            }
        }
        return s
    },
    // Phantoms advance on a line; men in false colours walk up to a block and strike at 20 s.
    "tricks": {
        var s = Stage(SIMD2(1000, 646))
        s.add(1, .foot, .line, SIMD2(560, 200), west); s.add(0, .foot, .block, SIMD2(330, 200), east)
        s.add(1, .foot, .block, SIMD2(560, 480), west)
        s.add(0, .raiders, .block, SIMD2(720, 420), west, men: 60)
        s.also = [1: Post.phantom]
        s.units[3].colours = 1
        s.script = { c, t in
            c.units[1].way = [SIMD2(620, 200)]
            if t < 20 { c.units[3].way = [SIMD2(600, 470)] } else { c.units[3].colours = 0; assault(c, 3, 2) }
        }
        return s
    },
    "clash": { clash() },
]

/// Two armies of 50,000 on open ground, who go straight at each other line by line.
func clash() -> Stage {
    var s = Stage(SIMD2(1728, 1120))
    for side in 0..<2 {
        let face = side == 0 ? east : west, x0: Float = side == 0 ? 760 : 968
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
            guard let f = live.filter({ c.units[$0].side != u.side }).min(by: { simd_distance_squared(c.units[$0].report.at, u.report.at) < simd_distance_squared(c.units[$1].report.at, u.report.at) }) else { c.units[i].way = []; c.units[i].target = nil; continue }
            let far = simd_distance(c.units[f].report.at, u.report.at), range = u.drill.range, k = i % half - 17
            // Each line of foot sets off a while after the one before it.
            let hold = u.arm == .foot ? Float(12 * min(k / 13, 5)) : u.arm == .horse ? 25 : 0
            if range > 0 {
                c.units[i].target = far < range ? f : nil
                c.units[i].way = far < range * 0.8 ? [] : [c.units[f].report.at]
            } else if t > hold { assault(c, i, f, within: u.arm == .horse ? 150 : 60) }
        }
    }
    return s
}

/// Plays a scene: into a film, or pictures at the times asked for, or a log.
func play(scene name: String) {
    guard let make = scenes[name] else { print("scenes: " + scenes.keys.sorted().joined(separator: ", ")); exit(2) }
    let stage = make(), t = stage.trial(), out = target(a.size), full = (SIMD2<Double>(stage.field.size) / 2, Double(stage.field.size.x)), view = fixed ?? full
    func tick() { stage.script(t.battle.command, t.battle.command.time); t.tick() }
    func log() {
        print(measure(t.battle.command), String(format: "%016llx", t.battle.likeness))
        guard a.times.last == 0 else { return }
        for (i, u) in t.battle.command.units.enumerated() {
            print(String(format: "      %2d %@ %@ %3.0f in hand %3.0f run, %.0f from their place, spread %.0f, nerve %.2f, engaged %.2f", i, "\(u.arm)", "\(u.shape)", u.report.men, u.report.broken,
                         simd_distance(u.report.at, u.middle), u.report.spread, u.report.nerve, u.report.engaged))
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

func table() {}
