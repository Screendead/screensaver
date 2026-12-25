import Foundation
import simd

extension Command {
    /// Whether the country between two places leaves one in view of the other, by squares of the staff's map.
    private func view(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        if field.setting != nil { return field.unwalled(a, b) }
        let n = Int(simd_distance(a, b) / Float(Field.square))
        guard n > 1 else { return true }
        let from = lie.height[lie.square(a)] + 4, to = lie.height[lie.square(b)] + 4
        for k in 1..<n { let t = Float(k) / Float(n); if lie.height[lie.square(a + (b - a) * t)] > from + (to - from) * t { return false } }
        return true
    }
    /// Troops in the trees who neither fight nor fire nor charge are hard to find.
    private func hides(_ u: Unit) -> Bool {
        u.report.engaged < 0.02 && !u.charges && (u.target == nil || u.holdsFire) && (field.cover[field.index(u.report.at)] > 0.35 || field.setting != nil && field.bared(u.report.at) < 0.7)
    }

    /// What a side sees of the others now. What it loses sight of it remembers where it was.
    func look(_ s: Staff) {
        let bit = UInt8(1) << s.side
        s.own.removeAll(keepingCapacity: true)
        for i in units.indices where units[i].side == s.side && units[i].report.men >= 1 && !units[i].phantom {
            let at = units[i].report.at, high = min(max(lie.prominence[lie.square(at)], 0), 25)
            s.own.append(Own(at: at, half: units[i].extent.y, sight: units[i].drill.sight * (1 + 0.02 * high), unit: i))
        }
        let eyes = skies?.eyes(s.side) ?? []
        for j in units.indices where units[j].side != s.side {
            units[j].seenBy &= ~bit
            guard units[j].report.men >= 1, !beaten[units[j].side], !units[j].aboard else { s.sightings[j].strength = 0; continue }
            let e = units[j], there = e.report.at, secret = e.colours != e.side, hidden = hides(e), close = e.drill.hides
            var seen = false, near = Float.infinity
            for o in s.own {
                let d = o.at - there, far = (d * d).sum()
                near = min(near, far)
                guard !seen, !secret else { continue }
                // Light troops are the ones who find what hides; their sight is the longest.
                let sight = hidden ? (o.sight > 300 ? close * 1.6 : close) : o.sight
                if far < sight * sight, far < 2500 || view(o.at, there) { seen = true }
            }
            // From above no hill is in the way, only leaves.
            if !seen, !secret { for o in eyes { let sight = hidden ? o.close : o.sight; if simd_distance_squared(o.at, there) < sight * sight { seen = true; break } } }
            // A stranger in the right colours is found out only by those he brushes past.
            if secret, near < 26 * 26, dice.uniform() < 0.06 { units[j].colours = e.side; seen = true }
            if e.phantom, near < 48 * 48 { s.sightings[j].empty = true }
            if s.sightings[j].empty { s.sightings[j].strength = 0; if seen { units[j].seenBy |= bit }; continue }
            if seen {
                units[j].seenBy |= bit
                s.sightings[j] = Sighting(at: there, face: e.face, strength: e.phantom ? Float(e.men) / 500 : e.strength, time: time)
            }
        }
        s.known.removeAll(keepingCapacity: true)
        for j in units.indices where s.sightings[j].strength > 0 && time - s.sightings[j].time < 120 {
            let g = s.sightings[j]
            s.known.append(Known(at: g.at, face: g.face, strength: g.strength, time: g.time, unit: j, arm: units[j].arm))
        }
    }

    /// How much a sighting still counts for: a report ages.
    @inline(__always) func weight(_ g: Sighting) -> Float { g.strength > 0 ? g.strength / (1 + (time - g.time) * (time - g.time) / 1600) : 0 }

    /// Takes the units' reports together, by corps and for the army.
    func gather(_ s: Staff) {
        var at = SIMD2<Float>(), all: Float = 0
        for c in s.corps.indices {
            var sum = SIMD2<Float>(), strength: Float = 0, nerve: Float = 0, engaged: Float = 0, spread: Float = 0
            for i in s.corps[c].units {
                let r = units[i].report, w = units[i].strength
                sum += r.at * w
                strength += w
                nerve += r.nerve * w
                engaged += r.engaged * w
            }
            let w = max(strength, 1e-3)
            if strength > 0 { s.corps[c].at = sum / w }
            for i in s.corps[c].units { spread += simd_distance(units[i].report.at, s.corps[c].at) * units[i].strength }
            (s.corps[c].strength, s.corps[c].nerve, s.corps[c].engaged, s.corps[c].spread) = (strength, nerve / w, engaged / w, spread / w)
            s.corps[c].met = s.corps[c].engaged > 0.03 || s.corps[c].met && s.corps[c].engaged > 0.004
            if !s.corps[c].phantom { at += sum; all += strength }
        }
        if all > 0 { s.at = at / all }
        s.strength = all
        var foes: Float = 0, there = SIMD2<Float>(), spread: Float = 0
        for g in s.sightings { let w = weight(g); foes += w; there += g.at * w }
        if foes > 0.01 { s.foesAt = there / foes } else { s.foesAt = SIMD2<Float>(field.size) - s.at }
        for g in s.sightings { spread += simd_distance(g.at, s.foesAt) * weight(g) }
        (s.foes, s.foesSpread, s.mostFoes) = (foes, spread / max(foes, 0.01), max(s.mostFoes, foes))
    }

    func chart(_ s: Staff) {
        s.chart.clear()
        for u in units where u.side == s.side && u.report.men >= 1 && !u.phantom { s.chart.put(0, u.report.at, u.strength) }
        for j in units.indices {
            let w = weight(s.sightings[j])
            guard w > 0.01 else { continue }
            s.chart.put(2, s.sightings[j].at, w)
            if units[j].drill.range > 0 { s.chart.put(4, s.sightings[j].at, w * (units[j].arm == .guns ? 3 : 1)) }
        }
        s.chart.spread()
        s.held = holds(s.side)
    }
}
