import Metal
import simd
import StrataCore

extension Ground {
    /// What a landform is made of (Country in Shaders/Battle/Scape.metal): what each stuff reflects, in linear light.
    struct Country {
        var dry: SIMD4<Float>, lush: SIMD4<Float>, soil: SIMD4<Float>, rock: SIMD4<Float>, sand: SIMD4<Float>, leaf: SIMD4<Float>, deep: SIMD4<Float>, roof: SIMD4<Float>
        var farms: Float = 0, crag: Float = 0.62, snow: Float = 9, strata: Float = 0, ripple: Float = 0, fir: Float = 0.15, dust: Float = 0.3, stony: Float = 0, scrub: Float = 0.5, crown: Float = 1
        var bottom: Float = 0, top: Float = 1, turn: Float, paved: UInt32 = 0, under = SIMD2<Float>(), aloft: Float = 0

        init(_ l: Landform, seed: UInt32, wind: SIMD2<Float>) {
            func of(_ r: Float, _ g: Float, _ b: Float) -> SIMD4<Float> { SIMD4(r, g, b, 1) }
            dry = of(0.155, 0.132, 0.066)
            lush = of(0.052, 0.080, 0.026)
            soil = of(0.120, 0.086, 0.056)
            rock = of(0.150, 0.138, 0.115)
            sand = of(0.250, 0.210, 0.150)
            leaf = of(0.036, 0.050, 0.020)
            deep = of(0.012, 0.028, 0.030)
            roof = of(0.170, 0.086, 0.056)
            var d = StrataCore.Dice(seed, 43)
            turn = d.uniform(0, 1.5)
            switch l {
            case .rivers: (farms, sand) = (0.75, of(0.27, 0.25, 0.21))
            case .ranges: (rock, dry, snow, fir, stony) = (of(0.165, 0.157, 0.145), of(0.135, 0.120, 0.062), 0.62, 0.85, 0.55)
            case .mesas:
                (rock, soil, sand) = (of(0.300, 0.125, 0.062), of(0.250, 0.125, 0.070), of(0.330, 0.200, 0.120))
                (dry, lush, leaf) = (of(0.235, 0.155, 0.085), of(0.120, 0.105, 0.050), of(0.050, 0.055, 0.026))
                (strata, stony, crag, dust, fir, scrub, crown) = (0.55, 0.7, 0.42, 0.9, 0, 0.9, 0.55)
            case .islands: (farms, sand, deep, lush) = (0.3, of(0.42, 0.36, 0.26), of(0.006, 0.050, 0.062), of(0.055, 0.092, 0.026))
            case .craters: (rock, soil, dry, lush, stony, dust) = (of(0.150, 0.138, 0.125), of(0.125, 0.105, 0.085), of(0.165, 0.142, 0.095), of(0.085, 0.092, 0.042), 0.6, 0.6)
            case .volcano:
                (rock, soil, sand) = (of(0.052, 0.045, 0.039), of(0.072, 0.056, 0.044), of(0.060, 0.056, 0.054))
                (dry, lush, stony, crag, dust) = (of(0.115, 0.100, 0.050), of(0.045, 0.078, 0.024), 0.9, 0.40, 0.5)
            case .city: (soil, dry, dust, stony, paved, fir) = (of(0.200, 0.172, 0.138), of(0.170, 0.150, 0.092), 0.8, 0.3, 1, 0)
            case .fortress: (farms, rock) = (0.85, of(0.235, 0.215, 0.180))
            case .dunes:
                (sand, soil, rock) = (of(0.400, 0.285, 0.165), of(0.345, 0.238, 0.135), of(0.170, 0.110, 0.075))
                (dry, lush, leaf) = (of(0.400, 0.265, 0.140), of(0.090, 0.110, 0.035), of(0.045, 0.068, 0.022))
                (ripple, dust, crag, fir, scrub, crown, turn) = (1, 1, 0.9, 0, 0.12, 0.6, atan2(wind.y, wind.x))
            case .fjords: (rock, dry, lush, deep, snow, fir, stony) = (of(0.140, 0.142, 0.145), of(0.110, 0.104, 0.052), of(0.045, 0.075, 0.028), of(0.006, 0.022, 0.032), 0.80, 0.7, 0.4)
            case .basalt: (rock, soil, dry, lush, stony, crag, strata) = (of(0.066, 0.061, 0.054), of(0.085, 0.072, 0.056), of(0.125, 0.115, 0.058), of(0.058, 0.090, 0.026), 0.8, 0.36, 0.2)
            case .delta: (farms, sand, deep, lush, soil, dust) = (0.55, of(0.160, 0.135, 0.100), of(0.034, 0.040, 0.028), of(0.050, 0.088, 0.026), of(0.092, 0.070, 0.048), 0.05)
            case .lakes: (farms, deep, fir, dust) = (0.45, of(0.008, 0.018, 0.022), 0.55, 0.1)
            }
        }
    }
    /// A house: its middle, the way its length runs, half its length and width, and its height.
    struct Roof { var at: SIMD2<Float>, way: SIMD2<Float>, half: SIMD2<Float>, high: Float, seed: UInt32 }

