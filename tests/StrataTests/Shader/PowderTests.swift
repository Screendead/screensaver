import Metal
import simd
@testable import Strata
@testable import StrataCore
import XCTest

final class PowderTests: XCTestCase {
    // Each size, field offset or constant (in probeLayouts' order) beside the CPU's.
    private var layouts: [(String, Int)] {
        let m = MemoryLayout<Moment>.self, b = MemoryLayout<Ball>.self, l = MemoryLayout<Air.Level>.self, k = MemoryLayout<Studio.Look>.self
        return [
            ("Blast", MemoryLayout<Moment.Blast>.stride), ("Blast.force", MemoryLayout<Moment.Blast>.offset(of: \.force)!),
            ("Moment", m.stride), ("Moment.draught", m.offset(of: \.draught)!), ("Moment.behind", m.offset(of: \.behind)!), ("Moment.out", m.offset(of: \.out)!), ("Moment.widest", m.offset(of: \.widest)!), ("Moment.focal", m.offset(of: \.focal)!), ("Moment.dt", m.offset(of: \.dt)!), ("Moment.span", m.offset(of: \.span)!),
            ("Moment.fine", m.offset(of: \.fine)!), ("Moment.stir", m.offset(of: \.stir)!), ("Moment.tick", m.offset(of: \.tick)!), ("Moment.turn", m.offset(of: \.turn)!), ("Moment.blasts", m.offset(of: \.blasts)!), ("Moment.blast", m.offset(of: \.blast)!),
            ("Ball", b.stride), ("Ball.axis", b.offset(of: \.axis)!), ("Ball.drift", b.offset(of: \.drift)!), ("Ball.facing", b.offset(of: \.facing)!), ("Ball.aside", b.offset(of: \.aside)!),
            ("Ball.plane", b.offset(of: \.plane)!), ("Ball.jets", b.offset(of: \.jets)!), ("Ball.grit", b.offset(of: \.grit)!), ("Ball.gain", b.offset(of: \.gain)!), ("Ball.spread", b.offset(of: \.spread)!), ("Ball.lumps", b.offset(of: \.lumps)!), ("Ball.seed", b.offset(of: \.seed)!), ("Ball.count", b.offset(of: \.count)!), ("Ball.slot", b.offset(of: \.slot)!),
            ("Level", l.stride), ("Level.coarser", l.offset(of: \.coarser)!), ("Level.at", l.offset(of: \.at)!), ("Level.below", l.offset(of: \.below)!), ("Level.odd", l.offset(of: \.odd)!),
            ("Look", k.stride), ("Look.headroom", k.offset(of: \.headroom)!), ("Look.encoded", k.offset(of: \.encoded)!), ("Ink", Studio.ink), ("Grain", Studio.grain),
            ("GRID.x", Air.grid.x), ("GRID.y", Air.grid.y), ("GRID.z", Air.grid.z), ("1 / CELL", Int(1 / Air.cell)),
        ]
    }
    private func gpu() throws -> GPU {
        let probes = try ShaderProbes.get("PowderProbes")
        return GPU(device: probes.device, library: probes.library)
    }

    func testLayoutsMatchTheShader() throws {
        let cpu = layouts, gpu = try ShaderProbes.get("PowderProbes").run("probeLayouts", [Int32]?.none, count: cpu.count, as: Int32.self)
        for ((name, c), g) in zip(cpu, gpu) { XCTAssertEqual(c, Int(g), name) }
    }

