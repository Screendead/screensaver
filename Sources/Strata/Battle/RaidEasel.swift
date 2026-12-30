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
    private let feed = Feed(), overlay = Overlay()
    private let plan: MTLBuffer, planned: Int, still: MTLTexture, lettering: Lettering
    /// What is told of it, in the one place it has for words; and for each team's number, since when it has been on the picture, since when off it, and where.
    private let teller: Teller
    private var tags: [Int: (since: Float, lost: Float?, at: SIMD2<Float>)] = [:]

    init(_ raid: Raid) {
        self.raid = raid
        lettering = Lettering(raid.lab.gpu.device, raid.engagement.era, sizes: [15])
        // The words stand where least lies under them: in a corner, or beside the compass or the numbers in one, or at the middle of the upper or the lower edge.
        let site = raid.site, block = SIMD2<Float>(640, 158 + 46) * site.size.x / 1728
        let rooms = site.rooms.flatMap { r in [r.box.mid, SIMD2(Float(r.box.x0), Float(r.box.y0)), SIMD2(Float(r.box.x1), Float(r.box.y0)), SIMD2(Float(r.box.x0), Float(r.box.y1)), SIMD2(Float(r.box.x1), Float(r.box.y1))].map { SIMD3($0, 2) } }
        let busy = rooms + site.posts.map { SIMD3($0.at, 1) } + raid.routes.joined().joined().map { SIMD3($0, 0.3) } + (site.ways + site.perches + [site.lz, site.prize]).map { SIMD3($0, 2) }
        func cost(_ seat: SIMD2<Float>) -> Float {
            let x = seat.x / site.size.x, middle = SIMD2(x < 0.36 ? seat.x + block.x / 2 : x > 0.64 ? seat.x - block.x / 2 : seat.x, seat.y < site.size.y / 2 ? seat.y + block.y / 2 : seat.y - block.y / 2)
            return busy.reduce(0) { $0 + (all(abs(SIMD2($1.x, $1.y) - middle) .< block / 2 + 2) ? $1.z : 0) }
        }
        let seats = [SIMD2<Float>(0.03, 0.03), SIMD2(0.895, 0.03), SIMD2(0.225, 0.97), SIMD2(0.97, 0.97), SIMD2(0.5, 0.03), SIMD2(0.5, 0.97)].map { $0 * site.size }
        teller = Teller(raid.lab.gpu.device, raid.engagement.era, inks: raid.inks, names: raid.names, size: site.size, seats: [seats.min { cost($0) < cost($1) }!], busy: busy, wide: 640, labels: raid.labels) { [size = SIMD2<Double>(site.size)] in [(size / 2, min(size.x, size.y * $0) * 0.985)] }
        let lines = raid.site.lines.map { Line(a: $0.a, b: $0.b, found: $0.found, kind: $0.kind) }
        (plan, planned) = (lines.withUnsafeBytes { raid.lab.gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)! }, lines.count)
        // Nothing bends a raid's picture.
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: 1, height: 1, mipmapped: false)
        still = raid.lab.gpu.device.makeTexture(descriptor: d)!
        still.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt32(0)], bytesPerRow: 4)
    }

    func draw(_ cb: MTLCommandBuffer, part: Float, into out: MTLTexture, headroom: Float, optic: Optic, dawn: Float, dusk: Float, fixed: (SIMD2<Double>, Double)?) {
        let m = raid.mission, site = raid.site, size = out.size, inks = raid.inks
        if picture?.size != size { picture = raid.lab.texture(Board.light, size, drawn: true) }
        var gpu = optic == .strategic ? raid.lab.gpu : raid.lab.gpu.camera, look = Look(raid, field: site.size, part: part, into: out, headroom: headroom, optic: optic, dawn: dawn, dusk: dusk, metre: 1, fixed: fixed ?? (optic == .thermal ? raid.gunner.view(part, shape: Double(out.width) / Double(out.height)) : nil))
        let now = Float(m.n - 1) + part, map = optic == .strategic, far = simd_length(site.size)
        var view = View(size: site.size, survey: min(now / Float(Mission.survey), 1.2), power: m.power ? 1 : 0, goal: UInt32(site.goal + 1), prize: m.prize)
        func found(_ p: SIMD2<Float>) -> Float { min(simd_distance(p, site.ways[0]) / far * 1.05, 1) }

        // What is drawn under the people: doors where they hang; and what the leader has drawn, on the map or over the camera's picture: rounds, ways in, marks, and what is hatched.
        var doors: [Line] = [], under: [Line] = [], over: [Line] = [], hatch: [Point] = []
        // What the leader drew goes from the picture in the second after the mark: `found` is then the tick at which it begins to.
        let quiet = m.phase < .assault, gone: Float = quiet ? -1 : Float(m.mark ?? 0), plans = optic != .thermal, chart = plans && (quiet || now < gone + 36)
        func ring(_ c: SIMD2<Float>, _ r: Float, kind: UInt32, ink: UInt32, born: Float, steps: Int = 16, into list: inout [Line]) {
            for k in 0..<steps { let a = Float(k) / Float(steps) * 2 * .pi, b = Float(k + 1) / Float(steps) * 2 * .pi; list.append(Line(a: c + SIMD2(cos(a), sin(a)) * r, b: c + SIMD2(cos(b), sin(b)) * r, found: gone, born: born, kind: kind, ink: ink)) }
        }
        func trail(_ way: [SIMD2<Float>], kind: UInt32, ink: UInt32, born: Float, closed: Bool = false) {
            for (a, b) in zip(way, way.dropFirst() + (closed ? [way[0]] : [])) { under.append(Line(a: a, b: b, found: gone, born: born, kind: kind, ink: ink)) }
        }
        for (i, d) in site.doors.enumerated() where m.doors[i] < 2 {
            let t = d.north ? SIMD2<Float>(1, 0) : SIMD2(0, 1), hinge = d.at - t * 0.5
            doors.append(Line(a: hinge, b: hinge + (m.doors[i] == 0 ? t : d.through * 0.92), found: found(d.at), kind: Kind.door))
        }
        let sets = Float(Mission.sets)
        for p in m.people where p.side == 1 && p.known && p.able && chart {
            let born = Float(min(p.spotted, m.n)), post = p.unit >= 0 ? site.posts[p.unit] : nil
            if let post, post.round.count > 1 { trail(post.round, kind: Kind.round, ink: Ink.garrison, born: born, closed: post.round.count > 2) }
            // Found: four corners about him, until the team sets out; one it means to take keeps his, in red.
            guard p.marked || now < sets + 36 else { continue }
            let at = p.at - p.step * (1 - part), fades: Float = p.marked ? gone : now >= sets ? sets : -1
            for c in [SIMD2<Float>(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)] {
                under.append(Line(a: at + c * 0.85, b: at + c * 0.85 - SIMD2(c.x * 0.35, 0), found: fades, born: born, kind: p.marked ? Kind.chalk : Kind.round, ink: p.marked ? 0 : Ink.white))
                under.append(Line(a: at + c * 0.85, b: at + c * 0.85 - SIMD2(0, c.y * 0.35), found: fades, born: born, kind: p.marked ? Kind.chalk : Kind.round, ink: p.marked ? 0 : Ink.white))
            }
        }
        // What it is all about, the one thing that stands out from the first moment: the room hatched and drawn round, or a ring about the thing; brighter still while it is spoken of.
        if plans, m.secured.map({ now < Float($0) + 30 }) ?? true {
            let left = m.secured.map { max(1 - (now - Float($0)) / 30, 0) } ?? 1, f = min(now / 45, 1) * left * (now / 30 < m.roomUntil ? 2.2 : 1)
            if site.goal >= 0 {
                let b = site.rooms[site.goal].box, c = [SIMD2(Float(b.x0), Float(b.y0)), SIMD2(Float(b.x1), Float(b.y0)), SIMD2(Float(b.x1), Float(b.y1)), SIMD2(Float(b.x0), Float(b.y1))]
                let ink = SIMD4<Float>(0.8 * f, 0.84 * f, 1.0 * f, 0.7)
                for k in [0, 1, 2, 0, 2, 3] { hatch.append(Point(at: c[k], uv: SIMD2(c[k].x + c[k].y + 0.7, 0), ink: ink)) }
                if left >= 1 { for k in 0..<4 { under.append(Line(a: c[k], b: c[(k + 1) % 4], born: 10, kind: Kind.chalk, ink: Ink.white)) } }
            } else if left >= 1 { ring(m.prize, 4.5, kind: Kind.chalk, ink: Ink.white, born: 10, into: &under) }
        }
        // The council: each way in is laid over the plan in its turn, and then only the one the leader has settled on, until the team sets out.
        let first = Mission.survey + 20, each = (Mission.sets - 240 - first) / max(m.schemes.count, 1), turn = (m.n - first) / max(each, 1), settled = turn >= m.schemes.count
        let born = Float(settled ? first + m.schemes.count * each : first + turn * each)
        if !m.schemes.isEmpty, m.n > Mission.survey, plans {
            if m.n < Mission.sets {
                // Each drawn once, from where the team comes to what it is after.
                for (k, way) in raid.routes[settled ? m.chosen : turn].enumerated() {
                    let all = max(zip(way, way.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }, 1)
                    var far: Float = 0
                    for (a, b) in zip(way, way.dropFirst()) { under.append(Line(a: a, b: b, born: born + Float(k) * 6 + far / all * 40, kind: Kind.route, ink: UInt32(k))); far += simd_distance(a, b) }
                }
            }
            if settled, chart { for (k, entry) in m.schemes[m.chosen].entries.enumerated() { ring(entry.stack, 1.6, kind: Kind.chalk, ink: UInt32(k), born: born + 30, steps: 10, into: &under) } }
            // The marksmen's arcs.
            if settled, now < sets + 30 {
                for p in site.perches.prefix(m.people.filter { $0.side == 0 }.count >= 12 ? 1 : 0) {
                    let aim = simd_normalize(site.rooms[0].box.mid - p), dim = min((sets + 30 - now) / 30, 1), ink = SIMD4<Float>(0.16 * dim, 0.17 * dim, 0.2 * dim, 6)
                    for k in 0..<8 {
                        let a = (Float(k) / 8 - 0.5) * 0.9, b = (Float(k + 1) / 8 - 0.5) * 0.9
                        func ray(_ a: Float) -> SIMD2<Float> { let d = SIMD2(aim.x * cos(a) - aim.y * sin(a), aim.x * sin(a) + aim.y * cos(a)); return d * 60 * site.reach(p, p + d * 60, m.north, m.west) }
                        hatch += [Point(at: p, uv: .zero, ink: ink), Point(at: p + ray(a), uv: SIMD2(simd_length(ray(a)), 0), ink: ink), Point(at: p + ray(b), uv: SIMD2(simd_length(ray(b)), 0), ink: ink)]
                    }
                }
            }
        }
        // Once it has set out, each team's way is what is still before it: what has been walked is gone from the picture.
        if m.phase >= .approach, m.phase < .out, plans {
            for (k, e) in m.elements.enumerated() {
                var way: [SIMD2<Float>] = []
                let lead = e.men.first { m.people[$0].able }.map { m.people[$0].at - m.people[$0].step * (1 - part) }
                if e.task == .lands { if k < raid.routes[m.chosen].count, e.entry.kind != .roof { way = raid.routes[m.chosen][k] } } else {
                    if e.task == .creeps {
                        // From as far as its foremost half has got.
                        var left = max(e.fronts[0], e.fronts[1]), last = e.start
                        for p in e.way { let d = simd_distance(last, p); if left < d { if way.isEmpty { way.append(last + (p - last) * (d > 0 ? left / d : 0)) }; way.append(p); left = 0 } else { left -= d }; last = p }
                    } else if [.stacks, .waits, .enters, .clears].contains(e.task), let lead { way = [lead] }
                    // And on through the house, door by door, to what it has come for.
                    if !way.isEmpty, e.entry.job == .strike, site.goal >= 0, e.rooms.count > 1 {
                        for i in max(e.at, 1)..<e.rooms.count { if let d = site.door(between: e.rooms[i - 1], and: e.rooms[i]) { way.append(site.doors[d].at) } }
                        if e.rooms.last == site.goal, e.at < e.rooms.count { way.append(site.rooms[site.goal].box.mid) }
                    }
                }
                for (a, b) in zip(way, way.dropFirst()) { under.append(Line(a: a, b: b, born: sets - 90, kind: Kind.route, ink: UInt32(e.colour))) }
            }
        }
        // Where it is fetched, once it has sent for that.
        if let called = m.called, m.kit.air, !site.afloat, m.victor == nil, plans { ring(site.lz, 5, kind: Kind.chalk, ink: Ink.white, born: Float(called), into: &under) }
        // What every guard who is up can see, as far as the walls let him: arcs a pace apart, all but dark unless he makes somebody out.
        if map {
            let ink = inks[1]
            for p in m.people where p.side == 1 && p.able && p.mode != .rises && (p.known || !quiet) {
                let at = p.at - p.step * (1 - part), wide: Float = p.mode == .fights || p.mode == .holds || p.mode == .seeks ? 1.2 : 0.95, reach: Float = 10
                let light = SIMD4<Float>(ink.x, ink.y, ink.z, 0) * (0.05 + 1.1 * p.glow) + SIMD4(0, 0, 0, 2.5)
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
        let toll = raid.toll(part)
        for lying in [true, false] {
            for (i, p) in m.people.enumerated() where p.mode != .gone && (p.mode == .down || p.mode == .sleeps) == lying {
                // On the map nobody is there until the survey has found him; whom it has not found, the team does not know of, and he is drawn faintly.
                let unknown = map && p.side == 1 && !p.known && quiet
                if map, m.n < Mission.survey, unknown { continue }
                let carried = p.mode == .down && m.people.contains { $0.load == i }
                // Who has fallen is seen to fall, and then only if somebody has him on his shoulders, until it is over.
                let there = p.mode != .down ? p.side == 2 ? 1 : p.glow : carried ? 1 : max((1.6 - (now - Float(p.fell)) / 30) / 0.9, toll)
                guard p.mode != .down || there > 0 else { continue }
                // A marksman lies at his perch.
                let prone = p.side == 0 && p.duty == Mission.Person.marksman && p.crouch && simd_length_squared(p.step) < 1e-6
                let pose: UInt32 = p.mode == .down ? 2 : p.mode == .sleeps ? 3 : p.mode == .yields ? 4 : p.mode == .bound || p.mode == .sits ? 5 : prone ? 6 : p.crouch ? 1 : 0
                let armed = p.side < 2 && p.mode != .yields && p.mode != .sleeps && p.mode != .rises && p.mode != .sits
                let element = p.side == 0 && p.unit >= 0 && p.unit < m.elements.count ? UInt32(m.elements[p.unit].colour) : 255
                men.append(Man(at: p.at - p.step * (1 - part) + (carried ? SIMD2(0.3, 0.2) : .zero), face: p.face, stride: p.stride, fired: (now - Float(p.fired)) / 30, lit: m.power ? site.lit[site.cell(p.at)] : 0,
                               notice: p.side == 1 && quiet ? p.notice : p.stun > m.n ? 0.5 : 0, side: UInt32(p.side), element: element, pose: pose,
                               flags: (armed ? 1 : 0) | (unknown ? 2 : 0) | (i == m.spoken && now / 30 < m.spokenUntil ? 4 : 0) | (p.side == 0 ? 8 : 0) | UInt32(min(max(there, 0), 1) * 255) << 8))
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
                // Light falls out of some windows onto the ground, and others are dark: no two rooms are lit alike.
                let own = Float((Int(mid.x * 7 + mid.y * 13) &* 2654435761) & 1023) / 1023
                if own < 0.4 { light = 0 } else { light *= 0.3 + 0.7 * (own - 0.4) / 0.6; if light > 0.1, flash <= 0.05 { outdoors.append(Trace(at: mid + out * 1.5, age: light * 1.4, size: 3.2 + 2 * own, kind: 5, ink: 0)) } }
                if simd_dot(out, mid - look.center) > 0 { windows.append(Line(a: l.a, b: l.b, found: light + (flash > 0.05 ? 1 + min(flash, 3) - light : 0), kind: Site.Stroke.window)) }
            }
            for v in m.craft where v.role == .lift && v.lift < 14 { outdoors.append(Trace(at: v.at, age: 1 - v.lift / 14, size: 15, kind: 6, ink: 0)) }
            men.removeAll { inside($0.at) }
            outdoors += traces.filter { $0.kind == 4 }
            traces.removeAll { $0.kind == 4 }
        }

        func bind(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ buffer: MTLBuffer?, into: MTLPixelFormat = Board.light) {
            var look = look
            e.setRenderPipelineState(gpu.shape(vertex, fragment, into))
            if let buffer { e.setVertexBuffer(buffer, offset: 0, index: 0) }
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
            inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
            e.setVertexBytes(&view, length: MemoryLayout<View>.stride, index: 3)
            e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
            e.setVertexTexture(raid.glow, index: 0)
        }
        func strips<T>(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ values: [T], each: Int = 1, into: MTLPixelFormat = Board.light, _ more: ((MTLRenderCommandEncoder) -> Void)? = nil) {
            guard !values.isEmpty, let b = values.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
            bind(e, vertex, fragment, b, into: into)
            more?(e)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: values.count * each)
        }

        func hatched(_ e: MTLRenderCommandEncoder, into format: MTLPixelFormat) {
            guard !hatch.isEmpty, let b = hatch.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
            bind(e, "raidHatchVertex", "raidHatchFragment", b, into: format)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: hatch.count)
        }
        func words(_ e: MTLRenderCommandEncoder, into format: MTLPixelFormat) {
            numbers(now, part)
            lettering.draw(e, gpu, look, into: format)
            teller.draw(m.telling, [], standards: [m.people.first { $0.side == 0 && $0.duty == Mission.Person.leader && $0.able }.map { $0.at - $0.step * (1 - part) }], labels: raid.labels, e, gpu, look, into: format)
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
        if map { hatched(e, into: Board.light) }
        bind(e, "raidLineVertex", "raidStrokeFragment", plan)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: planned * 2)
        strips(e, "raidLineVertex", "raidStrokeFragment", map ? doors + under : doors, each: 2)
        strips(e, "raidTraceVertex", "raidTraceFragment", traces)
        for shade in [1, 0] as [UInt32] { strips(e, "raidManVertex", "raidManFragment", men) { var shade = shade; $0.setVertexBytes(&shade, length: 4, index: 3); $0.setVertexBytes(&view, length: MemoryLayout<View>.stride, index: 4) } }
        if optic == .satellite {
            // Nobody parks by the ruler: gaps in the row, and one or two askew.
            let parked = site.parked.enumerated().compactMap { i, p -> Piece? in
                guard p.craft == Craft.car.rawValue || p.craft == Craft.jeep.rawValue else { return p }
                var d = StrataCore.Dice(UInt32(site.w * 131 + site.h), UInt32(900 + i)), p = p
                if d.uniform() < 0.28 { return nil }
                let a = d.uniform() < 0.25 ? d.uniform(-0.3, 0.3) : d.uniform(-0.04, 0.04)
                p.at += p.head * d.uniform(-1.3, 1.3)
                p.head = SIMD2(p.head.x * cos(a) - p.head.y * sin(a), p.head.x * sin(a) + p.head.y * cos(a))
                return p
            }
            Pieces.draw(e, gpu, parked, look, inks)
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
        if map { words(e, into: Board.light) }
        e.endEncoding()

        // The map as it is; the others through the camera.
        // A clear night, and little air between: moonlight has black in it.
        guard map else {
            feed.take(cb, raid.lab, picture, look, air: SIMD4(-1, 0, 520, 0.97), into: out)
            if optic == .satellite {
                overlay.lay(cb, raid.lab, look, into: out) { e, map, chart in
                    (gpu, look) = (map, chart)
                    hatched(e, into: Overlay.format)
                    strips(e, "raidLineVertex", "raidStrokeFragment", under, each: 2, into: Overlay.format)
                    words(e, into: Overlay.format)
                }
            }
            return
        }
        let last = cb.makeComputeCommandEncoder()!
        last.setComputePipelineState(gpu.pipeline("present")!)
        last.setTextures([picture, out, still], range: 0..<3)
        withUnsafeBytes(of: look) { last.setBytes($0.baseAddress!, length: $0.count, index: 0) }
        last.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        last.endEncoding()
    }

    /// Each team's number in its colour, and nothing beside it: at its way in while the plan stands, and over its men once they are on the picture.
    private func numbers(_ now: Float, _ part: Float) {
        let m = raid.mission, sets = Float(Mission.sets), up = SIMD2<Float>(0, -2.4)
        func ink(_ k: Int) -> SIMD4<Float> { [SIMD4<Float>(1, 0.06, 0.1, 1), SIMD4(0.1, 0.42, 1, 1), SIMD4(1, 0.72, 0.04, 1), SIMD4(0.1, 1, 0.3, 1), SIMD4(0.55, 0.6, 0.65, 1), SIMD4(0.6, 0.2, 1, 1), SIMD4(1, 0.35, 0.6, 1), SIMD4(0.9, 0.95, 1, 1)][k % 8] }
        if !m.schemes.isEmpty, now < sets + 15 {
            let settled = Float(Mission.survey + 20 + m.schemes.count * ((Mission.sets - 260 - Mission.survey) / m.schemes.count))
            let entries = m.schemes[m.chosen].entries
            for (k, e) in entries.enumerated() where now > settled + 30 {
                lettering.write("\(k + 1)", at: e.stack + up + SIMD2(1.8 * Float(entries[..<k].filter { simd_distance($0.stack, e.stack) < 2 }.count), 0), ink: ink(k), size: 15, much: now < sets ? min((now - settled - 30) / 12, 1) : 1 + (now - sets) / 15, light: 2.6, hang: SIMD2(0, 1))
            }
        }
        var placed: [SIMD2<Float>] = []
        for (k, e) in m.elements.enumerated() {
            let here = e.men.filter { m.people[$0].able }.map { m.people[$0].at - m.people[$0].step * (1 - part) }
            // Beside its own men: at the first of them, not in the middle of a team that has spread out.
            if !here.isEmpty { tags[k] = (tags[k]?.since ?? now, nil, here[0]) } else if let t = tags[k], t.lost == nil { tags[k] = (t.since, now, t.at) }
            guard let t = tags[k] else { continue }
            let aside = SIMD2(1.5 * Float(placed.filter { simd_distance($0, t.at) < 1.2 }.count), 0)
            placed.append(t.at)
            lettering.write("\(k + 1)", at: t.at + SIMD2(0.9, -1.5) + aside, ink: ink(e.colour), size: 15, much: t.lost.map { 1 + (now - $0) / 15 } ?? min((now - t.since) / 12, 1), light: 2.6, hang: SIMD2(0, 1))
        }
    }
}
