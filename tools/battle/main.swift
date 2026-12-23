// The battle's workbench: fights the saver's own battles offline. `make battle` builds it to build/battle/battle; run it under
// tools/vrgpu. With no arguments it lists its verbs.
import AppKit
import Metal
import QuartzCore
import Strata
import StrataCore
import simd

let usage = """
  still <out.png> --at 10,60       pictures after that many seconds of battle (one file per time)
  clip  <out.mp4> --from 30 --secs 10 [--fps 60] [--speed 1]
  map   <out.png>                  the ground alone, with its camps and places (no GPU)
  play  --secs 300                 fights it out and logs the armies every ten seconds
  bench --at 20,60                 GPU ms of a tick and of a picture at each time (run it under tools/vrgpu --time)
  all:  --seed n --size WxH --set name=value,... --span s [--center x,y]
        --headroom 4               for a screen that shows 4 times white: the picture is saved 4 times darker
"""

struct Arguments {
    var verb = "help", file = "", size = SIMD2(1728, 1116), seed: UInt32 = 1, span: Double?, center: SIMD2<Double>?
    var times: [Double] = [30], from = 30.0, secs = 10.0, fps = 60, speed = 1.0, headroom: Float = 1, set: [String: Float] = [:]

    init(_ a: [String]) {
        var i = 1
        func next() -> String { i += 1; return i < a.count ? a[i] : "" }
        func numbers(_ s: String, _ by: Character = ",") -> [Double] { s.split(separator: by).compactMap { Double($0) } }
        while i < a.count {
            switch a[i] {
            case "--size": let p = numbers(next(), "x"); size = SIMD2(Int(p[0]), Int(p[1]))
            case "--seed": seed = UInt32(next()) ?? 1
            case "--span": span = Double(next())
            case "--center": let p = numbers(next()); center = SIMD2(p[0], p[1])
            case "--at": times = numbers(next())
            case "--from": from = Double(next()) ?? 30
            case "--secs": secs = Double(next()) ?? 10
            case "--fps": fps = Int(next()) ?? 60
            case "--speed": speed = Double(next()) ?? 1
            case "--headroom": headroom = Float(next()) ?? 1
            case "--set": for s in next().split(separator: ",") { let p = s.split(separator: "="); if p.count == 2 { set[String(p[0])] = Float(p[1]) } }
            default: if verb == "help" { verb = a[i] } else { file = a[i] }
            }
            i += 1
        }
    }
}

let a = Arguments(CommandLine.arguments)
setvbuf(stdout, nil, _IOLBF, 0)
guard ["still", "clip", "map", "play", "bench"].contains(a.verb) else { print(usage); exit(a.verb == "help" ? 0 : 2) }

