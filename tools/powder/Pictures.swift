import AppKit
import CoreText
import Metal
import Strata
import StrataCore
import simd

/// A picture's light as the CPU has it, four half floats a pixel, in whites.
struct Light {
    let size: SIMD2<Int>, px: [Float16]
    init(_ t: MTLTexture) {
        size = SIMD2(t.width, t.height)
        var px = [Float16](repeating: 0, count: size.x * size.y * 4)
        t.getBytes(&px, bytesPerRow: size.x * 8, from: MTLRegionMake2D(0, 0, size.x, size.y), mipmapLevel: 0)
        self.px = px
    }
    /// How much of it is black, how much above white, and how bright all of it is taken together, by each pixel's strongest colour.
    var tally: (black: Double, above: Double, mean: Double) {
        var black = 0, above = 0, sum: Float = 0
        px.withUnsafeBufferPointer { p in
            for i in stride(from: 0, to: p.count, by: 4) {
                let m = max(p[i], p[i + 1], p[i + 2])
                if m < 0.02 { black += 1 } else { sum += Float(m) }
                if m > 1 { above += 1 }
            }
        }
        let n = Double(size.x * size.y)
        return (Double(black) / n, Double(above) / n, Double(sum) / n)
    }
}

/// How many threads take rows of a picture between them.
func rows(_ n: Int, _ work: @escaping (Int) -> Void) { DispatchQueue.concurrentPerform(iterations: n) { work($0) } }

/// Eight bits a colour for a screen with no room above white: what is brighter is as full as its hue can be.
func flat(_ t: MTLTexture) -> [UInt8] {
    let light = Light(t), w = light.size.x
    var out = [UInt8](repeating: 255, count: light.px.count)
    let code: [UInt8] = (0...4096).map { let x = Double($0) / 4096; return UInt8((x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055) * 255 + 0.5) }
    out.withUnsafeMutableBufferPointer { o in light.px.withUnsafeBufferPointer { p in
        nonisolated(unsafe) let o = o, p = p
        rows(light.size.y) { y in for i in stride(from: y * w * 4, to: (y + 1) * w * 4, by: 4) {
            let k = 4096 / max(1, Float(max(p[i], p[i + 1], p[i + 2])))
            for c in 0..<3 { o[i + c] = code[Int(Float(p[i + c]) * k + 0.5)] }
        } }
    } }
    return out
}
func cut(_ px: [UInt8]) -> ([UInt8], SIMD2<Int>) {
    guard let c = a.crop else { return (px, a.size) }
    var out: [UInt8] = []
    for y in c.y..<(c.y + c.h) {
        let first = (y * a.size.x + c.x) * 4
        out += px[first..<(first + c.w * 4)]
    }
    return (out, SIMD2(c.w, c.h))
}
func png(_ rgba: [UInt8], _ size: SIMD2<Int>, _ path: String) {
    let image = CGImage(width: size.x, height: size.y, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size.x * 4, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(rgba) as CFData)!,
                        decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let to = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(to, image, nil)
    CGImageDestinationFinalize(to)
}

/// What a picture has to show: how much of it is black, and which balls the rest is of.
func account(_ s: Studio, _ t: MTLTexture) -> String {
    let l = Light(t).tally, all = Double(a.size.x * a.size.y), air = s.tell(a.size)
    let balls = air.filter { Double($0.pixels) > 0.002 * all }.sorted { $0.pixels > $1.pixels }.map { String(format: "%@ %.1f", "\($0.hue)", 100 * Double($0.pixels) / all) }
    return String(format: "%8.2f s  black %.2f  above white %.3f  mean %.3f  %4.1fM grains  ", s.time, l.black, l.above, l.mean, Double(air.reduce(0) { $0 + $1.grains }) / 1e6) + balls.joined(separator: " ")
}

func pictures() {
    let out = target(), times = a.times.sorted(), cell = a.crop.map { SIMD2($0.w, $0.h) } ?? a.size, columns = min(a.columns, times.count)
    var s = studio(times[0]), sheet: CGContext?
    if a.verb == "sheet" {
        sheet = CGContext(data: nil, width: cell.x * columns, height: cell.y * ((times.count - 1) / columns + 1), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    }
    for (i, t) in times.enumerated() { autoreleasepool {
        if tick(t) - s.n > Studio.memory { s = studio(t) }
        s.picture(at: tick(t), into: out, headroom: 4, pace: a.pace)
        print(account(s, out))
        let (px, size) = cut(flat(out))
        guard let c = sheet else { return png(px, size, times.count == 1 ? a.file : a.file.replacingOccurrences(of: ".png", with: String(format: "_%g.png", t))) }
        let image = CGImage(width: size.x, height: size.y, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size.x * 4, space: c.colorSpace!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(px) as CFData)!,
                            decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let at = CGPoint(x: i % columns * size.x, y: c.height - (i / columns + 1) * size.y)
        c.draw(image, in: CGRect(origin: at, size: CGSize(width: size.x, height: size.y)))
        c.textPosition = CGPoint(x: at.x + 8, y: at.y + Double(size.y) - 20)
        let label = NSAttributedString(string: String(format: "%.2f", t), attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white])
        CTLineDraw(CTLineCreateWithAttributedString(label), c)
    } }
    if let image = sheet?.makeImage() {
        let to = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a.file) as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(to, image, nil)
        CGImageDestinationFinalize(to)
    }
}

