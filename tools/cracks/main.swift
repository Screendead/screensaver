import CoreGraphics
import Foundation
import ImageIO
import simd

// The cracks alone, with no GPU: a file of all that broke, a drawing of it, and what it costs. build.sh builds it.
//   plan SEED ASPECT SECONDS out.bin     every piece that ever lived (see `plan`)
//   draw SEED ASPECT TIME[,TIME..] out.png [scale]
//   tell SEED ASPECT SECONDS             how much crack there is as it goes on, how long the cracks are, and what a tick takes

let args = CommandLine.arguments
func fail(_ s: String) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(1) }
guard args.count > 4 || args.count > 3 && args[1] == "tell", let seed = UInt32(args[2]), let aspect = Double(args[3]) else { fail("plan|draw SEED ASPECT SECONDS|TIMES out, or tell SEED ASPECT SECONDS") }

/// Little-endian: Int32 pieces, Int32 blows, Float32 width, Float32 seconds; for each piece 20 Float32: a, b, born, when it is full at a and at b (1e9: never),
/// gap, wedge, pitch, along, force, heading, lean and open at a and at b, tree; for each blow 4 Float32: x, y, time, 0.
func plan(_ seconds: Double, _ path: String) {
    var c = Cracks(seed: seed, aspect: aspect), all: [[Float]] = [], blows: [SIMD3<Double>] = []
    var now = [Int](repeating: -1, count: Cracks.most), was = [Double](repeating: -1, count: Cracks.most)
    while c.time < seconds {
        c.tick()
        for b in c.blows where !blows.contains(b) { blows.append(b) }
        c.pieces.withUnsafeBufferPointer { pieces in
            for i in 0..<Cracks.most where pieces[i].live {
                let p = pieces[i]
                if now[i] < 0 || was[i] != p.born { (now[i], was[i]) = (all.count, p.born); all.append([]) }
                all[now[i]] = [p.a.x, p.a.y, p.b.x, p.b.y, Float(p.born), Float(p.full.x), Float(p.full.y), p.gap, p.wedge, p.pitch, p.along, p.force,
                               p.heading.x, p.heading.y, p.lean.x, p.lean.y, p.open.x, p.open.y, Float(p.tree), Float(i)]
            }
        }
    }
    var d = Data()
    func add<T>(_ v: T) { withUnsafeBytes(of: v) { d.append(contentsOf: $0) } }
    add(Int32(all.count)); add(Int32(blows.count)); add(Float(c.width)); add(Float(seconds))
    for p in all { for v in p { add(v) } }
    for b in blows { for v in [Float(b.x), Float(b.y), Float(b.z), 0] { add(v) } }
    try! d.write(to: URL(fileURLWithPath: path))
    print("\(all.count) pieces, \(blows.count) blows at \(blows.map { String(format: "%.2f", $0.z) }.joined(separator: " "))")
}

