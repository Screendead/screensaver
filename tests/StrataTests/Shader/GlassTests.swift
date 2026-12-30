import CoreGraphics
import ImageIO
import Metal
import simd
@testable import Strata
@testable import StrataCore
import XCTest

final class GlassTests: XCTestCase {
    // Each size, field offset or constant (in probeLayouts' order) beside the CPU's.
    private var layouts: [(String, Int)] {
        let s = MemoryLayout<Pane.Shard>.self, l = MemoryLayout<Pane.Lamp>.self, m = MemoryLayout<Pane.Moment>.self, c = MemoryLayout<Pane.Coarse>.self, k = MemoryLayout<Pane.Look>.self
        return [
            ("Shard", s.stride), ("Shard.b", s.offset(of: \.b)!), ("Shard.young", s.offset(of: \.young)!), ("Shard.full", s.offset(of: \.full)!), ("Shard.heading", s.offset(of: \.heading)!),
            ("Shard.lean", s.offset(of: \.lean)!), ("Shard.open", s.offset(of: \.open)!), ("Shard.gap", s.offset(of: \.gap)!), ("Shard.wedge", s.offset(of: \.wedge)!),
            ("Shard.pitch", s.offset(of: \.pitch)!), ("Shard.along", s.offset(of: \.along)!), ("Shard.force", s.offset(of: \.force)!), ("Shard.tree", s.offset(of: \.tree)!),
            ("Lamp", l.stride), ("Lamp.way", l.offset(of: \.way)!), ("Lamp.wide", l.offset(of: \.wide)!), ("Lamp.hue", l.offset(of: \.hue)!), ("Lamp.band", l.offset(of: \.band)!), ("Lamp.power", l.offset(of: \.power)!),
            ("Lamp.spread", l.offset(of: \.spread)!), ("Lamp.kind", l.offset(of: \.kind)!), ("Lamp.rays", l.offset(of: \.rays)!), ("Lamp.first", l.offset(of: \.first)!), ("Lamp.hues", l.offset(of: \.hues)!),
            ("Moment", m.stride), ("Moment.sheet", m.offset(of: \.sheet)!), ("Moment.fine", m.offset(of: \.fine)!), ("Moment.dt", m.offset(of: \.dt)!), ("Moment.lamps", m.offset(of: \.lamps)!),
            ("Moment.rays", m.offset(of: \.rays)!), ("Moment.lamp", m.offset(of: \.lamp)!),
            ("Strip", MemoryLayout<Pane.Strip>.stride), ("Kind", c.stride), ("Kind.coarse", c.offset(of: \.coarse)!), ("Look", k.stride), ("Look.headroom", k.offset(of: \.headroom)!), ("Look.encoded", k.offset(of: \.encoded)!),
            ("PIECES", Cracks.most), ("ROOM", Pane.room), ("BLOCK", Pane.block), ("CLOSING", Int(Cracks.closing * 100)),
            ("LASER", Int(Pane.Kind.laser.rawValue)), ("POINT", Int(Pane.Kind.point.rawValue)), ("SOFT", Int(Pane.Kind.soft.rawValue)),
        ]
    }
    func testLayoutsMatchTheShader() throws {
        let cpu = layouts, gpu = try ShaderProbes.get("GlassProbes").run("probeLayouts", [Int32]?.none, count: cpu.count, as: Int32.self)
        for ((name, c), g) in zip(cpu, gpu) { XCTAssertEqual(c, Int(g), name) }
    }

    private struct Meeting { var angle: Float = 0, gap: Float = 0, wedge: Float = 0, pitch: Float = 0, wet: Float = 0, hue: Float = 0.5, bend: Float = 0, widens: Float = 0, off: Float = 0, step: Float = 0, order: Int32 = 0, gone: Float = 1000 }
    private struct Leaving {
        var back: Float = 0, passes: Float = 0, mirrored: (Float, Float) = (0, 0), passed: (Float, Float) = (0, 0), widens: (Float, Float) = (0, 0), fans: Float = 0, pad: Float = 0
        var ways: SIMD2<Float> { SIMD2(atan2(mirrored.1, mirrored.0), atan2(passed.1, passed.0)) }
    }
    private func meet(_ m: [Meeting]) throws -> [Leaving] { try ShaderProbes.get("GlassProbes").run("probeMeet", m, count: m.count, as: Leaving.self) }
    private func degrees(_ d: Float) -> Float { d * .pi / 180 }

