import Metal
import simd
import StrataCore

/// One display's picture of a raid (Shaders/Battle/Raid.metal): the place, what the leader has drawn over it, the people, and what goes off among them.
final class RaidEasel: Easel {
    // As the shader has them: RaidView, RaidLine, RaidMan, RaidPoint, RaidTrace, and the battle's Burst.
    struct View { var size: SIMD2<Float>, survey: Float, power: Float, goal: UInt32, prize: SIMD2<Float> }
    struct Line { var a: SIMD2<Float>, b: SIMD2<Float>, found: Float = -1, born: Float = 0, kind: UInt32, ink: UInt32 = 0 }
    struct Man { var at: SIMD2<Float>, face: SIMD2<Float>, stride: Float, fired: Float, lit: Float, notice: Float, side: UInt32, element: UInt32, pose: UInt32, flags: UInt32 }
    struct Point { var at: SIMD2<Float>, uv: SIMD2<Float>, ink: SIMD4<Float> }
    struct Trace { var at: SIMD2<Float>, age: Float, size: Float, kind: UInt32, ink: UInt32, spare = SIMD2<Float>() }
    struct Burst { var at: SIMD2<Float>, size: Float, hurt: Float = 0, born: UInt32, side: UInt32 = 0, seed: UInt32, kind: UInt32 }
    private enum Kind { static let door: UInt32 = 11, route: UInt32 = 12, round: UInt32 = 13, chalk: UInt32 = 14, shot: UInt32 = 15 }
    private enum Ink { static let team: UInt32 = 8, garrison: UInt32 = 9, white: UInt32 = 10 }

    private unowned let raid: Raid
    private var picture: MTLTexture!
    private let feed = Feed()
    private let plan: MTLBuffer, planned: Int, still: MTLTexture, lettering: Lettering

