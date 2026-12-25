import Foundation
import Metal
import simd
import StrataCore

/// What men have built, for the soldiers and for the eye (Shaders/Battle/Works.metal): the cells of the ground as the works leave them, the battering the works
/// take, and the roads round them, which are made again out of sight whenever a wall falls, a gate opens or a bridge is thrown.
final class Works: Layer {
    struct Laid { var a: SIMD2<Float>, b: SIMD2<Float>, half: Float, stands: Float, kind: UInt32, side: UInt32 }
    private struct All { var count: UInt32, era: UInt32 }
    /// As many as a field may have; and the ticks from when the works bar another way until the soldiers' roads know it, in which those are made.
    static let most = 2048, slow = 36

    /// Field.built, once anything is built.
    private(set) var built: MTLTexture
    /// What each work took in each tick not yet reported, in 256ths of a field gun's shell.
    let worn: [MTLBuffer]
    private let laid: MTLBuffer, lab: Lab
    private var count = 0
    /// So many of the first are drawn by somebody else (Fronts).
    var others = 0
    /// The roads being made, and whoever waits for them.
    private var making: (done: DispatchGroup, made: Made)?
    private final class Made { var paths: Paths? }
    let depth = Depth.ground

    init(_ lab: Lab, _ command: Command, slots: Int) {
        self.lab = lab
        built = lab.texture(.rgba8Unorm, SIMD2(1, 1))
        laid = lab.buffer(Works.most * MemoryLayout<Laid>.stride, shared: true)
        worn = (0..<slots).map { _ in lab.buffer(Works.most * 4, shared: true) }
        for b in worn { memset(b.contents(), 0, b.length) }
        if !command.field.built.isEmpty {
            let cb = lab.queue.makeCommandBuffer()!
            built = lab.texture(.rgba8Unorm, command.field.grid)
            spread(cb, command.field, over: nil, all: true)
            cb.commit()
        }
        if let next = command.surveys.next { make(command, next) }
    }

    /// The soldiers' roads over a field as its works leave it, when a battle begins or is taken up again.
    static func paths(_ lab: Lab, _ command: Command) -> Paths {
        command.works.isEmpty ? Paths(lab, command.field, homes: command.homes) : Paths(lab, Command.ground(command.field, command.works, roads: command.surveys.known), homes: command.homes)
    }
    private func make(_ c: Command, _ roads: [Int]) {
        let made = Made(), done = DispatchGroup(), (lab, field, works, homes) = (lab, c.field.cleared, c.works, c.homes)
        making = (done, made)
        DispatchQueue.global(qos: .userInitiated).async(group: done) { made.paths = Paths(lab, Command.ground(field, works, roads: roads), homes: homes) }
    }

    /// The cells from `low` to `high` as the field has them now, into the soldiers' textures, of which the ground's own tells them how fast they cross it: in the
    /// tick's own commands, so that every tick finds what it found before.
    private func spread(_ cb: MTLCommandBuffer, _ field: Field, over land: MTLTexture?, all: Bool = false, _ low: SIMD2<Int> = .zero, _ high: SIMD2<Int> = .zero) {
        let g = field.grid, low = all ? .zero : low, high = all ? g &- 1 : high, wide = high.x - low.x + 1, tall = high.y - low.y + 1, n = wide * tall
        guard let cells = lab.gpu.device.makeBuffer(length: n * 8, options: .storageModeShared), let e = cb.makeBlitCommandEncoder() else { return }
        let b = cells.contents().bindMemory(to: SIMD4<UInt8>.self, capacity: 2 * n)
        for y in 0..<tall { for x in 0..<wide {
            let i = (y + low.y) * g.x + x + low.x
            b[y * wide + x] = field.built[i]
            // As Ground lays it.
            b[n + y * wide + x] = SIMD4<UInt8>(simd_clamp(SIMD4(field.going[i] / 1.25, field.cover[i], field.water[i] / 16, 0), .zero, .one) * 255, rounding: .up)
        } }
        let size = MTLSize(width: wide, height: tall, depth: 1), at = MTLOrigin(x: low.x, y: low.y, z: 0)
        e.copy(from: cells, sourceOffset: 0, sourceBytesPerRow: wide * 4, sourceBytesPerImage: n * 4, sourceSize: size, to: built, destinationSlice: 0, destinationLevel: 0, destinationOrigin: at)
        if let land { e.copy(from: cells, sourceOffset: n * 4, sourceBytesPerRow: wide * 4, sourceBytesPerImage: n * 4, sourceSize: size, to: land, destinationSlice: 0, destinationLevel: 0, destinationOrigin: at) }
        e.endEncoding()
    }