func draw(_ c: Cracks, _ path: String, _ scale: Double) {
    let w = Int(c.width * scale), h = Int(Cracks.height * scale), t = c.time
    var ink = [Float](repeating: 0, count: w * h)
    func each(_ lo: SIMD2<Double>, _ hi: SIMD2<Double>, _ work: (Int, SIMD2<Double>) -> Void) {
        let x0 = max(Int(lo.x) - 2, 0), x1 = min(Int(hi.x) + 2, w - 1), y0 = max(Int(lo.y) - 2, 0), y1 = min(Int(hi.y) + 2, h - 1)
        if x0 <= x1, y0 <= y1 { for y in y0...y1 { for x in x0...x1 { work(y * w + x, SIMD2(Double(x) + 0.5, Double(y) + 0.5)) } } }
    }
    let live = c.pieces.filter { $0.live && $0.full.max() > t }
    // The face behind the edge: what of it shows as it leans.
    for p in live {
        let a = SIMD2<Double>(p.a) * scale, b = SIMD2<Double>(p.b) * scale
        let A = a + SIMD2(-sin(Double(p.heading.x)), cos(Double(p.heading.x))) * Double(p.lean.x) * scale, B = b + SIMD2(-sin(Double(p.heading.y)), cos(Double(p.heading.y))) * Double(p.lean.y) * scale
        let wide = max(simd_distance(a, A), simd_distance(b, B)), grey = Float(0.05 + 0.10 / (1 + wide / 14))
        func tri(_ p: SIMD2<Double>, _ q: SIMD2<Double>, _ r: SIMD2<Double>) {
            func side(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>) -> Double { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
            let s = side(p, q, r)
            if abs(s) < 1e-6 { return }
            each(simd_min(simd_min(p, q), r), simd_max(simd_max(p, q), r)) { i, x in
                if side(p, q, x) / s >= 0, side(q, r, x) / s >= 0, side(r, p, x) / s >= 0 { ink[i] = max(ink[i], grey) }
            }
        }
        tri(a, b, B); tri(a, B, A)
    }
    for p in live {
        let a = SIMD2<Double>(p.a) * scale, e = SIMD2<Double>(p.b) * scale - a, l = max(simd_length_squared(e), 1e-9)
        each(simd_min(a, a + e) - 3 * scale, simd_max(a, a + e) + 3 * scale) { i, x in
            let u = min(max(simd_dot(x - a, e) / l, 0), 1), wide = Double(p.open.x + (p.open.y - p.open.x) * Float(u)) * scale, off = simd_distance(x, a + e * u)
            let melted = p.melting && t > p.full.x + (p.full.y - p.full.x) * u
            ink[i] = max(ink[i], Float(min(max(max(wide, 1) / 2 + 0.5 - off, 0), 1) * min(wide, 1).squareRoot()) * (melted ? 0.3 : 1))
        }
    }
    var bytes = ink.map { UInt8(min($0, 1) * 255) }
    let g = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
    let to = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(to, g.makeImage()!, nil)
    CGImageDestinationFinalize(to)
}

func tell(_ seconds: Double) {
    var c = Cracks(seed: seed, aspect: aspect), worst = 0.0, sum = 0.0, over = 0, open: [Double] = [], count: [Int] = [], ended: [Int32: Double] = [:], blown = 0
    while c.time < seconds {
        let a = DispatchTime.now().uptimeNanoseconds
        c.tick()
        let ms = Double(DispatchTime.now().uptimeNanoseconds - a) / 1e6
        sum += ms
        worst = max(worst, ms)
        if ms > 2 { over += 1 }
        if c.blows.last?.z == c.time { blown += 1 }
        if c.n % (Cracks.rate * 5) == 0, c.time > 30 {
            let live = c.pieces.filter(\.live)
            open.append(live.filter { !$0.melting }.reduce(0) { $0 + $1.length })
            count.append(live.count)
            var long: [Int32: Double] = [:]
            for p in live { long[p.arm, default: 0] += p.length }
            ended.merge(long) { max($0, $1) }
        }
    }
    let l = ended.values.sorted(), o = open.sorted()
    func at(_ q: Double, _ v: [Double]) -> Double { v.isEmpty ? 0 : v[min(Int(q * Double(v.count)), v.count - 1)] }
    print(String(format: "tick %.3f ms, worst %.2f, %d over 2 ms of %d; %d blows", sum / Double(c.n), worst, over, c.n, blown))
    print(String(format: "open crack: least %.0f, median %.0f, most %.0f; pieces %d to %d", o.first ?? 0, at(0.5, o), o.last ?? 0, count.min() ?? 0, count.max() ?? 0))
    print(String(format: "%d cracks: lengths at 5, 25, 50, 75, 95, 99%% are %.1f %.1f %.1f %.0f %.0f %.0f, longest %.0f", l.count, at(0.05, l), at(0.25, l), at(0.5, l), at(0.75, l), at(0.95, l), at(0.99, l), l.last ?? 0))
}

switch args[1] {
case "plan": plan(Double(args[4])!, args[5])
case "tell": tell(Double(args[4])!)
case "draw":
    var c = Cracks(seed: seed, aspect: aspect)
    let times = args[4].split(separator: ",").compactMap { Double($0) }.sorted()
    for t in times {
        while c.time < t { c.tick() }
        draw(c, times.count == 1 ? args[5] : args[5].replacingOccurrences(of: ".png", with: String(format: "_%g.png", t)), args.count > 6 ? Double(args[6])! : 1.5)
    }
    print("blows at \(c.blows.map { String(format: "%.2f (%.0f, %.0f)", $0.z, $0.x, $0.y) }.joined(separator: "; "))")
default: fail("plan, draw or tell")
}
