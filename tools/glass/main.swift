// The glass's workbench: breaks and lights the saver's own sheet offline. `make glass` builds it to build/glass/glass; run it under
// tools/vrgpu. With no arguments it lists its verbs.
import AppKit
import Darkroom
import Metal
import QuartzCore
import Strata
import StrataCore
import simd

let usage = """
  still <out.png> --at 60,75       pictures at those times (one file per time), highlights at their fullest in their own hue
  sheet <out.png> --at 60:61:0.1   the same in one picture, --columns of them side by side
  clip  <out.mp4> --from 60 --secs 20   in HDR (HEVC, PQ, white at 203 nits), or --sdr for a screen without it
  soak  <out dir> --secs 3600      runs on from --from without a break: a line a minute, a picture every tenth of the way
  bench --from 60 --secs 4         GPU ms of every frame of it, then of its steps (run it under tools/vrgpu --time)
  plan  --secs 600                 how much is cracked, healing and struck, and what a tick of it costs the CPU (no GPU)
  all:  --seed n --size WxH --fps 120|60|30 --set name=value,...   --crop x,y,w,h: that part of the picture alone
        --kept file: from a bug report's glass.cracks
"""

var verb = "help", file = "", size = SIMD2(1728, 1117), seed: UInt32 = 1, times = [60.0], from = 60.0, secs = 10.0, fps = 120, columns = 4, hdr = true
var crop: CGRect?, set: [String: Float] = [:], kept: Cracks?
var i = 1
func next() -> String { i += 1; return i < CommandLine.arguments.count ? CommandLine.arguments[i] : "" }
func numbers(_ s: some StringProtocol, _ by: Character = ",") -> [Double] { s.split(separator: by).compactMap { Double($0) } }
while i < CommandLine.arguments.count {
    switch CommandLine.arguments[i] {
    case "--size": let p = numbers(next(), "x"); size = SIMD2(Int(p[0]), Int(p[1]))
    case "--seed": seed = UInt32(next()) ?? 1
    case "--at":
        let s = next(), r = numbers(s, ":")
        times = r.count == 3 ? Array(stride(from: r[0], through: r[1] + 1e-6, by: r[2])) : numbers(s)
    case "--from": from = Double(next()) ?? 0
    case "--secs": secs = Double(next()) ?? 10
    case "--fps": fps = Int(next()) ?? 120
    case "--columns": columns = Int(next()) ?? 4
    case "--sdr": hdr = false
    case "--crop": let p = numbers(next()); crop = CGRect(x: p[0], y: p[1], width: p[2], height: p[3])
    case "--set": for s in next().split(separator: ",") { let p = s.split(separator: "="); set[String(p[0])] = Float(p[1]) }
    case "--kept": kept = (try? Data(contentsOf: URL(fileURLWithPath: next()))).flatMap { Cracks($0) }
    case let word: if verb == "help" { verb = word } else { file = word }
    }
    i += 1
}
setvbuf(stdout, nil, _IOLBF, 0)
func tick(_ seconds: Double) -> Int { Int((seconds * Double(Pane.rate)).rounded()) }
let pace = Pane.rate / fps

if verb == "plan" {
    var c = kept ?? Cracks(seed: seed, aspect: Double(size.x) / Double(size.y))
    let began = CACurrentMediaTime()
    var worst = 0.0
    for t in 1...max(tick(secs), 1) {
        let a = CACurrentMediaTime()
        c.tick()
        worst = max(worst, CACurrentMediaTime() - a)
        if t % tick(secs / 20) == 0 {
            let live = c.pieces.filter(\.live)
            print(String(format: "%7.1f s  %5d pieces, %4d of them healing", c.time, live.count, live.filter { max($0.full.x, $0.full.y) < c.time + 1 }.count))
        }
    }
    print(String(format: "%.1f us a tick, %.1f at the worst", (CACurrentMediaTime() - began) * 1e6 / Double(tick(secs)), worst * 1e6))
    exit(0)
}
guard ["still", "sheet", "clip", "soak", "bench"].contains(verb) else { print(usage); exit(verb == "help" ? 0 : 2) }
guard let device = MTLCreateSystemDefaultDevice() else { print("no GPU"); exit(1) }
guard let gpu = GPU(device: device, library: "Glass") else { print("no Glass.metallib beside me"); exit(1) }
let out = Light.target(device, size)

let start = tick(["still", "sheet"].contains(verb) ? times.min()! : from)
guard let pane = Pane.at(start, gpu: gpu, seed: seed, size: size, kept: kept, overrides: set) else { print("the pane failed to start"); exit(1) }
func look(_ t: Int) -> Light {
    pane.picture(at: max(t, pane.n + pace), into: out, headroom: hdr || verb != "clip" ? 4 : 1, pace: pace)
    return Light(out)
}

switch verb {
case "still", "sheet":
    var all: [(Double, CGImage)] = []
    for t in times.sorted() { autoreleasepool {
        let l = look(tick(t)), image = l.image(crop)
        print(String(format: "%8.2f s  ", t) + l.words)
        if verb == "sheet" { all.append((t, image)) } else { save(image, times.count == 1 ? file : file.replacingOccurrences(of: ".png", with: String(format: "_%g.png", t))) }
    } }
    if verb == "sheet" { contact(all, columns: columns, file) }
case "clip":
    let film = Film(file, size, fps: fps, hdr: hdr)
    for f in 1...Int(secs * Double(fps)) { autoreleasepool { film.add(look(start + f * pace)) } }
    film.end()
case "soak":
    let end = tick(from + secs)
    var ms: [Double] = [], shown = 0
    while pane.n < end { autoreleasepool {
        ms.append(pane.picture(at: pane.n + pace, into: out, headroom: 4, pace: pace))
        if pane.n % tick(60) < pace {
            ms.sort()
            print(String(format: "%8.0f s  %@  %d pieces  ms median %.1f, 99 in 100 %.1f, worst %.1f  memory %d MB", pane.time, Light(out).words, pane.cracks.pieces.lazy.filter(\.live).count,
                         ms[ms.count / 2], ms[ms.count * 99 / 100], ms.last!, device.currentAllocatedSize >> 20))
            ms = []
        }
        if (pane.n - start) * 10 / (end - start) > shown { shown += 1; save(Light(out).image(), "\(file)/\(shown).png") }
    } }
default:
    _ = look(start)
    let ms = (0..<Int(secs * Double(fps))).map { _ in pane.picture(at: pane.n + pace, into: out, headroom: 4, pace: pace) }.sorted()
    print(String(format: "a frame at %dx%d: median %.2f ms, 99 in 100 %.2f, worst %.2f", size.x, size.y, ms[ms.count / 2], ms[ms.count * 99 / 100], ms.last!))
    var each: [String: [Double]] = [:], buffers: [(String, MTLCommandBuffer)] = []
    Pass.each = { buffers.append(($0, $1)) }
    for _ in 0..<60 { pane.picture(at: pane.n + pace, into: out, headroom: 4, pace: pace) }
    for (name, cb) in buffers { cb.waitUntilCompleted(); each[name, default: []].append((cb.gpuEndTime - cb.gpuStartTime) * 1000) }
    for (name, v) in each.sorted(by: { $0.value.reduce(0, +) > $1.value.reduce(0, +) }) { print(String(format: "  %-8@ %.2f ms", name as NSString, v.sorted()[v.count / 2])) }
}