    init(_ raid: Raid) {
        self.raid = raid
        lettering = Lettering(raid.lab.gpu.device, raid.engagement.era)
        let lines = raid.site.lines.map { Line(a: $0.a, b: $0.b, found: $0.found, kind: $0.kind) }
        (plan, planned) = (lines.withUnsafeBytes { raid.lab.gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)! }, lines.count)
        // Nothing bends a raid's picture.
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: 1, height: 1, mipmapped: false)
        still = raid.lab.gpu.device.makeTexture(descriptor: d)!
        still.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt32(0)], bytesPerRow: 4)
    }

    func draw(_ cb: MTLCommandBuffer, part: Float, into out: MTLTexture, headroom: Float, optic: Optic, dawn: Float, dusk: Float, fixed: (SIMD2<Double>, Double)?) {
        let m = raid.mission, site = raid.site, gpu = optic == .satellite ? raid.lab.gpu.camera : raid.lab.gpu, size = out.size, inks = raid.inks
        if picture?.size != size { picture = raid.lab.texture(Board.light, size, drawn: true) }
        var fixed = fixed
        if fixed == nil, optic == .satellite {
            // The buildings, and as much round them as whoever comes at them needs.
            let shape = Double(out.width) / Double(out.height), whole = min(Double(site.size.x), Double(site.size.y) * shape) * 0.985, boxes = site.rooms.map(\.box)
            let low = SIMD2<Double>(Double(boxes.map(\.x0).min()!), Double(boxes.map(\.y0).min()!)) - 11, high = SIMD2<Double>(Double(boxes.map(\.x1).max()!), Double(boxes.map(\.y1).max()!)) + 11
            let across = min(max(high.x - low.x, (high.y - low.y) * shape, whole * 0.6), whole), half = SIMD2(across, across / shape) / 2, all = SIMD2<Double>(site.size)
            fixed = (simd_clamp((low + high) / 2, simd_min(half, all / 2), simd_max(all - half, all / 2)), across)
        }
        let look = Look(raid, field: site.size, part: part, into: out, headroom: headroom, optic: optic, dawn: dawn, dusk: dusk, metre: 1, fixed: fixed)
        let now = Float(m.n - 1) + part, map = optic == .strategic, far = simd_length(site.size)
        var view = View(size: site.size, survey: min(now / Float(Mission.survey), 1.2), power: m.power ? 1 : 0, goal: UInt32(site.goal + 1), prize: m.prize)
        func found(_ p: SIMD2<Float>) -> Float { min(simd_distance(p, site.ways[0]) / far * 1.05, 1) }

        // What is drawn under the people: doors where they hang, rounds, ways in, marks; and what is hatched.
        var under: [Line] = [], over: [Line] = [], hatch: [Point] = []
        // What the leader drew goes from the picture in the second after the mark: `found` is then the tick at which it begins to.
        let quiet = m.phase < .assault, gone: Float = quiet ? -1 : Float(m.mark ?? 0), chart = optic != .satellite && (quiet || now < gone + 36)
        func ring(_ c: SIMD2<Float>, _ r: Float, kind: UInt32, ink: UInt32, born: Float, steps: Int = 16, into list: inout [Line]) {
            for k in 0..<steps { let a = Float(k) / Float(steps) * 2 * .pi, b = Float(k + 1) / Float(steps) * 2 * .pi; list.append(Line(a: c + SIMD2(cos(a), sin(a)) * r, b: c + SIMD2(cos(b), sin(b)) * r, found: gone, born: born, kind: kind, ink: ink)) }
        }
        func trail(_ way: [SIMD2<Float>], kind: UInt32, ink: UInt32, born: Float, closed: Bool = false) {
            for (a, b) in zip(way, way.dropFirst() + (closed ? [way[0]] : [])) { under.append(Line(a: a, b: b, found: gone, born: born, kind: kind, ink: ink)) }
        }
        for (i, d) in site.doors.enumerated() where m.doors[i] < 2 {
            let t = d.north ? SIMD2<Float>(1, 0) : SIMD2(0, 1), hinge = d.at - t * 0.5
            under.append(Line(a: hinge, b: hinge + (m.doors[i] == 0 ? t : d.through * 0.92), found: found(d.at), kind: Kind.door))
        }
        for p in m.people where p.side == 1 && p.known && p.able && chart {
            let born = Float(min(p.spotted, m.n)), post = p.unit >= 0 ? site.posts[p.unit] : nil
            if let post, post.round.count > 1 { trail(post.round, kind: Kind.round, ink: Ink.garrison, born: born, closed: post.round.count > 2) }
            // Found: four corners in chalk about him.
            let at = p.at - p.step * (1 - part)
            for c in [SIMD2<Float>(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)] {
                under.append(Line(a: at + c * 0.85, b: at + c * 0.85 - SIMD2(c.x * 0.35, 0), found: gone, born: born, kind: p.marked ? Kind.chalk : Kind.round, ink: p.marked ? 0 : Ink.white))
                under.append(Line(a: at + c * 0.85, b: at + c * 0.85 - SIMD2(0, c.y * 0.35), found: gone, born: born, kind: p.marked ? Kind.chalk : Kind.round, ink: p.marked ? 0 : Ink.white))
            }
        }
        // What it is all about: the room hatched, or a ring about the thing.
        if m.n > Mission.survey - 90, m.secured.map({ now < Float($0) + 30 }) ?? true {
            let born = Float(Mission.survey - 90), left = m.secured.map { max(1 - (now - Float($0)) / 30, 0) } ?? 1
            if site.goal >= 0, map {
                let b = site.rooms[site.goal].box, c = [SIMD2(Float(b.x0), Float(b.y0)), SIMD2(Float(b.x1), Float(b.y0)), SIMD2(Float(b.x1), Float(b.y1)), SIMD2(Float(b.x0), Float(b.y1))]
                let f = min((now - born) / 30, 1) * 0.6 * left, ink = SIMD4<Float>(0.5 * f, 0.55 * f, 0.7 * f, 0.7)
                for k in [0, 1, 2, 0, 2, 3] { hatch.append(Point(at: c[k], uv: SIMD2(c[k].x + c[k].y + 0.7, 0), ink: ink)) }
            } else if site.goal < 0, optic != .satellite { ring(m.prize, 4.5, kind: Kind.chalk, ink: Ink.white, born: born, into: &under) }
        }
        // The council: each way in is laid over the plan in its turn, and then only the one the leader has settled on.
        if !m.schemes.isEmpty, m.n > Mission.survey, chart {
            let first = Mission.survey + 20, each = (Mission.sets - 240 - first) / m.schemes.count, turn = (m.n - first) / max(each, 1)
            let shown = turn < m.schemes.count ? turn : m.chosen, born = Float(turn < m.schemes.count ? first + turn * each : first + m.schemes.count * each)
            for (k, way) in raid.routes[shown].enumerated() { trail(way, kind: Kind.route, ink: UInt32(k == raid.routes[shown].count - 1 && way.last == site.perches.first ? 7 : k), born: born + Float(k) * 6) }
            if turn >= m.schemes.count {
                for (k, entry) in m.schemes[m.chosen].entries.enumerated() { ring(entry.stack, 1.6, kind: Kind.chalk, ink: UInt32(k), born: born + 30, steps: 10, into: &under) }
                if m.kit.air, !site.afloat { ring(site.lz, 5, kind: Kind.chalk, ink: Ink.white, born: born + 40, into: &under) }
                // The marksmen's arcs.
                for p in site.perches.prefix(m.people.filter { $0.side == 0 }.count >= 12 ? 1 : 0) {
                    let aim = simd_normalize(site.rooms[0].box.mid - p), dim = quiet ? Float(1) : max(1 - (now - gone) / 30, 0), ink = SIMD4<Float>(0.16 * dim, 0.17 * dim, 0.2 * dim, 6)
                    for k in 0..<8 {
                        let a = (Float(k) / 8 - 0.5) * 0.9, b = (Float(k + 1) / 8 - 0.5) * 0.9
                        func ray(_ a: Float) -> SIMD2<Float> { let d = SIMD2(aim.x * cos(a) - aim.y * sin(a), aim.x * sin(a) + aim.y * cos(a)); return d * 60 * site.reach(p, p + d * 60, m.north, m.west) }
                        hatch += [Point(at: p, uv: .zero, ink: ink), Point(at: p + ray(a), uv: SIMD2(simd_length(ray(a)), 0), ink: ink), Point(at: p + ray(b), uv: SIMD2(simd_length(ray(b)), 0), ink: ink)]
                    }
                }
            }
        }
        // What every guard who is up can see, as far as the walls let him: arcs a pace apart, brighter as he makes somebody out.
        if map {
            let ink = inks[1]
            for p in m.people where p.side == 1 && p.able && p.mode != .rises && (p.known || !quiet) {
                let at = p.at - p.step * (1 - part), wide: Float = p.mode == .fights || p.mode == .holds || p.mode == .seeks ? 1.2 : 0.95, reach: Float = 10
                let light = SIMD4<Float>(ink.x, ink.y, ink.z, 0) * (0.1 + 1.2 * min(p.notice, 1)) + SIMD4(0, 0, 0, 2.5)
                var last: SIMD2<Float>?
                for k in 0...10 {
                    let a = (Float(k) / 10 - 0.5) * 2 * wide, d = SIMD2(p.face.x * cos(a) - p.face.y * sin(a), p.face.x * sin(a) + p.face.y * cos(a)), end = d * reach * site.reach(at, at + d * reach, m.north, m.west)
                    if let last { hatch += [Point(at: at, uv: .zero, ink: light), Point(at: at + last, uv: SIMD2(simd_length(last), 0), ink: light), Point(at: at + end, uv: SIMD2(simd_length(end), 0), ink: light)] }
                    last = end
                }
            }
        }
        for s in m.shots { over.append(Line(a: s.from, b: s.to, born: Float(s.born), kind: Kind.shot, ink: s.side == 0 ? Ink.team : Ink.garrison)) }

        // The people: the fallen and the sleeping first, so that whoever stands is drawn over them.
        var men: [Man] = []
        for lying in [true, false] {
            for (i, p) in m.people.enumerated() where p.mode != .gone && (p.mode == .down || p.mode == .sleeps) == lying {
                // On the map nobody is there until the survey has found him; whom it has not found, the team does not know of, and he is drawn faintly.
                let unknown = map && p.side == 1 && !p.known && quiet
                if map, m.n < Mission.survey, unknown || (p.side == 2 && m.n < Mission.survey - 90) { continue }
                let carried = p.mode == .down && m.people.contains { $0.load == i }
                let pose: UInt32 = p.mode == .down ? 2 : p.mode == .sleeps ? 3 : p.mode == .yields ? 4 : p.mode == .bound || p.mode == .sits ? 5 : p.crouch ? 1 : 0
                let armed = p.side < 2 && p.mode != .yields && p.mode != .sleeps && p.mode != .rises && p.mode != .sits
                let element = p.side == 0 && p.unit >= 0 && p.unit < m.elements.count ? UInt32(m.elements[p.unit].colour) : 255
                men.append(Man(at: p.at - p.step * (1 - part) + (carried ? SIMD2(0.3, 0.2) : .zero), face: p.face, stride: p.stride, fired: (now - Float(p.fired)) / 30, lit: m.power ? site.lit[site.cell(p.at)] : 0,
                               notice: p.side == 1 && quiet ? p.notice : p.stun > m.n ? 0.5 : 0, side: UInt32(p.side), element: element, pose: pose,
                               flags: (armed ? 1 : 0) | (unknown ? 2 : 0)))
            }
        }
        var traces = m.traces.map { Trace(at: $0.at, age: (now - Float($0.born)) / 30, size: $0.kind == 0 ? 0.3 : $0.kind == 1 ? 4.5 : 7, kind: UInt32($0.kind), ink: 0) }
        for (r, c) in m.cleared.enumerated() where c > 0 { if let d = site.rooms[r].doors.first { traces.append(Trace(at: site.doors[d].at + (site.rooms[r].box.mid - site.doors[d].at) * 0.16, age: (now - Float(m.when[r])) / 30, size: 0.3, kind: 3, ink: UInt32(c - 1))) } }
        if !map { for p in site.props where p.kind == .tree { traces.append(Trace(at: p.a, age: 0, size: p.b.x, kind: 4, ink: 0)) } }
        let bursts = m.bangs.map { Burst(at: $0.at, size: [2.2, 1.2, 8, 1.0][Int($0.kind.rawValue)], born: UInt32($0.born), seed: UInt32(truncatingIfNeeded: $0.born &* 31 &+ Int($0.at.x * 7)), kind: [3, 0, 2, 3][Int($0.kind.rawValue)]) }
        let pieces = site.parked.filter { !map || found($0.at) < view.survey } + m.craft.compactMap { v in Craft(rawValue: v.craft).map { Piece($0, side: Int(v.side), at: v.at - v.step * (1 - part), head: v.head, lift: v.lift, scale: v.role == .eye ? 0.6 : 1, heat: v.role == .lorry || v.role == .lift ? 0.8 : 0.3, beat: v.beat) } }

        // For a camera the houses have their roofs on: of what is inside there is the light in the windows, whoever passes before it, and what goes off behind them.
        func inside(_ p: SIMD2<Float>) -> Bool { p.x >= 0 && p.y >= 0 && p.x < site.size.x && p.y < site.size.y && site.room[site.cell(p)] >= 0 }
        var windows: [Line] = [], outdoors: [Trace] = []
        if optic == .satellite {
            let lights = m.shots.filter { inside($0.from) }.map { ($0.from, Float(0.5), now - Float($0.born), Float(2)) } + m.bangs.filter { inside($0.at) }.map { ($0.at, Float(3), now - Float($0.born), Float(5)) }
            for l in site.lines where l.kind == Site.Stroke.window {
                let mid = (l.a + l.b) / 2, along = l.b - l.a, out = simd_normalize(SIMD2(-along.y, along.x)) * (inside(mid + simd_normalize(SIMD2(-along.y, along.x)) * 0.6) ? -1 : 1), room = mid - out * 0.6
                guard inside(room), !inside(mid + out * 0.6) else { continue }
                var light = m.power ? min(site.lit[site.cell(room)] * 1.4, 1) : 0
                if men.contains(where: { $0.pose < 2 && simd_distance($0.at, mid - out * 0.9) < 0.75 }) { light *= 0.3 }
                let flash = lights.reduce(Float(0)) { $0 + ($1.2 >= 0 && site.room[site.cell($1.0)] == site.room[site.cell(room)] ? $1.1 * exp(-$1.2 / $1.3) : 0) }
                if flash > 0.05 { outdoors.append(Trace(at: mid + out * 1.6, age: min(flash, 3), size: 5, kind: 5, ink: 0)) }
                // Those in the walls that lean away are not seen.
                if simd_dot(out, mid - look.center) > 0 { windows.append(Line(a: l.a, b: l.b, found: light + (flash > 0.05 ? 1 + min(flash, 3) - light : 0), kind: Site.Stroke.window)) }
            }
            for v in m.craft where v.role == .lift && v.lift < 14 { outdoors.append(Trace(at: v.at, age: 1 - v.lift / 14, size: 15, kind: 6, ink: 0)) }
            men.removeAll { inside($0.at) }
            outdoors += traces.filter { $0.kind == 4 }
            traces.removeAll { $0.kind == 4 }
        }

        func bind(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ buffer: MTLBuffer?) {
            var look = look
            e.setRenderPipelineState(gpu.shape(vertex, fragment, Board.light))
            if let buffer { e.setVertexBuffer(buffer, offset: 0, index: 0) }
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
            inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
            e.setVertexBytes(&view, length: MemoryLayout<View>.stride, index: 3)
            e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
            e.setVertexTexture(raid.glow, index: 0)
        }
        func strips<T>(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ values: [T], each: Int = 1, _ more: ((MTLRenderCommandEncoder) -> Void)? = nil) {
            guard !values.isEmpty, let b = values.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
            bind(e, vertex, fragment, b)
            more?(e)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: values.count * each)
        }

        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = picture
        d.colorAttachments[0].loadAction = .clear
        d.colorAttachments[0].storeAction = .store
        let e = cb.makeRenderCommandEncoder(descriptor: d)!
        bind(e, "wholeVertex", "raidGroundFragment", nil)
        e.setFragmentBytes(&view, length: MemoryLayout<View>.stride, index: 1)
        e.setFragmentTextures([raid.cells, raid.glow, raid.shore], range: 0..<3)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if !hatch.isEmpty, let b = hatch.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) {
            bind(e, "raidHatchVertex", "raidHatchFragment", b)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: hatch.count)
        }
        bind(e, "raidLineVertex", "raidStrokeFragment", plan)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: planned * 2)
        strips(e, "raidLineVertex", "raidStrokeFragment", under, each: 2)
        strips(e, "raidTraceVertex", "raidTraceFragment", traces)
        for shade in [1, 0] as [UInt32] { strips(e, "raidManVertex", "raidManFragment", men) { var shade = shade; $0.setVertexBytes(&shade, length: 4, index: 3); $0.setVertexBytes(&view, length: MemoryLayout<View>.stride, index: 4) } }
        if optic == .satellite {
            Pieces.draw(e, gpu, site.parked, look, inks)
            bind(e, "wholeVertex", "raidRoofFragment", nil)
            e.setFragmentBytes(&view, length: MemoryLayout<View>.stride, index: 1)
            e.setFragmentTextures([raid.cells, raid.glow], range: 0..<2)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            strips(e, "raidLineVertex", "raidStrokeFragment", windows, each: 2)
            strips(e, "raidTraceVertex", "raidTraceFragment", outdoors)
        }
        Pieces.draw(e, gpu, optic == .satellite ? Array(pieces.dropFirst(site.parked.count)) : pieces, look, inks)
        strips(e, "raidLineVertex", "raidStrokeFragment", optic == .satellite ? over.filter { !inside($0.a) } : over, each: 2)
        strips(e, "blastVertex", "blastFragment", optic == .satellite ? bursts.filter { $0.size > 2 || !inside($0.at) } : bursts)
        if optic != .satellite { words(now, look); lettering.draw(e, gpu, look) }
        e.endEncoding()

        // The map as it is; the others through the camera.
        guard map else { feed.take(cb, raid.lab, picture, look, into: out); return }
        let last = cb.makeComputeCommandEncoder()!
        last.setComputePipelineState(gpu.pipeline("present")!)
        last.setTextures([picture, out, still], range: 0..<3)
        withUnsafeBytes(of: look) { last.setBytes($0.baseAddress!, length: $0.count, index: 0) }
        last.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        last.endEncoding()
    }

    /// What there is to read: what the survey has found, what the leader weighs and settles on, and what is said over the wireless as it is said.
    private func words(_ now: Float, _ look: Look) {
        let m = raid.mission, site = raid.site, white = SIMD4<Float>(0.8, 0.86, 1, 1), corner = SIMD2<Float>(site.size.x * 0.02, site.size.y * 0.035)
        func pen(_ age: Float, lasts: Float) -> Float { age < 0 ? 0 : age < 0.6 ? age / 0.6 : age < lasts ? 1 : 1 + (age - lasts) / 0.5 }
        func ink(_ k: Int) -> SIMD4<Float> { k < 8 ? [SIMD4<Float>(1, 0.06, 0.1, 1), SIMD4(0.1, 0.42, 1, 1), SIMD4(1, 0.72, 0.04, 1), SIMD4(0.1, 1, 0.3, 1), SIMD4(0.55, 0.6, 0.65, 1), SIMD4(0.6, 0.2, 1, 1), SIMD4(1, 0.35, 0.6, 1), SIMD4(0.9, 0.95, 1, 1)][k] : white }
        let t = now / 30, survey = Float(Mission.survey) / 30, sets = Float(Mission.sets) / 30
        // Once the mark is called, what was written for the plan is taken away again, letter by letter.
        let gone: Float = m.phase < .assault ? -1 : Float(m.mark ?? 0), chart = gone < 0 || now < gone + 36
        func much(_ age: Float, lasts: Float) -> Float { gone < 0 ? pen(age, lasts: lasts) : max(pen(age, lasts: lasts), 1 + (now - gone) / 30) }
        if chart {
            // The place, and whom the survey has found there so far.
            let seen = m.people.filter { $0.side == 1 && $0.known }.count, what = site.aim == .hostages ? "HOSTAGES" : site.aim == .capture ? "THE MAN" : site.aim == .papers ? "PAPERS" : "TARGET"
            lettering.write("\(site.theme)".uppercased() + (seen > 0 ? ": \(seen) SEEN" : ""), at: corner, ink: white, size: 13, much: much(t - 1.5, lasts: sets - 6), hang: SIMD2(-1, -1))
            lettering.write(what, at: site.goal >= 0 ? SIMD2(site.rooms[site.goal].box.mid.x, Float(site.rooms[site.goal].box.y0) - 0.4) : m.prize + SIMD2(0, -5), ink: white, size: 10, much: much(t - survey + 2.5, lasts: 400), hang: SIMD2(0, 1))
        }
        if !m.schemes.isEmpty, chart {
            let first = Float(Mission.survey + 20) / 30, each = Float((Mission.sets - 240 - Mission.survey - 20) / m.schemes.count) / 30, under = corner + SIMD2(0, 13 * 1.6 * look.span.x / 1728)
            for (k, s) in m.schemes.enumerated() {
                let age = t - first - Float(k) * each
                lettering.write(String(format: "%d  %@   %.0f IN 10", k + 1, s.name, s.odds * 10), at: under, ink: white, size: 13, much: much(age, lasts: each - 0.7), hang: SIMD2(-1, -1))
            }
            let settled = t - first - Float(m.schemes.count) * each
            lettering.write("BY " + m.schemes[m.chosen].name, at: under, ink: white, size: 13, much: much(settled, lasts: m.phase == .approach ? sets - first - Float(m.schemes.count) * each + 6 : 400), hang: SIMD2(-1, -1))
            if settled > 1 {
                for (k, e) in m.schemes[m.chosen].entries.enumerated() { lettering.write("\(k + 1) " + Mission.Element.names[k], at: e.stack + SIMD2(0, -2), ink: ink(k), size: 9, much: much(settled - 1 - 0.3 * Float(k), lasts: 400), hang: SIMD2(0, 1)) }
                if m.kit.air, !site.afloat { lettering.write("LZ", at: site.lz, ink: white, size: 9, much: much(settled - 2.5, lasts: 400)) }
            }
        }
        // What is said, where it is said, for as long as it takes to read.
        for s in m.says {
            let colour = s.side == 1 ? raid.inks[1] : m.elements.first { e in s.words.hasPrefix(e.name) }.map { ink($0.colour) } ?? m.people.indices.first { m.people[$0].side == 0 && simd_distance(m.people[$0].at, s.from) < 3 }.map { m.people[$0].unit }.flatMap { $0 >= 0 && $0 < m.elements.count ? ink(m.elements[$0].colour) : nil } ?? raid.inks[0]
            let down = s.rank == 0 && !s.up
            lettering.write(s.words, at: down ? s.to + SIMD2(0, 2.4) : s.from + SIMD2(0, -1.6), ink: colour, size: down ? 11 : 9, much: pen((now - Float(s.sent)) / 30, lasts: 2.6), hang: SIMD2(0, down ? -1 : 1))
        }
    }
}
