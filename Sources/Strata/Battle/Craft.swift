import Metal
import simd
import StrataCore

/// Draws every vehicle, engine, beast, aircraft and ship of any fight (Shaders/Battle/Craft.metal).
enum Pieces {
    /// A stretch of a buffer of pieces that holds one sort of craft, and gaps: a piece of another craft, or of no scale, is passed over.
    struct Run {
        var craft: Craft, first: Int, count: Int
        init(_ craft: Craft, _ first: Int, _ count: Int) { (self.craft, self.first, self.count) = (craft, first, count) }
    }

    /// Their shadows first, then those low down under those that fly over them; of those equally high, each kind together, later ones over earlier. What
    /// stands on something (a jet on a deck) belongs in a later call than what it stands on. `at` is where it is now, whatever part of a tick that is.
    static func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ pieces: [Piece], _ look: Look, _ inks: [SIMD4<Float>], into: MTLPixelFormat = Board.light) {
        let order = pieces.indices.filter { pieces[$0].scale > 0 }.sorted {
            let (a, b) = (pieces[$0], pieces[$1])
            return (a.lift, a.craft, $0) < (b.lift, b.craft, $1)
        }
        guard !order.isEmpty else { return }
        let sorted = order.map { pieces[$0] }, buffer = sorted.withUnsafeBytes { gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)! }
        var runs: [Run] = []
        for (i, p) in sorted.enumerated() {
            if let r = runs.last, r.craft.rawValue == p.craft { runs[runs.count - 1].count += 1 } else if let c = Craft(rawValue: p.craft) { runs.append(Run(c, i, 1)) }
        }
        draw(e, gpu, buffer, runs, look, inks, into: into)
    }

    /// The same from a buffer of Pieces the GPU filled in. `before`: the same pieces in the same places a tick ago; then each is drawn `look.part` of the way
    /// from there to here, unless it was not there.
    static func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ pieces: MTLBuffer, before: MTLBuffer? = nil, _ runs: [Run], _ look: Look, _ inks: [SIMD4<Float>], into: MTLPixelFormat = Board.light) {
        var look = look
        if before == nil { look.part = 1 }
        e.setRenderPipelineState(gpu.shape("craftVertex", "craftFragment", into))
        e.setVertexBuffer(pieces, offset: 0, index: 0)
        e.setVertexBuffer(before ?? pieces, offset: 0, index: 1)
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 2)
        inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 3) }
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        for r in runs where r.count > 0 {
            var shape = SIMD4<Float>(r.craft.size.x, r.craft.size.y, Float(bitPattern: r.craft.rawValue), 0)
            e.setVertexBytes(&shape, length: 16, index: 4)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: r.count, baseInstance: r.first)
        }
    }
}
