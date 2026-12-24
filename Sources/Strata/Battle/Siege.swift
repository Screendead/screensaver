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
