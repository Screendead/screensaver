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
    for c in f.camps { add(c.at.x.bitPattern); add(c.at.y.bitPattern); add(c.width.bitPattern) }
    return h
}

/// What is wrong with a field, how open its camps are, and how far its armies are from each other.
private struct Finding { var landform: Landform, wrong: [String], open: Float, apart: Float, pressed: Float, turn: Float, ms: Double, sum: UInt64 }
private func look(at seed: UInt32, _ size: SIMD2<Int>) -> Finding {
    // The time of this core alone, however busy the others are.
    func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }
    let start = now(), f = Field(seed: seed, size: size, landform: a.landform, sides: a.sides), ms = now() - start, whole = Float(size.x) / 1728
    var wrong: [String] = []
    for i in 0..<3 { for j in (i + 1)..<4 { let n = f.routes(i, j).count; if n < 2 { wrong.append("camps \(i + 1) and \(j + 1) have \(n) ways") } } }
    let open = f.camps.prefix(a.sides).map { c -> Float in
        var open = 0, all = 0
        for y in stride(from: -c.depth / 2 + 4, through: c.depth / 2, by: 8) { for x in stride(from: -c.width / 2 + 4, through: c.width / 2, by: 8) {
            all += 1
            if f.going[f.index(c.at + c.along * x + c.face * y)] > 0.6 { open += 1 }
        } }
        return Float(open) / Float(all)
    }
    for (k, o) in open.enumerated() where o < 0.75 { wrong.append(String(format: "camp %d is only %.0f%% open", k + 1, o * 100)) }
    // The armies as their generals draw them up: what part of the men has no room but against the edge of the field.
    let size = SIMD2<Float>(f.size), men = Int(Float(Command.men(a.sides)) * Float(min(whole * whole, 1))), command = Command(field: f, houses: Array(League().houses.prefix(a.sides)), men: men, seed: seed)
    let units = withExtendedLifetime(command) { command.units.filter { !$0.phantom && $0.arm != .raiders } }
    let pressed = Float(units.reduce(0) { $0 + (any($1.middle .< 14) || any($1.middle .> size - 14) ? $1.men : 0) }) / Float(units.reduce(0) { $0 + $1.men })
    var apart = Float.infinity
    for i in 0..<a.sides { for j in 0..<i { apart = min(apart, f.camps[i].apart(f.camps[j])) } }
    if apart < 330 * whole { wrong.append(String(format: "armies only %.0f units apart", apart)) }
    let far = f.ways.distances(to: [f.camps[0].at])
    for p in f.places where f.going[f.index(p.at)] <= 0 || far[f.ways.footing(p.at)] == .infinity { wrong.append("nobody can stand at the \(p.kind) at \(Int(p.at.x)),\(Int(p.at.y))") }
    if f.places.count < 3 { wrong.append("only \(f.places.count) places") }
    if [.rivers, .delta].contains(f.landform), f.streams.isEmpty { wrong.append("no water runs") }
    return Finding(landform: f.landform, wrong: wrong, open: open.min()!, apart: apart, pressed: pressed, turn: abs(atan2(f.camps[0].face.y, abs(f.camps[0].face.x))), ms: ms, sum: hash(f))
}

/// Every camp must have two ways to every other for a body of men, the armies open ground to stand on well apart, and every place must be somewhere they can come to.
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

/// The field with its camps, its places and its first two ways marked on it.
private func marked(_ f: Field) -> Field {
    var f = f
    func line(_ a: SIMD2<Float>, _ b: SIMD2<Float>) { f.strokes.append(Field.Stroke(a: a, b: b, width: 1, kind: .wall)) }
    for (i, c) in f.camps.enumerated() {
        let r = c.along * c.width / 2, d = c.face * c.depth / 2, all = [c.at - r - d, c.at + r - d, c.at + r + d, c.at - r + d]
        for i in 0..<4 { line(all[i], all[(i + 1) % 4]) }
        if i < 2 { line(c.at + d, c.at + d + c.face * 24); line(c.at - r, c.at + r) }
    }
    for p in f.places { let r = 4 + 14 * p.worth, n = p.kind == .town ? 4 : p.kind == .height ? 3 : p.kind == .pass ? 2 : 10
        for i in 0..<n { let a = Float(i) * 2 * .pi / Float(n), b = Float(i + 1) * 2 * .pi / Float(n); line(p.at + r * SIMD2(sin(a), -cos(a)), p.at + r * SIMD2(sin(b), -cos(b))) } }
    for w in f.routes(0, 1) { for i in 1..<max(w.count, 1) { line(w[i - 1], w[i]) } }
    return f
}

func lands() {
    guard let device, let gpu = GPU(device: device, library: "Battle") else { print("no GPU, or no Battle.metallib beside me"); exit(1) }
    let all = a.verb == "sheet" ? Landform.allCases : [a.landform ?? Landform(drawnBy: a.seed)], columns = a.verb == "sheet" ? 3 : 1, rows = (all.count + columns - 1) / columns
    let out = target(a.size), sheet = SIMD2(a.size.x * columns, a.size.y * rows)
    var px = [UInt8](repeating: 24, count: sheet.x * sheet.y * 4)
    for (i, l) in all.enumerated() {
        let shape = Double(a.size.x) / Double(a.size.y), across = Int(a.set["across"] ?? 1728), f = Field(seed: a.seed, size: SIMD2(across, Int((Double(across) / shape / 16).rounded()) * 16), landform: l, sides: a.sides)
        guard Ground.picture(gpu, a.marks ? marked(f) : f, at: a.times[0], into: out, fixed: fixed) != nil else { print("no picture"); exit(1) }
        let one = pixels(out)
        for y in 0..<(a.size.y - (all.count > 1 ? 4 : 0)) {
            let from = y * a.size.x * 4, to = ((i / columns * a.size.y + y) * sheet.x + i % columns * a.size.x) * 4, n = (a.size.x - (all.count > 1 ? 4 : 0)) * 4
            px.replaceSubrange(to..<(to + n), with: one[from..<(from + n)])
        }
        print("\(l.rawValue): \(f.strokes.count) strokes, \(f.trees.count) trees, \(f.streams.count) streams, \(f.places.count) places")
    }
    png(px, sheet, a.file)
}

func groundBench() {
    guard let device, let gpu = GPU(device: device, library: "Battle") else { print("no GPU, or no Battle.metallib beside me"); exit(1) }
    let out = target(a.size)
    for l in a.landform.map({ [$0] }) ?? Landform.allCases {
        let f = Field(seed: a.seed, size: SIMD2(1728, 1120), landform: l)
        guard let ms = Ground.picture(gpu, f, at: 10, into: out, times: 40) else { print("no picture"); exit(1) }
        print(l.rawValue.padding(toLength: 10, withPad: " ", startingAt: 0) + String(format: "%.2f ms", ms))
    }
}

/// Each camp's size, and how far it is from the middle of its front to the edge of the field behind it.
func camps() {
    for seed in 1...UInt32(a.count) {
        let f = Field(seed: seed, size: SIMD2(1728, 1120), landform: a.landform, sides: a.armies ?? 2), all = SIMD2<Float>(f.size)
        let line = f.camps.prefix(a.armies ?? 2).map { c -> String in
            var behind: Float = 0
            while case let p = c.at + c.face * (c.depth * 0.42 - behind), p.x > 0, p.y > 0, p.x < all.x, p.y < all.y { behind += 4 }
            return String(format: "%4.0f x %3.0f, %3.0f behind", c.width, c.depth, behind)
        }.joined(separator: "  |  ")
        print("\(seed) \(f.landform.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)) \(line)")
    }
}
