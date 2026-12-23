import AppKit
import CoreText
import Metal
import MetalKit
import simd

/// A culture: matter on a wrapping grid, advanced a sixtieth of a second at a time.
protocol Culture: AnyObject {
    init(_ c: Context)
    /// One sixtieth of a second of life. `n` counts them from birth.
    func tick(_ cb: MTLCommandBuffer, _ n: Int)
    /// Brings `body` and `pigment` up to date for a picture (see Optics.metal for what they hold). Both need mips.
    func expose(_ cb: MTLCommandBuffer)
    var body: MTLTexture { get }
    var pigment: MTLTexture { get }
    /// Measurements for the log, read back after the queue is idle: strains alive, mean genes and so on.
    func stats() -> [(String, Double)]
    /// The kernel that draws it: the shared microscope, or the culture's own with the same bindings.
    var optics: String { get }
    /// Anything more that kernel reads, from buffer 1 up.
    func dress(_ e: MTLComputeCommandEncoder)
}
extension Culture {
    var optics: String { "microscope" }
    func dress(_ e: MTLComputeCommandEncoder) {}
}

struct View {
    var center = SIMD2<Float>(), span = SIMD2<Float>(), grid = SIMD2<Float>(), out = SIMD2<Float>()
    var time: Float = 0, line: Float = 1, fill: Float = 0, skin: Float = 0, core: Float = 0
    var seed: UInt32 = 0
}

final class Context {
    let device = MTLCreateSystemDefaultDevice()!
    let queue: MTLCommandQueue
    let library: MTLLibrary
    let seed: UInt32
    let grid: SIMD2<Int>
    private let overrides: [String: Float]
    private(set) var used: [String: Float] = [:]
    private var pipes: [String: MTLComputePipelineState] = [:]

    init(name: String, seed: UInt32, across: Int, aspect: Double, set: [String: Float]) {
        queue = device.makeCommandQueue()!
        self.seed = seed
        overrides = set
        grid = SIMD2(across, Int((Double(across) / aspect / 8).rounded()) * 8)
        // Read at launch, so a shader edit needs no rebuild.
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        let root = exe.appendingPathComponent("../../prototypes/microscope").standardized.path
        let files = ["host/Common.metal", "host/Optics.metal", "host/Survey.metal", "\(name)/\(name.capitalized).metal"]
        let source = files.map { f in
            let p = root + "/" + f
            guard let s = try? String(contentsOfFile: p, encoding: .utf8) else { fatalError("no \(p)") }
            return "#line 1 \"\(f)\"\n" + s
        }.joined(separator: "\n")
        let o = MTLCompileOptions()
        o.languageVersion = .version3_1
        do { library = try device.makeLibrary(source: source, options: o) } catch { print(error.localizedDescription); exit(1) }
    }

    /// A tuning number: its default, or what `--set name=value` says.
    func param(_ name: String, _ value: Float) -> Float {
        let v = overrides[name] ?? value
        used[name] = v
        return v
    }
    var unknown: [String] { overrides.keys.filter { used[$0] == nil } }