let device = MTLCreateSystemDefaultDevice()
func theatre() -> Theatre {
    guard let device, let gpu = GPU(device: device, library: "Battle") else { print("no GPU, or no Battle.metallib beside me"); exit(1) }
    guard let t = Theatre(gpu: gpu, seed: a.seed, aspect: Double(a.size.x) / Double(a.size.y), overrides: a.set) else { print("the battle failed to start"); exit(1) }
    print("\(t.battle.command.soldiers) men in \(t.battle.command.units.count) units")
    return t
}
func target(_ size: SIMD2<Int>) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: a.headroom > 1 ? .rgba16Float : .bgra8Unorm, width: size.x, height: size.y, mipmapped: false)
    d.usage = [.shaderRead, .shaderWrite, .renderTarget]
    d.storageMode = .shared
    return device!.makeTexture(descriptor: d)!
}
var fixed: (SIMD2<Double>, Double)? { a.span.map { (a.center ?? .zero, $0) } }
/// What each half float of light is in a PNG `headroom` times darker.
let darker: [UInt8] = (0..<65536).map {
    let x = min(max(Float(Float16(bitPattern: UInt16($0))) / a.headroom, 0), 1)
    return x.isNaN ? 0 : UInt8((x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055) * 255 + 0.5)
}
func pixels(_ out: MTLTexture) -> [UInt8] {
    var px = [UInt8](repeating: 0, count: out.width * out.height * 4)
    guard out.pixelFormat == .rgba16Float else {
        out.getBytes(&px, bytesPerRow: out.width * 4, from: MTLRegionMake2D(0, 0, out.width, out.height), mipmapLevel: 0)
        return px
    }
    var light = [Float16](repeating: 0, count: px.count)
    out.getBytes(&light, bytesPerRow: out.width * 8, from: MTLRegionMake2D(0, 0, out.width, out.height), mipmapLevel: 0)
    for i in stride(from: 0, to: px.count, by: 4) { for c in 0..<3 { px[i + 2 - c] = darker[Int(light[i + c].bitPattern)] } }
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
/// Each side's men in hand, running and lost, in thousands, and how much of it is fighting.
func measure(_ c: Command) -> String {
    let lines = (0..<c.sides).map { s in
        let u = c.units.filter { $0.side == s }, men = u.reduce(0) { $0 + $1.report.men }, broken = u.reduce(0) { $0 + $1.report.broken }, all = Float(u.reduce(0) { $0 + $1.men })
        return String(format: "%5.1fk in hand %4.1fk running %5.1fk lost  engaged %4.1f%%  nerve %.2f", men / 1000, broken / 1000, (all - men - broken) / 1000,
                      100 * u.reduce(0) { $0 + $1.report.engaged * $1.report.men } / max(men, 1), u.reduce(0) { $0 + $1.report.nerve * $1.report.men } / max(men, 1))
    }
    return String(format: "%5.0f s  ", c.time) + lines.joined(separator: "  |  ") + (c.victor.map { "  won by side \($0)" } ?? "")
}

switch a.verb {
case "still":
    let t = theatre(), out = target(a.size)
    for s in a.times.sorted() {
        t.picture(at: s, into: out, headroom: a.headroom, fixed: fixed)
        png(pixels(out), a.size, a.times.count == 1 ? a.file : a.file.replacingOccurrences(of: ".png", with: "_\(Int(s)).png"))
        print(measure(t.battle.command))
    }
case "clip":
    let t = theatre(), out = target(a.size), ff = Process(), pipe = Pipe()
    t.picture(at: a.from, into: out, fixed: fixed)
    ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
    ff.arguments = ["-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(a.size.x)x\(a.size.y)", "-r", "\(a.fps)", "-i", "-",
                    "-c:v", "libx264", "-preset", "medium", "-tune", "animation", "-crf", "20", "-pix_fmt", "yuv420p", "-movflags", "+faststart", a.file]
    ff.standardInput = pipe
    try! ff.run()
    for f in 0..<Int(a.secs * Double(a.fps)) { autoreleasepool {
        t.picture(at: a.from + Double(f + 1) * a.speed / Double(a.fps), into: out, lead: 0, fixed: fixed)
        pipe.fileHandleForWriting.write(Data(pixels(out)))
    } }
    try! pipe.fileHandleForWriting.close()
    ff.waitUntilExit()
    print(measure(t.battle.command))
case "play":
    let t = theatre(), start = CACurrentMediaTime()
    var s = 0.0
    while s < a.secs, t.run(to: s) { print(measure(t.battle.command)); s += 10 }
    print(measure(t.battle.command))
    print(String(format: "%.1f s of battle in %.1f s", t.battle.command.time, CACurrentMediaTime() - start))
case "bench":
    let t = theatre(), out = target(a.size)
    for s in a.times.sorted() {
        t.run(to: s)
        func line(_ v: [Double]) -> String { let s = v.sorted(); return String(format: "median %.2f  p95 %.2f  worst %.2f", s[s.count / 2], s[s.count * 95 / 100], s.last!) }
        var life: [Double] = [], frame: [Double] = [], mind: [Double] = []
        for _ in 0..<120 { autoreleasepool {
            let one = t.queue.makeCommandBuffer()!, two = t.queue.makeCommandBuffer()!, before = CACurrentMediaTime()
            t.battle.tick(one)
            mind.append((CACurrentMediaTime() - before) * 1000)
            t.draw(two, display: 0, into: out, headroom: a.headroom, fixed: fixed)
            one.commit()
            two.commit()
            two.waitUntilCompleted()
            life.append((one.gpuEndTime - one.gpuStartTime) * 1000)
            frame.append((two.gpuEndTime - two.gpuStartTime) * 1000)
        } }
        print("at \(Int(s)) s, \(a.size.x)x\(a.size.y): a tick, GPU ms \(line(life)); command, CPU ms \(line(mind)); a picture, GPU ms \(line(frame))")
    }
case "map":
    let field = Field(seed: a.seed, size: SIMD2(1728, 1120)), g = field.grid
    var px = [UInt8](repeating: 0, count: g.x * g.y * 4)
    for i in 0..<(g.x * g.y) {
        let line = i % g.x + 1 < g.x && Int(field.height[i] / 5) != Int(field.height[i + 1] / 5) || i + g.x < field.height.count && Int(field.height[i] / 5) != Int(field.height[i + g.x] / 5)
        px[i * 4] = field.water[i] > 0 ? 200 : line ? 150 : 0
        px[i * 4 + 1] = UInt8(min(field.cover[i] * 90, 255)) + (line ? 90 : 0)
        px[i * 4 + 2] = field.going[i] <= 0 && field.water[i] <= 0 ? 160 : line ? 90 : 0
    }
    png(px, g, a.file)
default: break
}
