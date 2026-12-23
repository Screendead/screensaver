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
    package private(set) var league = League()

    /// `genomes`: minds to command in place of the houses' own, side by side, for trials.
    package init?(gpu: GPU, seed: UInt32, aspect: Double, overrides: [String: Float] = [:], genomes: [[Float]] = []) {
        guard let queue = gpu.device.makeCommandQueue(), let first = Theatre.battle(gpu, queue, seed, aspect, overrides, genomes) else { return nil }
        (self.gpu, self.queue, self.seed, self.aspect, self.overrides, battle) = (gpu, queue, seed, aspect, overrides, first)
    }
    private static func battle(_ gpu: GPU, _ queue: MTLCommandQueue, _ seed: UInt32, _ aspect: Double, _ overrides: [String: Float], _ genomes: [[Float]]) -> Battle? {
        guard let lab = Lab(gpu: gpu, queue: queue, seed: seed, aspect: aspect, overrides: overrides) else { return nil }
        let field = Field(seed: seed, size: lab.grid)
        let league = League()
        var houses = league.contenders(seed, sides: Int(lab.number("sides", 2))).map { league.houses[$0] }
        for i in houses.indices where !genomes.isEmpty { houses[i].genome = genomes[i % genomes.count] }
        return Battle(lab, Command(field: field, houses: houses, men: Int(lab.number("men", 100_000)) / houses.count, seed: seed))
    }

    package func draw(_ cb: MTLCommandBuffer, display i: Int, into out: MTLTexture, headroom: Float = 1, fixed: (SIMD2<Double>, Double)? = nil) {
        while boards.count <= i { boards.append(Board()) }
        boards[i].draw(cb, battle, part: part, into: out, headroom: headroom, fade: 1, fixed: fixed)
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
