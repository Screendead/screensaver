// The microscope's workbench: grows the saver's own cultures offline. `make culture` builds it to build/microscope/culture; run
// it under tools/vrgpu. With no arguments it lists its verbs.
import AppKit
import CoreText
import Metal
import Strata
import StrataCore
import simd

let usage = """
  still <out.png> --at 10,60       pictures after that many seconds of life (one file per time), and the view each one took
  sheet <out.png> --at 60 --sweep feed=0.02,0.03 [--sweep pump=...]   a contact sheet over one or two numbers, or over seed
  clip  <out.mp4> --from 30 --secs 10 [--speed 1] [--fps 60]          the operator's path is written beside it, a line a tick
  soak  <out dir> --at 10,60,600,3600 --every 60   a long run: a line of measurements every so often, pictures at the times
  life  --from 60 --secs 60        how many bodies divide, merge and vanish a minute, looking every half second
  bench --at 60,300                GPU ms of a whole frame and of its two halves at each time, then of its dearest steps, for --slide
                                   or for all of them in turn (run it under tools/vrgpu --time)
  all:  --slide \(Slide.allCases.map(\.rawValue).joined(separator: "|")) --seed n --size WxH --set name=value,...
        --span s [--center x,y]    a fixed view, s grid cells across, in place of the operator's
        --change s                 change the slide after s seconds of each world, as the saver does after twenty minutes; with no
                                   --slide the next one is drawn from the seed
        --headroom 4               for a screen that shows 4 times white: the picture is saved 4 times darker, and its light printed
        --set duel=600 (wild)      evolve that long, then set the descendants against their ancestors
"""

struct Sweep { var name = "", values: [Float] = [0] }

struct Arguments {
    var verb = "help", file = "", slide: Slide?, size = SIMD2(1728, 1116), seed: UInt32 = 1
    var span: Double?, center: Point?, change: Double?
    var times: [Double] = [30], from = 30.0, secs = 10.0, fps = 60, every = 60.0, speed = 1, headroom: Float = 1
    var set: [String: Float] = [:], sweeps: [Sweep] = []

    init(_ a: [String]) {
        var i = 1
        func next() -> String { i += 1; return i < a.count ? a[i] : "" }
        func numbers(_ s: some StringProtocol, _ by: Character = ",") -> [Double] { s.split(separator: by).compactMap { Double($0) } }
        func pair(_ s: some StringProtocol) -> (String, String) { let p = s.split(separator: "=", maxSplits: 1); return (String(p[0]), p.count > 1 ? String(p[1]) : "") }
        while i < a.count {
            switch a[i] {
            case "--slide": slide = Slide(rawValue: next())
            case "--size": let p = numbers(next(), "x"); size = SIMD2(Int(p[0]), Int(p[1]))
            case "--seed": seed = UInt32(next()) ?? 1
            case "--span": span = Double(next())
            case "--center": let p = numbers(next()); center = Point(p[0], p[1])
            case "--change": change = Double(next())
            case "--at": times = numbers(next())
            case "--from": from = Double(next()) ?? 30
            case "--secs": secs = Double(next()) ?? 10
            case "--fps": fps = Int(next()) ?? 60
            case "--every": every = Double(next()) ?? 60
            case "--speed": speed = Int(next()) ?? 1
            case "--headroom": headroom = Float(next()) ?? 1
            case "--set": for s in next().split(separator: ",") { let p = pair(s); set[p.0] = Float(p.1) }
            case "--sweep": let p = pair(next()); sweeps.append(Sweep(name: p.0, values: numbers(p.1).map(Float.init)))
            default: if verb == "help" { verb = a[i] } else { file = a[i] }
            }
            i += 1
        }
    }
}

let a = Arguments(CommandLine.arguments)
setvbuf(stdout, nil, _IOLBF, 0)
guard ["still", "sheet", "clip", "soak", "life", "bench"].contains(a.verb) else { print(usage); exit(a.verb == "help" ? 0 : 2) }
guard let device = MTLCreateSystemDefaultDevice(), let gpu = GPU(device: device, library: "Microscope") else { print("no GPU, or no Microscope.metallib beside me"); exit(1) }

