import Foundation
import Metal
import QuartzCore
import Strata
import StrataCore
import simd

// The fields themselves: whether battles can be fought on them, how they look, and what they cost.

private func hash(_ f: Field) -> UInt64 {
    var h: UInt64 = 0xCBF2_9CE4_8422_2325
    func add(_ v: UInt32) { h = (h ^ UInt64(v)) &* 0x100_0000_01B3 }
    for i in f.height.indices { add(f.height[i].bitPattern); add(f.going[i].bitPattern); add(f.cover[i].bitPattern); add(f.shore[i].bitPattern) }
    for s in f.strokes { add(s.a.x.bitPattern); add(s.b.y.bitPattern) }
    for t in f.trees { add(t.at.x.bitPattern) }
    for p in f.places { add(p.at.x.bitPattern); add(p.worth.bitPattern) }
    for c in f.camps { add(c.at.x.bitPattern); add(c.at.y.bitPattern); add(c.width.bitPattern); add(c.seat.x.bitPattern) }
    return h
}

/// What is wrong with a field, how open its camps are, and how far its armies are from each other.
private struct Finding { var landform: Landform, wrong: [String], open: Float, apart: Float, pressed: Float, turn: Float, ms: Double, sum: UInt64 }
private func look(at seed: UInt32, _ size: SIMD2<Int>) -> Finding {
    // The time of this core alone, however busy the others are.
    func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }
    let start = now(), f = Field(seed: seed, size: size, landform: a.landform, sides: a.sides), ms = now() - start, whole = Float(size.x) / 1728
    var wrong: [String] = []
    let sides = f.camps.prefix(a.sides), extent = SIMD2<Float>(f.size), far = f.ways.distances(to: [f.camps[0].at])
    for i in sides.indices { for j in 0..<i { let n = f.routes(i, j).count; if n < 2 { wrong.append("camps \(j + 1) and \(i + 1) have \(n) ways") } } }
    /// How much of a round place men stand on firmly.
    func firm(_ p: SIMD2<Float>, _ r: Float) -> Float {
        var good: Float = 0, all: Float = 0
        for y in stride(from: -r, through: r, by: 4) { for x in stride(from: -r, through: r, by: 4) where x * x + y * y <= r * r { all += 1; if f.going[f.index(p + SIMD2(x, y))] > 0.5 { good += 1 } } }
        return good / all
    }
    let open = sides.map { c -> Float in
        var open = 0, all = 0
        for y in stride(from: -c.depth / 2 + 4, through: c.depth / 2, by: 8) { for x in stride(from: -c.width / 2 + 4, through: c.width / 2, by: 8) {
            all += 1
            if f.going[f.index(c.at + c.along * x + c.face * y)] > 0.6 { open += 1 }
        } }
        return Float(open) / Float(all)
    }
    for (k, o) in open.enumerated() where o < 0.75 { wrong.append(String(format: "camp %d is only %.0f%% open", k + 1, o * 100)) }
    // What each army fights to keep.
    for (k, c) in sides.enumerated() {
        let edge = min(c.seat.min(), (extent - c.seat).min()), back = simd_dot(c.at + c.face * c.depth / 2 - c.seat, c.face)
        if edge < 80 * whole { wrong.append(String(format: "seat %d is %.0f from the edge", k + 1, edge)) }
        if firm(c.seat, 60 * whole) < 0.97 { wrong.append(String(format: "seat %d is only %.0f%% firm", k + 1, firm(c.seat, 60 * whole) * 100)) }
        if back < (a.sides > 2 ? 90 : 240) * whole { wrong.append(String(format: "seat %d is %.0f behind the front", k + 1, back)) }
        let sides = (0..<8).filter { let a = Float($0) * .pi / 4, p = c.seat + SIMD2(cos(a), sin(a)) * 78 * whole; return f.going[f.index(p)] > 0 && far[f.ways.footing(p)] < .infinity }
        if sides.count < 4 { wrong.append("seat \(k + 1) can be come at from \(sides.count) sides of 8") }
    }
    let depth = simd_distance(f.camps[0].seat, f.camps[1].seat)
    if depth < (a.sides > 2 ? 0.55 : 0.68) * (abs(f.camps[0].face.y) > 0.7 && a.sides == 2 ? extent.y : extent.x) { wrong.append(String(format: "the seats are only %.0f apart", depth)) }
    // The ways between them, and whether one is hidden.
    let hidden = f.hidden(0, 1).share
    for i in sides.indices { for j in 0..<i {
        let lanes = f.lanes(j, i)
        if lanes.count < 3 { wrong.append("\(lanes.count) ways for a corps from seat \(j + 1) to seat \(i + 1)") }
        for (k, way) in lanes.enumerated() {
            if !f.places.contains(where: { p in way.contains { simd_distance($0, p.at) < 140 * whole } }) { wrong.append("nothing worth holding on way \(k + 1) from seat \(j + 1) to seat \(i + 1)") }
        }
    } }
    if hidden < 0.5 { wrong.append(String(format: "no way is hidden for more than %.0f%% of its length", hidden * 100)) }
    // The ground between the fronts: how wide it is, and how much of the front can go straight across it.
    var gap: Float = .infinity, straight: Float = 1
    for i in sides.indices {
        let c = sides[i], j = sides.indices.filter { $0 != i }.min { c.apart(sides[$0]) < c.apart(sides[$1]) }!, o = sides[j], between = c.apart(o)
        gap = min(gap, between)
        if between < 195 * whole || between > (a.sides > 2 ? 320 : 290) * whole { wrong.append(String(format: "camp %d is %.0f from the nearest", i + 1, between)) }
        guard a.sides == 2, i == 0 else { continue }
        let files = stride(from: Float(-0.48), through: 0.48, by: 0.04).map { x -> Bool in
            let p = c.at + c.along * (x * c.width) + c.face * (c.depth / 2)
            return stride(from: Float(0), through: between, by: 4).allSatisfy { f.going[f.index(p + c.face * $0)] > 0 }
        }
        straight = Float(files.filter { $0 }.count) / Float(files.count)
        if straight < 0.6 { wrong.append(String(format: "only %.0f%% of the front can go straight ahead", straight * 100)) }
    }
    // The armies as their generals draw them up: what part of the men has no room but against the edge of the field.
    let men = Int(Float(Command.men(a.sides)) * Float(min(whole * whole, 1))), command = Command(field: f, houses: Array(League().houses.prefix(a.sides)), men: men, seed: seed)
    let units = withExtendedLifetime(command) { command.units.filter { !$0.phantom && $0.arm != .raiders } }
    let pressed = Float(units.reduce(0) { $0 + (any($1.middle .< 14) || any($1.middle .> extent - 14) ? $1.men : 0) }) / Float(units.reduce(0) { $0 + $1.men })
    for p in f.places where f.going[f.index(p.at)] <= 0 || far[f.ways.footing(p.at)] == .infinity { wrong.append("nobody can stand at the \(p.kind) at \(Int(p.at.x)),\(Int(p.at.y))") }
    if !(5...10 ~= f.places.count) { wrong.append("\(f.places.count) places") }
    if [.rivers, .delta].contains(f.landform), f.streams.isEmpty { wrong.append("no water runs") }
    return Finding(landform: f.landform, wrong: wrong, open: open.min()!, apart: gap, pressed: pressed, turn: abs(atan2(f.camps[0].face.y, abs(f.camps[0].face.x))), ms: ms, sum: hash(f))
}