/// Frames for the encoder: ten bits of PQ in BT.2020 for a clip in HDR, or eight of sRGB for one without.
func clip() {
    let hdr = a.headroom > 1, w = a.size.x, h = a.size.y & ~1, out = target(), ff = Process(), pipe = Pipe(), s = studio(a.from), first = tick(a.from)
    ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
    let tags = ["-color_primaries", "bt2020", "-color_trc", "smpte2084", "-colorspace", "bt2020nc", "-color_range", "tv"]
    let input = ["-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", hdr ? "p010le" : "rgba", "-s", "\(w)x\(h)", "-r", "\(a.fps)"] + (hdr ? tags : []) + ["-i", "-"]
    ff.arguments = input + (hdr ? ["-c:v", "libx265", "-preset", "fast", "-pix_fmt", "yuv420p10le", "-tag:v", "hvc1", "-x265-params",
                                   "crf=20:hdr10=1:repeat-headers=1:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc:max-cll=812,400:log-level=error"] + tags
                                : ["-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p"]) + ["-movflags", "+faststart", a.file]
    ff.standardInput = pipe
    try! ff.run()
    for f in 0..<Int(a.secs * Double(a.fps)) { autoreleasepool {
        s.picture(at: first + (f + 1) * a.pace, into: out, headroom: a.headroom, pace: a.pace)
        let frame = hdr ? pq(Light(out), h) : Data(flat(out).prefix(w * h * 4))
        pipe.fileHandleForWriting.write(frame)
        if f % 60 == 59 { print(account(s, out)) }
    } }
    try! pipe.fileHandleForWriting.close()
    ff.waitUntilExit()
}
/// PQ of light in whites of 203 nits, by the bits of its half float.
private let coded: [Float] = (0..<65536).map {
    let y = pow(min(max(Double(Float16(bitPattern: UInt16($0))) * 0.0203, 0), 1), 0.1593017578125)
    return y.isNaN ? 0 : Float(pow((0.8359375 + 18.8515625 * y) / (1 + 18.6875 * y), 78.84375))
}
private func pq(_ l: Light, _ h: Int) -> Data {
    let w = l.size.x
    var out = [UInt16](repeating: 0, count: w * h * 3 / 2)
    out.withUnsafeMutableBufferPointer { o in l.px.withUnsafeBufferPointer { p in coded.withUnsafeBufferPointer { coded in
        nonisolated(unsafe) let o = o, p = p, coded = coded
        func wide(_ c: SIMD3<Float>) -> SIMD3<Float> {
            let b = SIMD3(simd_dot(c, SIMD3(0.753833, 0.198597, 0.047570)), simd_dot(c, SIMD3(0.045744, 0.941777, 0.012479)), max(simd_dot(c, SIMD3(-0.001210, 0.017602, 0.983609)), 0))
            return SIMD3(coded[Int(Float16(b.x).bitPattern)], coded[Int(Float16(b.y).bitPattern)], coded[Int(Float16(b.z).bitPattern)])
        }
        let Y = SIMD3<Float>(0.2627, 0.6780, 0.0593)
        rows(h / 2) { j in for x in stride(from: 0, to: w, by: 2) {
            // Colour is averaged as light, so that a speck of a pixel keeps more of its own.
            var sum = SIMD3<Float>()
            for k in 0..<4 {
                let i = (j * 2 + k / 2) * w + x + k % 2, c = SIMD3(Float(p[i * 4]), Float(p[i * 4 + 1]), Float(p[i * 4 + 2]))
                sum += c / 4
                o[i] = UInt16(simd_dot(wide(c), Y) * 876 + 64.5) << 6
            }
            let c = wide(sum), y = simd_dot(c, Y), at = w * h + j * w + x
            o[at] = UInt16(min(max((c.z - y) / 1.8814 * 896 + 512.5, 64), 960)) << 6
            o[at + 1] = UInt16(min(max((c.x - y) / 1.4746 * 896 + 512.5, 64), 960)) << 6
        } }
    } } }
    return out.withUnsafeBytes { Data($0) }
}
