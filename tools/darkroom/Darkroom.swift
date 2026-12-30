// Where the workbenches of the powder and the glass (tools/powder, tools/glass) turn what their shaders draw into files: pictures, contact sheets and films.
import AppKit
import CoreText
import Metal
import simd

/// A picture's light as the CPU has it, four half floats a pixel, in whites.
public struct Light {
    public let size: SIMD2<Int>
    let px: [Float16]
    public init(_ t: MTLTexture) {
        size = SIMD2(t.width, t.height)
        var px = [Float16](repeating: 0, count: size.x * size.y * 4)
        t.getBytes(&px, bytesPerRow: size.x * 8, from: MTLRegionMake2D(0, 0, size.x, size.y), mipmapLevel: 0)
        self.px = px
    }
    public static func target(_ device: MTLDevice, _ size: SIMD2<Int>) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: size.x, height: size.y, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .shared
        return device.makeTexture(descriptor: d)!
    }

    /// How much of it is black, how much above white, and how bright all of it is taken together, by each pixel's strongest colour.
    public var tally: (black: Double, above: Double, mean: Double) {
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
    public var words: String { let t = tally; return String(format: "black %.2f  above white %.3f  mean %.3f", t.black, t.above, t.mean) }

    private static func rows(_ n: Int, _ work: @escaping (Int) -> Void) { DispatchQueue.concurrentPerform(iterations: n) { work($0) } }

    /// Eight bits a colour for a screen with no room above white: what is brighter is as full as its hue can be.
    var flat: [UInt8] {
        let w = size.x
        var out = [UInt8](repeating: 255, count: px.count)
        let code: [UInt8] = (0...4096).map { let x = Double($0) / 4096; return UInt8((x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055) * 255 + 0.5) }
        out.withUnsafeMutableBufferPointer { o in px.withUnsafeBufferPointer { p in
            nonisolated(unsafe) let o = o, p = p
            Light.rows(size.y) { y in for i in stride(from: y * w * 4, to: (y + 1) * w * 4, by: 4) {
                let k = 4096 / max(1, Float(max(p[i], p[i + 1], p[i + 2])))
                for c in 0..<3 { o[i + c] = code[Int(Float(p[i + c]) * k + 0.5)] }
            } }
        } }
        return out
    }
    /// That, or a part of it.
    public func image(_ part: CGRect? = nil) -> CGImage {
        let whole = CGImage(width: size.x, height: size.y, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size.x * 4, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(flat) as CFData)!,
                            decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return part.flatMap { whole.cropping(to: $0) } ?? whole
    }

    /// PQ of light in whites of 203 nits, by the bits of its half float.
    private static let coded: [Float] = (0..<65536).map {
        let y = pow(min(max(Double(Float16(bitPattern: UInt16($0))) * 0.0203, 0), 1), 0.1593017578125)
        return y.isNaN ? 0 : Float(pow((0.8359375 + 18.8515625 * y) / (1 + 18.6875 * y), 78.84375))
    }
    /// Ten bits of PQ in BT.2020, two chroma to four luma. Colour is averaged as light, so that a speck of a pixel keeps more of its own.
    func pq(rows h: Int) -> Data {
        let w = size.x
        var out = [UInt16](repeating: 0, count: w * h * 3 / 2)
        out.withUnsafeMutableBufferPointer { o in px.withUnsafeBufferPointer { p in Light.coded.withUnsafeBufferPointer { coded in
            nonisolated(unsafe) let o = o, p = p, coded = coded
            func wide(_ c: SIMD3<Float>) -> SIMD3<Float> {
                let b = SIMD3(simd_dot(c, SIMD3(0.753833, 0.198597, 0.047570)), simd_dot(c, SIMD3(0.045744, 0.941777, 0.012479)), max(simd_dot(c, SIMD3(-0.001210, 0.017602, 0.983609)), 0))
                return SIMD3(coded[Int(Float16(b.x).bitPattern)], coded[Int(Float16(b.y).bitPattern)], coded[Int(Float16(b.z).bitPattern)])
            }
            let luma = SIMD3<Float>(0.2627, 0.6780, 0.0593)
            Light.rows(h / 2) { j in for x in stride(from: 0, to: w, by: 2) {
                var sum = SIMD3<Float>()
                for k in 0..<4 {
                    let i = (j * 2 + k / 2) * w + x + k % 2, c = SIMD3(Float(p[i * 4]), Float(p[i * 4 + 1]), Float(p[i * 4 + 2]))
                    sum += c / 4
                    o[i] = UInt16(simd_dot(wide(c), luma) * 876 + 64.5) << 6
                }
                let c = wide(sum), y = simd_dot(c, luma), at = w * h + j * w + x
                o[at] = UInt16(min(max((c.z - y) / 1.8814 * 896 + 512.5, 64), 960)) << 6
                o[at + 1] = UInt16(min(max((c.x - y) / 1.4746 * 896 + 512.5, 64), 960)) << 6
            } }
        } } }
        return out.withUnsafeBytes { Data($0) }
    }
}

