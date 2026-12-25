import Metal
import simd
import StrataCore

/// The ground on the GPU: its height, which bursts dig into, what lies on it, and how it is drawn (Shaders/Battle/Ground.metal).
package final class Ground {
    /// How a landform is drawn: the colours of its lines from the lowest ground to the highest, in linear light, and of all that lies on it.
    struct Tint {
        var low: SIMD4<Float>, mid: SIMD4<Float>, high: SIMD4<Float>, shore: SIMD4<Float>, water: SIMD4<Float>, road: SIMD4<Float>, wall: SIMD4<Float>, tree: SIMD4<Float>, mote: SIMD4<Float>
        var bottom: Float = 0, top: Float = 1, interval: Float = 5
        /// Motes on the wind, over the whole field.
        var drift = 300

        init(_ l: Landform) {
            func ink(_ r: Float, _ g: Float, _ b: Float) -> SIMD4<Float> { SIMD4(r, g, b, 1) }
            shore = ink(0.02, 0.17, 0.34)
            water = ink(0.01, 0.10, 0.24)
            road = ink(0.17, 0.13, 0.08)
            wall = ink(0.26, 0.24, 0.22)
            tree = ink(0.015, 0.10, 0.03)
            mote = ink(0.03, 0.20, 0.36)
            switch l {
            case .rivers: (low, mid, high) = (ink(0.02, 0.09, 0.12), ink(0.04, 0.12, 0.13), ink(0.13, 0.20, 0.16))
            case .ranges:
                (low, mid, high) = (ink(0.03, 0.07, 0.12), ink(0.09, 0.12, 0.20), ink(0.22, 0.26, 0.33))
                (interval, drift, tree) = (6, 500, ink(0.01, 0.08, 0.05))
            case .mesas:
                (low, mid, high) = (ink(0.15, 0.04, 0.02), ink(0.24, 0.085, 0.025), ink(0.31, 0.17, 0.07))
                (road, mote, drift, tree, shore, interval) = (ink(0.22, 0.16, 0.09), ink(0.10, 0.17, 0.14), 500, ink(0.07, 0.09, 0.02), ink(0.04, 0.17, 0.17), 4.7)
            case .islands:
                (low, mid, high) = (ink(0.05, 0.12, 0.05), ink(0.09, 0.15, 0.05), ink(0.20, 0.21, 0.09))
                (shore, water) = (ink(0.03, 0.22, 0.32), ink(0.01, 0.12, 0.26))
            case .craters: (low, mid, high, drift) = (ink(0.07, 0.065, 0.085), ink(0.13, 0.12, 0.145), ink(0.25, 0.23, 0.26), 900)
            case .volcano:
                (low, mid, high) = (ink(0.06, 0.055, 0.06), ink(0.11, 0.085, 0.085), ink(0.24, 0.13, 0.10))
                (interval, drift, tree) = (6, 900, ink(0.04, 0.07, 0.03))
            case .city: (low, mid, high, wall, tree, drift, road) = (ink(0.05, 0.055, 0.075), ink(0.07, 0.075, 0.10), ink(0.12, 0.12, 0.14), ink(0.30, 0.25, 0.19), ink(0.03, 0.09, 0.03), 700, ink(0.20, 0.12, 0.05))
            case .fortress: (low, mid, high, wall) = (ink(0.04, 0.09, 0.04), ink(0.07, 0.12, 0.05), ink(0.16, 0.18, 0.08), ink(0.34, 0.31, 0.25))
            case .dunes: (low, mid, high, interval, drift, tree) = (ink(0.13, 0.075, 0.02), ink(0.20, 0.125, 0.035), ink(0.30, 0.20, 0.07), 3, 5000, ink(0.04, 0.13, 0.02))
            case .fjords: (low, mid, high, shore, water, interval, tree) = (ink(0.03, 0.11, 0.12), ink(0.08, 0.16, 0.18), ink(0.20, 0.27, 0.31), ink(0.02, 0.24, 0.32), ink(0.01, 0.12, 0.22), 6, ink(0.01, 0.09, 0.06))
            case .basalt: (low, mid, high, interval, drift) = (ink(0.05, 0.05, 0.11), ink(0.10, 0.09, 0.18), ink(0.22, 0.20, 0.30), 3.5, 700)
            case .delta: (low, mid, high, interval, shore, tree) = (ink(0.05, 0.11, 0.05), ink(0.08, 0.14, 0.06), ink(0.14, 0.18, 0.09), 2, ink(0.02, 0.21, 0.27), ink(0.04, 0.12, 0.02))
            case .lakes: (low, mid, high, interval, tree) = (ink(0.05, 0.10, 0.10), ink(0.09, 0.13, 0.11), ink(0.20, 0.21, 0.16), 3, ink(0.01, 0.10, 0.05))
            }
        }
    }
    struct Mark { var a: SIMD2<Float>, b: SIMD2<Float>, width: Float, from: Float, kind: UInt32, spare: UInt32 = 0 }
    struct Mote { var first: UInt32, count: UInt32, across: Float, phase: Float, pace: Float, size: Float }

    /// Height in units; as parts of 1 how fast men cross (of 1.25), trees, and depth of water (of 16 units); and how far inside water and lava a place is, in units.
    let relief: MTLTexture, land: MTLTexture
    let tint: Tint, trees: MTLBuffer?, treeCount: Int
    /// What lies on the ground of a front or a city, under the trees.
    var fronts: Fronts?
    let wet: MTLTexture
    private let wind: SIMD4<Float>
    /// For a camera: the relief as it was made; the horizon towards the sun and how each place lies among those about it; noise; what the land is made of; its houses, and whatever
    /// else lies along lines.
    let bedrock: MTLTexture, rise: MTLTexture, grain: MTLTexture, country: Country, roofs: MTLBuffer?, roofCount: Int, lines: MTLBuffer?, lineCount: Int
    private let marks: MTLBuffer?, motes: MTLBuffer?, course: MTLBuffer?, markCount: Int, moteCount: Int
    /// For a camera: where a place under siege lies, its gates, its walls and its besieger's lines (Shaders/Battle/Environs.metal, which says what each pair of numbers is).
    let environs: [SIMD2<Float>]

    init(_ lab: Lab, _ field: Field) {
        relief = lab.texture(.r32Float, field.grid, drawn: true)
        bedrock = lab.texture(.r32Float, field.grid)
        rise = lab.texture(.rgba16Float, field.grid)
        land = lab.texture(.rgba8Unorm, field.grid)
        wet = lab.texture(.rg16Float, field.grid)
        let noise = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1024, height: 1024, mipmapped: true)
        noise.usage = [.shaderRead, .shaderWrite]
        noise.storageMode = .private
        grain = lab.gpu.device.makeTexture(descriptor: noise)!
        func filled<T>(_ v: [T]) -> MTLBuffer? { v.isEmpty ? nil : v.withUnsafeBytes { lab.gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) } }
        (trees, treeCount) = (filled(field.trees), field.trees.count)
        (marks, markCount) = (filled(field.strokes.map { Mark(a: $0.a, b: $0.b, width: $0.width, from: $0.from, kind: $0.kind.rawValue) }), field.strokes.count)
        let built = Ground.built(field)
        (roofs, roofCount, lines, lineCount) = (filled(built.roofs), built.roofs.count, filled(built.rest.map { Mark(a: $0.a, b: $0.b, width: $0.width, from: $0.from, kind: $0.kind.rawValue) }), built.rest.count)
        var bed: [SIMD4<Float>] = [], motes: [Mote] = [], d = StrataCore.Dice(field.seed, 41)
        for s in field.streams where s.course.count > 8 {
            // In steps of 4 units, whatever the stream was laid in.
            var course: [(SIMD2<Float>, Float)] = [(s.course[0], s.half[0])], left: Float = 0
            for i in 1..<s.course.count {
                let far = simd_distance(s.course[i - 1], s.course[i])
                var at = 4 - left
                while at <= far { let t = at / far; course.append((simd_mix(s.course[i - 1], s.course[i], SIMD2(repeating: t)), s.half[i - 1] + (s.half[i] - s.half[i - 1]) * t)); at += 4 }
                left = far - (at - 4)
            }
            guard course.count > 8 else { continue }
            let wide = course.reduce(0) { $0 + $1.1 } / Float(course.count), many = Int(Float(course.count) * 4 * (0.05 + wide * 0.012))
            for _ in 0..<many {
                motes.append(Mote(first: UInt32(bed.count), count: UInt32(course.count), across: d.uniform(-0.86, 0.86), phase: d.uniform(), pace: s.lava ? d.uniform(1.2, 2.6) : d.uniform(9, 17), size: s.lava ? d.uniform(2, 5) : d.uniform(3, 9)))
            }
            bed += course.map { SIMD4($0.0.x, $0.0.y, $0.1, s.lava ? 1 : 0) }
        }
        (self.motes, moteCount, course) = (filled(motes), motes.count, filled(bed))
        var tint = Tint(field.landform)
        let some = stride(from: 0, to: field.height.count, by: 97).filter { field.shore[$0] <= 0 }.map { field.height[$0] }.sorted()
        if some.count > 9 { (tint.bottom, tint.top) = (some[some.count / 50], max(some[some.count * 49 / 50], some[some.count / 50] + 30)) }
        // In trenches the land is what one looks past.
        if field.setting?.trace.isEmpty == false { for k in [\Tint.low, \.mid, \.high] { tint[keyPath: k] *= SIMD4(0.5, 0.5, 0.5, 1) } }
        self.tint = tint
        var country = Country(field.landform, seed: field.seed, wind: field.wind)
        // Nobody ploughs up to the walls of a town on whose hills snow lies.
        if field.stronghold != nil { country.snow = 9 }
        (country.bottom, country.top) = (tint.bottom, tint.top)
        self.country = country
        var environs = [SIMD2<Float>](repeating: .zero, count: 14 + 64)
        if let h = field.stronghold, let lines = field.camps.first {
            let gates = h.stretches.compactMap { s in s.gate.map { ((field.works[$0].a + field.works[$0].b) / 2, s.out) } }, door = h.inner.first { $0.gate != nil }?.mid ?? h.ward
            environs.replaceSubrange(0..<4, with: [h.at, h.out, SIMD2(h.reach, h.close), h.ward])
            for (k, g) in gates.prefix(2).enumerated() { (environs[4 + 2 * k], environs[5 + 2 * k]) = g }
            environs.replaceSubrange(8..<14, with: [door, lines.at, lines.face, SIMD2(lines.width, lines.depth), SIMD2(Float(min(h.stretches.count, 32)), 0), SIMD2(h.moat ? 1 : 0, field.works[h.stretches[0].works.lowerBound].width / 2)])
            for (k, s) in h.stretches.prefix(32).enumerated() { let half = SIMD2(-s.out.y, s.out.x) * s.long / 2; (environs[14 + 2 * k], environs[15 + 2 * k]) = (s.mid - half, s.mid + half) }
        }
        self.environs = environs
        wind = SIMD4(field.wind.x, field.wind.y, Float(field.size.x), Float(field.size.y))

        let g = field.grid, n = g.x * g.y, heights = lab.buffer(n * 4, shared: true), kinds = lab.buffer(n * 4, shared: true), shores = lab.buffer(n * 4, shared: true)
        heights.contents().bindMemory(to: Float.self, capacity: n).update(from: field.height, count: n)
        let k = kinds.contents().bindMemory(to: SIMD4<UInt8>.self, capacity: n), w = shores.contents().bindMemory(to: SIMD2<Float16>.self, capacity: n)
        for i in 0..<n {
            k[i] = SIMD4<UInt8>(simd_clamp(SIMD4(field.going[i] / 1.25, field.cover[i], field.water[i] / 16, 0), .zero, .one) * 255, rounding: .up)
            w[i] = SIMD2(Float16(field.shore[i]), field.lava.isEmpty ? -64 : Float16(field.lava[i]))
        }
        let cb = lab.queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!, all = MTLSize(width: g.x, height: g.y, depth: 1)
        for (from, to) in [(heights, relief), (heights, bedrock), (kinds, land), (shores, wet)] {
            e.copy(from: from, sourceOffset: 0, sourceBytesPerRow: g.x * 4, sourceBytesPerImage: n * 4, sourceSize: all, to: to, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        }
        e.endEncoding()
        let p = Pass(cb, lab.gpu)
        p.run("horizon", field.grid, textures: [relief, rise], SIMD2<Float>(field.size))
        p.run("grain", grain.size, textures: [grain])
        p.end()
        let mips = cb.makeBlitCommandEncoder()!
        mips.generateMipmaps(for: grain)
        mips.endEncoding()
        cb.commit()
        fronts = Fronts(lab, field, wet: wet)
    }

    /// All of the picture that no one moves, over the whole target.
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ rules: Battle.Rules, sway: MTLTexture, inks: [SIMD4<Float>]) {
        var look = look, rules = rules, tint = tint
        e.setRenderPipelineState(gpu.shape("wholeVertex", "groundFragment", Board.light))
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        e.setFragmentBytes(&rules, length: MemoryLayout<Battle.Rules>.stride, index: 1)
        e.setFragmentBytes(&tint, length: MemoryLayout<Tint>.stride, index: 2)
        inks.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 3) }
        e.setFragmentTextures([relief, wet, sway], range: 0..<3)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        fronts?.floor(e, look, inks)
        func lay(_ vertex: String, _ fragment: String, _ things: MTLBuffer?, _ count: Int, points: Bool = false, _ more: MTLBuffer? = nil) {
            guard let things, count > 0 else { return }
            e.setRenderPipelineState(gpu.shape(vertex, fragment, Board.light, points: points))
            e.setVertexBuffer(things, offset: 0, index: 0)
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
            e.setVertexBytes(&tint, length: MemoryLayout<Tint>.stride, index: 2)
            if let more { e.setVertexBuffer(more, offset: 0, index: 3) }
            if points { e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count) } else { e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count) }
        }
        inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 3) }
        e.setVertexTexture(sway, index: 0)
        lay("treeVertex", "speckFragment", trees, treeCount, points: true)
        lay("currentVertex", "markFragment", motes, moteCount, course)
        lay("markVertex", "markFragment", marks, markCount)
        if tint.drift > 0 {
            var wind = wind
            e.setRenderPipelineState(gpu.shape("windVertex", "markFragment", Board.light))
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
            e.setVertexBytes(&tint, length: MemoryLayout<Tint>.stride, index: 1)
            e.setVertexBytes(&wind, length: 16, index: 2)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: tint.drift)
        }
    }

    /// The ground of a field alone, with nobody on it, `seconds` into a battle; how long the GPU took, in ms, as the least of `times`.
    package static func picture(_ gpu: GPU, _ field: Field, at seconds: Double, into out: MTLTexture, optic: Optic = .strategic, sun: Float = 1, times: Int = 1, fixed: (SIMD2<Double>, Double)? = nil) -> Double? {
        guard let queue = gpu.device.makeCommandQueue(), let lab = Lab(gpu: gpu, queue: queue, seed: field.seed, aspect: 1, grid: field.size) else { return nil }
        let ground = Ground(lab, field), inks = [0, 4, 6, 2].map { League().houses[$0].ink }, size = out.size, shape = Double(size.x) / Double(size.y), all = SIMD2<Double>(field.size), light = lab.texture(Board.light, size, drawn: true)
        let (center, across) = fixed ?? (all / 2, min(all.x, all.y * shape))
        var look = Look(center: SIMD2<Float>(center), span: SIMD2(Float(across), Float(across / shape)), out: SIMD2<Float>(size), line: max(1.25 * Float(size.x) / 1728, 1), part: 0,
                              time: Float(seconds), dawn: 1, dusk: 0, headroom: 1, encoded: out.pixelFormat == .rgba16Float ? 0 : 1, n: 0, rate: 30, optic: optic.number, sun: sun, metre: 2.5)
        let rules = Battle.Rules(size: SIMD2<Float>(field.size), cells: SIMD2(1, 1), seed: 0, shots: 0, bursts: 0, units: 0, fear: 0, calm: 0, dread: 0, shove: 0, blast: 0, wrath: 0, shock: 0,
                                 squares: SIMD2(1, 1), goals: SIMD2(1, 1), open: 1)
        let level = lab.texture(.rg16Float, SIMD2(1, 1), drawn: true), clear = MTLRenderPassDescriptor(), first = queue.makeCommandBuffer()!
        clear.colorAttachments[0].texture = level
        clear.colorAttachments[0].loadAction = .clear
        first.makeRenderCommandEncoder(descriptor: clear)!.endEncoding()
        first.commit()
        var least = Double.infinity
        if optic != .strategic {
            // Nothing burns yet, and nobody has trodden on it.
            let blank = lab.texture(.rgba16Float, SIMD2(1, 1), drawn: true), scape = Scape(), one = queue.makeCommandBuffer()!
            clear.colorAttachments[0].texture = blank
            clear.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            one.makeRenderCommandEncoder(descriptor: clear)!.endEncoding()
            one.commit()
            for k in 0..<times {
                look.time += k > 0 ? 2 : 0
                let cb = queue.makeCommandBuffer()!
                scape.develop(cb, lab, look, ground, rules, blaze: blank, wear: blank, moves: false)
                cb.commit()
                cb.waitUntilCompleted()
                least = min(least, (cb.gpuEndTime - cb.gpuStartTime) * 1000)
            }
            let cb = queue.makeCommandBuffer()!, d = MTLRenderPassDescriptor()
            (d.colorAttachments[0].texture, d.colorAttachments[0].loadAction, d.colorAttachments[0].storeAction) = (light, .dontCare, .store)
            let e = cb.makeRenderCommandEncoder(descriptor: d)!
            var rules = rules, wind = field.wind * 8
            e.setRenderPipelineState(gpu.through(look).shape("wholeVertex", "plateFragment", Board.light))
            e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
            e.setFragmentBytes(&rules, length: MemoryLayout<Battle.Rules>.stride, index: 1)
            e.setFragmentBytes(&wind, length: 8, index: 2)
            e.setFragmentTextures([scape.coat, scape.lie, blank, ground.grain, blank], range: 0..<5)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
            Feed().take(cb, lab, light, look, into: out)
            cb.commit()
            cb.waitUntilCompleted()
            return least
        }
        for _ in 0..<times {
            let cb = queue.makeCommandBuffer()!, d = MTLRenderPassDescriptor()
            d.colorAttachments[0].texture = light
            d.colorAttachments[0].loadAction = .dontCare
            d.colorAttachments[0].storeAction = .store
            let e = cb.makeRenderCommandEncoder(descriptor: d)!
            ground.draw(e, gpu, look, rules, sway: level, inks: inks)
            ground.fronts?.rise(e, look, inks)
            e.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
            least = min(least, (cb.gpuEndTime - cb.gpuStartTime) * 1000)
        }
        let cb = queue.makeCommandBuffer()!, e = cb.makeComputeCommandEncoder()!
        e.setComputePipelineState(gpu.pipeline("present")!)
        e.setTextures([light, out, level], range: 0..<3)
        e.setBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        e.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        e.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        return least
    }
}
