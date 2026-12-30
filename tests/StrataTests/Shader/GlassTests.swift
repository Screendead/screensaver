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
        let s = MemoryLayout<Pane.Shard>.self, l = MemoryLayout<Pane.Lamp>.self, m = MemoryLayout<Pane.Moment>.self, k = MemoryLayout<Pane.Look>.self
        return [
            ("Shard", s.stride), ("Shard.b", s.offset(of: \.b)!), ("Shard.young", s.offset(of: \.young)!), ("Shard.full", s.offset(of: \.full)!), ("Shard.gap", s.offset(of: \.gap)!),
            ("Shard.wedge", s.offset(of: \.wedge)!), ("Shard.pitch", s.offset(of: \.pitch)!), ("Shard.along", s.offset(of: \.along)!), ("Shard.force", s.offset(of: \.force)!),
            ("Lamp", l.stride), ("Lamp.way", l.offset(of: \.way)!), ("Lamp.hue", l.offset(of: \.hue)!), ("Lamp.share", l.offset(of: \.share)!), ("Lamp.power", l.offset(of: \.power)!),
            ("Moment", m.stride), ("Moment.sheet", m.offset(of: \.sheet)!), ("Moment.fine", m.offset(of: \.fine)!), ("Moment.gain", m.offset(of: \.gain)!), ("Moment.keep", m.offset(of: \.keep)!),
            ("Moment.tick", m.offset(of: \.tick)!), ("Moment.ticks", m.offset(of: \.ticks)!), ("Moment.lamps", m.offset(of: \.lamps)!), ("Moment.lamp", m.offset(of: \.lamp)!), ("Moment.blow", m.offset(of: \.blow)!),
            ("Look", k.stride), ("Look.encoded", k.offset(of: \.encoded)!), ("Photon", 16), ("PIECES", Cracks.most), ("LIFE", Pane.life), ("PATCH", Pane.patch), ("CLOSING", Int(Cracks.closing * 100)),
        ]
    }
    func testLayoutsMatchTheShader() throws {
        let cpu = layouts, gpu = try ShaderProbes.get("GlassProbes").run("probeLayouts", [Int32]?.none, count: cpu.count, as: Int32.self)
        for ((name, c), g) in zip(cpu, gpu) { XCTAssertEqual(c, Int(g), name) }
    }

    private struct Meeting { var way = SIMD4<Float>(), gap: Float = 0, wedge: Float = 0, pitch: Float = 0, wet: Float = 0, hue: Float = 0, chance: Float = 0, order: Float = 0, pad: Float = 0 }
    private func meet(_ m: [Meeting]) throws -> [SIMD2<Float>] { try ShaderProbes.get("GlassProbes").run("probeMeet", m, count: m.count, as: SIMD2<Float>.self) }

    // The light is meant to behave as light does. The eye takes any pretty fan for right.
    func testLightObeysTheGlass() throws {
        func at(_ degrees: Float) -> SIMD4<Float> { SIMD4(cos(degrees * .pi / 180), sin(degrees * .pi / 180), 0, 0) }
        /// How likely a crack is to turn a photon back, by trying every chance.
        func back(_ m: Meeting) throws -> Float {
            let out = try meet((0..<1000).map { var q = m; q.chance = (Float($0) + 0.5) / 1000; return q })
            return Float(out.filter { $0.x < 0 }.count) / 1000
        }
        // Past the critical angle (about 42 degrees) a wide gap turns all of it back; a gap much thinner than the light is long lets most of it through.
        XCTAssertGreaterThan(try back(Meeting(way: at(60), gap: 2000, hue: 0.5)), 0.999)
        XCTAssertLessThan(try back(Meeting(way: at(60), gap: 10, hue: 0.5)), 0.2)
        // Head on, a film half a wavelength thick turns nothing back, and one of a quarter 4r / (1 + r)^2 with r = 4 parts in 100.
        XCTAssertLessThan(try back(Meeting(way: at(0), gap: 265, hue: 0.5)), 0.005)
        XCTAssertEqual(try back(Meeting(way: at(0), gap: 132.5, hue: 0.5)), 0.148, accuracy: 0.02)
        // Once the melt has closed it there is no crack: light runs straight on, whatever the crack was like.
        for angle: Float in [0, 30, 60, 80] {
            let out = try meet([Meeting(way: at(angle), gap: 900, wedge: 0.3, pitch: 2, wet: 1, hue: 0.8, chance: 0.001, order: 0.99)])[0]
            XCTAssertEqual(simd_distance(out, SIMD2(at(angle).x, at(angle).y)), 0, accuracy: 1e-3, "\(angle) degrees")
        }
        // Through a wedge violet is bent more than red; by a grating red is thrown wider than violet, by wavelength over spacing.
        let bent = try meet([0, 1].map { Meeting(way: at(0), gap: 265, wedge: 0.3, hue: $0, chance: 0.999) })
        XCTAssertGreaterThan(abs(bent[1].y), abs(bent[0].y) + 0.02)
        let thrown = try meet([0, 1].map { Meeting(way: at(0), gap: 265, pitch: 2, hue: $0, chance: 0.999, order: 0.8) })
        XCTAssertEqual(abs(thrown[0].y), 0.650 / 2, accuracy: 0.01)
        XCTAssertEqual(abs(thrown[1].y), 0.410 / 2, accuracy: 0.01)
    }

    // Where a laser meets a crack more light lands on a pixel than its 16 bits hold. It has to stay the laser's colour.
    func testAFloodOfLightKeepsItsColour() throws {
        for (light, over) in [(SIMD4<Float>(250, 0, 0, 0), 0), (SIMD4(0, 250, 0, 0), 1)] {
            let ink = try ShaderProbes.get("GlassProbes").run("probeDrop", [SIMD4<Float>](repeating: light, count: 200_000), count: 2, as: UInt32.self)
            let c = [ink[0] & 0xffff, ink[0] >> 16, ink[1]]
            XCTAssertGreaterThanOrEqual(c[over], 0x4000)
            XCTAssertEqual(c.reduce(0, +), c[over])
        }
    }

    // A bug report holds the sheet as it was some seconds before: broken and lit again from there it must be the same picture. It is left in build/glass
    // for whoever wants to see what was tested.
    func testAMomentComesOutTheSameFromTheSheetThatWasKept() throws {
        let probes = try ShaderProbes.get("GlassProbes"), gpu = GPU(device: probes.device, library: probes.library), size = SIMD2(1152, 744), end = 62 * Pane.rate
        func picture(_ kept: Cracks?) throws -> (Pane, [SIMD4<UInt8>]) {
            let pane = try XCTUnwrap(Pane.at(end, gpu: gpu, seed: 5, size: size, kept: kept, overrides: ["photons": 2e6])), out = Snapshot.sheet(probes.device, size)
            pane.picture(at: end, into: out)
            var px = [SIMD4<UInt8>](repeating: SIMD4(), count: size.x * size.y)
            out.getBytes(&px, bytesPerRow: size.x * 4, from: MTLRegionMake2D(0, 0, size.x, size.y), mipmapLevel: 0)
            return (pane, px)
        }
        let (pane, once) = try picture(nil), kept = try XCTUnwrap(Cracks(pane.origin.kept)), again = try picture(kept).1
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
