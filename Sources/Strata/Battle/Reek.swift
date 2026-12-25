import Metal
import simd
import StrataCore

/// The smoke and the dust over a battle, and how its ground is trodden and burnt (Shaders/Battle/Reek.metal): the battle's own, whatever it is seen through, and nothing in it reads them.
final class Reek {
    private static let cell = 2
    /// The smoke at the last tick and the one before it.
    var now: MTLTexture { air[0] }
    var before: MTLTexture { air[1] }
    /// How the ground is worn at the last tick, and at the one before it.
    let wear: MTLTexture, wore: MTLTexture
    private var air: [MTLTexture]

    init(_ lab: Lab, _ field: Field) {
        let g = field.size / Reek.cell
        air = (0..<2).map { _ in lab.texture(.rgba16Float, g, drawn: true) }
        wear = lab.texture(.rgba16Float, g, drawn: true)
        wore = lab.texture(.rgba16Float, g, drawn: true)
        let cb = lab.queue.makeCommandBuffer()!
        for t in air + [wear, wore] { Reek.open(cb, t, .clear).endEncoding() }
        cb.commit()
    }
    private static func open(_ cb: MTLCommandBuffer, _ t: MTLTexture, _ load: MTLLoadAction) -> MTLRenderCommandEncoder {
        let d = MTLRenderPassDescriptor()
        (d.colorAttachments[0].texture, d.colorAttachments[0].loadAction, d.colorAttachments[0].storeAction) = (t, load, .store)
        d.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        return cb.makeRenderCommandEncoder(descriptor: d)!
    }

    /// The end of a tick, once the men have moved.
    func tick(_ cb: MTLCommandBuffer, _ battle: Battle) {
        let gpu = battle.lab.gpu, p = Pass(cb, gpu), wind = battle.havoc.wind, second = 1 / battle.pace
        p.run("drift", now.size, textures: [now, before, battle.havoc.blaze], battle.rules, wind, battle.seconds)
        p.end()
        air.swapAt(0, 1)
        // By night the ground is wet with dew.
        var rules = battle.rules, dry = SIMD2<Float>(battle.command.time < 0 ? 0 : battle.ground.country.dust, 0)
        func add(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ from: MTLBuffer, _ count: Int) {
            e.setRenderPipelineState(gpu.shape(vertex, fragment, .rgba16Float, points: true, .sum))
            e.setVertexBuffer(from, offset: 0, index: 0)
            e.setVertexBytes(&rules, length: MemoryLayout<Battle.Rules>.stride, index: 1)
            e.setVertexBuffer(battle.latest, offset: 0, index: 2)
            e.setVertexBytes(&dry, length: 8, index: 3)
            e.setVertexBuffer(battle.drills, offset: 0, index: 4)
            e.setVertexTexture(battle.ground.wet, index: 0)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
        }
        var e = Reek.open(cb, now, .load)
        add(e, "whiffVertex", "whiffFragment", battle.men, battle.count)
        add(e, "burstWhiffVertex", "whiffFragment", battle.bursts, Int(rules.bursts))
        e.endEncoding()
        let b = cb.makeBlitCommandEncoder()!
        b.copy(from: wear, to: wore)
        b.endEncoding()
        e = Reek.open(cb, wear, .load)
        e.setRenderPipelineState(gpu.shape("wholeVertex", "coolingFragment", .rgba16Float, .cooling))
        e.setBlendColor(red: 1, green: 1, blue: exp(-second / 14), alpha: exp(-second / 11))
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        add(e, "treadVertex", "treadFragment", battle.men, battle.count)
        add(e, "scorchVertex", "whiffFragment", battle.bursts, Int(rules.bursts))
        e.endEncoding()
    }
}
