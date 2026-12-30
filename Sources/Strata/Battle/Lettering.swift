import CoreText
import Metal
import simd
import StrataCore

/// Words on the picture of any fight, in the lettering of its age, cut at the display's own pixels (Shaders/Battle/Lettering.metal, whose Letter this mirrors).
/// One for each easel, since each has pixels of its own: `write` what is to be read in a picture, then `draw` it, last of all, over everything.
final class Lettering {
    struct Letter { var at: SIMD2<Float>, off: SIMD2<Float>, size: SIMD2<Float>, from: SIMD2<Float>, ink: SIMD4<Float> }
    /// A face; how much larger it is cut than asked for, so that all of them read as the same size; and what lies between its letters beside their own room, of its size.
    private struct Face { let name: String, scale: Float, apart: Float }
    private static func face(_ era: Era) -> Face {
        switch era {
        case .bronze: return Face(name: "Herculanum", scale: 1.16, apart: 0.09)
        case .antiquity: return Face(name: "Skia-Regular_Bold", scale: 1.0, apart: 0.11)
        case .medieval: return Face(name: "Luminari-Regular", scale: 1.10, apart: 0.11)
        case .powder: return Face(name: "Baskerville-SemiBoldItalic", scale: 1.14, apart: 0.07)
        case .greatWar: return Face(name: "AmericanTypewriter-Semibold", scale: 1.02, apart: 0.05)
        case .worldWar: return Face(name: "Futura-Medium", scale: 1.0, apart: 0.08)
        case .jets: return Face(name: "Menlo-Bold", scale: 0.96, apart: 0.03)
        case .drones: return Face(name: "DINAlternate-Bold", scale: 1.08, apart: 0.08)
        }
    }
    /// Every letter there is of one face at one size, in pixels: how much of each it covers in red, and of the dark it stands on in green.
    private struct Case {
        let font: CTFont, sheet: MTLTexture, side: Int, row: Int
        /// Where in its box a letter stands, in pixels from the left and from above.
        let foot: SIMD2<Float>
    }
    private static let letters = Array(" !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~£—–’“”°·×→←↑↓é".utf16)
    private static let place = Dictionary(uniqueKeysWithValues: letters.enumerated().map { ($1, $0) })

    private let device: MTLDevice, face: Face, lining: Bool, lock = NSLock()
    /// Those that will be asked for.
    var sizes: [Float]
    private var cases: [Int: Case] = [:], measures: [String: SIMD2<Float>] = [:], settings: [String: [(letter: Int, at: Float, end: Float)]] = [:], out = SIMD2<Float>()
    private struct Line { let words: String, at: SIMD2<Float>, ink: SIMD4<Float>, size: Float, much: Float, hang: SIMD2<Float>, figures: Bool }
    private var lines: [Line] = []

