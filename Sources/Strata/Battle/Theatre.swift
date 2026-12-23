import Metal
import QuartzCore
import simd
import StrataCore

/// The battles, one after another, and their clock, shared by every display that looks on.
package final class Theatre {
    package let queue: MTLCommandQueue
    private let gpu: GPU, aspect: Double, overrides: [String: Float]
    package private(set) var seed: UInt32, battle: Battle
    /// How far on from the last tick but one, in ticks.
    private var part: Float = 1, boards: [Board] = []
    /// The neon of each side.
    package var inks: [SIMD4<Float>] = [SIMD4(1.0, 0.02, 0.42, 1), SIMD4(0.0, 0.80, 1.0, 1), SIMD4(1.0, 0.62, 0.0, 1), SIMD4(0.25, 1.0, 0.12, 1)]

    package init?(gpu: GPU, seed: UInt32, aspect: Double, overrides: [String: Float] = [:]) {
        guard let queue = gpu.device.makeCommandQueue(), let first = Theatre.battle(gpu, queue, seed, aspect, overrides) else { return nil }
        (self.gpu, self.queue, self.seed, self.aspect, self.overrides, battle) = (gpu, queue, seed, aspect, overrides, first)
    }
    private static func battle(_ gpu: GPU, _ queue: MTLCommandQueue, _ seed: UInt32, _ aspect: Double, _ overrides: [String: Float]) -> Battle? {
        guard let lab = Lab(gpu: gpu, queue: queue, seed: seed, aspect: aspect, overrides: overrides) else { return nil }
        let field = Field(seed: seed, size: lab.grid)
        return Battle(lab, Command(field: field, sides: Int(lab.number("sides", 2)), men: Int(lab.number("men", 50_000)), seed: seed))
    }

    package func draw(_ cb: MTLCommandBuffer, display i: Int, into out: MTLTexture, headroom: Float = 1, fixed: (SIMD2<Double>, Double)? = nil) {
        while boards.count <= i { boards.append(Board()) }
        boards[i].draw(cb, battle, part: part, inks: inks, into: out, headroom: headroom, fade: 1, fixed: fixed)
    }
}

// Offline.
extension Theatre {
    /// Fights on to `seconds` since the battle began; false if it was over first.
    @discardableResult package func run(to seconds: Double) -> Bool {
        let ticks = seconds * Double(Battle.rate)
        while Double(battle.n) < ticks, battle.command.victor == nil { autoreleasepool {
            let cb = queue.makeCommandBuffer()!
            battle.tick(cb)
            cb.commit()
        } }
        part = Float(min(ticks - Double(battle.n - 1), 1))
        return battle.command.victor == nil
    }
    /// The picture at `seconds`, drawn for the half second before as well, which is about how long its trails take.
    package func picture(at seconds: Double, into out: MTLTexture, headroom: Float = 1, lead: Int = 30, fixed: (SIMD2<Double>, Double)? = nil) {
        for f in (0...lead).reversed() { autoreleasepool {
            run(to: max(seconds - Double(f) / 60, 0.1))
            let cb = queue.makeCommandBuffer()!
            draw(cb, display: 0, into: out, headroom: headroom, fixed: fixed)
            cb.commit()
            cb.waitUntilCompleted()
        } }
    }
}