    func pipeline(_ name: String) -> MTLComputePipelineState {
        if let p = pipes[name] { return p }
        guard let f = library.makeFunction(name: name) else { fatalError("no kernel \(name)") }
        let p = try! device.makeComputePipelineState(function: f)
        pipes[name] = p
        return p
    }
    func texture(_ format: MTLPixelFormat, _ w: Int, _ h: Int, mips: Bool = false, shared: Bool = false) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: mips)
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = shared ? .shared : .private
        return device.makeTexture(descriptor: d)!
    }
    func texture(_ format: MTLPixelFormat, mips: Bool = false) -> MTLTexture { texture(format, grid.x, grid.y, mips: mips) }
    func buffer(_ length: Int, shared: Bool = false) -> MTLBuffer {
        device.makeBuffer(length: length, options: shared ? .storageModeShared : .storageModePrivate)!
    }
    func buffer<T>(_ values: [T]) -> MTLBuffer {
        values.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)! }
    }
    func now(_ work: (MTLCommandBuffer) -> Void) {
        let cb = queue.makeCommandBuffer()!
        work(cb)
        cb.commit()
        cb.waitUntilCompleted()
        if let e = cb.error { print("GPU error: \(e.localizedDescription)"); exit(1) }
    }
    /// A texture's pixels, for measurements.
    func read<T>(_ t: MTLTexture, _ zero: T) -> [T] {
        let row = t.width * MemoryLayout<T>.stride, b = buffer(row * t.height, shared: true)
        now { cb in
            let e = cb.makeBlitCommandEncoder()!
            e.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: t.width, height: t.height, depth: 1),
                   to: b, destinationOffset: 0, destinationBytesPerRow: row, destinationBytesPerImage: row * t.height)
            e.endEncoding()
        }
        return Array(UnsafeBufferPointer(start: b.contents().bindMemory(to: T.self, capacity: t.width * t.height), count: t.width * t.height))
    }
    func read<T>(_ b: MTLBuffer, _ zero: T, _ count: Int) -> [T] {
        let c = buffer(count * MemoryLayout<T>.stride, shared: true)
        now { cb in
            let e = cb.makeBlitCommandEncoder()!
            e.copy(from: b, sourceOffset: 0, to: c, destinationOffset: 0, size: c.length)
            e.endEncoding()
        }
        return Array(UnsafeBufferPointer(start: c.contents().bindMemory(to: T.self, capacity: count), count: count))
    }
}

extension MTLCommandBuffer {
    /// One dispatch over a grid: textures and buffers bind in the order given.
    func run(_ p: MTLComputePipelineState, _ w: Int, _ h: Int = 1, textures: [MTLTexture?] = [], buffers: [MTLBuffer?] = [], constants: (MTLComputeCommandEncoder) -> Void = { _ in }) {
        let e = makeComputeCommandEncoder()!
        e.setComputePipelineState(p)
        for (i, t) in textures.enumerated() { e.setTexture(t, index: i) }
        for (i, b) in buffers.enumerated() { e.setBuffer(b, offset: 0, index: i) }
        constants(e)
        e.dispatchThreads(MTLSize(width: w, height: h, depth: 1),
                          threadsPerThreadgroup: h == 1 ? MTLSize(width: p.maxTotalThreadsPerThreadgroup, height: 1, depth: 1) : MTLSize(width: 16, height: 16, depth: 1))
        e.endEncoding()
    }
    func mips(_ t: MTLTexture...) {
        let e = makeBlitCommandEncoder()!
        for t in t { e.generateMipmaps(for: t) }
        e.endEncoding()
    }
}
extension MTLComputeCommandEncoder {
    func set<T>(_ v: T, _ i: Int) { var v = v; setBytes(&v, length: MemoryLayout<T>.stride, index: i) }
}

/// Draws a culture through the shared microscope.
final class Scope {
    let c: Context
    let size: SIMD2<Int>
    var view = View()
    let zoom: Float, drift: Float, at: SIMD2<Float>?
    let survey: Survey?

    init(_ c: Context, size: SIMD2<Int>, zoom: Float, drift: Float, at: SIMD2<Float>?, survey: Survey?) {
        self.c = c
        self.size = size
        self.zoom = zoom
        self.drift = drift
        self.at = at
        self.survey = survey
        view.seed = c.seed
        view.grid = SIMD2<Float>(c.grid)
        view.out = SIMD2<Float>(size)
        // In points of a 1728-point screen, whatever the picture's size.
        view.line = max(c.param("line", 1.25) * Float(size.x) / 1728, 1)
        view.fill = c.param("fill", 0.014)
        view.skin = c.param("skin", 0.35)
        view.core = c.param("core", 0.5)
    }