    /// The houses among a field's strokes, each four walls one after another, with their roofs' ridges, which are drawn afresh; and the strokes that are left.
    static func built(_ field: Field) -> (roofs: [Roof], rest: [Field.Stroke]) {
        var roofs: [Roof] = [], rest: [Field.Stroke] = [], i = 0, d = StrataCore.Dice(field.seed, 44)
        let s = field.strokes
        while i < s.count {
            guard s[i].kind == .house, i + 3 < s.count, simd_distance(s[i + 3].b, s[i].a) < 0.1 else { rest.append(s[i]); i += 1; continue }
            let long = s[i].b - s[i].a, wide = s[i + 1].b - s[i + 1].a, roof = Roof(at: (s[i].a + s[i + 1].b) / 2, way: simd_normalize(long + SIMD2(1e-4, 0)), half: SIMD2(simd_length(long), simd_length(wide)) / 2,
                                                                                     high: d.uniform(9, 17), seed: UInt32(truncatingIfNeeded: d.bits()))
            roofs.append(roof)
            i += 4
            while i < s.count, s[i].kind == .ruin, case let o = (s[i].a + s[i].b) / 2 - roof.at, abs(simd_dot(o, roof.way)) < roof.half.x, abs(simd_dot(o, SIMD2(-roof.way.y, roof.way.x))) < roof.half.y { i += 1 }
        }
        return (roofs, rest)
    }
}

/// The ground as a camera sees it, for one display (Shaders/Battle/Scape.metal). It is dear and changes slowly, as the sun climbs and shells and feet wear it: so it is drawn onto a
/// plate a strip at a time, all of it in half a second or a whole one, and every picture begins with the plate. A camera that moves has a second plate, somewhat larger than its picture and drawn about
/// where it is by then, which takes the place of the first once it is done; of either it shows what lies in its frame.
final class Scape {
    /// One is drawn for each picture, more while the light changes fast, and after so many the plate is new. The country about a place under siege is much the dearest.
    private var strips = 32
    private struct Plate { var coat: MTLTexture, lie: MTLTexture, center = SIMD2<Float>() }
    /// What the picture begins with.
    private(set) var coat: MTLTexture!, lie: MTLTexture!
    private var plates: [Plate] = [], laid: MTLTexture!, coats: MTLTexture!, lies: MTLTexture!
    private var next = 0, last: Look?, room = SIMD2<Int>()

