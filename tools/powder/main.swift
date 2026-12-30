// The powder's workbench: throws the saver's own powder offline. `make powder` builds it to build/powder/powder; run it under
// tools/vrgpu. With no arguments it lists its verbs.
import AppKit
import CoreText
import Metal
import QuartzCore
import Strata
import StrataCore
import simd

let usage = """
  still <out.png> --at 9.3,20.4    pictures at those times (one file per time), highlights at their fullest in their own hue
  sheet <out.png> --at 9:12:0.25   the same in one picture, --columns of them side by side
  clip  <out.mp4> --from 5 --secs 20   in HDR (HEVC, PQ, white at 203 nits), or --headroom 1 for a screen without it
  watch --from 0 --secs 120        no pictures: what each fifth of a second has to show, and the fullest and emptiest of them
  soak  <out dir> --secs 3600      runs on from --from without a break: a line a minute, a picture every tenth of the way
  bench --from 8.5 --secs 2.5      GPU ms of every frame of it, then of its dearest steps (run it under tools/vrgpu --time)
  plan  --secs 600                 what is thrown and when (no GPU)
  all:  --seed n --size WxH --fps 120|60 --set name=value,...   --crop x,y,w,h: that part of the picture alone
        Each picture is drawn from the seed and its time, whatever came before it left out: the last \(Studio.memory / Studio.rate) seconds are thrown again.
"""

struct Arguments {
    var verb = "help", file = "", size = SIMD2(1728, 1117), seed: UInt32 = 1, times: [Double] = [9.3], from = 0.0, secs = 10.0, fps = Studio.rate, columns = 4, headroom: Float = 4
    var crop: (x: Int, y: Int, w: Int, h: Int)?, set: [String: Float] = [:]
    /// Ticks a frame.
    var pace: Int { Studio.rate / fps }

    init(_ a: [String]) {
        var i = 1
        func next() -> String { i += 1; return i < a.count ? a[i] : "" }
        func numbers(_ s: some StringProtocol, _ by: Character = ",") -> [Double] { s.split(separator: by).compactMap { Double($0) } }
        while i < a.count {
            switch a[i] {
            case "--size": let p = numbers(next(), "x"); size = SIMD2(Int(p[0]), Int(p[1]))
            case "--seed": seed = UInt32(next()) ?? 1
            case "--at":
                let s = next(), r = numbers(s, ":")
                times = r.count == 3 ? Array(stride(from: r[0], through: r[1] + 1e-6, by: r[2])) : numbers(s)
            case "--from": from = Double(next()) ?? 0
            case "--secs": secs = Double(next()) ?? 10
            case "--fps": fps = Int(next()) ?? Studio.rate
            case "--columns": columns = Int(next()) ?? 4
            case "--headroom": headroom = Float(next()) ?? 4
            case "--crop": let p = numbers(next()).map { Int($0) }; crop = (p[0], p[1], p[2], p[3])
            case "--set": for s in next().split(separator: ",") { let p = s.split(separator: "="); set[String(p[0])] = Float(p[1]) }
            default: if verb == "help" { verb = a[i] } else { file = a[i] }
            }
            i += 1
        }
    }
}

let a = Arguments(CommandLine.arguments), aspect = Double(a.size.x) / Double(a.size.y)
setvbuf(stdout, nil, _IOLBF, 0)
func tick(_ seconds: Double) -> Int { Int((seconds * Double(Studio.rate)).rounded()) }

if a.verb == "plan" { plan(); exit(0) }
guard ["still", "sheet", "clip", "watch", "soak", "bench"].contains(a.verb) else { print(usage); exit(a.verb == "help" ? 0 : 2) }
let device: MTLDevice = MTLCreateSystemDefaultDevice() ?? { print("no GPU"); exit(1) }()
let gpu: GPU = GPU(device: device, library: "Powder") ?? { print("no Powder.metallib beside me"); exit(1) }()

/// The studio as it is shortly before a time.
func studio(_ seconds: Double) -> Studio {
    guard let s = Studio(gpu: gpu, seed: a.seed, aspect: aspect, tick: tick(seconds), overrides: a.set) else { print("the studio failed to start"); exit(1) }
    for u in s.lab.unread { print("warning: nothing reads --set \(u)") }
    return s
}
func target(_ format: MTLPixelFormat = .rgba16Float) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: a.size.x, height: a.size.y, mipmapped: false)
    d.usage = [.shaderRead, .shaderWrite]
    d.storageMode = .shared
    return device.makeTexture(descriptor: d)!
}

switch a.verb {
case "still", "sheet": pictures()
case "clip": clip()
case "watch": watch()
case "soak": soak()
case "bench": bench()
default: break
}
