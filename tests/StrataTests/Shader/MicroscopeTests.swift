import Metal
@testable import Strata
@testable import StrataCore
import XCTest

final class MicroscopeTests: XCTestCase {
    // Each size or field offset (in probeLayouts' order) beside the CPU's; the genome's are in floats.
    private var layouts: [(String, Int)] {
        let v = MemoryLayout<View>.self, r = MemoryLayout<NeuralCulture.Rules>.self, c = MemoryLayout<DividingCulture.Rates>.self, b = MemoryLayout<DividingCulture.Bump>.self
        let l = MemoryLayout<SoupCulture.Laws>.self, d = MemoryLayout<Specks.Drift>.self, w = MemoryLayout<Water.Waves>.self, t = MemoryLayout<Plate.Trail>.self
        let ink = MemoryLayout<SoupCulture.Ink>.self
        return [
            ("View", v.stride), ("View.out", v.offset(of: \.out)!), ("View.line", v.offset(of: \.line)!), ("View.fade", v.offset(of: \.fade)!),
            ("View.headroom", v.offset(of: \.headroom)!), ("View.encoded", v.offset(of: \.encoded)!),
            ("Mote", Specks.mote), ("Drift", d.stride), ("Drift.seed", d.offset(of: \.seed)!), ("Drift.crowd", d.offset(of: \.crowd)!), ("Drift.glow", d.offset(of: \.glow)!),
            ("Waves", w.stride), ("Waves.push", w.offset(of: \.push)!), ("Waves.time", w.offset(of: \.time)!), ("Waves.seed", w.offset(of: \.seed)!),
            ("Trail", t.stride), ("Trail.cool", t.offset(of: \.cool)!), ("Trail.ticks", t.offset(of: \.ticks)!), ("Trail.floor", t.offset(of: \.floor)!),
            ("Light", MemoryLayout<Plate.Light>.stride), ("Light.toe", MemoryLayout<Plate.Light>.offset(of: \.toe)!),
            ("Rules", r.stride), ("Rules.spread", r.offset(of: \.spread)!), ("Rules.thinAt", r.offset(of: \.thinAt)!), ("Rules.feed", r.offset(of: \.feed)!),
            ("Rules.mutation", r.offset(of: \.mutation)!), ("Rules.sigma", r.offset(of: \.sigma)!), ("Rules.swirl", r.offset(of: \.swirl)!),
            ("Rules.squeeze", r.offset(of: \.squeeze)!), ("Rules.seed", r.offset(of: \.seed)!),
            ("Genome", NeuralCulture.genes), ("Genome.mind", NeuralCulture.excite), ("Genome.make", NeuralCulture.make),
            ("Genome.appetite", NeuralCulture.appetite), ("Genome.hears", NeuralCulture.hears),
            ("Rates", c.stride), ("Rates.feed", c.offset(of: \.feed)!), ("Rates.zeal", c.offset(of: \.zeal)!), ("Rates.girth", c.offset(of: \.girth)!),
            ("Rates.copy0", c.offset(of: \.copy0)!), ("Rates.crowd", c.offset(of: \.crowd)!), ("Rates.seed", c.offset(of: \.seed)!),
            ("Laws", l.stride), ("Laws.touch", l.offset(of: \.touch)!), ("Laws.shy", l.offset(of: \.shy)!), ("Laws.mutation", l.offset(of: \.mutation)!),
            ("Laws.cool", l.offset(of: \.cool)!), ("Laws.cellsX", l.offset(of: \.cellsX)!), ("Laws.seed", l.offset(of: \.seed)!),
            ("Ink", ink.stride), ("Ink.steps", ink.offset(of: \.steps)!), ("Ink.strokes", ink.offset(of: \.strokes)!),
            ("Molecule", SoupCulture.molecule), ("Strain", SoupCulture.genes), ("Strain.badge", SoupCulture.badge), ("Strain.haste", SoupCulture.haste), ("Strain.bite", SoupCulture.bite),
            ("Blur", MemoryLayout<Lens.Blur>.stride), ("Bump", b.stride), ("Bump.at", b.offset(of: \.at)!), ("Bump.r", b.offset(of: \.r)!),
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
                for first in stride(from: 0, to: 640, by: 16) { lab.now { p in for n in first..<(first + 16) { culture.tick(p, n) } } }
                lab.now { culture.show($0, 640, ticks: 640) }
                return lab.read(culture.body, as: SIMD4<Float16>())
            }
            let once = try grown(), again = try grown()
            XCTAssertTrue(once.contains { $0.x > 0.35 }, "\(slide): nothing grew")
            XCTAssertEqual(once, again, "\(slide)")
        }
    }
    // The saver puts a world away as it goes and takes it up as it next comes up: it must grow on as if it had never been away, or a
    // bug report's slide, seed and tick would no longer name it.
    func testAWorldPutAwayGrowsOnAsIfItHadStayed() throws {
        let probes = try ShaderProbes.get("MicroscopeProbes")
        for slide in Slide.allCases {
            func dish(_ kept: Kept? = nil) throws -> Dish {
                try XCTUnwrap(Dish(gpu: GPU(device: probes.device, library: probes.library), slide: slide, seed: 7, aspect: 1.5, overrides: ["across": 192], kept: kept))
            }
            let stayed = try dish()
            stayed.run(to: 330)
            let back = try dish(Kept(XCTUnwrap(stayed.keep()?.data)))
            XCTAssertEqual(back.n, 330, "\(slide)")
            let grown = [stayed, back].map { d in d.run(to: 480); return d.culture.lab.read(d.culture.body, as: SIMD4<Float16>()) }
            XCTAssertTrue(grown[0].contains { $0.x > 0.35 }, "\(slide): nothing grew")
            XCTAssertEqual(grown[0], grown[1], "\(slide)")
        }
    }
    // A world that has had its time gives way to another from a new seed, on the same command queue.
    func testTheSlideChangesAtTheEndOfAWorld() throws {
        let probes = try ShaderProbes.get("MicroscopeProbes")
        let dish = try XCTUnwrap(Dish(gpu: GPU(device: probes.device, library: probes.library), slide: .dividing, seed: 7, aspect: 1.55, lifetime: 40))
        dish.run(to: 40)
        XCTAssertEqual(dish.seed, 7)
        dish.run(to: 64)
        XCTAssertEqual(dish.n, 24)
        XCTAssertNotEqual(dish.seed, 7)
        XCTAssertTrue(dish.culture.lab.read(dish.culture.body, as: SIMD4<Float16>()).contains { $0.x > 0.35 }, "nothing grew on the new slide")
    }
}
