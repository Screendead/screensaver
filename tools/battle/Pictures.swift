import AppKit
import Metal
import QuartzCore
import Strata
import StrataCore
import simd

// What the verbs share: the battle asked for, a target to draw it on, PNGs, and a line on how it goes.

let device = MTLCreateSystemDefaultDevice()
func theatre(_ truce: Truce? = nil) -> Theatre {
    guard let device, let gpu = GPU(device: device, library: "Battle") else { print("no GPU, or no Battle.metallib beside me"); exit(1) }
    // Given minds take the place of those who would have commanded, side by side.
    var league = a.league
    let armies = a.armies ?? (a.minds.isEmpty ? nil : 2)
    if let armies, !a.minds.isEmpty { for (k, h) in league.contenders(a.seed, sides: armies).enumerated() { league.houses[h].genome = genome(a.minds[k % a.minds.count]) } }
    guard let t = Theatre(gpu: gpu, seed: a.seed, aspect: Double(a.size.x) / Double(a.size.y), wish: Wish(era: a.era, action: a.action, terrain: a.landform, armies: armies), league: league, overrides: a.set, truce: truce, curtain: a.curtain || a.verb == "live") else { print("the battle failed to start"); exit(1) }
    t.optic = a.optic
    if let b = t.fight as? Battle { print("\(b.command.soldiers) men in \(b.command.units.count) units") }
    return t
}
/// The same battle, put away and taken up again as between two showings.
func again(_ t: Theatre) -> Theatre {
    let start = CACurrentMediaTime()
    guard let data = t.keep()?.data, let truce = Truce(data) else { print("the battle could not be put away"); exit(1) }
    let away = CACurrentMediaTime(), back = theatre(truce)
    guard back.seed == t.seed, back.fight.n == t.fight.n else { print("the battle could not be taken up again"); exit(1) }
    print(String(format: "put away at tick %d: %.1f MB, %.0f ms; taken up in %.0f ms", t.fight.n, Double(data.count) / 1e6, (away - start) * 1000, (CACurrentMediaTime() - away) * 1000))
    return back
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
/// What anyone would want to know of a fight just now.
func tell(_ f: any Fight, digest: Bool = false, marks: String? = nil) {
    let end = (digest ? String(format: " %016llx", f.likeness) : "") + (marks.map { " " + $0 } ?? "")
    guard let b = f as? Battle else { print(String(format: "%5.1f s  ", Double(f.n) / Double(Battle.rate)) + f.story + (f.victor.map { "  won by side \($0)" } ?? "") + end); return }
    plans(b.command)
    print(String(format: "%6.1f s seen, sun %+.2f, ", f.seconds + 1 / f.pace, f.sun) + measure(b.command) + end)
    if b.command.besieging != nil { print("         " + b.command.leaguered) } else if b.command.time < 0 { print("        " + b.command.setting) } else if b.command.time < 30 { print(String(format: "        %.0f%% of the foot within musket shot", 100 * b.command.met)) }
}
func measure(_ c: Command) -> String {
    let lines = (0..<c.sides).map { s in
        let u = c.units.filter { $0.side == s }, men = u.reduce(0) { $0 + $1.report.men }, broken = u.reduce(0) { $0 + $1.report.broken }, all = Float(u.reduce(0) { $0 + $1.men })
        return String(format: "%5.1fk in hand %4.1fk running %5.1fk lost  engaged %4.1f%%  nerve %.2f", men / 1000, broken / 1000, (all - men - broken) / 1000,
                      100 * u.reduce(0) { $0 + $1.report.engaged * $1.report.men } / max(men, 1), u.reduce(0) { $0 + $1.report.nerve * $1.report.men } / max(men, 1))
    }
    return String(format: "%5.0f s  ", c.time) + lines.joined(separator: "  |  ") + (c.victor.map { "  won by side \($0)" } ?? "")
}
/// Frames on their way to an mp4.
final class Film {
    private let ff = Process(), pipe = Pipe()
    init(_ file: String, _ size: SIMD2<Int>, fps: Int) {
        ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        ff.arguments = ["-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(size.x)x\(size.y)", "-r", "\(fps)", "-i", "-",
                        "-c:v", "libx264", "-preset", "medium", "-tune", "animation", "-crf", "20", "-pix_fmt", "yuv420p", "-movflags", "+faststart", file]
        ff.standardInput = pipe
        try! ff.run()
    }
    func add(_ bgra: [UInt8]) { pipe.fileHandleForWriting.write(Data(bgra)) }
    func end() {
        try! pipe.fileHandleForWriting.close()
        ff.waitUntilExit()
    }
}