    // The light is meant to behave as light does. The eye takes any pretty fan for right.
    func testLightObeysTheGlass() throws {
        func back(_ m: Meeting) throws -> Float { try meet([m])[0].back }
        // Past the critical angle (about 42 degrees) a wide gap turns all of it back; a gap much thinner than the light is long lets most of it through.
        XCTAssertGreaterThan(try back(Meeting(angle: degrees(60), gap: 2000)), 0.999)
        XCTAssertLessThan(try back(Meeting(angle: degrees(60), gap: 10)), 0.2)
        // Head on, a film half a wavelength thick turns nothing back, and one of a quarter 4r / (1 + r)^2 with r = 4 parts in 100.
        XCTAssertLessThan(try back(Meeting(gap: 265)), 0.005)
        XCTAssertEqual(try back(Meeting(gap: 132.5)), 0.148, accuracy: 0.02)
        // Once the melt has closed it there is no crack: light runs straight on, whatever the crack was like.
        for d: Float in [0, 30, 60, 80] {
            let out = try meet([Meeting(angle: degrees(d), gap: 900, wedge: 0.3, pitch: 2, wet: 1, hue: 0.8, order: 1)])[0]
            XCTAssertLessThan(out.back, 1e-3)
            XCTAssertEqual(out.ways.y, degrees(d), accuracy: 1e-3, "\(d) degrees")
        }
        // Through a wedge violet is bent more than red; by a grating red is thrown wider than violet, by wavelength over spacing.
        let bent = try meet([0, 1].map { Meeting(gap: 265, wedge: 0.3, hue: $0) }), thrown = try meet([0, 1].map { Meeting(gap: 265, pitch: 2, hue: $0, order: 1) })
        XCTAssertGreaterThan(abs(bent[1].passed.1), abs(bent[0].passed.1) + 0.02)
        XCTAssertEqual(abs(thrown[0].passed.1), 0.650 / 2, accuracy: 0.01)
        XCTAssertEqual(abs(thrown[1].passed.1), 0.410 / 2, accuracy: 0.01)
    }

    // A lamp that drifts through a crack would throw all its light from one side of it to the other within a frame, if the crack stood as it does elsewhere.
    func testACrackGivesWayToALampBitByBit() throws {
        let near = try meet((0...120).map { Meeting(angle: degrees(60), gap: 900, gone: Float($0) / 2) }).map(\.back)
        XCTAssertLessThan(near[0], 1e-3)
        XCTAssertGreaterThan(near[120], 0.999)
        XCTAssertLessThan(zip(near, near.dropFirst()).map { abs($1 - $0) }.max()!, 0.05)
    }

    // A ray stands for a strip of its beam. How fast that strip widens after a crack has to be how fast two rays beside each other part, or caustics would be
    // bright in the wrong places, and the colours of a spectrum would lie over each other or leave gaps.
    func testAStripWidensAsItsRaysPart() throws {
        let e: Float = 0.02
        func around(_ a: SIMD2<Float>) -> SIMD2<Float> { SIMD2(remainder(a.x, 2 * .pi), remainder(a.y, 2 * .pi)) }
        for angle: Float in [-35, 0, 25, 50] { for bend: Float in [-0.004, 0, 0.01] { for order: Int32 in [0, 1] {
            var m = Meeting(angle: degrees(angle), gap: 300, wedge: 0.2, pitch: 2.5, hue: 0.4, bend: bend, widens: 0.002, order: order)
            let middle = try meet([m])[0]
            guard middle.passes == 1 else { continue }
            let sides = try meet([-e, e].map { m.off = $0; return m }), part = around(sides[1].ways - sides[0].ways) / (2 * e)
            XCTAssertEqual(middle.widens.0, part.x, accuracy: 4e-4, "mirrored at \(angle), bend \(bend)")
            XCTAssertEqual(middle.widens.1, part.y, accuracy: 4e-4, "passed at \(angle), bend \(bend), order \(order)")
            m.off = 0
            m.step = 0.01
            let hues = try meet([-e, e].map { var q = m; q.hue += $0; return q }), fan = around(hues[1].ways - hues[0].ways).y / (2 * e) * m.step
            XCTAssertEqual(try meet([m])[0].fans, fan, accuracy: 1e-4, "colours at \(angle), order \(order)")
        } } }
    }

    // A bug report holds the sheet as it was some seconds before: broken again from there it must come to the same picture. It is left in build/glass
    // for whoever wants to see what was tested.
    func testAMomentComesOutTheSameFromTheSheetThatWasKept() throws {
        let probes = try ShaderProbes.get("GlassProbes"), gpu = GPU(device: probes.device, library: probes.library), size = SIMD2(1152, 744), end = 62 * Pane.rate
        func picture(from start: Int, _ kept: Cracks?) throws -> (Pane, [SIMD4<UInt8>]) {
            let pane = try XCTUnwrap(Pane.at(start, gpu: gpu, seed: 5, size: size, kept: kept)), out = Snapshot.sheet(probes.device, size)
            pane.picture(at: end, into: out)
            var px = [SIMD4<UInt8>](repeating: SIMD4(), count: size.x * size.y)
            out.getBytes(&px, bytesPerRow: size.x * 4, from: MTLRegionMake2D(0, 0, size.x, size.y), mipmapLevel: 0)
            return (pane, px)
        }
        // Running for longer than the seconds a report replays.
        let (pane, once) = try picture(from: end - Pane.replayed * Pane.rate, nil), kept = try XCTUnwrap(Cracks(pane.origin.kept)), again = try picture(from: end, kept).1
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../build/glass").standardized
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = once.withUnsafeBytes { Data($0) }
        let image = try XCTUnwrap(CGImage(width: size.x, height: size.y, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size.x * 4, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let to = try XCTUnwrap(CGImageDestinationCreateWithURL(folder.appendingPathComponent("tested.png") as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(to, image, nil)
        CGImageDestinationFinalize(to)

        XCTAssertLessThanOrEqual(kept.n, end - Pane.memory - Pane.replayed * Pane.rate)
        let bright = once.filter { max($0.x, $0.y, $0.z) > 40 }.count, off = zip(once, again).filter { a, b in (0..<3).contains { abs(Int(a[$0]) - Int(b[$0])) > 24 } }.count
        XCTAssertGreaterThan(bright, size.x * size.y / 50, "no light got in")
        XCTAssertLessThan(Double(off), Double(bright) * 0.01, "another picture")
    }
}