public func save(_ image: CGImage, _ path: String) {
    try? FileManager.default.createDirectory(at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
    let to = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(to, image, nil)
    CGImageDestinationFinalize(to)
}

/// Pictures side by side, each with its time.
public func contact(_ pictures: [(time: Double, image: CGImage)], columns: Int, _ path: String) {
    guard let first = pictures.first?.image else { return }
    let columns = min(columns, pictures.count), w = first.width, h = first.height
    let c = CGContext(data: nil, width: w * columns, height: h * ((pictures.count - 1) / columns + 1), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    for (i, p) in pictures.enumerated() {
        let at = CGPoint(x: i % columns * w, y: c.height - (i / columns + 1) * h)
        c.draw(p.image, in: CGRect(origin: at, size: CGSize(width: w, height: h)))
        c.textPosition = CGPoint(x: at.x + 8, y: at.y + Double(h) - 20)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: String(format: "%.2f", p.time), attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white])), c)
    }
    save(c.makeImage()!, path)
}

/// A film: ten bits of PQ in BT.2020 for a screen with room above white, or eight of sRGB for one without.
public final class Film {
    private let hdr: Bool, rows: Int, ff = Process(), pipe = Pipe()
    public init(_ path: String, _ size: SIMD2<Int>, fps: Int, hdr: Bool) {
        self.hdr = hdr
        rows = size.y & ~1
        ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        let tags = ["-color_primaries", "bt2020", "-color_trc", "smpte2084", "-colorspace", "bt2020nc", "-color_range", "tv"]
        let input = ["-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", hdr ? "p010le" : "rgba", "-s", "\(size.x)x\(rows)", "-r", "\(fps)"] + (hdr ? tags : []) + ["-i", "-"]
        // Fine grain keeps its edges only at a rate near the most this Mac's decoder plays at full size and 60 frames a second.
        ff.arguments = input + (hdr ? ["-c:v", "libx265", "-preset", "fast", "-pix_fmt", "yuv420p10le", "-tag:v", "hvc1", "-x265-params",
                                       "crf=14:vbv-maxrate=360000:vbv-bufsize=360000:keyint=60:no-sao=1:hdr10=1:repeat-headers=1:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc:max-cll=812,400:log-level=error"] + tags
                                    : ["-c:v", "libx264", "-preset", "medium", "-crf", "16", "-pix_fmt", "yuv420p"]) + ["-movflags", "+faststart", path]
        ff.standardInput = pipe
        try! ff.run()
    }
    public func add(_ l: Light) { pipe.fileHandleForWriting.write(hdr ? l.pq(rows: rows) : Data(l.flat.prefix(l.size.x * rows * 4))) }
    public func end() {
        try! pipe.fileHandleForWriting.close()
        ff.waitUntilExit()
    }
}