    /// `moves`: whether it does; then it goes by whole pixels (Look.settle).
    func develop(_ cb: MTLCommandBuffer, _ lab: Lab, _ look: Look, _ ground: Ground, _ rules: Battle.Rules, blaze: MTLTexture, wear: MTLTexture, moves: Bool) {
        let gpu = lab.gpu.through(look), out = SIMD2<Int>(Int(look.out.x), Int(look.out.y)), px = look.out / look.span
        if coat?.size != out || moves != (plates.count > 1) {
            room = moves ? out / 16 : .zero
            strips = ground.environs[12].x == 0 ? 32 : 64
            let size = out &+ 2 &* room, strip = SIMD2(size.x, (size.y + strips - 1) / strips)
            plates = (0..<(moves ? 2 : 1)).map { _ in Plate(coat: lab.texture(Board.light, size), lie: lab.texture(.rgba8Unorm, size)) }
            (coat, lie) = moves ? (lab.texture(Board.light, out), lab.texture(.rgba8Unorm, out)) : (plates[0].coat, plates[0].lie)
            (laid, coats, lies) = (lab.texture(.rgba8Unorm, strip, drawn: true), lab.texture(Board.light, strip, drawn: true), lab.texture(.rgba8Unorm, strip, drawn: true))
            last = nil
        }
        let size = plates[0].coat.size, high = laid.height, off = plates[0].center - look.center
        let whole = last.map { any(abs(off) * px .> SIMD2<Float>(room) + 0.25) || $0.span != look.span || $0.optic != look.optic || abs($0.time - look.time) > 1 || abs($0.sun - look.sun) > 0.05 } ?? true
        // All of it at once if there is none yet, or another place or another optic is to be seen.
        let many = whole ? strips : min(1 + Int(abs(look.sun - last!.sun) * 12000), strips / 2), first = whole ? 0 : next, onto = whole ? 0 : plates.count - 1
        last = look
        if first == 0 { plates[onto].center = look.center }
        for i in first..<min(first + many, strips) {
            let top = i * high, rows = min(high, size.y - top)
            guard rows > 0 else { continue }
            var part = look, rules = rules, country = ground.country
            (country.under, country.aloft) = (plates[onto].center, 1.8 * look.span.x)
            part.span = SIMD2(Float(size.x), Float(high)) / px
            part.center = plates[onto].center + SIMD2(0, (Float(top) + Float(high) / 2 - Float(size.y) / 2) / px.y)
            part.out = SIMD2(Float(size.x), Float(high))
            func bind(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ things: MTLBuffer? = nil, both: Bool, _ textures: [MTLTexture] = []) {
                e.setRenderPipelineState(both ? gpu.plate(vertex, fragment) : gpu.shape(vertex, fragment, .rgba8Unorm, .most))
                if let things { e.setVertexBuffer(things, offset: 0, index: 0) }
                e.setVertexBytes(&part, length: MemoryLayout<Look>.stride, index: 1)
                e.setVertexBytes(&country, length: MemoryLayout<Ground.Country>.stride, index: 2)
                e.setVertexTexture(blaze, index: 0)
                e.setFragmentBytes(&part, length: MemoryLayout<Look>.stride, index: 0)
                e.setFragmentTextures(textures, range: 0..<textures.count)
            }
            func lay(_ e: MTLRenderCommandEncoder, _ corners: Int, _ count: Int) { if count > 0 { e.drawPrimitives(type: corners == 4 ? .triangleStrip : .triangle, vertexStart: 0, vertexCount: corners, instanceCount: count) } }
            func target(_ t: [MTLTexture]) -> MTLRenderCommandEncoder {
                let d = MTLRenderPassDescriptor()
                for (k, t) in t.enumerated() { (d.colorAttachments[k].texture, d.colorAttachments[k].loadAction, d.colorAttachments[k].storeAction) = (t, .clear, .store) }
                return cb.makeRenderCommandEncoder(descriptor: d)!
            }

            var e = target([laid])
            // About a place under siege the camera takes the hills for swells of the ground (scapeFragment), which throw no shadows.
            if ground.environs[12].x == 0 {
                bind(e, "wholeVertex", "umbraFragment", both: false, [ground.rise])
                e.setFragmentBytes(&rules, length: MemoryLayout<Battle.Rules>.stride, index: 1)
                lay(e, 3, 1)
            }
            if ground.lineCount > 0 {
                for (vertex, corners) in [("lineCastVertex", 4), ("rubbleVertex", 4), ("wallCastVertex", 12)] { bind(e, vertex, "castFragment", ground.lines, both: false); lay(e, corners, ground.lineCount) }
            }
            if ground.roofCount > 0 { bind(e, "roofCastVertex", "castFragment", ground.roofs, both: false); lay(e, 30, ground.roofCount) }
            if ground.treeCount > 0 { bind(e, "crownCastVertex", "crownCastFragment", ground.trees, both: false); lay(e, 4, ground.treeCount) }
            e.endEncoding()

            e = target([coats, lies])
            bind(e, "wholeVertex", "scapeFragment", both: true, [ground.relief, ground.bedrock, ground.wet, ground.land, ground.rise, ground.grain, laid, wear, blaze])
            e.setFragmentBytes(&rules, length: MemoryLayout<Battle.Rules>.stride, index: 1)
            e.setFragmentBytes(&country, length: MemoryLayout<Ground.Country>.stride, index: 2)
            ground.environs.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 3) }
            lay(e, 3, 1)
            e.setFragmentBytes(&country, length: MemoryLayout<Ground.Country>.stride, index: 1)
            if ground.lineCount > 0 { bind(e, "courseVertex", "courseFragment", ground.lines, both: true, [ground.grain]); lay(e, 4, ground.lineCount) }
            if ground.roofCount > 0 { bind(e, "roofFlankVertex", "roofFlankFragment", ground.roofs, both: true); lay(e, 24, ground.roofCount) }
            if ground.roofCount > 0 { bind(e, "roofVertex", "roofFragment", ground.roofs, both: true, [ground.grain]); lay(e, 4, ground.roofCount) }
            if ground.treeCount > 0 { bind(e, "crownVertex", "crownFragment", ground.trees, both: true, [ground.grain]); lay(e, 4, ground.treeCount) }
            e.endEncoding()

