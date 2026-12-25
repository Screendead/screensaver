import Metal
import simd
import StrataCore

/// What a front or a city is made of, as it is seen (Shaders/Battle/Fronts.metal): what lies flat goes under the trees, the houses with their shadows over them.
final class Fronts: Layer {
    struct Span { var a: SIMD2<Float>, b: SIMD2<Float>, width: Float, from: Float = 0, stands: Float = 1, since: Float = -9, kind: UInt32, side: UInt32 = 4 | 4 << 8 }
    struct House { var at: SIMD2<Float>, way: SIMD2<Float>, half: SIMD2<Float>, height: Float, tone: Float, stands: Float, since: Float = -9, roof: UInt32, side: UInt32 = 4 | 4 << 8, light: Float = 0, spare: Float = 0 }
    struct Spot { var at: SIMD2<Float>, kind: UInt32, tone: Float }
    struct Coat { var units: Float, points: Float, layer: UInt32, spare: UInt32 = 0 }

    let depth = Depth.ground
    private let field: Field, setting: Setting, gpu: GPU, city: Bool, wet: MTLTexture
    private let plots: MTLBuffer?, lines: MTLBuffer?, holes: MTLBuffer?, cars: MTLBuffer?, wrecks: MTLBuffer?, trees: MTLBuffer?, snags: MTLBuffer?, churn: MTLTexture?, plotCount: Int, lineCount: Int, runs: [Pieces.Run]
    /// Which of the works are dug, which are wire and which are houses.
    private let dug: [Int], wire: [Int], houses: [Int]
    /// The three lines of each side, piece by piece, as the map has them: how bright each is, and whose; and the ways between them.
    private var rooms: [Span] = [], shades: [(Int, Float)] = [], decided = 0, fronts: [Span] = [], painted: Float = -1, drawn: MTLBuffer?, ways: (MTLBuffer?, Int) = (nil, 0)
    private var spans: [Span], strung: [Span], roofs: [House], made: (dug: MTLBuffer?, wire: MTLBuffer?, roofs: MTLBuffer?)

