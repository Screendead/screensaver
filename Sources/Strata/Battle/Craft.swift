import Metal
import simd
import StrataCore

/// Draws every vehicle, engine, beast, aircraft and ship of any fight (Shaders/Battle/Craft.metal), as Craft+*.swift draws each of them.
enum Pieces {
    /// A stretch of a buffer of pieces that holds one sort of craft, and gaps: a piece of another craft, or of no scale, is passed over.
    struct Run {
        var craft: Craft, first: Int, count: Int
        /// The most any of them is enlarged.
        var scale: Float = 2
        init(_ craft: Craft, _ first: Int, _ count: Int, scale: Float = 2) { (self.craft, self.first, self.count, self.scale) = (craft, first, count, scale) }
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
            if let r = runs.last, r.craft.rawValue == p.craft { runs[runs.count - 1].count += 1; runs[runs.count - 1].scale = max(r.scale, p.scale) } else if let c = Craft(rawValue: p.craft) { runs.append(Run(c, i, 1, scale: p.scale)) }
        }
        draw(e, gpu, buffer, runs, look, inks, into: into)
    }

    /// The same from a buffer of Pieces the GPU filled in. `before`: the same pieces in the same places a tick ago; then each is drawn `look.part` of the way
    /// from there to here, unless it was not there.
    static func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ pieces: MTLBuffer, before: MTLBuffer? = nil, _ runs: [Run], _ look: Look, _ inks: [SIMD4<Float>], into: MTLPixelFormat = Board.light) {
        var look = look
        if before == nil { look.part = 1 }
        let all = drawings
        let sunlit = look.optic == Optic.satellite.number
        // Shadows that do not add up want to know what is there already, as Apple's own GPUs can tell them.
        func seeing(_ vertex: String, _ fragment: String) -> MTLRenderPipelineState? {
            gpu.pipeline("\(fragment) \(into.rawValue)") {
                let d = MTLRenderPipelineDescriptor()
                (d.vertexFunction, d.fragmentFunction) = (gpu.library.makeFunction(name: vertex), gpu.library.makeFunction(name: fragment))
                d.colorAttachments[0].pixelFormat = into
                return d
            }
        }
        let day = sunlit && gpu.device.supportsFamily(.apple7) ? seeing("craftVertex", "craftDayFragment") : nil
        e.setRenderPipelineState(day ?? gpu.shape("craftVertex", "craftFragment", into))
        e.setVertexBuffers([pieces, before ?? pieces], offsets: [0, 0], range: 0..<2)
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 2)
        inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 3) }
        e.setVertexBuffers([all.points, all.parts, all.nodes, all.stuffs], offsets: [0, 0, 0, 0], range: 4..<8)
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        func lay(_ r: Run, _ range: Range<Int>, shades: UInt32 = 0) {
            guard r.count > 0, !range.isEmpty else { return }
            var asked = SIMD3(r.craft.rawValue, 4 + shades, UInt32(inks.count))
            e.setVertexBytes(&asked, length: 16, index: 8)
            e.drawIndexedPrimitives(type: .triangle, indexCount: range.count, indexType: .uint32, indexBuffer: all.indices, indexBufferOffset: range.lowerBound * 4, instanceCount: r.count, baseVertex: 0, baseInstance: r.first)
        }
        if sunlit { for pass: UInt32 in day == nil ? [0] : [1, 2] { for r in runs { lay(r, all.ranges[Int(r.craft.rawValue)].ground, shades: pass) } } }
        for r in runs {
            // The least extent, in metres, that the shader lets anybody see at this size.
            let u = look.out.x / look.span.x * look.metre * r.scale, least = look.optic == Optic.strategic.number ? 2.2 * look.line / u : 0.35 / u
            lay(r, all.ranges[Int(r.craft.rawValue)].body[max((Drawings.cuts.firstIndex { $0 > least } ?? Drawings.cuts.count) - 1, 0)])
        }
        guard day != nil, let last = seeing("wholeVertex", "craftUnveiled") else { return }
        e.setRenderPipelineState(last)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    /// Draws them all, so that nobody waits for it when the first is to be seen. A fight calls it while it is made.
    static func ready() { _ = drawings }
    private static let drawings = Drawings(MTLCreateSystemDefaultDevice()!)
}

/// All craft as triangles.
private struct Drawings {
    /// For each of these, what is left of a craft without what is finer, in metres.
    static let cuts: [Float] = [0, 0.05, 0.1, 0.2, 0.4, 0.8, 1.6]
    let points: MTLBuffer, parts: MTLBuffer, nodes: MTLBuffer, stuffs: MTLBuffer, indices: MTLBuffer
    let ranges: [(ground: Range<Int>, body: [Range<Int>])]

    init(_ device: MTLDevice) {
        var points: [CraftPoint] = [], parts: [CraftPart] = [], nodes: [Joint] = [], indices: [UInt32] = [], ranges: [(Range<Int>, [Range<Int>])] = []
        for craft in Craft.allCases {
            let pen = Pen()
            pen.draw(craft)
            let (p, q, j) = (UInt32(points.count), UInt32(parts.count), UInt32(nodes.count))
            func add(_ lists: [[UInt32]]) -> Range<Int> {
                let start = indices.count
                for l in lists { for i in l { indices.append(i + p) } }
                return start..<indices.count
            }
            let ground = add(pen.ground)
            ranges.append((ground, Drawings.cuts.map { c in add(pen.body.filter { pen.parts[Int(pen.points[Int($0[0])].part)].fine >= c }) }))
            points += pen.points.map { var x = $0; x.part += q; return x }
            parts += pen.parts.map { var x = $0; x.node += j; return x }
            nodes += pen.nodes.map { var x = $0; x.parent += j; return x }
        }
        func buffer<T>(_ v: [T]) -> MTLBuffer { v.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)! } }
        // As packed as the shader has them: CraftStuff.
        let stuffs = Made.allCases.flatMap { m -> [Float] in let s = m.stuff; return [s.skin.x, s.skin.y, s.skin.z, s.gloss, s.warmth, s.heat, s.dye, s.coat] }
        (self.points, self.parts, self.nodes, self.stuffs, self.indices, self.ranges) = (buffer(points), buffer(parts), buffer(nodes), buffer(stuffs), buffer(indices), ranges)
    }
}
