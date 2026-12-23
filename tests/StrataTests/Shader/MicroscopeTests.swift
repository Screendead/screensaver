import Metal
@testable import Strata
@testable import StrataCore
import XCTest

final class MicroscopeTests: XCTestCase {
    // Each size or field offset (in probeLayouts' order) beside the CPU's; the genome's are in floats.
    private var layouts: [(String, Int)] {
        let v = MemoryLayout<View>.self, r = MemoryLayout<NeuralCulture.Rules>.self, c = MemoryLayout<DividingCulture.Rates>.self, b = MemoryLayout<DividingCulture.Bump>.self
        let l = MemoryLayout<SoupCulture.Laws>.self
        return [
            ("View", v.stride), ("View.out", v.offset(of: \.out)!), ("View.time", v.offset(of: \.time)!), ("View.skin", v.offset(of: \.skin)!),
            ("View.fill", v.offset(of: \.fill)!), ("View.firing", v.offset(of: \.firing)!), ("View.swirl", v.offset(of: \.swirl)!),
            ("View.fade", v.offset(of: \.fade)!), ("View.seed", v.offset(of: \.seed)!),
            ("Rules", r.stride), ("Rules.spread", r.offset(of: \.spread)!), ("Rules.thinAt", r.offset(of: \.thinAt)!), ("Rules.feed", r.offset(of: \.feed)!),
            ("Rules.mutation", r.offset(of: \.mutation)!), ("Rules.sigma", r.offset(of: \.sigma)!), ("Rules.swirl", r.offset(of: \.swirl)!),
            ("Rules.squeeze", r.offset(of: \.squeeze)!), ("Rules.seed", r.offset(of: \.seed)!),
            ("Genome", NeuralCulture.genes), ("Genome.mind", NeuralCulture.excite), ("Genome.make", NeuralCulture.make),
            ("Genome.appetite", NeuralCulture.appetite), ("Genome.hears", NeuralCulture.hears),
            ("Rates", c.stride), ("Rates.feed", c.offset(of: \.feed)!), ("Rates.zeal", c.offset(of: \.zeal)!), ("Rates.girth", c.offset(of: \.girth)!),
            ("Rates.copy0", c.offset(of: \.copy0)!), ("Rates.crowd", c.offset(of: \.crowd)!), ("Rates.seed", c.offset(of: \.seed)!),
            ("Laws", l.stride), ("Laws.touch", l.offset(of: \.touch)!), ("Laws.shy", l.offset(of: \.shy)!), ("Laws.mutation", l.offset(of: \.mutation)!),
            ("Laws.settle", l.offset(of: \.settle)!), ("Laws.cellsX", l.offset(of: \.cellsX)!), ("Laws.seed", l.offset(of: \.seed)!),
            ("Molecule", SoupCulture.molecule), ("Strain", SoupCulture.genes), ("Strain.badge", SoupCulture.badge), ("Strain.haste", SoupCulture.haste), ("Strain.bite", SoupCulture.bite),
            ("Blur", MemoryLayout<NeuralCulture.Blur>.stride), ("Bump", b.stride), ("Bump.at", b.offset(of: \.at)!), ("Bump.r", b.offset(of: \.r)!),
            // Buffers only the shader writes: NeuralCulture allocates 16 bytes for each.
            ("Slip", 16), ("Spore", 16),
        ]
    }

    func testLayoutsMatchTheShader() throws {
        let cpu = layouts
        let gpu = try ShaderProbes.get("MicroscopeProbes").run("probeLayouts", [Int32]?.none, count: cpu.count, as: Int32.self)
        for ((name, c), g) in zip(cpu, gpu) { XCTAssertEqual(c, Int(g), name) }
    }

    // A bug report names a world by its slide, seed and tick: grown twice from the same seed it must be the same world.
    func testAWorldGrowsTheSameFromItsSeed() throws {
        let probes = try ShaderProbes.get("MicroscopeProbes"), queue = try XCTUnwrap(probes.device.makeCommandQueue())
        for slide in Slide.allCases {
            func grown() throws -> [SIMD4<Float16>] {
                let lab = try XCTUnwrap(Lab(gpu: GPU(device: probes.device, library: probes.library), queue: queue, seed: 7, across: 192, aspect: 1.5))
                let culture = slide.culture(on: lab)
                for first in stride(from: 0, to: 192, by: 16) { lab.now { p in for n in first..<(first + 16) { culture.tick(p, n) } } }
                lab.now(culture.expose)
                return lab.read(culture.body, as: SIMD4<Float16>())
            }
            let once = try grown(), again = try grown()
            XCTAssertTrue(once.contains { $0.x > 0.35 }, "\(slide): nothing grew")
            XCTAssertEqual(once, again, "\(slide)")
        }
    }
    // A world that has had its time gives way to another from a new seed, on the same command queue.
    func testTheSlideChangesAtTheEndOfAWorld() throws {
        let probes = try ShaderProbes.get("MicroscopeProbes")
        let dish = try XCTUnwrap(Dish(gpu: GPU(device: probes.device, library: probes.library), slide: .dividing, seed: 7, aspects: [0.65], lifetime: 40, patient: true))
        dish.run(to: 40)
        XCTAssertEqual(dish.seed, 7)
        dish.run(to: 64)
        XCTAssertEqual(dish.n, 24)
        XCTAssertNotEqual(dish.seed, 7)
        XCTAssertTrue(dish.culture.lab.read(dish.culture.body, as: SIMD4<Float16>()).contains { $0.x > 0.35 }, "nothing grew on the new slide")
    }
}