func dish(_ slide: Slide? = a.slide ?? (a.change == nil ? .wild : nil), seed: UInt32 = a.seed, _ set: [String: Float] = a.set) -> Dish {
    guard let d = Dish(gpu: gpu, slide: slide, seed: seed, aspects: [Double(a.size.y) / Double(a.size.x)], lifetime: a.change.map { Int($0 * 60) }, patient: true, overrides: set) else { print("the culture failed to start"); exit(1) }
    for u in d.culture.lab.unread { print("warning: nothing reads --set \(u)") }
    return d
}
func target(_ size: SIMD2<Int>) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: a.headroom > 1 ? .rgba16Float : .bgra8Unorm, width: size.x, height: size.y, mipmapped: false)
    d.usage = [.shaderRead, .shaderWrite, .renderTarget]
    d.storageMode = .shared
    return device.makeTexture(descriptor: d)!
}
var fixed: (Point, Double)? { a.span.map { (a.center ?? .zero, $0) } }
/// What each half float of light is in a PNG `headroom` times darker.
let darker: [UInt8] = (0..<65536).map {
    let x = min(max(Float(Float16(bitPattern: UInt16($0))) / a.headroom, 0), 1)
    return x.isNaN ? 0 : UInt8((x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055) * 255 + 0.5)
}
func picture(_ d: Dish, _ out: MTLTexture) -> [UInt8] {
    let cb = d.queue.makeCommandBuffer()!
    d.draw(cb, eye: 0, into: out, headroom: a.headroom, fixed: fixed)
    cb.commit()
    cb.waitUntilCompleted()
    var px = [UInt8](repeating: 0, count: out.width * out.height * 4)
    if out.pixelFormat == .rgba16Float {
        var light = [Float16](repeating: 0, count: px.count)
        out.getBytes(&light, bytesPerRow: out.width * 8, from: MTLRegionMake2D(0, 0, out.width, out.height), mipmapLevel: 0)
        for i in stride(from: 0, to: px.count, by: 4) { for c in 0..<3 { px[i + 2 - c] = darker[Int(light[i + c].bitPattern)] } }
        return px
    }
    out.getBytes(&px, bytesPerRow: out.width * 4, from: MTLRegionMake2D(0, 0, out.width, out.height), mipmapLevel: 0)
    return px
}
func png(_ bgra: [UInt8], _ size: SIMD2<Int>, _ path: String) {
    let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    let image = CGImage(width: size.x, height: size.y, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size.x * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: info, provider: CGDataProvider(data: Data(bgra) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let to = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(to, image, nil)
    CGImageDestinationFinalize(to)
}

/// The separate bodies in a culture, counted from its matter on a grid half its size, or smaller if that is all it shows.
struct Bodies {
    var count = 0, cover = 0.0, median = 0, largest = 0.0, matter: [Float] = []
    /// Each place's body (0 for none) and each body's area, for following bodies from one look to the next.
    var label: [Int32] = [], areas: [Int32: Int] = [:], each: Int

    init(_ d: Dish) {
        d.culture.lab.now(d.culture.expose)
        let map = d.culture.body, px = d.culture.lab.read(map, as: SIMD4<Float16>()), g = d.culture.lab.grid
        let k = map.width == g.x ? 2 : 1, w = map.width / k, h = map.height / k
        each = g.x * g.x / w / w
        matter = (0..<(w * h)).map { let i = $0 / w * k * map.width + $0 % w * k; return Float(px[i].x + px[i + k - 1].x + px[i + (k - 1) * map.width].x + px[i + (k - 1) * (map.width + 1)].x) / 4 }
        var parent = Array(0..<(w * h))
        func root(_ i: Int) -> Int { var i = i; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
        let on = matter.map { $0 > 0.35 }
        for i in on.indices where on[i] {
            for j in [i / w * w + (i % w + 1) % w, (i + w) % (w * h)] where on[j] { parent[root(i)] = root(j) }
        }
        label = on.indices.map { on[$0] ? Int32(root($0) + 1) : 0 }
        for l in label where l != 0 { areas[l, default: 0] += each }
        cover = Double(areas.values.reduce(0, +)) / Double(g.x * g.y)
        areas = areas.filter { $0.value >= 24 }
        let sizes = areas.values.sorted()
        count = sizes.count
        median = sizes.isEmpty ? 0 : sizes[sizes.count / 2]
        largest = Double(sizes.last ?? 0) / Double(g.x * g.y)
    }

    /// What became of the bodies by the look `b`, half a second later.
    func became(_ b: Bodies) -> SIMD3<Int> {
        var shared: [Int32: [Int32: Int]] = [:], kept: Set<Int32> = [], children: [Int32: Int] = [:], merged = 0
        for i in label.indices where areas[label[i]] != nil && b.areas[b.label[i]] != nil {
            shared[b.label[i], default: [:]][label[i], default: 0] += 1
            kept.insert(label[i])
        }
        for parents in shared.values {
            children[parents.max { ($0.value, $0.key) < ($1.value, $1.key) }!.key, default: 0] += 1
            merged += max(0, parents.filter { Double($0.value * each) > 0.3 * Double(areas[$0.key]!) }.count - 1)
        }
        return SIMD3(children.values.reduce(0) { $0 + $1 - 1 }, merged, areas.count - kept.count)
    }
}

/// How much of the slide the water stirs, and how far it bends the light there, in points of a 1728-point screen: half of it less
/// than the first number, all but a fiftieth less than the second. Past a fold of 1 a place is seen twice.
func swell(_ d: Dish) -> String {
    let px = d.culture.lab.read(d.water.lens, as: SIMD4<Float16>()).filter { $0.w > 0 }, bend = Picture.bend * 1.25
    guard !px.isEmpty else { return "water still  " }
    let far = px.map { (Float($0.x) * Float($0.x) + Float($0.y) * Float($0.y)).squareRoot() * bend }.sorted()
    let fold = px.map { -Float($0.z) * bend * Float(d.water.lens.width) / 1728 / 0.96 }.sorted()
    let n = px.count, all = d.water.lens.width * d.water.lens.height
    return String(format: "water stirs %.0f%%, bends %.1f %.1f, folds %.2f  ", 100 * Double(n) / Double(all), far[n / 2], far[n * 98 / 100], fold[n * 98 / 100])
}

var before: [Float] = []
func measure(_ d: Dish) -> String {
    let b = Bodies(d)
    // How much of the matter is somewhere else than at the last line: 0 is frozen.
    let moved = before.count == b.matter.count ? zip(before, b.matter).reduce(0) { $0 + abs($1.0 - $1.1) } / max(before.reduce(0, +) + b.matter.reduce(0, +), 1e-6) : 0
    before = b.matter
    return String(format: "%6.0f s  bodies %4d  cover %4.1f%%  median area %5d  largest %4.1f%%  moved %.2f  ", Double(d.age) / 60, b.count, b.cover * 100, b.median, b.largest * 100, moved)
        + swell(d) + d.culture.census().map { String(format: "%@ %.4g", $0.0, $0.1) }.joined(separator: "  ")
}

switch a.verb {
case "still":
    let d = dish(), out = target(a.size)
    for t in a.times.sorted() {
        // Its trails take the last second to draw.
        let end = Int((t * 60).rounded())
        d.run(to: end - 60)
        for n in max(end - 59, 1)...end { autoreleasepool { d.run(to: n); _ = picture(d, out) } }
        png(picture(d, out), a.size, a.times.count == 1 ? a.file : a.file.replacingOccurrences(of: ".png", with: "_\(Int(t)).png"))
        print(measure(d), String(format: " --center %.0f,%.0f --span %.0f", d.eyes[0].center.x, d.eyes[0].center.y, d.eyes[0].span))
    }
case "sheet":
    let xs = a.sweeps.first ?? Sweep(), ys = a.sweeps.count > 1 ? a.sweeps[1] : Sweep()
    let w = min(720, 2600 / xs.values.count), size = SIMD2(w, w * a.size.y / a.size.x), all = SIMD2(size.x * xs.values.count, size.y * ys.values.count), out = target(size)
    var px = [UInt8](repeating: 0, count: all.x * all.y * 4)
    for (j, y) in ys.values.enumerated() { for (i, x) in xs.values.enumerated() { autoreleasepool {
        var set = a.set, seed = a.seed
        for (name, v) in [(xs.name, x), (ys.name, y)] where !name.isEmpty { if name == "seed" { seed = UInt32(v) } else { set[name] = v } }
        let d = dish(seed: seed, set)
        d.run(to: Int(a.times[0] * 60))
        let p = picture(d, out)
        print("\(xs.name) \(x) \(ys.name) \(y)", measure(d))
        for r in 0..<size.y { let o = ((j * size.y + r) * all.x + i * size.x) * 4; px.replaceSubrange(o..<(o + size.x * 4), with: p[(r * size.x * 4)..<((r + 1) * size.x * 4)]) }
    } } }
    let c = CGContext(data: &px, width: all.x, height: all.y, bitsPerComponent: 8, bytesPerRow: all.x * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    for (j, y) in ys.values.enumerated() { for (i, x) in xs.values.enumerated() {
        let text = [(xs.name, x), (ys.name, y)].filter { !$0.0.isEmpty }.map { "\($0.0) \($0.1)" }.joined(separator: "  ")
        c.textPosition = CGPoint(x: i * size.x + 8, y: all.y - j * size.y - 20)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white])), c)
    } }
    png(px, all, a.file)
case "clip":
    let d = dish(), out = target(a.size), ff = Process(), pipe = Pipe()
    d.run(to: Int(a.from * 60))
    ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
    ff.arguments = ["-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(a.size.x)x\(a.size.y)", "-r", "\(a.fps)", "-i", "-",
                    "-c:v", "libx264", "-preset", "slow", "-tune", "animation", "-crf", "20", "-pix_fmt", "yuv420p", "-movflags", "+faststart", a.file]
    ff.standardInput = pipe
    try! ff.run()
    var path = ""
    d.eyes[0].onShot = { n, shot, move in print(String(format: "%7.1f s  %@  span %.0f  move %.1f s  hold %.0f s", Double(n) / 60, shot.kind.rawValue, shot.span, move, shot.hold)) }
    for f in 0..<Int(a.secs * Double(a.fps)) { autoreleasepool {
        d.run(to: Int(a.from * 60) + (f + 1) * a.speed * 60 / a.fps)
        path += "\(d.age) \(d.eyes[0].center.x) \(d.eyes[0].center.y) \(d.eyes[0].span)\n"
        pipe.fileHandleForWriting.write(Data(picture(d, out)))
    } }
    try? path.write(toFile: a.file + ".path", atomically: true, encoding: .utf8)
    try! pipe.fileHandleForWriting.close()
    ff.waitUntilExit()
case "soak":
    let d = dish(), out = target(a.size), name = "\(d.slide.rawValue)_\(a.seed)"
    try? FileManager.default.createDirectory(atPath: a.file, withIntermediateDirectories: true)
    var log = ""
    for t in Set(stride(from: a.every, through: a.times.max()!, by: a.every)).union(a.times).sorted() { autoreleasepool {
        d.run(to: Int((t * 60).rounded()))
        let line = measure(d)
        print(line)
        log += line + "\n"
        try? log.write(toFile: "\(a.file)/\(name).txt", atomically: true, encoding: .utf8)
        if a.times.contains(t) { png(picture(d, out), a.size, "\(a.file)/\(name)_\(Int(t)).png") }
    } }
case "life":
    let d = dish()
    d.run(to: Int(a.from * 60))
    var last = Bodies(d), sum = SIMD3<Int>(), bodies = 0
    for _ in 0..<Int(a.secs * 2) { autoreleasepool {
        d.run(to: d.age + 30)
        let now = Bodies(d)
        sum &+= last.became(now)
        bodies += now.count
        last = now
    } }
    let rate = SIMD3<Double>(sum) * 60 / a.secs
    print(String(format: "%@ seed %d from %.0f s: %.0f bodies on average; a minute: %.0f divide, %.0f merge, %.0f vanish", d.slide.rawValue, a.seed, a.from, Double(bodies) / (a.secs * 2), rate.x, rate.y, rate.z))
case "bench": for slide in a.slide.map({ [$0] }) ?? Slide.allCases {
    let d = dish(slide), out = target(a.size)
    for t in a.times.sorted() {
        d.run(to: Int((t * 60).rounded()))
        func line(_ v: [Double]) -> String { let s = v.sorted(); return String(format: "median %.2f  p95 %.2f  worst %.2f", s[s.count / 2], s[s.count * 95 / 100], s.last!) }
        // A tick a frame on mains, two at 30 frames a second on battery.
        for ticks in [1, 2] {
            var life: [Double] = [], picture: [Double] = []
            for _ in 0..<240 / ticks { autoreleasepool {
                let one = d.queue.makeCommandBuffer()!, two = d.queue.makeCommandBuffer()!
                d.advance(one, ticks: ticks)
                d.draw(two, eye: 0, into: out, fixed: fixed)
                one.commit()
                two.commit()
                two.waitUntilCompleted()
                life.append((one.gpuEndTime - one.gpuStartTime) * 1000)
                picture.append((two.gpuEndTime - two.gpuStartTime) * 1000)
            } }
            print("\(slide.rawValue) at \(Int(t)) s, \(a.size.x)x\(a.size.y), \(ticks) tick\(ticks == 1 ? "" : "s") a frame, GPU ms: life \(line(life)); picture \(line(picture)); frame \(line(zip(life, picture).map(+)))")
        }
        // Each step alone, so they add up to more than the frame: nothing overlaps, and every buffer has its own overhead.
        var kernels: [String: Double] = [:], alone: [(String, MTLCommandBuffer)] = []
        for _ in 0..<60 { autoreleasepool {
            Pass.each = { alone.append(($0, $1)) }
            let cb = d.queue.makeCommandBuffer()!
            d.advance(cb, ticks: 1)
            d.draw(cb, eye: 0, into: out, fixed: fixed)
            Pass.each = nil
            cb.commit()
            cb.waitUntilCompleted()
            for (name, b) in alone { kernels[name, default: 0] += (b.gpuEndTime - b.gpuStartTime) * 1000 / 60 }
            alone.removeAll()
        } }
        print("  " + kernels.sorted { $0.value > $1.value }.prefix(8).map { String(format: "%@ %.2f", $0.key, $0.value) }.joined(separator: "  "))
    }
}
default: break
}