    /// `sizes`: those that will be asked for. `lining`: with figures as tall as capitals, for a table of them, where the face has such.
    init(_ device: MTLDevice, _ era: Era, sizes: [Float] = [], lining: Bool = false) { (self.device, face, self.sizes, self.lining) = (device, Lettering.face(era), sizes, lining) }
    private func glyph(_ letter: UInt16, _ font: CTFont) -> CGGlyph? {
        var u = letter, g = CGGlyph()
        // A face that has no such letter leaves a gap rather than a box.
        guard CTFontGetGlyphsForCharacters(font, &u, &g, 1) else { return nil }
        guard lining, letter >= 48, letter <= 57 else { return g }
        let upper = [kCTFontFeatureSettingsAttribute: [[kCTFontFeatureTypeIdentifierKey: kNumberCaseType, kCTFontFeatureSelectorIdentifierKey: kUpperCaseNumbersSelector]]] as CFDictionary
        let tall = CTFontCreateCopyWithAttributes(font, 0, nil, CTFontDescriptorCreateWithAttributes(upper))
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, String(utf16CodeUnits: [letter], count: 1) as CFString, [kCTFontAttributeName: tall] as CFDictionary))
        if let run = (CTLineGetGlyphRuns(line) as? [CTRun])?.first { CTRunGetGlyphs(run, CFRange(location: 0, length: 1), &g) }
        return g
    }
    /// To be called before there is anything to read: the letters of a size take three pictures' time to cut, so it is done elsewhere.
    func ready(for look: Look) {
        guard look.out != out else { return }
        out = look.out
        let pixels = Set(sizes.map { Lettering.pixels($0, look) })
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in for p in pixels { _ = self?.cut(p) } }
    }
    /// Whether that is done; and has it done, if not.
    func isReady(for look: Look) -> Bool {
        ready(for: look)
        return lock.withLock { sizes.allSatisfy { cases[Lettering.pixels($0, look)] != nil } }
    }
    private static func pixels(_ size: Float, _ look: Look) -> Int { max(Int((size * look.out.x / 1728).rounded()), 6) }

    /// These words, here on the field, in this ink, so high in points of a 1728-point screen, and this much of them: from 0 to 1 they are written letter by letter, and from 1 to 2
    /// they go dark again, all at once. `light`: how many times the ink's own. `hang`: which part of them is at `at`: 0 the middle, -1 the left or the upper end, 1 the other.
    /// A "\n" begins a new line. `figures`: a number, whose digits are all as wide as each other, so that nothing moves when it changes.
    func write(_ words: String, at: SIMD2<Float>, ink: SIMD4<Float>, size: Float = 11, much: Float = 1, light: Float = 2.2, hang: SIMD2<Float> = .zero, figures: Bool = false) {
        guard much > 0, much < 2, light > 0, !words.isEmpty else { return }
        lines.append(Line(words: words, at: at, ink: SIMD4(ink.x, ink.y, ink.z, light), size: size, much: much, hang: hang, figures: figures))
    }
    /// How wide and how high words come out, in points of a 1728-point screen, which are units of a field that fills it.
    func room(_ words: String, size: Float = 11) -> SIMD2<Float> {
        if let m = measures[words] { return m * size }
        let font = CTFontCreateWithName(face.name as CFString, CGFloat(100 * face.scale), nil), rows = words.split(separator: "\n", omittingEmptySubsequences: false)
        let m = SIMD2(rows.map { (set(String($0), font, 100).last?.end ?? 0) / 100 }.max() ?? 0, Float(rows.count) * Lettering.leading)
        if measures.count > 400 { measures = [:] }
        measures[words] = m
        return m * size
    }
    /// From one line to the next, of the size.
    private static let leading: Float = 1.4

    /// How wide a number comes out, likewise.
    func room(figures: String, size: Float) -> Float { (line(figures: figures, 100).last?.end ?? 0) * size / 100 }
    private func line(figures: String, _ size: Float) -> [(letter: Int, at: Float, end: Float)] {
        let all = digits.max() ?? 0
        var x: Float = 0
        return figures.utf16.map { u in
            // What sets off the thousands takes no more room than it needs.
            let digit = u >= 48 && u <= 57, own = (digit ? digits[Int(u) - 48] : u == 44 || u == 46 ? all * 0.42 : sign(u)) * size, room = digit ? all * 1.06 * size : own
            defer { x += room }
            return (Lettering.place[u] ?? 0, x + (room - own) / 2, x + room)
        }
    }
    /// How wide the sign of a money or the letter behind a number is, of the size.
    private var signs: [UInt16: Float] = [:]
    private func sign(_ u: UInt16) -> Float {
        if let w = signs[u] { return w }
        let w = room(String(utf16CodeUnits: [u], count: 1), size: 100).x / 100
        signs[u] = w
        return w
    }
    /// How wide each digit is, of the size.
    private lazy var digits: [Float] = {
        let font = CTFontCreateWithName(face.name as CFString, CGFloat(100 * face.scale), nil)
        return (UInt16(48)..<58).map { u in var g = glyph(u, font) ?? 0, a = CGSize.zero; CTFontGetAdvancesForGlyphs(font, .horizontal, &g, &a, 1); return Float(a.width) / 100 }
    }()

    /// Where each letter begins and the next one would, and which it is.
    private func set(_ words: String, _ font: CTFont, _ size: Float) -> [(letter: Int, at: Float, end: Float)] {
        let known = "\(size) \(words)"
        if let k = settings[known] { return k }
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, words as CFString, [kCTFontAttributeName: font] as CFDictionary))
        let text = Array(words.utf16), begins = (0...text.count).map { Float(CTLineGetOffsetForStringIndex(line, $0, nil)) + Float($0) * face.apart * size }
        let out = text.indices.map { (letter: Lettering.place[text[$0]] ?? 0, at: begins[$0], end: begins[$0 + 1] - ($0 == text.count - 1 ? face.apart * size : 0)) }
        if settings.count > 400 { settings = [:] }
        settings[known] = out
        return out
    }

    /// `pixels`: the size it was asked for in, on this display.
    private func cut(_ pixels: Int) -> Case {
        if let c = lock.withLock({ cases[pixels] }) { return c }
        let high = CGFloat(Float(pixels) * face.scale), font = CTFontCreateWithName(face.name as CFString, high, nil)
        // Dark all round each letter, as on a chart, so that it can be read on whatever it lies on.
        let dark = max(Int((Float(pixels) * 0.17).rounded()), 2)
        let side = Int(high * 1.9) + 2 * dark + 2, row = 12, first = Int(high * 0.35) + dark, base = Int(high * 0.62) + dark
        let wide = side * row, tall = side * ((Lettering.letters.count + row - 1) / row)
        func paint(_ dark: Bool, _ width: Int) -> [UInt8] {
            var px = [UInt8](repeating: 0, count: wide * tall)
            px.withUnsafeMutableBytes { b in
                let c = CGContext(data: b.baseAddress, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: wide, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
                c.setFillColor(gray: 1, alpha: 1)
                c.setStrokeColor(gray: 1, alpha: 1)
                c.setAllowsFontSmoothing(false)
                c.setLineJoin(.round)
                c.setLineWidth(CGFloat(2 * width))
                c.setTextDrawingMode(dark ? .fillStroke : .fill)
                for (i, letter) in Lettering.letters.enumerated() {
                    guard var g = glyph(letter, font) else { continue }
                    var p = CGPoint(x: i % row * side + first, y: tall - (i / row + 1) * side + base)
                    CTFontDrawGlyphs(font, &g, &p, 1, c)
                }
            }
            return px
        }
        let ink = paint(false, 0), shade = paint(true, dark)
        var both = [UInt8](repeating: 0, count: 2 * ink.count)
        for i in ink.indices { (both[2 * i], both[2 * i + 1]) = (ink[i], shade[i]) }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg8Unorm, width: wide, height: tall, mipmapped: false)
        let sheet = device.makeTexture(descriptor: d)!
        sheet.replace(region: MTLRegionMake2D(0, 0, wide, tall), mipmapLevel: 0, withBytes: both, bytesPerRow: 2 * wide)
        let c = Case(font: font, sheet: sheet, side: side, row: row, foot: SIMD2(Float(first), Float(side - base)))
        lock.withLock { cases[pixels] = c }
        return c
    }

    /// Draws all that was written since it last did. `together`: none of it lies on any other, so that what is of one size goes in one piece.
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, into format: MTLPixelFormat = Board.light, together: Bool = false) {
        ready(for: look)
        defer { lines.removeAll(keepingCapacity: true) }
        guard !lines.isEmpty else { return }
        var look = look
        e.setRenderPipelineState(gpu.shape("letterVertex", "letterFragment", format))
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
        var out: [Letter] = []
        for (i, l) in lines.enumerated() {
            let pixels = Lettering.pixels(l.size, look), c = cut(pixels), size = Float(pixels), rows = l.words.split(separator: "\n", omittingEmptySubsequences: false).map { l.figures ? line(figures: String($0), size) : set(String($0), c.font, size) }
            let count = Float(rows.reduce(0) { $0 + $1.count }), box = SIMD2(rows.map { $0.last?.end ?? 0 }.max() ?? 0, Float(rows.count) * Lettering.leading * size)
            let corner = -box * (l.hang + 1) / 2
            var n: Float = 0
            for (k, row) in rows.enumerated() {
                // A shorter line hangs as the whole does.
                let aside = (box.x - (row.last?.end ?? 0)) * (l.hang.x + 1) / 2
                // The middle of a capital is the middle of its line.
                let base = corner.y + (Float(k) + 0.5) * Lettering.leading * size + 0.36 * size
                for x in row {
                    // The pen is a few letters wide.
                    let come = simd_clamp((l.much * (count + 4) - n) / 4, 0, 1), gone = simd_clamp(l.much - 1, 0, 1)
                    n += 1
                    guard x.letter > 0, come > 0, gone < 1 else { continue }
                    let from = SIMD2(Float(x.letter % c.row * c.side), Float(x.letter / c.row * c.side))
                    out.append(Letter(at: l.at, off: SIMD2(corner.x + aside + x.at, base) - c.foot, size: SIMD2(repeating: Float(c.side)), from: from, ink: SIMD4(l.ink.x, l.ink.y, l.ink.z, l.ink.w * (1 + 0.8 * (1 - come)) * come * (1 - gone))))
                }
            }
            if together, i + 1 < lines.count, lines[i + 1].size == l.size { continue }
            defer { out.removeAll(keepingCapacity: true) }
            guard !out.isEmpty, let b = out.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { continue }
            var each = UInt32(out.count)
            e.setVertexBuffer(b, offset: 0, index: 0)
            e.setVertexBytes(&each, length: 4, index: 2)
            e.setFragmentTexture(c.sheet, index: 0)
            // The dark of all of them first, or each would lie on the letter before it.
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 2 * out.count)
        }
    }
}

