import Metal
import simd
import StrataCore

/// One display's picture of a fight at sea (Shaders/Battle/FleetSea.metal and Fleet.metal, whose records these are).
final class FleetChart: Easel {
    /// The sea and the hour, for every shader here.
    struct Water { var size: SIMD2<Float>, wind: SIMD2<Float>, clock: Float, long: Float, cells: SIMD2<Float>, metre: Float, era: UInt32 }
    /// Where a ship's wake begins: its stern, and how far its ring of marks has come.
    struct Stern { var at: SIMD2<Float>, head: SIMD2<Float>, born: Float, force: Float, wide: Float, long: Float, mark: UInt32, side: UInt32, seen: Float, gone: Float }
    /// Something on its way from one place to another between two times of the fight's clock.
    struct Dart { var from: SIMD2<Float>, to: SIMD2<Float>, born: Float, lands: Float, side: UInt32, kind: UInt32 }

    private unowned let fleet: Fleet
    private let feed = Feed()
    private var gaze = Gaze()
    /// Where fleets fight from beyond each other's sight, the fleet the camera hangs over: whose, where it lay when the camera came, and since when.
    private var watched: (side: Int, at: SIMD2<Float>, since: Float)?
    private var picture: MTLTexture!, haze: MTLTexture!, folds: [MTLTexture] = [], still: MTLTexture