    func draw(_ cb: MTLCommandBuffer, _ culture: Culture, seconds t: Double, into out: MTLTexture) {
        culture.expose(cb)
        let t = Float(t)
        var across = view.grid.x * zoom
        if let hand = survey?.hand {
            across = Float(hand.span)
            view.center = SIMD2<Float>(hand.center - hand.grid * (hand.center / hand.grid).rounded(.down))
        } else {
            // The stage creeps on for ever; the world wraps.
            view.center = (at ?? view.grid * 0.5) + SIMD2(t, 26 * sin(t * 0.017)) * drift
        }
        view.span = SIMD2(across, across * view.out.y / view.out.x)
        view.time = t
        cb.run(c.pipeline(culture.optics), size.x, size.y, textures: [culture.body, culture.pigment, out]) { $0.set(self.view, 0); culture.dress($0) }
    }
}

/// What a frame holds, counted from the thickness map: measurement only, never read by a culture.
struct Census {
    var bodies = 0, cover = 0.0, median = 0.0, mass = 0.0, broth = 0.0, largest = 0.0
    /// Each place's body (0 for none) and each body's area, for following bodies from one look to the next.
    var label: [Int32] = [], areas: [Int32: Int] = [:]

    init(_ px: [SIMD4<Float16>], _ g: SIMD2<Int>, threshold: Float) {
        // Labels on a half-size grid, joined across the wrap.
        let w = g.x / 2, h = g.y / 2
        var on = [Bool](repeating: false, count: w * h)
        for y in 0..<h { for x in 0..<w {
            let i = (y * 2) * g.x + x * 2
            let m = (Float(px[i].x) + Float(px[i + 1].x) + Float(px[i + g.x].x) + Float(px[i + g.x + 1].x)) / 4
            mass += Double(m); broth += Double(px[i].w)
            on[y * w + x] = m > threshold
        } }
        mass /= Double(w * h); broth /= Double(w * h)
        var parent = Array(0..<(w * h))
        func root(_ i: Int) -> Int { var i = i; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
        for y in 0..<h { for x in 0..<w where on[y * w + x] {
            let i = y * w + x
            for j in [y * w + (x + 1) % w, ((y + 1) % h) * w + x] where on[j] { parent[root(i)] = root(j) }
        } }
        var area: [Int: Int] = [:]
        for i in 0..<(w * h) where on[i] { area[root(i), default: 0] += 4 }
        label = (0..<(w * h)).map { on[$0] ? Int32(root($0) + 1) : 0 }
        areas = Dictionary(uniqueKeysWithValues: area.filter { $0.value >= 24 }.map { (Int32($0.key + 1), $0.value) })
        let sizes = area.values.filter { $0 >= 24 }.sorted()
        bodies = sizes.count
        cover = Double(area.values.reduce(0, +)) / Double(g.x * g.y)
        median = sizes.isEmpty ? 0 : Double(sizes[sizes.count / 2])
        largest = Double(sizes.last ?? 0) / Double(g.x * g.y)
    }
}

/// What became of the bodies between two looks half a second apart.
struct Changes {
    var divided = 0, merged = 0, vanished = 0

    init(_ a: Census, _ b: Census) {
        var shared: [Int64: Int] = [:]
        for i in 0..<a.label.count where a.areas[a.label[i]] != nil && b.areas[b.label[i]] != nil {
            shared[Int64(a.label[i]) << 32 | Int64(b.label[i]), default: 0] += 4
        }
        var from: [Int32: [Int32: Int]] = [:], to: [Int32: Int] = [:]
        for (k, n) in shared {
            let x = Int32(k >> 32), y = Int32(truncatingIfNeeded: k & 0xffffffff)
            from[y, default: [:]][x] = n
            to[x, default: 0] += n
        }
        var young: [Int32: Int] = [:]
        for (_, parents) in from {
            young[parents.max { $0.value < $1.value }!.key, default: 0] += 1
            merged += max(0, parents.filter { Double($0.value) > 0.3 * Double(a.areas[$0.key]!) }.count - 1)
        }
        divided = young.values.reduce(0) { $0 + $1 - 1 }
        vanished = a.areas.keys.filter { to[$0] == nil }.count
    }
}

func png(_ bgra: [UInt8], _ w: Int, _ h: Int, _ path: String) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: cs, bitmapInfo: info,
                      provider: CGDataProvider(data: Data(bgra) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil)
    CGImageDestinationFinalize(d)
}

