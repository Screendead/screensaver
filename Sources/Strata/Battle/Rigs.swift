import Metal
import simd
import StrataCore

/// Everything in a battle that fights with a body longer than a man's (Shaders/Battle/Rigs.metal). Each keeps one place in these buffers from the first tick to the last,
/// a wreck as well, so that they can be handed as they are to whoever draws Pieces.
final class Rigs: Layer {
    static let crew = 16
    let count: Int
    /// The bodies as Pieces, at the last tick and the one before it; who mans each; and the first of each unit's, ~0 if it has none.
    private let bodies: [MTLBuffer]
    let crews: MTLBuffer, of: MTLBuffer
    /// The bodies near each cell, and every man's place among the sorted, by his unit and rank.
    private let near: MTLBuffer, roll: MTLBuffer
    private let runs: [Pieces.Run]
    /// Whether nobody has a body, and nobody picks his man: so it was in the age of powder.
    let plain: Bool

    init(_ lab: Lab, _ command: Command) {
        var first: [UInt32] = [], n = 0, runs: [Pieces.Run] = []
        for u in command.units {
            guard u.drill.long > 0, let craft = Craft(rawValue: u.drill.craft) else { first.append(.max); continue }
            first.append(UInt32(n))
            if let r = runs.last, r.craft == craft { runs[runs.count - 1].count += u.men } else { runs.append(Pieces.Run(craft, n, u.men)) }
            n += u.men
        }
        (count, self.runs) = (n, runs)
        plain = n == 0 && command.era.troops.allSatisfy { $0.drill.missile == 0 }
        bodies = (0..<2).map { _ in lab.buffer(max(n, 1) * MemoryLayout<Piece>.stride) }
        crews = lab.buffer(max(n, 1) * Rigs.crew)
        of = first.withUnsafeBytes { lab.gpu.device.makeBuffer(bytes: $0.baseAddress!, length: max($0.count, 4))! }
        near = lab.buffer(n == 0 ? 16 : command.field.size.x / 4 * (command.field.size.y / 4) * 8)
        roll = lab.buffer(plain ? 16 : command.soldiers * 4)
    }
    func now(_ n: Int) -> MTLBuffer { bodies[n % 2] }
    func was(_ n: Int) -> MTLBuffer { bodies[(n + 1) % 2] }
    /// What a soldier's kernels are told of them in tick `n`.
    func about(_ n: Int) -> [MTLBuffer] { [was(n), crews, near, of, roll] }
    var living: [MTLResource] { count == 0 ? [] : bodies + [crews] }

    func harness(_ b: Battle) {
        guard count > 0 else { return }
        Pieces.ready()
        b.lab.now { $0.run("harness", SIMD2(b.count, 1), buffers: [b.men, b.posts[0], b.drills, of, bodies[0], bodies[1], crews], b.rules) }
    }
    /// Once the men are sorted.
    func gather(_ p: Pass, _ b: Battle, _ sorted: MTLBuffer, _ start: MTLBuffer, _ posts: MTLBuffer) {
        guard !plain else { return }
        p.run("unroll", SIMD2(roll.length / 4, 1), buffers: [roll])
        if count > 0 { p.run("rest", SIMD2(count, 1), buffers: [was(b.n), now(b.n), crews]) }
        p.run("seat", SIMD2(b.count, 1), buffers: [sorted, start, posts, b.drills, of, crews, roll], b.rules)
        guard count > 0 else { return }
        p.run("wipe", SIMD2(near.length / 4, 1), buffers: [near])
        p.run("shade", SIMD2(count, 1), buffers: [was(b.n), crews, b.drills, near], b.rules)
    }

    var depth: Depth { .men }
    func tick(_ p: Pass, _ battle: Battle) { p.run("smoulder", SIMD2(count, 1), buffers: [now(battle.n), crews, battle.drills, battle.havoc.cinders, battle.havoc.head], battle.rules, battle.havoc.wind) }
    /// From where the camera hangs a tank would be lost among the bushes: like the men it is drawn larger than life.
    private func enlarged(_ look: Look) -> Look { var l = look; if look.optic == Optic.satellite.number { l.metre *= 1.6 }; return l }
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) {
        let look = enlarged(look)
        Pieces.draw(e, gpu, now(battle.n), before: was(battle.n), runs, look, battle.command.houses.map(\.ink), shadows: false)
    }
    func shade(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) { Pieces.shade(e, gpu, now(battle.n), before: was(battle.n), runs, enlarged(look)) }
}
