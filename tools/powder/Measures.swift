import Foundation
import Darkroom
import Metal
import QuartzCore
import Strata
import StrataCore
import simd

/// What is thrown, without throwing it.
func plan() {
    var b = Barrage(seed: a.seed, aspect: aspect), grains = 0, n = 0, late = 9.0, film: [Burst] = []
    while b.next < a.from + a.secs {
        let s = b.burst(), t = s.balls[0]
        guard t.strike >= a.from else { continue }
        n += 1
        grains += s.balls.reduce(0) { $0 + $1.count }
        late = min(late, s.balls.map { $0.strike - $0.born }.min()!)
        film.append(s)
        print(String(format: "%8.2f  at %5.2f %5.2f %5.2f  ", t.strike, t.at.x, t.at.y, t.at.z)
            + s.balls.map { String(format: "%@ %.2f x %.2f (%.1fM)", "\($0.hue)", simd_length($0.velocity), $0.radius, Double($0.count) / 1e6) }.joined(separator: ", "))
    }
    if !a.file.isEmpty { dump(film, a.file) }
    print(String(format: "%d strikes, one every %.2f s, %.2fM grains a second; seen for at least %.2f s before it strikes", n, a.secs / Double(max(n, 1)), Double(grains) / a.secs / 1e6, late))
}

/// The programme for the mock-up's bench.
func dump(_ film: [Burst], _ path: String) {
    func v(_ x: SIMD3<Double>) -> [Double] { [x.x, x.y, x.z] }
    let all: [[String: Any]] = film.map { b in
        ["great": b.great, "gust": ["strike": b.gust.strike, "at": v(b.gust.at), "drift": v(b.gust.drift), "radius": b.gust.radius, "force": b.gust.force] as [String: Any],
         "throws": b.balls.map { t in
            ["strike": t.strike, "born": t.born, "at": v(t.at), "velocity": v(t.velocity), "drift": v(t.drift), "aside": v(t.aside), "radius": t.radius, "count": t.count, "reach": t.reach, "gain": t.gain,
             "spread": t.spread, "rebound": t.rebound, "shed": t.shed, "jets": t.jets, "grit": t.grit, "plane": v(t.plane), "share": t.share, "seed": Int(t.seed), "great": b.great, "hue": "\(t.hue)", "inks": t.hue.inks.map { [Double($0.x), Double($0.y), Double($0.z)] }] as [String: Any] }]
    }
    try! JSONSerialization.data(withJSONObject: all).write(to: URL(fileURLWithPath: path))
}

/// Half a picture each way tells how full it is as well as a whole one.
func watch() {
    let s = studio(a.from), out = Light.target(device, a.size)
    var seen: [(Double, Double)] = []
    for t in stride(from: a.from + 0.2, through: a.from + a.secs, by: 0.2) { autoreleasepool {
        s.picture(at: tick(t), into: out, headroom: 4, pace: a.pace)
        let l = Light(out).tally
        seen.append((t, l.black))
        print(account(s, out))
    } }
    let by = seen.sorted { $0.1 < $1.1 }
    print(String(format: "black: median %.2f; fullest %@; emptiest %@", by[by.count / 2].1, by.prefix(4).map { String(format: "%.2f at %.1f", $0.1, $0.0) }.joined(separator: ", "),
                 by.suffix(4).reversed().map { String(format: "%.2f at %.1f", $0.1, $0.0) }.joined(separator: ", ")))
}

func soak() {
    try? FileManager.default.createDirectory(atPath: a.file, withIntermediateDirectories: true)
    let s = studio(a.from), out = Light.target(device, a.size), start = CACurrentMediaTime()
    for minute in 1...max(1, Int(a.secs / 60)) { autoreleasepool {
        let end = tick(a.from + Double(minute) * 60)
        var ms: [Double] = [], black: [Double] = []
        // A second of it is drawn frame by frame and timed; the rest is only lived through.
        for part in 1...4 {
            s.run(to: end - (4 - part) * 15 * Studio.rate - Studio.rate, pace: a.pace)
            for _ in 0..<(Studio.rate / a.pace) { ms.append(s.picture(at: s.n + a.pace, into: out, headroom: 4, pace: a.pace)) }
            black.append(Light(out).tally.black)
        }
        ms.sort()
        print(account(s, out) + String(format: "  ms %.2f, worst %.2f  black %@  crowded %d  %.0f MB  %.0f s gone", ms[ms.count / 2], ms.last!, black.map { String(format: "%.2f", $0) }.joined(separator: " "),
                                       s.crowded, Double(device.currentAllocatedSize) / 1e6, CACurrentMediaTime() - start))
        if minute % max(1, Int(a.secs / 600)) == 0 { save(Light(out).image(a.crop), "\(a.file)/\(a.seed)_\(Int(s.time)).png") }
    } }
}

func bench() {
    var s = studio(a.from), frames: [(Double, Double)] = []
    let out = Light.target(device, a.size), end = tick(a.from + a.secs)
    s.run(to: tick(a.from), pace: a.pace)
    // Frames follow one another as they do in the saver, a few in flight, so that the GPU keeps its pace.
    var last: MTLCommandBuffer?, waiting: [(Double, MTLCommandBuffer)] = []
    while s.n < end { autoreleasepool {
        let cb = s.queue.makeCommandBuffer()!
        s.advance(cb, ticks: a.pace, size: a.size)
        s.draw(cb, into: out, headroom: 4)
        cb.commit()
        waiting.append((s.time, cb))
        if waiting.count > 2 { waiting[waiting.count - 3].1.waitUntilCompleted() }
        last = cb
    } }
    last?.waitUntilCompleted()
    frames = waiting.map { ($0.0, ($0.1.gpuEndTime - $0.1.gpuStartTime) * 1000) }
    let by = frames.map(\.1).sorted(), worst = frames.max { $0.1 < $1.1 }!
    print(String(format: "%dx%d, %d fps, %.1f to %.1f s, GPU ms a frame: median %.2f  p95 %.2f  worst %.2f at %.2f s", a.size.x, a.size.y, a.fps, a.from, a.from + a.secs, by[by.count / 2], by[by.count * 95 / 100], worst.1, worst.0))
    // Each step alone around the worst of it, so they add up to more than the frame: nothing overlaps, and every buffer has its own overhead.
    s = studio(worst.0)
    s.run(to: tick(worst.0) - 5 * a.pace, pace: a.pace)
    var kernels: [String: Double] = [:], alone: [(String, MTLCommandBuffer)] = []
    for _ in 0..<10 { autoreleasepool {
        Pass.each = { alone.append(($0, $1)) }
        let cb = s.queue.makeCommandBuffer()!
        s.advance(cb, ticks: a.pace, size: a.size)
        s.draw(cb, into: out, headroom: 4)
        Pass.each = nil
        cb.commit()
        cb.waitUntilCompleted()
        for (name, b) in alone { b.waitUntilCompleted(); kernels[name, default: 0] += (b.gpuEndTime - b.gpuStartTime) * 100 }
        alone.removeAll()
    } }
    print("  " + kernels.sorted { $0.value > $1.value }.map { String(format: "%@ %.2f", $0.key, $0.value) }.joined(separator: "  "))
}