struct Arguments {
    var verb = "help", file = ""
    var size = SIMD2(1728, 1116), across = 0, seed: UInt32 = 1
    var zoom: Float?, drift: Float?, at: SIMD2<Float>?
    var times: [Double] = [30], from = 30.0, secs = 10.0, fps = 60, every = 60.0, speed = 1
    var operated = false
    var set: [String: Float] = [:]
    var sweeps: [(String, [Float])] = []

    init(_ a: [String]) {
        var i = 1
        func next() -> String { i += 1; return i < a.count ? a[i] : "" }
        func pair(_ s: String) -> [String] { s.split(separator: "=", maxSplits: 1).map(String.init) }
        while i < a.count {
            switch a[i] {
            case "--size": let p = next().split(separator: "x").compactMap { Int($0) }; size = SIMD2(p[0], p[1])
            case "--grid": across = Int(next())!
            case "--seed": seed = UInt32(next())!
            case "--zoom": zoom = Float(next())!
            case "--drift": drift = Float(next())!
            case "--center": let p = next().split(separator: ",").compactMap { Float($0) }; at = SIMD2(p[0], p[1])
            case "--at": times = next().split(separator: ",").compactMap { Double($0) }
            case "--from": from = Double(next())!
            case "--secs": secs = Double(next())!
            case "--fps": fps = Int(next())!
            case "--every": every = Double(next())!
            case "--speed": speed = Int(next())!
            case "--operator": operated = true
            case "--set": for s in next().split(separator: ",") { let p = pair(String(s)); set[p[0]] = Float(p[1])! }
            case "--sweep": let p = pair(next()); sweeps.append((p[0], p[1].split(separator: ",").compactMap { Float($0) }))
            default: if verb == "help" { verb = a[i] } else { file = a[i] }
            }
            i += 1
        }
    }
}

let usage = """
  still <out.png> --at 10,60       pictures after that many seconds of life (one file per time)
  sheet <out.png> --at 60 --sweep feed=0.02,0.03 [--sweep kill=...]   a contact sheet over one or two numbers
  clip  <out.mp4> --from 30 --secs 10 [--speed 1]
  soak  <out dir> --at 10,60,600,3600 --every 60   a long run: a line of measurements every so often, pictures at the times
  life  --from 60 --secs 60        how many bodies divide, merge and vanish a minute, looking every half second
  bench                            whole-frame GPU ms (run it under tools/vrgpu --time)
  live  [--secs n]                 full screen; any key or click closes it
  all:  --seed n --size WxH --grid across --zoom z --center x,y --drift d --set name=value,...
        --operator  someone at the microscope moves the view; live and clip have it already where the stage drifts, and
                    --zoom, --center or --drift takes it away. A clip's path is written beside it, a line a tick.
"""