/// A field must give each army firm ground at its back to keep, and both sides room to fight at once in the middle, three ways for a corps and one
/// of them hidden, and on every way a place worth holding.
func survey() {
    let size = SIMD2(a.size.x / 16 * 16, (a.size.y + 8) / 16 * 16)
    var all = [Finding?](repeating: nil, count: a.count)
    let next = NSLock(), done = DispatchGroup()
    var taken = 0
    for _ in 0..<a.threads {
        let t = Thread {
            while true {
                next.lock(); let i = taken; taken += 1; next.unlock()
                guard i < a.count else { break }
                let found = look(at: a.seed + UInt32(i), size)
                next.lock(); all[i] = found; next.unlock()
            }
            done.leave()
        }
        t.stackSize = 8 << 20
        done.enter()
        t.start()
    }
    done.wait()
    let found = all.map { $0! }
    for (i, f) in found.enumerated() where !f.wrong.isEmpty { print("seed \(Int(a.seed) + i) \(f.landform): " + f.wrong.joined(separator: "; ")) }
    for l in Landform.allCases {
        let k = found.filter { $0.landform == l }
        guard !k.isEmpty else { continue }
        print(l.rawValue.padding(toLength: 10, withPad: " ", startingAt: 0) + String(format: "%3d fields  %2d short  worst camp %3.0f%% open  slowest %4.0f ms", k.count, k.filter { !$0.wrong.isEmpty }.count, k.map(\.open).min()! * 100, k.map(\.ms).max()!))
    }
    let ms = found.map(\.ms).sorted(), turns = [found.filter { $0.turn < 0.35 }.count, found.filter { $0.turn >= 0.35 && $0.turn < 1.1 }.count, found.filter { $0.turn >= 1.1 }.count]
    print(String(format: "%d fields of %dx%d for %d armies, %d short; median %.0f ms, worst %.0f; armies %.0f to %.0f apart; %.0f%% of the men against the edge, at worst %.0f%%; %d side to side, %d corner to corner, %d top to bottom; sum %016llx", a.count, size.x, size.y, a.sides,
                 found.filter { !$0.wrong.isEmpty }.count, ms[ms.count / 2], ms.last!, found.map(\.apart).min()!, found.map(\.apart).max()!,
                 100 * found.reduce(0) { $0 + $1.pressed } / Float(found.count), 100 * found.map(\.pressed).max()!, turns[0], turns[1], turns[2], found.reduce(UInt64(0)) { ($0 ^ $1.sum) &* 0x100_0000_01B3 }))
}