            let b = cb.makeBlitCommandEncoder()!
            for (from, to) in [(coats!, plates[onto].coat), (lies!, plates[onto].lie)] {
                b.copy(from: from, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: size.x, height: rows, depth: 1), to: to, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: top, z: 0))
            }
            b.endEncoding()
        }
        next = (first + many) >= strips ? 0 : first + many
        guard plates.count > 1 else { return }
        if next == 0, !whole { plates.swapAt(0, 1) }
        let from = ((look.center - plates[0].center) * px).rounded(.toNearestOrAwayFromZero), x = min(max(Int(from.x) + room.x, 0), 2 * room.x), y = min(max(Int(from.y) + room.y, 0), 2 * room.y), b = cb.makeBlitCommandEncoder()!
        for (plate, to) in [(plates[0].coat, coat!), (plates[0].lie, lie!)] {
            b.copy(from: plate, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: x, y: y, z: 0), sourceSize: MTLSize(width: out.x, height: out.y, depth: 1), to: to, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        }
        b.endEncoding()
    }
}

extension Look {
    /// Moves by whole pixels alone, so that a plate drawn for one picture does for the next.
    mutating func settle() { center = (center * out / span).rounded(.toNearestOrAwayFromZero) * span / out }
}

extension GPU {
    /// A shape laid on a plate: what is seen of it, and how it lies.
    fileprivate func plate(_ vertex: String, _ fragment: String) -> MTLRenderPipelineState {
        pipeline("plate \(vertex) \(fragment)") {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            for (k, format) in [Board.light, .rgba8Unorm].enumerated() {
                let a = d.colorAttachments[k]!
                (a.pixelFormat, a.isBlendingEnabled) = (format, true)
                (a.sourceRGBBlendFactor, a.destinationRGBBlendFactor, a.sourceAlphaBlendFactor, a.destinationAlphaBlendFactor) = (.one, .oneMinusSourceAlpha, .one, .oneMinusSourceAlpha)
            }
            return d
        }!
    }
}