    init?(_ lab: Lab, _ field: Field, wet: MTLTexture) {
        guard let setting = field.setting else { return nil }
        (self.field, self.setting, gpu, self.wet, city) = (field, setting, lab.gpu, wet, field.engagement.action == .streets)
        func filled<T>(_ v: [T]) -> MTLBuffer? { v.isEmpty ? nil : v.withUnsafeBytes { lab.gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) } }
        var corners: [Spot] = []
        for (n, p) in setting.plots.enumerated() {
            func lay(_ c: [SIMD2<Float>], _ kind: UInt32) {
                let tone = Float((n * 37) % 64) / 64
                for i in 1..<max(c.count - 1, 1) { corners += [c[0], c[i], c[i + 1]].map { Spot(at: $0, kind: kind, tone: tone) } }
            }
            switch p.kind {
            case .yard:
                lay(p.corners, 0)
                lay(Setting.inside(p.corners, 7), 4)
            case .park: lay(p.corners, 0); lay(Setting.inside(p.corners, 5), 1)
            case .square: lay(p.corners, 2)
            case .rails: lay(p.corners, 3)
            }
        }
        (plots, plotCount) = (filled(corners), corners.count)
        let some = setting.lines.map { Span(a: $0.a, b: $0.b, width: $0.width, from: $0.from, kind: $0.kind.rawValue) }.sorted { $0.kind < $1.kind }
        (lines, lineCount) = (filled(some), some.count)
        holes = filled(setting.craters.flatMap { [$0.x, $0.y, $0.z] })
        let parked = setting.cars.enumerated().map { i, c in var c = c; (c.side, c.flags) = (9, UInt32(i * 37 % 255 + 1)); return c }.sorted { $0.craft < $1.craft }
        cars = filled(parked)
        // For the camera, days of fighting have been over them: the nearer the houses that are fought for, the more of them are burnt out, and a bus stands as it was left.
        wrecks = filled(parked.enumerated().map { i, c in
            var c = c, dice = StrataCore.Dice(field.seed, UInt32(7100 + i))
            let u = dice.uniform(), w = dice.uniform(), near = exp(-(setting.keeps.map { simd_distance($0.at, c.at) }.min() ?? 900) / 170), bus = c.craft == Craft.bus.rawValue
            if u < (bus ? 0.5 : 0.12) + 0.6 * near { c.harm = 0.62 + 0.38 * w; if bus { let a = (w - 0.5) * 0.7; c.head = SIMD2(c.head.x * cos(a) - c.head.y * sin(a), c.head.x * sin(a) + c.head.y * cos(a)) } }
            return c
        })
        trees = filled(field.trees)
        snags = filled(setting.snags)
        if setting.churn.isEmpty { churn = nil } else {
            let g = field.grid / 4, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: g.x, height: g.y, mipmapped: false), t = lab.gpu.device.makeTexture(descriptor: d)!
            setting.churn.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, g.x, g.y), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: g.x * 4) }
            churn = t
        }
        var runs: [Pieces.Run] = []
        for (i, c) in parked.enumerated() { if runs.last?.craft.rawValue == c.craft { runs[runs.count - 1].count += 1 } else { runs.append(Pieces.Run(Craft(rawValue: c.craft)!, i, 1)) } }
        self.runs = runs
        dug = field.works.indices.filter { [.trench, .pit].contains(field.works[$0].kind) }
        wire = field.works.indices.filter { field.works[$0].kind == .wire }
        houses = Array(setting.first..<(setting.first + setting.buildings.count))
        (spans, strung, roofs) = ([], [], [])
        func span(_ w: Work) -> Span { Span(a: w.a, b: w.b, width: w.width, from: w.a.x + w.a.y, stands: w.stands, kind: w.kind == .trench ? 6 : w.kind == .pit ? 7 : 8, side: Fronts.sides(w.side, w.side)) }
        spans = dug.map { span(field.works[$0]) }
        strung = wire.map { span(field.works[$0]) }
        roofs = houses.map { i in let b = setting.buildings[i - setting.first], w = field.works[i]; return House(at: b.at, way: b.way, half: b.half, height: b.height, tone: b.tone, stands: w.stands, roof: b.roof.rawValue, side: Fronts.sides(w.side, w.side)) }
        made = (filled(spans), filled(strung), filled(roofs))
        for (s, all) in setting.trace.enumerated() { for line in all { for i in stride(from: 0, to: line.count - 2, by: 2) { fronts.append(Span(a: line[i], b: line[i + 2], width: 0, stands: 0, kind: 9, side: Fronts.sides(s, s))) } } }
        let short = setting.trace.isEmpty ? [] : dug.filter { field.works[$0].kind == .trench && field.works[$0].width < 4.5 }.map { span(field.works[$0]) }
        ways = (filled(short), short.count)
    }
    /// The building that is fought for is lit, and a street for a moment when it changes hands; of all else there is only the outline.
    private func glow(_ c: Command, _ now: Float, _ gone: Float, _ part: Float) {
        for h in roofs.indices {
            let aim = roofs[h].stands < 0.1 ? 0 : now - roofs[h].since < 1.5 && now > 2 ? 0.6 : c.lit(h)
            roofs[h].light += (aim - roofs[h].light) * min((aim > roofs[h].light ? 4 : 1.2) * gone, 1)
        }
        made.roofs = roofs.withUnsafeBytes { gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }
        // Its rooms, and what there is to be known about it, each only while it matters: what it looks down on, first and last; the ring round it, as far as it is closed; the hole in its wall.
        rooms = []
        guard var o = c.objective else { drawn = nil; return }
        let late = (part - 1) / (Float(Battle.rate) * Campaign.second)
        (o.seconds, o.over) = (o.seconds + late, o.over.map { $0 + late })
        let w = o.way, n = o.front, him = UInt32(o.side), had = UInt32(1 - o.side)
        func ink(_ s: UInt32) -> UInt32 { s | s << 8 }
        func fades(_ from: Float, _ to: Float, _ x: Float) -> Float { simd_smoothstep(from, from + 0.5, x) * (1 - simd_smoothstep(to - 0.6, to, x)) }
        func line(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ light: Float, _ s: UInt32, dashed: Bool = false, wide: Float = 0) { if light > 0.02 { rooms.append(Span(a: a, b: b, width: wide, from: 0, stands: light, kind: dashed ? 12 : 11, side: ink(s))) } }
        let rest = o.over.map { 1 - simd_smoothstep(2.5, 4, $0) } ?? 1
        if o.seconds > -2.5 || o.over != nil {
            for r in o.rooms {
                let k = r.side == 0 ? 0 : 1
                if shades.count != o.rooms.count { shades = Array(repeating: (k, -9), count: o.rooms.count) }
                let at = rooms.count
                if shades[at].0 != k { shades[at] = (k, now) }
                let fresh = max(1 - (now - shades[at].1) / 1.2, 0)
                rooms.append(Span(a: r.at - w * (o.room.x - 0.4), b: r.at + w * (o.room.x - 0.4), width: 2 * (o.room.y - 0.4), from: (0.22 + 0.9 * fresh) * rest, stands: 1, kind: 10, side: ink(UInt32(r.side))))
            }
        }
        // What the small drone has seen: somebody in there.
        for r in o.seen { let p = o.rooms[r].at, x = w * (o.room.x - 2.4), y = n * (o.room.y - 2.4); for (a, b) in [(p - x - y, p + x - y), (p + x - y, p + x + y), (p + x + y, p - x + y), (p - x + y, p - x - y)] { line(a, b, 1.6, had) } }
        if let q = c.above(after: part / Float(Battle.rate)), q.lift < 20, let r = o.rooms.min(by: { simd_distance($0.at, q.at) < simd_distance($1.at, q.at) }) { for e: Float in [-1, 1] { line(q.at, r.at + w * e * o.room.x * 0.8, 0.8, him) } }
        if o.ropes { for e: Float in [-1, 1] { for f: Float in [-1, 1] { line(o.at + w * e * 5 + n * f * 3, o.at + w * e * 10 + n * f * 7, 1.6, him) } } }
        // The ring: before it, at either end, behind it to the right and to the left.
        if o.over == nil || o.over! < 1 {
            let spans: [(Float, Float)] = [(42, 138), (-28, 38), (142, 208), (272, 328), (212, 268)], hold = o.over.map { 1 - $0 } ?? 1
            for (k, (a, b)) in spans.enumerated() where o.closed[k] {
                for t in 0..<8 { func p(_ t: Int) -> SIMD2<Float> { let x = (a + (b - a) * Float(t) / 8) / 180 * .pi; return o.at + w * cos(x) * (o.half.x + 26) + n * sin(x) * (o.half.y + 24) }; line(p(t), p(t + 1), 0.9 * hold, him, dashed: true) }
            }
        }
        if let b = o.breach, o.over == nil { let along = abs(simd_dot(b - o.at, w)) > o.half.x - 1 ? n : w; line(b - along * 4, b + along * 4, 4, him, wide: 1.5) }
        drawn = rooms.withUnsafeBytes { gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }
    }
    /// Follows the war: the trench an attack starts from and the one it is after stand out, the other foremost ones less, what lies behind them hardly.
    private func trace(_ c: Campaign, _ now: Float, _ gone: Float) {
        let a = c.attack.flatMap { $0.over == nil ? $0 : nil }, each = fronts.count / 6
        guard each > 0 else { return }
        // How it ended is told by the trench: all of it lights up for a moment in the colour of whoever has it now.
        let told = c.attack?.over != nil && decided != c.count ? c.attack!.plan : nil
        if told != nil { decided = c.count }
        for i in fronts.indices {
            let s = i / each / 3, k = i / each % 3, part = Campaign.part((Float(i % each) + 0.5) / Float(each) * Float(field.size.y), field), sector = part * Campaign.sectors / Campaign.parts, owner = c.held[s][k][part]
            // While it is fought for it is the front, whoever is in it.
            let foremost = a?.plan.sector == sector && a?.plan.how != .counter ? k == 0 : owner != s || !(0..<Campaign.sectors).contains { $0 == sector && c.has(owner, $0) } && (k == 0 || c.held[s][k - 1][part] != s)
            let light: Float = !foremost ? 0.10 : a?.plan.sector == sector ? 2.4 : 0.6
            fronts[i].stands += (light - fronts[i].stands) * min((fronts[i].stands > light ? 0.9 : 4) * gone, 1)
            if let t = told, t.sector == sector, k == 0, s == (t.how == .counter ? t.side : 1 - t.side) { fronts[i].stands = 6 }
            fronts[i].width = 0
            if fronts[i].side & 255 != UInt32(owner) { (fronts[i].side, fronts[i].since) = (UInt32(owner) | (fronts[i].side & 255) << 8, now); fronts[i].stands = 4 }
        }
        drawn = fronts.withUnsafeBytes { gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }
    }
    private static func sides(_ now: Int, _ was: Int) -> UInt32 { UInt32(now < 0 ? 4 : now) | UInt32(was < 0 ? 4 : was) << 8 }

    /// Takes over what has changed of the works.
    func tick(_ p: Pass, _ battle: Battle) {
        let works = battle.command.works, now = battle.seconds
        func follow<T>(_ list: [Int], _ to: inout [T], _ buffer: inout MTLBuffer?, _ stands: WritableKeyPath<T, Float>, _ side: WritableKeyPath<T, UInt32>, _ since: WritableKeyPath<T, Float>) {
            var changed = false
            for (k, i) in list.enumerated() where i < works.count {
                let w = works[i], s = UInt32(w.side < 0 ? 4 : w.side)
                if to[k][keyPath: stands] != w.stands { to[k][keyPath: stands] = w.stands; changed = true }
                if to[k][keyPath: side] & 255 != s { (to[k][keyPath: side], to[k][keyPath: since]) = (s | (to[k][keyPath: side] & 255) << 8, now); changed = true }
            }
            // A new buffer: frames on their way still read the old one.
            if changed { buffer = to.withUnsafeBytes { gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) } }
        }
        follow(dug, &spans, &made.dug, \.stands, \.side, \.since)
        follow(wire, &strung, &made.wire, \.stands, \.side, \.since)
        follow(houses, &roofs, &made.roofs, \.stands, \.side, \.since)
    }

    /// Something in every place, for shaders that look a side up.
    private func paints(_ inks: [SIMD4<Float>]) -> [SIMD4<Float>] { inks + Array(repeating: SIMD4(0.1, 0.1, 0.12, 1), count: max(4 - inks.count, 0)) }
    private func bind(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ b: MTLBuffer?, _ look: Look, _ inks: [SIMD4<Float>], _ laying: GPU.Laying = .over, into: MTLPixelFormat = Board.light) {
        var look = look
        e.setRenderPipelineState(gpu.through(look).shape(vertex, fragment, into, laying))
        e.setVertexBuffer(b, offset: 0, index: 0)
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
        inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
    }
    private func strips(_ e: MTLRenderCommandEncoder, _ n: Int) { if n > 0 { e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: n) } }

    /// All that lies flat.
    func floor(_ e: MTLRenderCommandEncoder, _ look: Look, _ inks: [SIMD4<Float>]) {
        let inks = paints(inks)
        if city {
            var size = SIMD2<Float>(field.size)
            bind(e, "wholeVertex", "cityFragment", nil, look, inks)
            e.setFragmentBytes(&size, length: 8, index: 1)
            e.setFragmentTexture(wet, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        if plotCount > 0, look.optic != 0 { bind(e, "plotVertex", "plotFragment", plots, look, inks); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: plotCount) }
        if let churn, look.optic != 0 {
            var size = SIMD2<Float>(field.size)
            bind(e, "wholeVertex", "wasteFragment", nil, look, inks)
            e.setFragmentBytes(&size, length: 8, index: 1)
            e.setFragmentTexture(churn, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        // On the map of a front there is one thing to look at, and it is not the ground.
        let bare = look.optic == 0 && !city
        if !bare {
            var paved: UInt32 = city ? 1 : 0
            bind(e, "holeVertex", "holeFragment", holes, look, inks)
            e.setFragmentBytes(&paved, length: 4, index: 1)
            strips(e, setting.craters.count)
        }
        func coat(_ vertex: String, _ fragment: String, _ b: MTLBuffer?, _ n: Int, _ c: Coat, from: Int = 0) {
            var c = c
            bind(e, vertex, fragment, b, look, inks)
            e.setVertexBufferOffset(from, index: 0)
            e.setVertexBytes(&c, length: 16, index: 3)
            e.setFragmentBytes(&c, length: 16, index: 1)
            strips(e, n)
        }
        // Of a city's streets the map shows only the kerbs, the railway and the trams.
        if look.optic != 0 || !city { coat("spanVertex", "spanFragment", lines, lineCount, Coat(units: 0, points: 0, layer: 0)) } else {
            let from = setting.lines.filter { $0.kind == .street }.count
            coat("spanVertex", "spanFragment", lines, lineCount - from, Coat(units: 0, points: 0, layer: 0), from: from * MemoryLayout<Span>.stride)
        }
        if bare { return coat("spanVertex", "digFragment", ways.0, ways.1, Coat(units: -1.4, points: 0, layer: 3)) }
        if city, look.optic == Optic.satellite.number { coat("cityRubbleVertex", "cityRubbleFragment", made.roofs, roofs.count, Coat(units: 0, points: 0, layer: 0)) }
        coat("spanVertex", "wireFragment", made.wire, strung.count, Coat(units: 0, points: 0, layer: 0))
        coat("spanVertex", "digFragment", made.dug, spans.count, look.optic == 0 ? Coat(units: 0, points: 0.55, layer: 1) : Coat(units: 5, points: 0, layer: 0))
        coat("spanVertex", "digFragment", made.dug, spans.count, Coat(units: 0, points: 0, layer: 2))
    }
    /// The houses, or their shadows, and in a photograph a city's trees.
    /// `low`, `high`: what men stand beside, and what they stand under.
    func rise(_ e: MTLRenderCommandEncoder, _ look: Look, _ inks: [SIMD4<Float>], shadow: Bool = false, low: Bool = true, high: Bool = true) {
        let inks = paints(inks)
        var shades: UInt32 = shadow ? 1 : 0
        func draw(_ vertex: String, _ fragment: String, _ b: MTLBuffer?, _ n: Int) {
            bind(e, vertex, fragment, b, look, inks, shadow ? .most : .over, into: shadow ? .r8Unorm : Board.light)
            e.setVertexBytes(&shades, length: 4, index: 3)
            strips(e, n)
        }
        if low, let cars, look.optic != 0 || city { if shadow { Pieces.shade(e, gpu, wrecks ?? cars, runs, look) } else {
            // On the map a car is there to say that this is a street, and no more.
            let dim = look.optic == 0 ? inks + Array(repeating: SIMD4<Float>(0.055, 0.060, 0.076, 1), count: max(10 - inks.count, 0)) : inks
            Pieces.draw(e, gpu.through(look), look.optic == Optic.satellite.number ? wrecks ?? cars : cars, runs, look, dim, shadows: false)
        } }
        if high, city, look.optic != 0 { draw("cityCrownVertex", shadow ? "cityCrownShade" : "cityCrownFragment", trees, field.trees.count) }
        guard high else { return }
        if let snags, look.optic != 0 { draw("snagVertex", shadow ? "snagShade" : "snagFragment", snags, setting.snags.count) }
        if look.optic == Optic.satellite.number, !shadow, roofs.count > 0 {
            bind(e, "houseFlankVertex", "houseFlankFragment", made.roofs, look, inks)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 24, instanceCount: roofs.count)
        }
        if look.optic != 0 || city { draw("houseVertex", shadow ? "houseShade" : "houseFragment", made.roofs, roofs.count) }
    }
    func cover(_ e: MTLRenderCommandEncoder, _ look: Look, _ battle: Battle) { if city { rise(e, look, battle.command.houses.map(\.ink), low: false) } }
    func shade(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) { rise(e, look, battle.command.houses.map(\.ink), shadow: true) }
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) {
        let inks = battle.command.houses.map(\.ink)
        // What comes up and fades does so from picture to picture, not from tick to tick.
        if look.optic == 0, let c = battle.command.campaign, look.time != painted {
            let gone = min(max(look.time - painted, 0), 0.25)
            painted = look.time
            if city { glow(battle.command, look.time, gone, look.part) } else { trace(c, look.time, gone) }
        }
        // On the map the ground lays the floor, under its trees; in a photograph there is only this.
        if look.optic != 0 { floor(e, look, inks) }
        // A camera over a city sees roofs and crowns, and nobody under them: those it lays once the men are drawn (cover).
        rise(e, look, inks, high: !(city && look.optic == Optic.satellite.number))
        guard look.optic == 0, let drawn else { return }
        var coat = Coat(units: 0, points: city ? 0.55 : 0.8, layer: 0)
        bind(e, "spanVertex", city ? "roomFragment" : "trenchFragment", drawn, look, paints(inks))
        e.setVertexBytes(&coat, length: 16, index: 3)
        strips(e, city ? rooms.count : fronts.count)
    }

    /// For each cell of the ground the way to the nearest trench, or to the inside of the nearest wall of a house; nothing where none is near, and a single cell for a field without any.
    static func lodgings(_ lab: Lab, _ field: Field) -> MTLTexture {
        guard field.setting != nil else { let t = lab.texture(.rg16Float, SIMD2(1, 1), drawn: true); return t }
        let g = field.grid, n = g.x * g.y, t = lab.texture(.rg16Float, g), b = lab.buffer(n * 4, shared: true), to = b.contents().bindMemory(to: SIMD2<Float16>.self, capacity: n)
        var near = [Float](repeating: .infinity, count: n)
        for i in 0..<n { to[i] = .zero }
        for w in field.works where [.trench, .pit, .house].contains(w.kind) {
            let house = w.kind == .house, reach: Float = house ? w.width / 2 + 13 : 26, low = simd_max((simd_min(w.a, w.b) - reach) / 2, .zero), high = simd_min((simd_max(w.a, w.b) + reach) / 2, SIMD2<Float>(g &- 1))
            guard low.x <= high.x, low.y <= high.y else { continue }
            let long = max(simd_distance(w.a, w.b), 0.01), way = (w.b - w.a) / long, side = SIMD2(-way.y, way.x)
            for y in Int(low.y)...Int(high.y) { for x in Int(low.x)...Int(high.x) {
                let p = (SIMD2(Float(x), Float(y)) + 0.5) * 2, q = SIMD2(simd_dot(p - w.a, way), simd_dot(p - w.a, side)), i = y * g.x + x
                var o: SIMD2<Float>
                if house {
                    // To the window: a step inside the nearest of the four walls.
                    let c = SIMD2(q.x - long / 2, q.y), h = SIMD2(long, w.width) / 2 - 2.6, k = simd_clamp(c, -h, h), e = h - abs(k)
                    o = (e.x < e.y ? SIMD2(k.x < 0 ? -h.x : h.x, k.y) : SIMD2(k.x, k.y < 0 ? -h.y : h.y)) - c
                } else { o = SIMD2(min(max(q.x, 0), long), 0) - q }
                let far = simd_length(o)
                if far < near[i], far < (house ? 17 : 26) { near[i] = far; to[i] = SIMD2<Float16>(way * o.x + side * o.y) }
            } }
        }
        let cb = lab.queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!
        e.copy(from: b, sourceOffset: 0, sourceBytesPerRow: g.x * 4, sourceBytesPerImage: n * 4, sourceSize: MTLSize(width: g.x, height: g.y, depth: 1), to: t, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        e.endEncoding()
        cb.commit()
        return t
    }
}

/// What hangs over the trenches, gas, and by night star shells; and smoke in a street.
final class Flares: Layer {
    struct Flare { var at: SIMD2<Float>, from: SIMD2<Float>, lit: Float, r: Float, side: UInt32, spare: UInt32 = 0 }
    struct Gas { var at: SIMD2<Float>, wide: Float, thick: Float }
    /// The gas there is, for the men and for the eye.
    static func gas(_ c: Command) -> [Gas] { c.clouds.filter { !$0.smoke }.map { Gas(at: $0.at, wide: $0.wide, thick: $0.thick(at: c.time)) } }
    /// Smoke, for the eye alone: as thick below nothing as it is.
    static func smoke(_ c: Command) -> [Gas] { c.clouds.filter(\.smoke).map { Gas(at: $0.at, wide: $0.wide, thick: -$0.thick(at: c.time)) } }
    let depth = Depth.air
    /// Seconds of battle that one burns, and that pass from one to the next.
    private static let burns: Float = 3.4, every: Float = 0.8
    private let trace: [[[SIMD2<Float>]]], seed: UInt32, wind: SIMD2<Float>

    init?(_ field: Field) {
        guard let t = field.setting?.trace else { return nil }
        (trace, seed, wind) = (t, field.seed, field.wind)
    }
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) {
        let time = battle.command.time + look.part / Float(Battle.rate)
        var all: [Flare] = []
        for k in max(Int((time - Flares.burns) / Flares.every), 0)...max(Int(time / Flares.every), 0) where !trace.isEmpty && (battle.command.light ?? 1) < 0.1 {
            var d = StrataCore.Dice(seed, UInt32(9000 + k))
            let born = (Float(k) + d.uniform(0, 0.8)) * Flares.every, lit = (time - born) / Flares.burns, s = d.below(2)
            guard lit > 0, lit < 1, d.uniform() < 0.8 else { continue }
            let from = trace[s][0][d.below(trace[s][0].count)], to = trace[1 - s][0].min { simd_distance_squared($0, from) < simd_distance_squared($1, from) }!
            all.append(Flare(at: simd_mix(from, to, SIMD2(repeating: d.uniform(0.35, 0.7))) + wind * 26 * lit, from: from, lit: lit, r: d.uniform(80, 120), side: UInt32(s)))
        }
        var look = look
        let inks = battle.command.houses.map(\.ink)
        func lay<T>(_ list: [T], _ vertex: String, _ fragment: String, _ star: UInt32, _ laying: GPU.Laying = .over) {
            guard !list.isEmpty, let b = list.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
            var star = star
            e.setRenderPipelineState(gpu.shape(vertex, fragment, Board.light, laying))
            e.setVertexBuffer(b, offset: 0, index: 0)
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
            inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
            e.setVertexBytes(&star, length: 4, index: 3)
            e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: list.count)
        }
        var wind = battle.command.field.wind
        e.setFragmentBytes(&wind, length: 8, index: 1)
        lay(Flares.gas(battle.command).map { var g = $0; g.at += wind * Command.gale * look.part / Float(Battle.rate); return g }, "gasVertex", "gasFragment", 0)
        lay(Flares.smoke(battle.command), "gasVertex", "gasFragment", 0)
        if let q = battle.command.above(after: look.part / Float(Battle.rate)) { Pieces.draw(e, gpu.through(look), [q], look, inks) }
        // On the map they would be one more sign to ask about: only a camera sees them.
        if look.optic != Optic.strategic.number {
            lay(all, "flareVertex", "flareLight", 0, .veil)
            lay(all, "flareVertex", "flareStar", 1)
        }
    }
}

