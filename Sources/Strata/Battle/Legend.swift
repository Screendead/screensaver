import Metal
import simd
import StrataCore

/// What each side has left, in the lower left corner of every fight, the same through every optic: a column under each house's name, a row for each sort, and beside it the sign by which
/// the strategist's map draws it (StrataCore's Tally; Shaders/Battle/Legend.metal). The table is drawn on a sheet of its own whenever a number changes, and the sheet is laid on the
/// finished picture. One for each display.
final class Legend {
    /// A sign that stands for men, as Board.metal draws one: where on the sheet and its two bars, in points; how round, how bright.
    private struct Mark { var at: SIMD2<Float>, bar: SIMD4<Float>, round: Float, light: Float }
    /// How the sheet lies on the picture, in its pixels.
    private struct Laid { var corner: SIMD2<Float>, size: SIMD2<Float> }

    private let letters: Lettering, houses: [House]
    /// Points of a 1728-point screen: how large its numbers are, the right edge of each column, and all of it; and how far it stays off the edges of the picture.
    private let figure: Float, columns: [Float], size: SIMD2<Float>, words: Float
    private static let most = SIMD2<Float>(340, 190), off = SIMD2<Float>(18, 14), sign: Float = 30, edge: Float = 5
    private let row: Float
    private var sheet: MTLTexture?, shown: Tally?

    init(_ device: MTLDevice, _ era: Era, _ houses: [House], _ tally: Tally) {
        let letters = Lettering(device, era, lining: true)
        (self.letters, self.houses) = (letters, houses)
        row = min((Legend.most.y - 2 * Legend.edge) / Float(tally.rows.count + 2), 22)
        // As large as there is room for, with as much of it to each number as the largest of its column may need.
        var figure: Float = 18, columns: [Float] = [], words: Float = 0
        repeat {
            words = figure * (houses.count > 2 ? 0.7 : 0.74)
            var x = Legend.edge + Legend.sign + ((tally.rows.map(\.name) + [tally.coin]).map { letters.room($0, size: words).x }.max() ?? 0)
            // All columns are as wide as the widest.
            let wide = houses.indices.map { s in max(tally.rows.map { letters.room(figures: Legend.said($0.many[s] ?? 0), size: figure) }.max() ?? 0, letters.room(figures: "00", size: figure), letters.room(houses[s].name, size: words).x, letters.room(figures: Legend.dearest, size: figure)) }.max() ?? 0
            x -= figure * 0.3
            columns = houses.indices.map { _ in
                x += wide + figure * (houses.count > 2 ? 0.8 : 1.3)
                return x
            }
            figure -= 0.5
        } while (columns.last ?? 0) + Legend.edge > Legend.most.x && figure > 8
        (self.figure, self.columns, self.words) = (figure + 0.5, columns, words)
        size = SIMD2((columns.last ?? 0) + Legend.edge, row * Float(tally.rows.count + 2) + 2 * Legend.edge)
    }

    /// As wide as any bill is ever written, so that the columns stay where they are while it runs up.
    private static let dearest = "$000.0M"
    /// A number with its thousands set off.
    private static func said(_ n: Int) -> String { n < 1000 ? "\(n)" : said(n / 1000) + "," + String(String(n % 1000 + 1000).dropFirst()) }

