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
            // Its arm is loosed at every whole number, and wound back before the next; a barrel is hot when it has fired.
            pieces.append(Piece(g.craft, side: 0, at: g.at, head: g.head, scale: 1.25, heat: g.craft == .bombard || g.craft == .mortar ? max(1.5 - since * 0.8, 0.15) : 0,
                                beat: Float(g.shots) + min(max(since / max(g.next - g.loosed, 1), 0), 0.98), harm: manned ? 0 : 0.5))
        }
        for (i, u) in c.units.enumerated() where u.side == 0 && u.report.men >= 1 {
            guard let craft = siege.craft(of: i) else { continue }
            let to = simd_normalize(u.face + SIMD2(1e-4, 0))
            pieces.append(Piece(craft, side: 0, at: u.report.at + to * (craft == .ladder ? 0 : 6), head: to, scale: 1.25, beat: t * 0.7))
        }
        // A ladder that is up lies on its wall.
        for l in siege.ladders where c.works[l.x].stands > 0 && c.works[l.x].width < 8 {
            let w = c.works[l.x]
            pieces.append(Piece(.ladder, side: 0, at: (w.a + w.b) / 2, head: simd_normalize(w.b - w.a), scale: 1.25))
        }
        Pieces.draw(e, gpu, pieces, look, c.houses.map(\.ink))
    }
}

extension Battle {
    /// What a display looks at, where that is not the whole field: a siege is seen whole while the lines are dug, and from nearer and nearer as the storm comes on. `steady`: from as near as it comes, all the while.
    func framed(_ part: Float, shape: Double, steady: Bool = false) -> (SIMD2<Double>, Double)? {
        guard let hold = command.field.stronghold else { return nil }
        let field = SIMD2<Double>(command.field.size), whole = min(field.x, field.y * shape) * 0.985, reach = Double(hold.reach)
        let near = min(max(2 * (reach + 110) * shape, 2 * reach + 620), whole), t = Double(command.time) + (Double(part) - 1) / Double(Battle.rate)
        let x = min(max((t - 0.3 * Double(Siege.day)) / Double(Siege.dawn - 4 - 0.3 * Siege.day), 0), 1), close = steady ? 1 : x * x * (3 - 2 * x), across = whole + (near - whole) * close
        // The place and whoever lies before it, as far as the field goes.
        // As far towards him as leaves all of the place in the picture.
        let half = SIMD2(across, across / shape) / 2, way = SIMD2<Double>(hold.out), room = (half - reach - 50) / simd_max(simd_abs(way), SIMD2(repeating: 1e-3))
        let middle = SIMD2<Double>(hold.at) + way * min(max(room.min(), 0), 150)
        let at = simd_clamp(field / 2 + (middle - field / 2) * close, half, simd_max(field - half, half))
        return (at, across)
    }
}