/// Every age's lettering on black and over a pale and a busy ground, for the workbench to look at.
package func specimen(_ gpu: GPU, _ queue: MTLCommandQueue, into out: MTLTexture, optic: Optic, headroom: Float) {
    let size = SIMD2<Float>(out.size), look = Look(center: SIMD2(864, 864 * size.y / size.x), span: SIMD2(1728, 1728 * size.y / size.x), out: size, line: max(1.25 * size.x / 1728, 1), part: 1, time: 1, dawn: 1, dusk: 0,
                                                   headroom: headroom, encoded: out.pixelFormat == .rgba16Float ? 0 : 1, n: 1, rate: 8, optic: optic.number, sun: 1, metre: 2.5)
    let d = MTLTextureDescriptor.kernel(Board.light, width: out.width, height: out.height), b = MTLTextureDescriptor.kernel(.rg16Float, width: 4, height: 4)
    d.usage.insert(.renderTarget)
    b.usage.insert(.renderTarget)
    let picture = gpu.device.makeTexture(descriptor: d)!, still = gpu.device.makeTexture(descriptor: b)!, cb = queue.makeCommandBuffer()!, houses = League().houses
    for t in [still, picture] {
        let pass = MTLRenderPassDescriptor(), grey = optic == .strategic || t === still ? 0 : 0.3
        pass.colorAttachments[0].texture = t
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(grey, grey, grey, 1)
        let e = cb.makeRenderCommandEncoder(descriptor: pass)!
        if t === picture { for (k, era) in Era.allCases.enumerated() {
            let letters = Lettering(gpu.device, era), y = 40 + 130 * Float(k)
            for (n, s) in [Float(9), 10, 11, 13].enumerated() { letters.write("HOOK ROUND THEIR LEFT. HOLD THE FORD TO THE LAST MAN.", at: SIMD2(30, y + 24 * Float(n)), ink: houses[(k + n) % 8].ink, size: s, hang: SIMD2(-1, 0)) }
            for n in 0..<8 { letters.write("THE BRIDGE IS OURS", at: SIMD2(760 + 220 * Float(n % 4), y + 24 * Float(n / 4)), ink: houses[n].ink, much: 0.25 * Float(n + 1), hang: SIMD2(-1, 0)) }
            letters.write("They come by the ford at dawn,\nfour thousand horse and 12 guns", at: SIMD2(900, y + 70), ink: houses[k].ink, size: 12)
            letters.draw(e, gpu, look)
        } }
        e.endEncoding()
    }
    let last = cb.makeComputeCommandEncoder()!
    last.setComputePipelineState(gpu.pipeline("present")!)
    last.setTextures([picture, out, still], range: 0..<3)
    withUnsafeBytes(of: look) { last.setBytes($0.baseAddress!, length: $0.count, index: 0) }
    last.dispatchThreads(MTLSize(width: out.width, height: out.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    last.endEncoding()
    cb.commit()
    cb.waitUntilCompleted()
}