    /// Before the men's tick: they find the works as command left them. The roads that were being made are theirs once the tick set for it has come, and are
    /// given back here.
    func lay(_ cb: MTLCommandBuffer, _ battle: Battle) -> Paths? {
        let c = battle.command, field = c.field
        guard !field.built.isEmpty else { return nil }
        if built.width != field.grid.x {
            built = lab.texture(.rgba8Unorm, field.grid)
            spread(cb, field, over: battle.ground.land, all: true)
        } else { for (low, high) in c.relaid { spread(cb, field, over: battle.ground.land, low, high) } }
        count = min(c.works.count, Works.most)
        let w = laid.contents().bindMemory(to: Laid.self, capacity: Works.most)
        for i in 0..<count {
            let k = c.works[i]
            w[i] = Laid(a: k.a, b: k.b, half: max(k.width / 2, 1.5), stands: k.stands, kind: k.kind.rawValue | (k.open ? 256 : 0) | (k.fallen ? 512 : 0) | (k.carries ? 1024 : 0) | (i < others ? 2048 : 0), side: UInt32(truncatingIfNeeded: k.side))
        }
        var new: Paths?
        if let next = c.surveys.next, battle.n >= c.surveys.due, let m = making {
            m.done.wait()
            (new, making, c.surveys.known, c.surveys.next) = (m.made.paths, nil, next, nil)
        }
        if c.surveys.next == nil, case let now = Command.roadworks(c.works), now != c.surveys.known {
            (c.surveys.next, c.surveys.due) = (now, battle.n + Works.slow)
            make(c, now)
        }
        return new
    }

    /// What the bursts of the tick `late` ticks ago did to the works, as the soldiers counted it.
    func hear(_ slot: Int, _ command: Command) {
        let v = worn[slot].contents().bindMemory(to: UInt32.self, capacity: Works.most)
        for i in 0..<min(command.works.count, Works.most) where v[i] > 0 { command.wear(i, Float(v[i]) / 256) }
    }
    func clear(_ slot: Int) { memset(worn[slot].contents(), 0, worn[slot].length) }

    func tick(_ p: Pass, _ battle: Battle) {
        guard count > 0 else { return }
        p.run("batter", SIMD2(count, Int(battle.rules.bursts)), buffers: [battle.bursts, laid, worn[(battle.n - 1) % worn.count]], battle.rules)
    }

    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) {
        guard count > 0 else { return }
        var look = look, all = All(count: UInt32(count), era: UInt32(Era.allCases.firstIndex(of: battle.engagement.era)!))
        e.setRenderPipelineState(gpu.shape("workVertex", "workFragment", Board.light))
        e.setVertexBuffer(laid, offset: 0, index: 0)
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
        battle.command.houses.map(\.ink).withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
        e.setVertexBytes(&all, length: MemoryLayout<All>.stride, index: 3)
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        e.setFragmentBytes(&all, length: MemoryLayout<All>.stride, index: 1)
        // The camera's shadows are laid in its shadow pass: here only the side each work shows, and the work.
        if look.optic == Optic.satellite.number { e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 2 * count, baseInstance: count) }
        else { e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 2 * count) }
    }
    func shade(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) {
        guard count > 0 else { return }
        var look = look, all = All(count: UInt32(count), era: 0)
        e.setRenderPipelineState(gpu.shape("workVertex", "workShadeFragment", .r8Unorm, .most))
        e.setVertexBuffer(laid, offset: 0, index: 0)
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
        battle.command.houses.map(\.ink).withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
        e.setVertexBytes(&all, length: MemoryLayout<All>.stride, index: 3)
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
    }
}