    /// Lays it on a picture that is finished. `light`, 0 to 1: how far it has come up with it. `waiting`: for its letters to be cut; else it comes a few pictures later, with the light still low.
    func draw(_ cb: MTLCommandBuffer, _ gpu: GPU, _ tally: Tally, into out: MTLTexture, headroom: Float, optic: Optic, light: Float, waiting: Bool) {
        let scale = Float(out.width) / 1728, pixels = SIMD2<Int>((size * scale).rounded(.up))
        if sheet?.size != pixels { (sheet, shown) = (Legend.sheet(gpu, pixels), nil) }
        let page = Legend.page(pixels, scale), span = page.span
        // Lettering reckons its sizes by a picture as wide as the screen, which the sheet is not.
        letters.sizes = [words, figure].map { $0 * 1728 / span.x }
        let ready = letters.isReady(for: page)
        guard light > 0, ready || waiting else { return }
        if shown != tally { write(cb, gpu, tally, page); shown = tally }
        Legend.lay(cb, gpu, sheet!, at: SIMD2(Int((Legend.off.x * scale).rounded()), out.height - Int((Legend.off.y * scale).rounded()) - pixels.y), into: out, headroom: headroom, optic: optic, light: light)
    }
    /// A sheet of so many pixels to write on; and how it is looked at while that is done, at so many pixels to a point.
    static func sheet(_ gpu: GPU, _ pixels: SIMD2<Int>) -> MTLTexture {
        let d = MTLTextureDescriptor.kernel(.rgba16Float, width: pixels.x, height: pixels.y)
        d.usage = [.shaderRead, .renderTarget]
        return gpu.device.makeTexture(descriptor: d)!
    }
    static func page(_ pixels: SIMD2<Int>, _ scale: Float) -> Look {
        let span = SIMD2<Float>(pixels) / scale
        return Look(center: span / 2, span: span, out: SIMD2<Float>(pixels), line: max(1.25 * scale, 1), part: 1, time: 0, dawn: 1, dusk: 0, headroom: 1, encoded: 0, n: 0, rate: 1, optic: Optic.strategic.number, sun: 1, metre: 1)
    }
    static func lay(_ cb: MTLCommandBuffer, _ gpu: GPU, _ sheet: MTLTexture, at corner: SIMD2<Int>, into out: MTLTexture, headroom: Float, optic: Optic, light: Float) {
        let d = MTLRenderPassDescriptor(), pixels = sheet.size
        guard corner.x >= 0, corner.y >= 0, corner.x + pixels.x <= out.width, corner.y + pixels.y <= out.height else { return }
        d.colorAttachments[0].texture = out
        d.colorAttachments[0].loadAction = .load
        d.colorAttachments[0].storeAction = .store
        // The rest of the picture has not to be fetched and put back for it.
        (d.renderTargetWidth, d.renderTargetHeight) = (corner.x + pixels.x, corner.y + pixels.y)
        let e = cb.makeRenderCommandEncoder(descriptor: d)!
        var laid = Laid(corner: SIMD2<Float>(corner), size: SIMD2<Float>(pixels)), look = Look(center: .zero, span: SIMD2(1, 1), out: SIMD2<Float>(out.size), line: 1, part: 1, time: 0, dawn: light, dusk: 0, headroom: headroom,
                                                                                               encoded: out.pixelFormat == .rgba16Float ? 0 : 1, n: 0, rate: 1, optic: optic.number, sun: 1, metre: 1)
        e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(out.width), height: Double(out.height), znear: 0, zfar: 1))
        e.setRenderPipelineState(gpu.shape("legendVertex", "legendFragment", out.pixelFormat))
        e.setVertexBytes(&laid, length: MemoryLayout<Laid>.stride, index: 0)
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
        e.setFragmentBytes(&laid, length: MemoryLayout<Laid>.stride, index: 0)
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
        e.setFragmentTexture(sheet, index: 0)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        e.endEncoding()
    }

    private func write(_ cb: MTLCommandBuffer, _ gpu: GPU, _ tally: Tally, _ look: Look) {
        let sheet = sheet!, d = MTLRenderPassDescriptor(), format = sheet.pixelFormat, pale = SIMD4<Float>(0.62, 0.68, 0.76, 1), sizes = letters.sizes
        d.colorAttachments[0].texture = sheet
        d.colorAttachments[0].loadAction = .clear
        d.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        d.colorAttachments[0].storeAction = .store
        let e = cb.makeRenderCommandEncoder(descriptor: d)!
        var look = look
        var marks: [Mark] = [], pieces: [Piece] = []
        for (s, h) in houses.enumerated() { letters.write(h.name, at: SIMD2(columns[s], Legend.edge + row / 2), ink: h.ink, size: sizes[0], light: 1.5, hang: SIMD2(1, 0)) }
        for (k, r) in tally.rows.enumerated() {
            let y = Legend.edge + row * (Float(k) + 1.5), gone = r.many.allSatisfy { ($0 ?? 0) == 0 }, at = SIMD2(Legend.edge + Legend.sign * 0.4, y), light: Float = gone ? 0.35 : 1
            switch r.sign {
            case .none: break
            case .man(let bars, let round):
                // As much larger than on the map as makes it plain, and no longer than there is room for.
                let more = min(5.2, 9.5 / max(bars.max(), 0.1))
                marks.append(Mark(at: at, bar: bars * more, round: round * more, light: light))
            case .craft(let craft): pieces.append(Piece(craft, side: 0, at: at, head: SIMD2(1, 0), scale: min(20 / craft.size.x, 13 / craft.size.y), harm: 0))
            }
            letters.write(r.name, at: SIMD2(Legend.edge + Legend.sign, y), ink: pale, size: sizes[0], light: k == 0 ? 1.4 : gone ? 0.42 : 1, hang: SIMD2(-1, 0))
        }
        for (k, r) in tally.rows.enumerated() {
            for (s, n) in r.many.enumerated() { if let n { letters.write(Legend.said(n), at: SIMD2(columns[s], Legend.edge + row * (Float(k) + 1.5)), ink: houses[s].ink, size: sizes[1], light: n == 0 ? 0.4 : k == 0 ? 2.4 : 1.5, hang: SIMD2(1, 0), figures: true) } }
        }
        // What it has cost, under all that is left.
        let y = Legend.edge + row * (Float(tally.rows.count) + 1.5)
        letters.write(tally.coin, at: SIMD2(Legend.edge + Legend.sign, y), ink: pale, size: sizes[0], light: 1.4, hang: SIMD2(-1, 0))
        for (s, x) in tally.bill.enumerated() { letters.write(x, at: SIMD2(columns[s], y), ink: houses[s].ink, size: sizes[1], light: 2.4, hang: SIMD2(1, 0), figures: true) }
        if !marks.isEmpty {
            e.setRenderPipelineState(gpu.shape("legendMarkVertex", "legendMarkFragment", format))
            marks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 0) }
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
            var ink = pale
            e.setVertexBytes(&ink, length: 16, index: 2)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: marks.count)
        }
        Pieces.draw(e, gpu, pieces, look, [pale], shadows: false, into: format)
        letters.draw(e, gpu, look, into: format, together: true)
        e.endEncoding()
    }
}