    init(_ fleet: Fleet) {
        self.fleet = fleet
        let lab = fleet.lab
        for _ in 0..<2 {
            let d = MTLTextureDescriptor.kernel(.rgba16Float, width: Fleet.waves, height: Fleet.waves)
            d.mipmapLevelCount = 6
            folds.append(lab.gpu.device.makeTexture(descriptor: d)!)
        }
        folds += [lab.texture(.rgba32Float, SIMD2(Fleet.waves, Fleet.waves)), lab.texture(.rgba32Float, SIMD2(Fleet.waves, Fleet.waves))]
        // Nothing at sea bends the picture.
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: 1, height: 1, mipmapped: false)
        d.storageMode = .shared
        still = lab.gpu.device.makeTexture(descriptor: d)!
        still.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt32(0)], bytesPerRow: 4)
    }

    func draw(_ cb: MTLCommandBuffer, part: Float, into out: MTLTexture, headroom: Float, optic: Optic, dawn: Float, dusk: Float, fixed: (SIMD2<Double>, Double)?) {
        let lab = fleet.lab, gpu = optic == .satellite ? lab.gpu.camera : lab.gpu, a = fleet.armada, navy = fleet.navy, size = out.size
        if picture?.size != size {
            picture = lab.texture(Board.light, size, drawn: true)
            haze = lab.texture(.rgba16Float, size / 2, drawn: true)
        }
        var fixed = fixed
        // Carriers lie so far apart that neither sight shows more of it than one fleet at a time, from near.
        let apart = [.worldWar, .jets, .drones].contains(a.era), near = optic == .thermal && apart
        if fixed == nil, near {
            let shape = Double(out.width) / Double(out.height), size = fleet.sea.size, fight = a.ships.filter { $0.state == .fights }.map { (at: $0.at, much: Float(1)) }
            let middles = (0..<2).map { s in a.ships.filter { Int($0.first) == s }.reduce(SIMD2<Float>()) { $0 + $1.at } / Float(max(a.ships.filter { Int($0.first) == s }.count, 1)) }
            if apart {
                // Two fleets at the edges of an empty sea are nothing to look at: the camera has the one that is under attack, from near, and cuts to the other when the blow falls there.
                let across = min(Double(size.x), Double(size.y) * shape) * 0.985 * Double(lab.number("near", 0.30)), reach = Float(across) * 0.55, now = fleet.seconds
                let threat = (0..<2).map { s in
                    Float(a.runners.filter { ![.none, .spy, .helicopter, .interceptor].contains($0.kind) && Int($0.side) != s && simd_distance($0.at, middles[s]) < reach }.count)
                        + 2 * Float(a.bangs.filter { $0.kind != Armada.Bang.Kind.muzzle.rawValue && $0.kind != Armada.Bang.Kind.launch.rawValue && now - $0.born < 3 && simd_distance($0.at, middles[s]) < reach }.count)
                }
                func nearest(_ s: Int) -> Float { a.runners.filter { $0.kind != .none && Int($0.side) != s }.map { simd_distance($0.at, middles[s]) }.min() ?? .infinity }
                if let w = watched {
                    let other = 1 - w.side
                    if now - w.since > 6, threat[other] > threat[w.side] * 1.5 + 2 { watched = (other, middles[other], now) }
                    else if now - w.since > 4, simd_distance(middles[w.side], w.at) > Float(across) * 0.22 { watched = (w.side, middles[w.side], now) }
                } else { let s = threat[0] != threat[1] ? (threat[0] > threat[1] ? 0 : 1) : nearest(0) <= nearest(1) ? 0 : 1; watched = (s, middles[s], now) }
                fixed = gaze.cuts(to: watched!.at, across: across, field: size, shape: shape)
            } else {
            fixed = gaze.rests(on: (middles[0] + middles[1]) / 2, across: min(Double(size.x), Double(size.y) * shape) * 0.985 * Double(lab.number("near", 0.72)), field: size, shape: shape, fight: fight, now: fleet.seconds)
            }
        }
        let look = Look(fleet, field: fleet.sea.size, part: part, into: out, headroom: headroom, optic: optic, dawn: dawn, dusk: dusk, metre: navy.metre, fixed: fixed)
        // Whoever is not being told of has less light.
        let inks = fleet.houses.indices.map { fleet.houses[$0].ink * (optic == .strategic ? a.telling.light($0, at: look.time) : 1) }
        let clock = a.clocked + (a.clock - a.clocked) * part, now = look.time
        var water = Water(size: fleet.sea.size, wind: fleet.sea.wind, clock: clock, long: Fleet.longest(navy), cells: SIMD2<Float>(fleet.sea.cells), metre: navy.metre, era: UInt32(Era.allCases.firstIndex(of: a.era)!))

        // The sea of this moment, out of its spectrum: two nets of waves, one coarse and one fine.
        let blows = cb.makeComputeCommandEncoder()!
        for k in 0..<2 {
            var wave = SIMD4<Float>(water.long * (k == 0 ? 9 : 2.9), now, 9.81 * 1.25, 0)
            blows.setComputePipelineState(gpu.pipeline("fleetWaves")!)
            blows.setTextures([fleet.swells[k], folds[2]], range: 0..<2)
            blows.setBytes(&wave, length: 16, index: 0)
            blows.dispatchThreads(MTLSize(width: Fleet.waves, height: Fleet.waves, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
            blows.setComputePipelineState(gpu.pipeline("fleetFold")!)
            for down in 0..<2 {
                var d = UInt32(down)
                blows.setTextures(down == 0 ? [folds[2], folds[3]] : [folds[3], folds[k]], range: 0..<2)
                blows.setBytes(&d, length: 4, index: 0)
                blows.dispatchThreads(MTLSize(width: Fleet.waves, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
            }
        }
        blows.endEncoding()
        let shrink = cb.makeBlitCommandEncoder()!
        for k in 0..<2 { shrink.generateMipmaps(for: folds[k]) }
        shrink.endEncoding()

        // Buffers bind to the vertex function in the order given, then the look, the inks and the water; the look and the water to the fragment as well.
        func bind(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ buffers: [MTLBuffer], _ laying: GPU.Laying = .over, into: MTLPixelFormat = Board.light) {
            var look = look
            e.setRenderPipelineState(gpu.shape(vertex, fragment, into, laying))
            e.setVertexBuffers(buffers, offsets: buffers.map { _ in 0 }, range: 0..<buffers.count)
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: buffers.count)
            inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: buffers.count + 1) }
            e.setVertexBytes(&water, length: MemoryLayout<Water>.stride, index: buffers.count + 2)
            e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
            e.setFragmentBytes(&water, length: MemoryLayout<Water>.stride, index: 1)
        }
        func buffer<T>(_ values: [T]) -> MTLBuffer? { values.isEmpty ? nil : values.withUnsafeBytes { gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) } }
        func strips(_ e: MTLRenderCommandEncoder, _ count: Int) { if count > 0 { e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count) } }
        func list<T>(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ values: [T], each: Int = 1, into: MTLPixelFormat = Board.light) {
            guard let b = buffer(values) else { return }
            bind(e, vertex, fragment, [b], into: into)
            strips(e, values.count * each)
        }
        func whole(_ e: MTLRenderCommandEncoder, _ fragment: String, _ textures: [MTLTexture], _ laying: GPU.Laying = .over) {
            bind(e, "wholeVertex", fragment, [], laying)
            inks.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 2) }
            e.setFragmentTextures(textures, range: 0..<textures.count)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }

        // Smoke, soft as it is, is drawn at half the size.
        let steam = Armada.Puff.Kind.steam.rawValue
        let puffs = (0..<a.puffs.count).map { a.puffs[(a.puff + $0) % a.puffs.count] }.filter { $0.born <= now && now - $0.born < $0.life }
        if optic != .strategic {
            let e = target(cb, haze, .clear)
            list(e, "fleetPuffVertex", "fleetPuffFragment", optic == .satellite ? puffs.filter { $0.kind != steam } : puffs, into: haze.pixelFormat)
            e.endEncoding()
        }

        let e = target(cb, picture, .dontCare)
        whole(e, "fleetSeaFragment", [fleet.depth, folds[0], folds[1]])
        let ships = a.ships
        func at(_ s: Armada.Ship) -> SIMD2<Float> { s.was + (s.at - s.was) * part }
        func way(_ was: Float, _ to: Float) -> SIMD2<Float> { let d = (to - was) / (2 * .pi), x = was + (d - d.rounded()) * 2 * .pi * part; return SIMD2(cos(x), sin(x)) }
        let sterns = ships.map { s -> Stern in
            let r = navy.rigs[Int(s.rig)], h = way(s.headed, s.head), sails = s.state != .gone && s.under < 1.5
            return Stern(at: at(s) - h * r.long * 0.42, head: h, born: clock, force: sails ? min(abs(s.speed) / r.speed, 1.2) * (s.under > 0.5 ? 0.35 : 1) : -1, wide: r.wide, long: r.long, mark: UInt32(s.mark), side: UInt32(s.first), seen: s.seen, gone: s.gone)
        }
        if let marks = buffer(a.washes), let heads = buffer(sterns) {
            bind(e, "fleetWakeVertex", "fleetWakeFragment", [marks, heads])
            strips(e, ships.count * Armada.marks)
        }
        // Where a ship went down is marked for a moment, and again once it is over (Fight.toll).
        let over = fleet.toll(part)
        list(e, "fleetWreckVertex", "fleetWreckFragment", a.wrecks.map { var w = $0; if now - w.born > 1.5 { w.born = now - max(1.5 * over, 4.5 - (now - w.born), 0) }; return w })
        list(e, "fleetTrackVertex", "strokeFragment", a.runners.filter { $0.kind == .torpedo && $0.born <= a.clock }.map { r -> Dart in
            Dart(from: r.start, to: r.was + (r.at - r.was) * part, born: r.born, lands: clock, side: UInt32(r.side), kind: 0)
        }, each: 10)
        let bangs = a.bangs.filter { $0.born <= now }
        list(e, "fleetBangVertex", "fleetBangFragment", bangs.filter { [Armada.Bang.Kind.splash, .boil, .plume].map(\.rawValue).contains($0.kind) })
        // An arrow from one fleet to the other has no place in a picture of one.
        for x in near || optic == .satellite ? [] : fleet.plans.arrows {
            guard let points = buffer(Atlas.points(x.line, x.line)) else { continue }
            var sweep = x.sweep
            bind(e, "planVertex", "planFragment", [points])
            e.setVertexBytes(&sweep, length: MemoryLayout<Atlas.Sweep>.stride, index: 3)
            e.setFragmentBytes(&sweep, length: MemoryLayout<Atlas.Sweep>.stride, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: x.line.count * 2)
            guard x.filled > 0 else { continue }
            var filled = x.filled
            bind(e, "planVertex", "fleetFillFragment", [points])
            e.setVertexBytes(&sweep, length: MemoryLayout<Atlas.Sweep>.stride, index: 3)
            e.setFragmentBytes(&sweep, length: MemoryLayout<Atlas.Sweep>.stride, index: 1)
            e.setFragmentBytes(&filled, length: 4, index: 2)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: x.line.count * 2)
        }
        // On the chart smoke may not hide a ship.
        if optic == .strategic { list(e, "fleetGrainVertex", "strokeFragment", puffs, each: 3) }
        Pieces.draw(e, gpu, ships.indices.compactMap { i -> Piece? in
            let s = ships[i], r = navy.rigs[Int(s.rig)]
            guard s.state != .gone, s.under < 1.5 else { return nil }
            var p = Piece(r.craft, side: Int(s.side), at: at(s), head: way(s.headed, s.head), aim: SIMD2(cos(s.aim), sin(s.aim)), scale: r.scale, heat: s.heat, beat: s.beat, harm: s.gone > 0.02 ? 1 : min(max(1 - s.hull / r.hull, 0), 0.9))
            // Hundreds of men and what they cook and burn: a ship is warmer than the sea.
            if s.state != .sinks { p.flags |= 256 } else {
                // She settles, and then the sea closes over her from her stern, or from her bow (Craft.metal).
                p.lift = -1000 + (Armada.drowned(s) - 0.5) * (r.craft.size.x + 4)
                if i % 2 == 1 { p.flags |= 512 }
            }
            // Sails are braced to the wind, on whichever side it is.
            if r.drive == .sail { p.aim = FleetChart.brace(p.head, simd_normalize(fleet.sea.wind)) }
            return p
        }, look, inks)
        list(e, "fleetBangVertex", "fleetBangFragment", bangs.filter { [Armada.Bang.Kind.muzzle, .hit, .ram, .melee, .arrows, .launch].map(\.rawValue).contains($0.kind) })
        if optic != .strategic { whole(e, "fleetHazeFragment", [haze]) }
        // The camera has all smoke as one cloud, and the trails of missiles, which are none, by themselves.
        if optic == .satellite { list(e, "fleetPuffVertex", "fleetPuffFragment", puffs.filter { $0.kind == steam }) }
        list(e, "fleetDartVertex", "strokeFragment", a.shots.filter { $0.born <= clock && clock < $0.lands }.map { s in
            Dart(from: s.from, to: s.to, born: s.born, lands: s.lands, side: UInt32(s.side), kind: UInt32(s.kind.rawValue))
        })
        list(e, "blastVertex", optic == .strategic ? "blastFragment" : "craterFragment", bangs.enumerated().compactMap { k, b -> Atlas.Burst? in
            let kind: UInt32
            switch Armada.Bang.Kind(rawValue: b.kind) { case .burst: kind = 0; case .magazine: kind = 2; default: return nil }
            return Atlas.Burst(at: b.at, size: b.size, born: UInt32(max(b.born * 30, 0)), side: b.side, seed: UInt32(truncatingIfNeeded: Int(b.at.x * 16) &* 31 &+ Int(b.at.y * 16)) & 0xFFFF, kind: kind)
        })
        list(e, "fleetBangVertex", "fleetBangFragment", bangs.filter { $0.kind == Armada.Bang.Kind.flak.rawValue })
        Pieces.draw(e, gpu, a.runners.compactMap { r in FleetChart.flier(r, a.era, part, navy.metre, near: near) }, look, inks)
        if optic != .satellite { fleet.teller.draw(a.telling, a.dispatches, standards: a.admirals.map { $0.broken != nil ? nil : $0.flag.map { at(a.ships[$0]) } }, labels: fleet.labels, e, gpu, look) }
        if optic == .strategic, dawn < 1 || dusk > 0 { whole(e, "fleetVeilFragment", [], .veil) }
        e.endEncoding()

        guard optic == .strategic else { feed.take(cb, lab, picture, look, into: out); return }
        let last = cb.makeComputeCommandEncoder()!
        last.setComputePipelineState(gpu.pipeline("present")!)
        last.setTextures([picture, out, still], range: 0..<3)
        withUnsafeBytes(of: look) { last.setBytes($0.baseAddress!, length: $0.count, index: 0) }
        last.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        last.endEncoding()
    }

    /// The way a yard points: across the ship, and turned so that the wind fills its sail.
    private static func brace(_ head: SIMD2<Float>, _ wind: SIMD2<Float>) -> SIMD2<Float> {
        let half = head + wind * 1.0, l = simd_length(half)
        return l > 0.2 ? half / l : simd_normalize(head + SIMD2(-head.y, head.x) * 0.9)
    }
    /// `near`: for the camera, which is near enough for an aircraft to be small beside a ship, as it is.
    private static func flier(_ r: Armada.Runner, _ era: Era, _ part: Float, _ metre: Float, near: Bool) -> Piece? {
        var craft: Craft, wide: Float, lift: Float
        switch r.kind {
        case .fighter: (craft, wide, lift) = era == .jets ? (.jet, 9, 16) : (.fighter, 7, 14)
        case .bomber: (craft, wide, lift) = (.diveBomber, 8.5, r.phase == .attacks ? 9 : 17)
        case .torpedoBomber: (craft, wide, lift) = (.diveBomber, 9, r.phase == .attacks ? 3 : 12)
        case .jet: (craft, wide, lift) = (.strikeJet, 10, 15)
        case .helicopter: (craft, wide, lift) = (.liftHelicopter, 10, 7)
        case .spy: (craft, wide, lift) = era == .worldWar ? (.fighter, 7, 20) : (.spyDrone, 12, 24)
        case .missile: (craft, wide, lift) = (.missile, 3, 4)
        default: return nil
        }
        if near, r.kind != .missile { wide *= 0.45 }
        let d = (r.head - r.headed) / (2 * .pi), x = r.headed + (d - d.rounded()) * 2 * .pi * part, up = min(r.trail / 60, 1)
        return Piece(craft, side: Int(r.side), at: r.was + (r.at - r.was) * part, head: SIMD2(cos(x), sin(x)), lift: lift * (0.15 + 0.85 * up), scale: wide / (max(craft.size.y, craft == .missile ? 1.5 : 0) * metre) * (0.6 + 0.4 * up), heat: 0.8, beat: r.trail * 0.4)
    }

    private func target(_ cb: MTLCommandBuffer, _ t: MTLTexture, _ load: MTLLoadAction) -> MTLRenderCommandEncoder {
        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = t
        d.colorAttachments[0].loadAction = load
        d.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        d.colorAttachments[0].storeAction = .store
        return cb.makeRenderCommandEncoder(descriptor: d)!
    }
}
