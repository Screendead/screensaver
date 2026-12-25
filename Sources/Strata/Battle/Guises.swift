import Metal
import simd

/// What is seen of the men beyond what the battle knows of them, carried from tick to tick so that nothing drawn of them jumps as one ends and the next begins (Shaders/Battle/Guise.metal).
/// The battle never reads it, and it is not put away: whoever takes a battle up again begins with new ones, in the dark.
final class Guises {
    static let guise = 28, colours = 24
    private let guises: [MTLBuffer], colours: [MTLBuffer], bearers: MTLBuffer, units: Int
    /// Where each man's record is, by the number he is drawn by.
    let roll: MTLBuffer
    private var fresh: UInt32 = 1

    init(_ lab: Lab, men: Int, units: Int) {
        self.units = units
        guises = (0..<2).map { _ in lab.buffer(men * Guises.guise) }
        colours = (0..<2).map { _ in lab.buffer(units * Guises.colours) }
        bearers = lab.buffer(units * Guises.colours)
        roll = lab.buffer(men * 4)
        for b in colours + [bearers, roll] { lab.clear(b) }
    }
    /// As of tick `n`.
    func men(_ n: Int) -> MTLBuffer { guises[n % 2] }
    func colours(_ n: Int) -> MTLBuffer { colours[n % 2] }

    /// The end of a tick, once the men have moved. `order`: which record each man's was made of.
    func tick(_ p: Pass, _ b: Battle, order: MTLBuffer, start: MTLBuffer, posts: MTLBuffer) {
        p.run("guise", SIMD2(b.count, 1), buffers: [b.men, order, start, posts, b.drills, b.bursts, men(b.n + 1), men(b.n), roll, bearers], b.rules, fresh)
        p.run("colours", SIMD2(units, 1), buffers: [bearers, colours(b.n + 1), colours(b.n)], b.rules)
        fresh = 0
    }
}
