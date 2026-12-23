// The battle's workbench: fights the saver's own battles offline. `make battle` builds it to build/battle/battle; run it under
// tools/vrgpu. With no arguments it lists its verbs.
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
  school <out.genome> --secs 600   schools a genome against itself on the staff's table, from --against or from noise (no GPU)
  trial  <a.genome> --against <b.genome> --set battles=200   how often the first beats the second, on fresh fields (no GPU)
  bench --at 20,60                 GPU ms of a tick and of a picture at each time (run it under tools/vrgpu --time)
  survey --count 200               makes that many fields and says which fall short, and how long they take (no GPU)
  sheet <out.png> [--marks 1]      every landform's ground, drawn small on one sheet; marks: its camps and places too
  land  <out.png> [--marks 1]      one field's ground
  ground                           GPU ms of the ground alone (run it under tools/vrgpu --time)
  all of these: --landform name    in place of the one the seed draws
  all:  --seed n --size WxH --set name=value,... --span s [--center x,y]
        --minds a.genome,b.genome  who commands each side: a file, or drilled, infant, none
        --headroom 4               for a screen that shows 4 times white: the picture is saved 4 times darker
"""

struct Arguments {
    var verb = "help", file = "", size = SIMD2(1728, 1116), seed: UInt32 = 1, span: Double?, center: SIMD2<Double>?
    var times: [Double] = [30], from = 30.0, secs = 10.0, fps = 60, speed = 1.0, headroom: Float = 1, set: [String: Float] = [:]
    var rival = "", threads = 8, minds: [String] = []
    var landform: Landform?, count = 200, marks = false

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
            case "--against": rival = next()
            case "--minds": minds = next().split(separator: ",").map(String.init)
            case "--threads": threads = Int(next()) ?? 8
            case "--headroom": headroom = Float(next()) ?? 1
            case "--landform": landform = Landform(rawValue: next())
            case "--count": count = Int(next()) ?? 200
            case "--marks": marks = next() != "0"
            case "--set": for s in next().split(separator: ",") { let p = s.split(separator: "="); if p.count == 2 { set[String(p[0])] = Float(p[1]) } }
            default: if verb == "help" { verb = a[i] } else { file = a[i] }
            }
            i += 1
        }
    }
}

let a = Arguments(CommandLine.arguments)
setvbuf(stdout, nil, _IOLBF, 0)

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
case "school": school()
case "trial": trial()
case "map":
    let field = Field(seed: a.seed, size: SIMD2(1728, 1120), landform: a.landform), g = field.grid
    var px = [UInt8](repeating: 0, count: g.x * g.y * 4)
    for i in 0..<(g.x * g.y) {
        let line = i % g.x + 1 < g.x && Int(field.height[i] / 5) != Int(field.height[i + 1] / 5) || i + g.x < field.height.count && Int(field.height[i] / 5) != Int(field.height[i + g.x] / 5)
        px[i * 4] = field.water[i] > 0 ? 200 : line ? 150 : 0
        px[i * 4 + 1] = UInt8(min(field.cover[i] * 90, 255)) + (line ? 90 : 0)
        px[i * 4 + 2] = field.going[i] <= 0 && field.water[i] <= 0 ? 160 : line ? 90 : 0
    }
    png(px, g, a.file)
case "survey": survey()
case "sheet", "land": lands()
case "ground": groundBench()
default:
    print(usage)
    exit(a.verb == "help" ? 0 : 2)
}
