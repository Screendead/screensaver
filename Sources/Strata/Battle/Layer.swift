import Metal
import StrataCore

/// Something laid on the picture of a battle beside what its board draws of its own accord. It belongs to the battle, whichever displays look on; Battle.layers lists them all.
protocol Layer: AnyObject {
    /// Where it lies: on the ground, under the fallen and the men; among the men, over them and under the fire; over fire and smoke; over everything, as marks on a map.
    var depth: Depth { get }
    /// The end of a tick, once the men have moved.
    func tick(_ p: Pass, _ battle: Battle)
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle)
}
enum Depth { case ground, men, air, chart }
extension Layer {
    func tick(_ p: Pass, _ battle: Battle) {}
}