/// Runs the prototype named `name`. What the flags don't say: the grid's width, how much of it the picture shows, and how fast
/// the stage creeps (grid cells a second); one that creeps is handed to the operator in `live` and `clip`.
func prototype(_ name: String, across: Int, zoom: Float = 1, drift: Float = 0, threshold: Float = 0.25, _ make: @escaping (Context) -> Culture) {
    let a = Arguments(CommandLine.arguments)
    setvbuf(stdout, nil, _IOLBF, 0)

    func bench(_ size: SIMD2<Int>, _ set: [String: Float]) -> (Context, Culture, Scope) {
        let c = Context(name: name, seed: a.seed, across: a.across > 0 ? a.across : across, aspect: Double(a.size.x) / Double(a.size.y), set: set)
        let culture = make(c)
        let free = a.zoom == nil && a.at == nil && a.drift == nil, shown = a.verb == "live" || a.verb == "clip"
        let survey = free && (a.operated || (shown && drift > 0))
            ? Survey(c, start: a.verb == "clip" ? Int(a.from * 60) : 0, aspect: Double(size.y) / Double(size.x), patient: a.verb != "live") : nil
        let s = Scope(c, size: size, zoom: a.zoom ?? zoom, drift: a.drift ?? drift, at: a.at, survey: survey)
        for u in c.unknown { print("warning: nothing reads --set \(u)") }
        return (c, culture, s)
    }
    // Committed in batches: one command buffer a tick would spend longer in the driver than on the GPU.
    func advance(_ c: Context, _ culture: Culture, _ from: Int, _ to: Int, _ s: Scope? = nil) {
        var n = from
        while n < to { autoreleasepool {
            let cb = c.queue.makeCommandBuffer()!
            for _ in 0..<min(8, to - n) { s?.survey?.tick(cb, culture, n); culture.tick(cb, n); n += 1 }
            cb.commit()
            if n % 64 < 8 || n >= to { cb.waitUntilCompleted() }
            if let e = cb.error { print("GPU error: \(e.localizedDescription)"); exit(1) }
        } }
    }
    func picture(_ c: Context, _ culture: Culture, _ s: Scope, _ t: Double) -> [UInt8] {
        let out = c.texture(.bgra8Unorm, s.size.x, s.size.y, shared: true)
        c.now { s.draw($0, culture, seconds: t, into: out) }
        var px = [UInt8](repeating: 0, count: s.size.x * s.size.y * 4)
        out.getBytes(&px, bytesPerRow: s.size.x * 4, from: MTLRegionMake2D(0, 0, s.size.x, s.size.y), mipmapLevel: 0)
        return px
    }
    func named(_ path: String, _ t: Double) -> String {
        a.times.count == 1 ? path : path.replacingOccurrences(of: ".png", with: "_\(Int(t)).png")
    }
    func measure(_ c: Context, _ culture: Culture, _ t: Double, _ last: inout [SIMD4<Float16>]) -> String {
        c.now { culture.expose($0) }
        let px = c.read(culture.body, SIMD4<Float16>())
        let k = Census(px, c.grid, threshold: threshold)
        // How much of the matter is somewhere else than at the last line: 0 is frozen.
        var moved = 0.0, sum = 0.0
        if last.count == px.count { for i in stride(from: 0, to: px.count, by: 7) { moved += Double(abs(px[i].x - last[i].x)); sum += Double(px[i].x + last[i].x) } }
        last = px
        let own = culture.stats().map { String(format: "%@ %.4g", $0.0, $0.1) }.joined(separator: "  ")
        return String(format: "%6.0f s  bodies %4d  cover %4.1f%%  median area %5.0f  largest %4.1f%%  matter %.3f  broth %.3f  moved %.2f  ",
                      t, k.bodies, k.cover * 100, k.median, k.largest * 100, k.mass, k.broth, sum > 0 ? moved / sum : 0) + own
    }

    switch a.verb {
    case "still":
        let (c, culture, s) = bench(a.size, a.set)
        var n = 0, last: [SIMD4<Float16>] = []
        for t in a.times {
            advance(c, culture, n, Int(t * 60), s); n = Int(t * 60)
            png(picture(c, culture, s, t), s.size.x, s.size.y, named(a.file, t))
            print(measure(c, culture, t, &last))
        }
    case "sheet":
        let xs = a.sweeps.first ?? ("", [0]), ys = a.sweeps.count > 1 ? a.sweeps[1] : ("", [0])
        let w = min(720, 2600 / xs.1.count), h = w * a.size.y / a.size.x, W = w * xs.1.count, H = h * ys.1.count
        var all = [UInt8](repeating: 0, count: W * H * 4)
        for (j, y) in ys.1.enumerated() { for (i, x) in xs.1.enumerated() { autoreleasepool {
            var set = a.set
            if !xs.0.isEmpty { set[xs.0] = x }
            if !ys.0.isEmpty { set[ys.0] = y }
            let (c, culture, s) = bench(SIMD2(w, h), set)
            var last: [SIMD4<Float16>] = []
            advance(c, culture, 0, Int(a.times[0] * 60))
            let px = picture(c, culture, s, a.times[0])
            print("\(xs.0)=\(x) \(ys.0)=\(y)", measure(c, culture, a.times[0], &last))
            for r in 0..<h { let o = ((j * h + r) * W + i * w) * 4; all.replaceSubrange(o..<(o + w * 4), with: px[(r * w * 4)..<((r + 1) * w * 4)]) }
        } } }
        let ctx = CGContext(data: &all, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        for (j, y) in ys.1.enumerated() { for (i, x) in xs.1.enumerated() {
            let text = [xs.0.isEmpty ? "" : "\(xs.0) \(x)", ys.0.isEmpty ? "" : "\(ys.0) \(y)"].filter { !$0.isEmpty }.joined(separator: "  ")
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white]))
            ctx.textPosition = CGPoint(x: i * w + 8, y: H - j * h - 20)
            CTLineDraw(line, ctx)
        } }
        png(all, W, H, a.file)
    case "clip":
        let (c, culture, s) = bench(a.size, a.set)
        var n = Int(a.from * 60)
        advance(c, culture, 0, n)
        let ff = Process(), pipe = Pipe()
        ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        ff.arguments = ["-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(a.size.x)x\(a.size.y)", "-r", "\(a.fps)", "-i", "-",
                        "-c:v", "libx264", "-preset", "slow", "-crf", "19", "-pix_fmt", "yuv420p", "-movflags", "+faststart", a.file]
        ff.standardInput = pipe
        try! ff.run()
        var path = ""
        s.survey?.onShot = { n, shot, move in
            print(String(format: "%7.1f s  %@  span %.0f  move %.1f s  hold %.0f s", Double(n) / 60, shot.kind.rawValue, shot.span, move, shot.hold))
            path += "# \(n) \(shot.kind.rawValue) \(shot.span)\n"
        }
        s.survey?.onStep = { path += "\($0) \($1.center.x) \($1.center.y) \($1.span)\n" }
        for f in 0..<Int(a.secs * Double(a.fps)) { autoreleasepool {
            let to = Int(a.from * 60) + (f + 1) * a.speed * 60 / a.fps
            advance(c, culture, n, to, s); n = to
            pipe.fileHandleForWriting.write(Data(picture(c, culture, s, Double(n) / 60)))
        } }
        if s.survey != nil { try? path.write(toFile: a.file + ".path", atomically: true, encoding: .utf8) }
        try! pipe.fileHandleForWriting.close()
        ff.waitUntilExit()
    case "soak":
        let (c, culture, s) = bench(a.size, a.set)
        try? FileManager.default.createDirectory(atPath: a.file, withIntermediateDirectories: true)
        var n = 0, last: [SIMD4<Float16>] = []
        let end = a.times.max()!
        let log = a.file + "/s\(a.seed).txt"
        var lines = ""
        var marks = Set(stride(from: a.every, through: end, by: a.every)); marks.formUnion(a.times)
        for t in marks.sorted() { autoreleasepool {
            advance(c, culture, n, Int(t * 60), s); n = Int(t * 60)
            let line = measure(c, culture, t, &last)
            print(line)
            lines += line + "\n"
            try? lines.write(toFile: log, atomically: true, encoding: .utf8)
            if a.times.contains(t) { png(picture(c, culture, s, t), s.size.x, s.size.y, a.file + "/s\(a.seed)_\(Int(t)).png") }
        } }
    case "life":
        let (c, culture, _) = bench(a.size, a.set)
        var n = Int(a.from * 60), before: Census?, sum = SIMD3<Int>(), bodies = 0, looks = 0
        advance(c, culture, 0, n)
        for _ in 0...Int(a.secs * 2) { autoreleasepool {
            c.now { culture.expose($0) }
            let k = Census(c.read(culture.body, SIMD4<Float16>()), c.grid, threshold: threshold)
            if let b = before { let d = Changes(b, k); sum &+= SIMD3(d.divided, d.merged, d.vanished) }
            before = k; bodies += k.bodies; looks += 1
            advance(c, culture, n, n + 30); n += 30
        } }
        print(String(format: "%@ seed %d from %.0f s: %d bodies on average; a minute: %.0f divide, %.0f merge, %.0f vanish", name, a.seed, a.from,
                     bodies / looks, Double(sum.x) * 60 / a.secs, Double(sum.y) * 60 / a.secs, Double(sum.z) * 60 / a.secs))
    case "bench":
        let (c, culture, s) = bench(a.size, a.set)
        advance(c, culture, 0, Int(a.from * 60))
        let out = c.texture(.bgra8Unorm, a.size.x, a.size.y)
        var ms: [Double] = []
        for f in 0..<240 {
            let cb = c.queue.makeCommandBuffer()!
            culture.tick(cb, Int(a.from * 60) + f)
            s.draw(cb, culture, seconds: a.from + Double(f) / 60, into: out)
            cb.commit(); cb.waitUntilCompleted()
            ms.append((cb.gpuEndTime - cb.gpuStartTime) * 1000)
        }
        ms.sort()
        print(String(format: "%@ %dx%d grid, %dx%d picture: median %.2f ms  p95 %.2f  worst %.2f", name, c.grid.x, c.grid.y, a.size.x, a.size.y, ms[120], ms[228], ms[239]))
    case "live":
        Live.run(a, name) { size in bench(size, a.set) }
    default:
        print("\(name)\n\(usage)")
    }
}

