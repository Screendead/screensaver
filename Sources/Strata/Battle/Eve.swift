import Metal
import simd
import StrataCore

/// The night before a battle as it is laid on the picture (Shaders/Battle/Eve.metal, whose records this mirrors): the dark, in which what no scout has
/// seen lies darker; the fires of the camps; the torches of those who march.
final class Night {
    /// The field, and the battle's clock, in seconds; `over`: 1 if what is drawn lies over the men.
    struct Hour { var size: SIMD2<Float>, now: Float, over: Float = 0 }
    /// Of each unit: when it left its fires, by the battle's clock, and whether it carries torches.
    struct Fate { var left: Float, torch: Float }

    /// One of the depths it is laid at.
    final class Part: Layer {
        let night: Night, depth: Depth
        init(_ night: Night, _ depth: Depth) { (self.night, self.depth) = (night, depth) }
        func tick(_ p: Pass, _ battle: Battle) { if depth == .ground { night.tick(battle.command) } }
        func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) { night.draw(e, gpu, look, battle, depth) }
    }
    var parts: [any Layer] { [Part(self, .ground), Part(self, .men)] }

    /// The units' camps, as posts; every fire, as its unit and its number there; and what has become of each unit.
    private let camps: MTLBuffer, fires: MTLBuffer, fates: MTLBuffer, count: Int
    /// Of each of the staff's squares, the moment of the battle's clock at which somebody's scouts first saw it.
    private let opens: MTLTexture

    init(_ battle: Battle) {
        let c = battle.command, eve = c.eve!, device = battle.lab.gpu.device
        func filled<T>(_ values: [T]) -> MTLBuffer { values.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: max($0.count, 16))! } }
        camps = filled(c.camps)
        let all = eve.bivouacs.enumerated().flatMap { u, b in (0..<b.fires).map { SIMD2(UInt32(u), UInt32($0)) } }
        (fires, count) = (filled(all), all.count)
        fates = battle.lab.buffer(c.units.count * MemoryLayout<Fate>.stride, shared: true)
        let squares = c.field.ways.squares, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: squares.x, height: squares.y, mipmapped: false)
        opens = device.makeTexture(descriptor: d)!
        eve.opens.withUnsafeBytes { opens.replace(region: MTLRegionMake2D(0, 0, squares.x, squares.y), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: squares.x * 4) }
        tick(c)
    }

    private func tick(_ c: Command) {
        guard let eve = c.eve else { return }
        let f = fates.contents().bindMemory(to: Fate.self, capacity: c.units.count)
        for i in c.units.indices { f[i] = Fate(left: eve.left[i], torch: eve.dark[i] ? 0 : 1) }
    }

    private func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle, _ depth: Depth) {
        var look = look, hour = Hour(size: SIMD2<Float>(battle.command.field.size), now: battle.command.time + (look.part - 1) / Float(Battle.rate), over: depth == .men ? 1 : 0)
        // The sun is up, and the last of the night has gone from the field.
        guard hour.now < 1 else { return }
        e.setRenderPipelineState(gpu.shape("wholeVertex", "eveDarkFragment", Board.light, .veil))
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        e.setFragmentBytes(&hour, length: MemoryLayout<Hour>.stride, index: 1)
        e.setFragmentTexture(opens, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        guard depth == .men else { return }
        for (vertex, buffers, points) in [("eveFireVertex", [camps, fires, fates], count), ("eveTorchVertex", [battle.men, battle.latest, fates], battle.count)] {
            e.setRenderPipelineState(gpu.shape(vertex, "speckFragment", Board.light, points: true))
            e.setVertexBuffers(buffers, offsets: [0, 0, 0], range: 0..<3)
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 3)
            e.setVertexBytes(&hour, length: MemoryLayout<Hour>.stride, index: 4)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: points)
        }
    }
}