    // Air that is pushed gives way everywhere at once: what flows into any part of it flows out. Nobody would see it fail, only that the clouds swell and
    // thin for no reason.
    func testThePressureTakesOutWhatPilesUp() throws {
        let gpu = try gpu(), queue = try XCTUnwrap(gpu.device.makeCommandQueue()), g = Air.grid
        let lab = try XCTUnwrap(Lab(gpu: gpu, queue: queue, seed: 1, aspect: 1.5)), air = Air(lab)
        // A push to the right in the middle of the box, as wide as a ball is.
        let push = lab.buffer(air.given.length, shared: true), p = push.contents().assumingMemoryBound(to: SIMD4<Int32>.self)
        for z in 0..<g.z { for y in 0..<g.y { for x in 0..<g.x {
            let d = (SIMD3<Float>(SIMD3(x, y, z)) + 0.5 - SIMD3<Float>(g) / 2) / 7
            p[(z * g.y + y) * g.x + x] = SIMD4(4096 * exp(-simd_length_squared(d)) * SIMD4<Float>(4, 12, 0, 0), rounding: .towardZero)
        } } }
        let read = lab.buffer(g.x * g.y * g.z * 8, shared: true)
        let cb = try XCTUnwrap(queue.makeCommandBuffer()), first = try XCTUnwrap(cb.makeBlitCommandEncoder())
        first.copy(from: push, sourceOffset: 0, to: air.given, destinationOffset: 0, size: push.length)
        first.endEncoding()
        let pass = Pass(cb, gpu), step = Moment(span: 1 / 60)
        air.blow(pass, step)
        air.settle(pass, step)
        pass.end()
        let last = try XCTUnwrap(cb.makeBlitCommandEncoder())
        last.copy(from: air.now, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: g.x, height: g.y, depth: g.z), to: read,
                  destinationOffset: 0, destinationBytesPerRow: g.x * 8, destinationBytesPerImage: g.x * g.y * 8)
        last.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        let v = read.contents().assumingMemoryBound(to: SIMD4<Float16>.self)
        /// How much flows out of every third cell each way, away from the faces, altogether; `of` a velocity at a cell.
        func outflow(_ of: (Int, Int, Int) -> SIMD3<Float>) -> Float {
            var sum: Float = 0
            for z in stride(from: 8, to: g.z - 8, by: 3) { for y in stride(from: 8, to: g.y - 8, by: 3) { for x in stride(from: 8, to: g.x - 8, by: 3) {
                let d = of(x + 1, y, z).x - of(x - 1, y, z).x + of(x, y + 1, z).y - of(x, y - 1, z).y + of(x, y, z + 1).z - of(x, y, z - 1).z
                sum += d * d
            } } }
            return sum.squareRoot()
        }
        func after(_ x: Int, _ y: Int, _ z: Int) -> SIMD3<Float> { let a = v[(z * g.y + y) * g.x + x]; return SIMD3(Float(a.x), Float(a.y), Float(a.z)) }
        func pushed(_ x: Int, _ y: Int, _ z: Int) -> SIMD3<Float> { let a = SIMD4<Float>(p[(z * g.y + y) * g.x + x]) / 4096; return SIMD3(a.y, a.z, a.w) / (1 + a.x) }
        let was = outflow(pushed), now = outflow(after), middle = after(g.x / 2, g.y / 2, g.z / 2)
        XCTAssertGreaterThan(was, 2)
        XCTAssertLessThan(now / was, 0.08, "it still piles up")
        XCTAssertGreaterThan(middle.x, 1, "the push itself is gone")
    }

    // The saver puts away a seed and a tick and no more, and a bug report is replayed from the same two: begun at a tick, a studio must have in the air what
    // one that never stopped has.
    func testAMomentComesBackFromItsSeedAndTick() throws {
        let gpu = try gpu(), size = SIMD2(432, 279), end = 16 * Studio.rate
        /// How much of each ball there still is.
        func air(_ tick: Int) throws -> [String: Double] {
            let s = try XCTUnwrap(Studio(gpu: gpu, seed: 5, aspect: 1.55, tick: tick))
            s.run(to: end - 2, pace: 2)
            s.picture(at: end, into: Snapshot.sheet(gpu.device, size), pace: 2)
            return Dictionary(uniqueKeysWithValues: s.tell(size).map { ("\($0.hue.at) \($0.strike)", Double($0.grains) / Double($0.thrown)) })
        }
        let stayed = try air(0), back = try air(end)
        XCTAssertGreaterThan(stayed.values.filter { $0 > 0.3 }.count, 4)
        XCTAssertEqual(Set(stayed.keys), Set(back.keys))
        // What stirred the air before is left out, so a cloud spreads, and thins, a little otherwise.
        for (ball, part) in stayed { XCTAssertEqual(back[ball] ?? 0, part, accuracy: 0.15, ball) }
    }
}
