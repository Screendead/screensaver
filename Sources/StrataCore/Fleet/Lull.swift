import simd

/// What there is nothing to see in while two fleets come on, or while planes are on their way, is left out: the picture goes dark, the fight goes on behind it by longer strides, and the
/// light comes back shortly before anybody can strike.
extension Armada {
    /// In seconds of whoever looks on: how long there is light at the least after the last word, and for how long nothing may be about to happen if it is to go, the first time and any
    /// other; and how long before it does the light is back.
    private static let stays: [Float] = [18, 45], worth: [Float] = [26, 40], before: Float = 8

    mutating func lull(_ rigs: [Rig]) {
        if telling.over > time || !held.isEmpty || dim.y >= 1 { lit = time }
        if dim.y >= 1 { cuts = 1 }
        let secs = dim.y > 0 ? Armada.before : time > lit + Armada.stays[cuts] ? Armada.worth[cuts] : .infinity
        let idle = victor == nil && telling.over < time && secs < .infinity && calm(rigs, secs * navy.life)
        dim = SIMD2(dim.y, simd_clamp(dim.y + (idle ? 1 : -1) / 24, 0, 1))
        haste = dim.x >= 1 && idle ? 1 : navy.life
    }
    /// Whether nobody can strike at anybody for so many seconds of the fight to come, and nobody goes down or takes off.
    private func calm(_ rigs: [Rig], _ secs: Float) -> Bool {
        // Two of a fleet that touch, or a scout who is shot at, are not missed.
        let trifles = [Bang.Kind.ram, .splash, .flak, .plume, .hit].map(\.rawValue)
        guard bangs.allSatisfy({ trifles.contains($0.kind) }), !(era == .jets || era == .drones) || !admirals.contains(where: { $0.fires > clock && $0.fires < clock + secs }),
              !sorties.contains(where: { $0.fighters + $0.bombers + $0.torpedoes > 0 && $0.next < clock + secs }) else { return false }
        for r in runners where r.kind != .none {
            switch r.phase {
            case .climbs, .attacks: return false
            case .forms, .returns, .circles: break
            case .goes:
                // How far short of his goal he strikes. An interceptor goes for something that is in the air already.
                let short: Float
                switch r.kind {
                case .spy, .helicopter: continue
                case .interceptor: return false
                case .jet: short = 235
                case .fighter, .bomber, .torpedoBomber: short = 135
                default: short = 0
                }
                let to = short == 0 && ships.indices.contains(Int(r.target)) ? ships[Int(r.target)].at : r.to
                if simd_distance(r.at, to) - short < secs * max(r.speed, 20) { return false }
            }
        }
        guard !ships.contains(where: { $0.state == .sinks && $0.gone < Armada.under }) else { return false }
        let all = ships.indices.filter(fights), reach = rigs.map { r in (0..<r.guns.count).map { r.guns[$0] }.reduce(r.long) { $1.kind == .flak || $1.kind == .shield ? $0 : max($0, $1.range) } }
        for i in all where ships[i].side == 0 { for j in all where ships[j].side == 1 {
            let a = ships[i], b = ships[j], o = b.at - a.at, far = simd_length(o), to = o / max(far, 1), closes = simd_dot(heading(a.head) * a.speed - heading(b.head) * b.speed, to)
            // They may turn towards each other at any moment.
            if far - max(reach[Int(a.rig)], reach[Int(b.rig)]) < secs * max(closes, 0.35 * (rigs[Int(a.rig)].speed + rigs[Int(b.rig)].speed)) { return false }
        } }
        return true
    }
}