/// On the map a city is seen whole to begin with, and then from nearer (a camera keeps still): the block that is fought for and what lies round it. From one block to the next one's eye goes while it is quiet.
struct Glide {
    private let whole: SIMD2<Double>
    /// The middle and how near, before and after it last set out, and when that was.
    private var from: SIMD3<Double>, to: SIMD3<Double>, since: Float, count = 0
    private static let near = 0.26, takes: Float = 3
    init(field: SIMD2<Int>, now: Float) {
        whole = SIMD2<Double>(SIMD2<Float>(field))
        from = SIMD3(whole / 2, 1)
        (to, since) = (from, now)
    }
    func toward(_ p: SIMD2<Float>, _ n: Int, now: Float) -> Glide {
        guard n != count else { return self }
        var g = self
        (g.from, g.to, g.since, g.count) = (here(now), SIMD3(SIMD2<Double>(p), Glide.near), now, n)
        return g
    }
    private func here(_ now: Float) -> SIMD3<Double> { let x = Double(simd_smoothstep(0, Glide.takes, now - since)); return from + (to - from) * x }
    /// The middle and the width of the picture.
    func at(_ now: Float, _ shape: Double) -> (SIMD2<Double>, Double) {
        let h = here(now)
        return Glide.seen(SIMD2(h.x, h.y), h.z, shape, whole)
    }
    private static func seen(_ p: SIMD2<Double>, _ near: Double, _ shape: Double, _ whole: SIMD2<Double>) -> (SIMD2<Double>, Double) {
        let across = min(whole.x, whole.y * shape) * 0.985 * near, half = SIMD2(across, across / shape) / 2
        return (simd_clamp(p, half, simd_max(whole - half, half)), across)
    }
    /// The same once it has come to a place.
    static func view(_ p: SIMD2<Float>, _ shape: Double, _ whole: SIMD2<Double>) -> (SIMD2<Double>, Double) { seen(SIMD2<Double>(p), near, shape, whole) }
}