/// The field with its camps, what they keep, its places and the ways for a corps marked on it.
private func marked(_ f: Field) -> Field {
    var f = f
    func line(_ a: SIMD2<Float>, _ b: SIMD2<Float>) { f.strokes.append(Field.Stroke(a: a, b: b, width: 1, kind: .wall)) }
    for (i, c) in f.camps.prefix(a.sides).enumerated() {
        let r = c.along * c.width / 2, d = c.face * c.depth / 2, all = [c.at - r - d, c.at + r - d, c.at + r + d, c.at - r + d]
        for i in 0..<4 { line(all[i], all[(i + 1) % 4]) }
        if i < a.sides { line(c.at + d, c.at + d + c.face * 24); for r: Float in [60, 52] { for k in 0..<16 { let a = Float(k) * .pi / 8, b = a + .pi / 8; line(c.seat + r * SIMD2(cos(a), sin(a)), c.seat + r * SIMD2(cos(b), sin(b))) } } }
    }
    for p in f.places { let r = 4 + 14 * p.worth, n = p.kind == .town ? 4 : p.kind == .height ? 3 : p.kind == .pass ? 2 : 10
        for i in 0..<n { let a = Float(i) * 2 * .pi / Float(n), b = Float(i + 1) * 2 * .pi / Float(n); line(p.at + r * SIMD2(sin(a), -cos(a)), p.at + r * SIMD2(sin(b), -cos(b))) } }
    for i in 0..<a.sides { for j in 0..<i where i == 1 || a.sides == 2 { for w in f.lanes(j, i) + (i == 1 ? [f.hidden(j, i).way] : []) { for i in 1..<max(w.count, 1) { line(w[i - 1], w[i]) } } } }
    return f
}

/// A field made for a sort of fight, if one is asked for.
var front: Engagement? { a.action.map { Engagement(Wish(era: a.era ?? $0.eras[0], action: $0), seed: a.seed) } }

func lands() {
    guard let device, let gpu = GPU(device: device, library: "Battle") else { print("no GPU, or no Battle.metallib beside me"); exit(1) }
    let all = a.verb == "sheet" ? Landform.allCases : [a.landform ?? Landform(drawnBy: a.seed)], columns = a.verb == "sheet" ? 3 : 1, rows = (all.count + columns - 1) / columns
    let out = target(a.size), sheet = SIMD2(a.size.x * columns, a.size.y * rows)
    var px = [UInt8](repeating: 24, count: sheet.x * sheet.y * 4)
    for (i, l) in all.enumerated() {
        let shape = Double(a.size.x) / Double(a.size.y), across = Int(a.set["across"] ?? 1728), f = Field(seed: a.seed, size: SIMD2(across, Int((Double(across) / shape / 16).rounded()) * 16), landform: a.action == nil ? l : nil, sides: a.sides, for: front)
        guard Ground.picture(gpu, a.marks ? marked(f) : f, at: a.times[0], into: out, optic: a.optic, sun: a.set["sun"] ?? 1, fixed: fixed) != nil else { print("no picture"); exit(1) }
        let one = pixels(out)
        for y in 0..<(a.size.y - (all.count > 1 ? 4 : 0)) {
            let from = y * a.size.x * 4, to = ((i / columns * a.size.y + y) * sheet.x + i % columns * a.size.x) * 4, n = (a.size.x - (all.count > 1 ? 4 : 0)) * 4
            px.replaceSubrange(to..<(to + n), with: one[from..<(from + n)])
        }
        print("\(l.rawValue): \(f.strokes.count) strokes, \(f.trees.count) trees, \(f.streams.count) streams, \(f.places.count) places")
    }
    png(px, sheet, a.file)
}

