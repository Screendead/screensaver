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

/// Every camp must have two ways to every other for a body of men, open ground to stand on, and every place must be somewhere they can come to.
func survey() {
    let size = SIMD2(a.size.x / 16 * 16, (a.size.y + 8) / 16 * 16)
    var short = 0, times: [Double] = [], sum: UInt64 = 0, kinds: [Landform: (n: Int, open: Float, ms: Double, ways: Int)] = [:], fronts: [Float] = [], turns = [0, 0, 0]
    // The time of this core alone, however busy the others are.
    func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }
    for i in 0..<a.count {
        let start = now(), f = Field(seed: a.seed + UInt32(i), size: size, landform: a.landform)
        times.append(now() - start)
        sum = (sum ^ hash(f)) &* 0x100_0000_01B3
        var wrong: [String] = []
        for i in 0..<3 { for j in (i + 1)..<4 where f.routes(i, j).count < 2 { wrong.append("camps \(i + 1) and \(j + 1) have \(f.routes(i, j).count) ways") } }
        let open = f.camps.map { c -> Float in
            var open = 0, all = 0
            for y in stride(from: -c.depth / 2 + 4, through: c.depth / 2, by: 8) { for x in stride(from: -c.width / 2 + 4, through: c.width / 2, by: 8) {
                all += 1
                if f.going[f.index(c.at + c.along * x + c.face * y)] > 0.6 { open += 1 }
            } }
            return Float(open) / Float(all)
        }
        for (k, o) in open.enumerated() where o < (k < 2 ? 0.8 : 0.6) { wrong.append(String(format: "camp %d is only %.0f%% open", k + 1, o * 100)) }
        let far = f.ways.distances(to: [f.camps[0].at])
        for p in f.places where f.going[f.index(p.at)] <= 0 || far[f.ways.footing(p.at)] == .infinity { wrong.append("nobody can stand at the \(p.kind) at \(Int(p.at.x)),\(Int(p.at.y))") }
        if f.places.count < 3 { wrong.append("only \(f.places.count) places") }
        let (one, two) = (f.camps[0], f.camps[1]), front = abs(simd_dot(one.at + one.face * one.depth / 2 - two.at - two.face * two.depth / 2, simd_normalize(one.face - two.face)))
        fronts.append(front)
        let turn = abs(atan2(one.face.y, abs(one.face.x)))
        turns[turn < 0.35 ? 0 : turn < 1.1 ? 1 : 2] += 1
        var k = kinds[f.landform] ?? (0, 1, 0, 0)
        k = (k.n + 1, min(k.open, open[0], open[1]), max(k.ms, times.last!), k.ways + (wrong.isEmpty ? 0 : 1))
        kinds[f.landform] = k
        if !wrong.isEmpty { short += 1; print("seed \(f.seed) \(f.landform): " + wrong.joined(separator: "; ")) }
    }
    for l in Landform.allCases { if let k = kinds[l] { print(l.rawValue.padding(toLength: 10, withPad: " ", startingAt: 0) + String(format: "%3d fields  %2d short  worst camp %3.0f%% open  slowest %4.0f ms", k.n, k.ways, k.open * 100, k.ms)) } }
    times.sort()
    print(String(format: "%d fields of %dx%d, %d short; median %.0f ms, worst %.0f; fronts %.0f to %.0f apart; %d side to side, %d corner to corner, %d top to bottom; sum %016llx", a.count, size.x, size.y,
                 short, times[times.count / 2], times.last!, fronts.min()!, fronts.max()!, turns[0], turns[1], turns[2], sum))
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
        let shape = Double(a.size.x) / Double(a.size.y), f = Field(seed: a.seed, size: SIMD2(1728, Int((1728 / shape / 16).rounded()) * 16), landform: l)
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