final class Live: NSObject, MTKViewDelegate, NSApplicationDelegate {
    let parts: (Context, Culture, Scope), end: Double
    var n = 0, start = 0.0, debt = 0.0, last = 0.0
    var out: MTLTexture?

    init(_ p: (Context, Culture, Scope), secs: Double) { parts = p; end = secs }

    static func run(_ a: Arguments, _ name: String, _ make: (SIMD2<Int>) -> (Context, Culture, Scope)) {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let screen = NSScreen.main!, scale = screen.backingScaleFactor
        let size = SIMD2(Int(screen.frame.width * scale), Int(screen.frame.height * scale))
        let p = make(size)
        let live = Live(p, secs: CommandLine.arguments.contains("--secs") ? a.secs : .infinity)
        let w = LiveWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        let v = MTKView(frame: CGRect(origin: .zero, size: screen.frame.size), device: p.0.device)
        v.framebufferOnly = false
        v.colorPixelFormat = .bgra8Unorm
        // The same numbers read as Display P3: the neons reach the screen's own primaries.
        v.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        v.autoResizeDrawable = false
        v.drawableSize = CGSize(width: size.x, height: size.y)
        v.preferredFramesPerSecond = 60
        v.delegate = live
        w.contentView = v
        w.level = .screenSaver
        w.backgroundColor = .black
        w.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        NSCursor.setHiddenUntilMouseMoves(true)
        withExtendedLifetime((live, w)) { app.run() }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        if start == 0 { start = now; last = now }
        if now - start > end { NSApp.terminate(nil) }
        debt = min(debt + (now - last) * 60, 4)
        last = now
        guard let d = view.currentDrawable, let cb = parts.0.queue.makeCommandBuffer() else { return }
        while debt >= 0.5 { parts.2.survey?.tick(cb, parts.1, n); parts.1.tick(cb, n); n += 1; debt -= 1 }
        parts.2.draw(cb, parts.1, seconds: Double(n) / 60, into: d.texture)
        cb.present(d)
        cb.commit()
    }
}

final class LiveWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) { NSApp.terminate(nil) }
    override func mouseDown(with event: NSEvent) { NSApp.terminate(nil) }
}