func map() {
    let across = Int(a.set["across"] ?? 1728), plain = Field(seed: a.seed, size: SIMD2(across, across * 1120 / 1728 / 16 * 16), landform: a.landform, sides: a.sides, for: front), field = a.marks ? marked(plain) : plain, g = field.grid
    var px = [UInt8](repeating: 0, count: g.x * g.y * 4)
    for i in 0..<(g.x * g.y) {
        let line = i % g.x + 1 < g.x && Int(field.height[i] / 5) != Int(field.height[i + 1] / 5) || i + g.x < field.height.count && Int(field.height[i] / 5) != Int(field.height[i + g.x] / 5)
        let shut = field.going[i] <= 0, wet = field.water[i] > 0
        px[i * 4] = wet ? (shut ? 230 : 120) : line ? 110 : 0
        px[i * 4 + 1] = max(wet ? (shut ? 60 : 110) : UInt8(min(field.cover[i] * 90, 255)), line ? 80 : 0)
        px[i * 4 + 2] = shut && !wet ? 170 : line ? 70 : 0
    }
    if a.marks {
        for s in field.strokes[plain.strokes.count...] {
            let n = max(Int(simd_distance(s.a, s.b)), 1)
            for k in 0...n { let i = field.index(simd_clamp(simd_mix(s.a, s.b, SIMD2(repeating: Float(k) / Float(n))), .zero, SIMD2<Float>(field.size) - 1)) * 4; (px[i], px[i + 1], px[i + 2]) = (255, 255, 255) }
        }
    }
    png(px, g, a.file)
}

func groundBench() {
    guard let device, let gpu = GPU(device: device, library: "Battle") else { print("no GPU, or no Battle.metallib beside me"); exit(1) }
    let out = target(a.size)
    for l in a.landform.map({ [$0] }) ?? Landform.allCases {
        let f = Field(seed: a.seed, size: SIMD2(1728, 1120), landform: l)
        guard let ms = Ground.picture(gpu, f, at: 10, into: out, optic: a.optic, times: 40) else { print("no picture"); exit(1) }
        print(l.rawValue.padding(toLength: 10, withPad: " ", startingAt: 0) + String(format: "%.2f ms", ms))
    }
}

/// How many units lie on another's ground the night before, with less than half their own room between their middles.
private func huddled(_ f: Field, sides: Int, seed: UInt32) -> (huddled: Int, units: Int) {
    let c = Command(field: f, houses: League().contenders(seed, sides: sides).map { League().houses[$0] }, men: Command.men(sides), seed: seed, wit: .none, eve: true)
    let lie = zip(c.units, c.eve!.bivouacs).map { u, b -> (at: SIMD2<Float>, half: Float) in
        let deep = u.arm == .horse ? Float(b.fires) * Eve.picket : u.arm == .guns ? 14 : Float((b.fires + b.row - 1) / b.row) * b.pitch
        return (b.at - b.face * deep / 2, min(Float(b.row) * b.pitch, deep) / 2)
    }
    return (lie.indices.filter { i in lie.indices.contains { $0 != i && simd_distance(lie[$0].at, lie[i].at) < (lie[i].half + lie[$0].half) / 2 } }.count, lie.count)
}

/// Each camp's size, and how far it is from the middle of its front to the edge of the field behind it; and whether there is room for everybody the night before.
func camps() {
    var all = (huddled: 0, units: 0)
    defer { print("\(all.huddled) of \(all.units) units lie on others") }
    for seed in 1...UInt32(a.count) {
        let f = Field(seed: seed, size: SIMD2(1728, 1120), landform: a.landform, sides: a.armies ?? 2), size = SIMD2<Float>(f.size), h = huddled(f, sides: a.armies ?? 2, seed: seed)
        all = (all.huddled + h.huddled, all.units + h.units)
        let line = f.camps.prefix(a.armies ?? 2).map { c -> String in
            var behind: Float = 0
            while case let p = c.at + c.face * (c.depth * 0.42 - behind), p.x > 0, p.y > 0, p.x < size.x, p.y < size.y { behind += 4 }
            return String(format: "%4.0f x %3.0f, %3.0f behind", c.width, c.depth, behind)
        }.joined(separator: "  |  ")
        print("\(seed) \(f.landform.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)) \(line); \(h.huddled) of \(h.units) lie on others")
    }
}
