import Metal
import StrataCore

/// Something laid on the picture of a battle beside what its board draws of its own accord. It belongs to the battle, whichever displays look on; Battle.layers lists them all.
protocol Layer: AnyObject {
    /// Where it lies: on the ground, under the fallen and the men; among the men, over them and under the fire; over fire and smoke; over everything, as marks on a map.
    var depth: Depth { get }
    /// The end of a tick, once the men have moved.
    func tick(_ p: Pass, _ battle: Battle)
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle)
    /// Its shadow, for the satellite alone: one channel (.r8Unorm), 1 where it lets no sun through, laid with GPU.Laying.most so that two shadows are no darker than one.
    func shade(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle)
    /// What of it is marks on the map, plans and words, wherever they are drawn.
    func chart(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle, into format: MTLPixelFormat)
    /// What of it is put away with the battle.
    var living: [MTLResource] { get }
}
enum Depth { case ground, men, air, chart }
extension Layer {
    func tick(_ p: Pass, _ battle: Battle) {}
    var living: [MTLResource] { [] }
    func shade(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) {}
    func chart(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle, into format: MTLPixelFormat) {}
}
