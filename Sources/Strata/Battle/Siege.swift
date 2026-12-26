import Metal
import simd
import StrataCore

/// What a siege shows beside its men and its works: the engines, the ram, the belfries and the ladders, as the owner of Craft draws them.
final class Leaguer: Layer {
    let depth = Depth.men

    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) {
        let c = battle.command
        guard let siege = c.besieging else { return }
        let t = c.time
        var pieces: [Piece] = []
        for g in siege.engines {
            let crew = c.units[g.crew], manned = crew.report.men >= 0.3 * Float(crew.men), since = t - g.loosed
            // Its arm is loosed at every whole number, up at 0.09 (Craft.metal) while its stone leaves, a trebuchet's half as fast, and wound back before the next; a barrel is hot when it has fired.
            let up = (since * Float(Battle.rate) + look.part) / (g.craft == .trebuchet ? 2 : 1), winds = min(max(since / max(g.next - g.loosed, 1), 0), 1)
            pieces.append(Piece(g.craft, side: 0, at: g.at, head: g.head, scale: 1.25, heat: g.craft == .bombard || g.craft == .mortar ? max(1.5 - since * 0.8, 0.15) : 0,
                                beat: Float(g.shots) + (up < 1 ? 0.09 * max(up, 0) : 0.09 + 0.89 * winds), harm: g.burnt.map { min((t - $0) / 0.8, 1) } ?? (manned ? 0 : 0.5)))
        }
        for (i, u) in c.units.enumerated() where u.side == 0 && u.report.men >= 1 {
            guard let craft = siege.craft(of: i) else { continue }
            let to = simd_normalize(u.face + SIMD2(1e-4, 0))
            // What they bring is seen coming from far off.
            // On the map; a camera has them nearer what they are: a belfry is a little higher than the wall it is made for.
            let near = look.optic != Optic.strategic.number
            pieces.append(Piece(craft, side: 0, at: u.report.at + to * (craft == .ladder ? 0 : 6), head: to, scale: craft == .ladder ? 2.4 : craft == .siegeTower && near ? 0.62 : near ? 1.3 : 2, beat: Siege.swing(look.time)))
        }
        // A ladder that is up lies on its wall. Thrown down, it goes over backwards and lies in the ditch.
        for (l, dropped) in zip(siege.ladders, siege.dropped) {
            let w = c.works[l.x], along = simd_normalize(w.b - w.a), over = dropped < 0 ? 0 : min((t - dropped) / 0.5, 1), half = simd_distance(w.a, w.b) / 2
            if w.width > 8 { pieces.append(Piece(.siegeTower, side: 0, at: w.a - along * 4, head: along, scale: 2, harm: over)) }
            else if w.stands > 0 || dropped >= 0 { pieces.append(Piece(.ladder, side: 0, at: w.a + along * half * (1 - 2 * over * over), head: along, scale: 1.8)) }
        }
        for w in siege.wrecks { pieces.append(Piece(w.craft, side: 0, at: w.at, head: w.head, scale: 2, harm: min((t - w.since) / 0.8, 1))) }
        Pieces.draw(e, gpu, pieces, look, c.houses.map(\.ink))
    }
}

/// A wall coming down, or a mine going up: stone thrown out, dust rolling over the ditch, for as long as it hangs there.
final class Breaches: Layer {
    let depth = Depth.air
    /// As Works.metal has it: where, which way the wall ran, half its length, the tick, and whether it was a mine (1) or part of one (2).
    struct Fallen { var at: SIMD2<Float>, way: SIMD2<Float>, half: Float, born: Float, mine: Float, seed: Float }

    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) {
        guard let siege = battle.command.besieging else { return }
        // Its dust is gone within half a minute.
        let falls = siege.falls.filter { Float(battle.n - $0.tick) < 25 * battle.pace }.enumerated().map { Fallen(at: $1.at, way: $1.way, half: $1.half, born: Float($1.tick), mine: $1.mine ? 1 : $1.quiet ? 2 : 0, seed: Float($0)) }
        guard !falls.isEmpty else { return }
        var look = look, out = SIMD2<Float>(battle.command.field.stronghold!.at)
        e.setRenderPipelineState(gpu.shape("breachVertex", "breachFragment", Board.light))
        falls.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 0) }
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
        e.setVertexBytes(&out, length: 8, index: 2)
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: falls.count)
    }
}

extension Battle {
    /// What a display looks at, where that is not the whole field: a siege is seen whole while the lines are dug, and from nearer and nearer as the storm comes on.
    /// `nearest`: as it is then.
    func framed(_ part: Float, shape: Double, nearest: Bool = false) -> (SIMD2<Double>, Double)? {
        guard let hold = command.field.stronghold else { return glide?.at(seconds + part / pace, shape) }
        let field = SIMD2<Double>(command.field.size), whole = min(field.x, field.y * shape) * 0.985, reach = Double(hold.reach)
        let near = min(max(2 * (reach + 110) * shape, 2 * reach + 620), whole), t = Double(command.time) + (Double(part) - 1) / Double(Battle.rate)
        let x = nearest ? 1 : min(max((t - 0.3 * Double(Siege.day)) / Double(Siege.dawn - 4 - 0.3 * Siege.day), 0), 1), close = x * x * (3 - 2 * x), across = whole + (near - whole) * close
        // The place and whoever lies before it, as far as the field goes.
        // As far towards him as leaves all of the place in the picture.
        let half = SIMD2(across, across / shape) / 2, way = SIMD2<Double>(hold.out), room = (half - reach - 50) / simd_max(simd_abs(way), SIMD2(repeating: 1e-3))
        let middle = SIMD2<Double>(hold.at) + way * min(max(room.min(), 0), 150)
        let at = simd_clamp(field / 2 + (middle - field / 2) * close, half, simd_max(field - half, half))
        return (at, across)
    }
    /// What the satellite's camera hangs over from first to last: the whole field, or as near as leaves all that is fought for in the picture.
    func overhead(_ shape: Double) -> (SIMD2<Double>, Double)? {
        if command.besieging != nil { return framed(1, shape: shape, nearest: true) }
        guard let first = command.scenes.first else { return nil }
        let low = command.scenes.reduce(first, simd_min), high = command.scenes.reduce(first, simd_max), room = SIMD2<Double>(high - low) + SIMD2(320, 260)
        let field = SIMD2<Double>(command.field.size), across = min(max(room.x, room.y * shape), min(field.x, field.y * shape) * 0.985), half = SIMD2(across, across / shape) / 2
        return (simd_clamp(SIMD2<Double>(low + high) / 2, half, field - half), across)
    }
}
