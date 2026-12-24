import simd

extension Skies {
    /// What there is to hear of the last tick: whatever flies for as long as it does, and what shoots and bursts up there. What comes down on the ground is a Strike,
    /// and is heard as one.
    package func sound(_ d: inout Din, _ c: Command) {
        let size = SIMD2<Float>(c.field.size)
        func at(_ p: SIMD2<Float>) -> SIMD2<Float> { p / size }
        // A flight sounds as one, but whoever has left his place as himself.
        for g in s.flights {
            let all = s.flyers.filter { $0.flight == g.id && $0.flies }
            guard let first = all.first, !out(c, first.now.at, by: 260) else { continue }
            let middle = all.reduce(SIMD2<Float>()) { $0 + $1.now.at } / Float(all.count), many = Float(all.count), hard = min(all.map { $0.now.pace }.max()! / max(first.make.fast, 1), 1), far = 1 / (1 + all.map(\.now.lift).min()! / 260)
            switch g.craft {
            case .biplane, .fighter, .diveBomber, .heavyBomber, .transport, .spyDrone, .loiterer:
                d.add(.propeller, at: at(middle), power: (0.35 + 0.65 * hard) * far * (g.craft == .spyDrone || g.craft == .loiterer ? 0.4 : 1), many: many * (g.craft == .heavyBomber ? 4 : 1), whose: g.id)
            case .jet, .strikeJet, .strategicBomber: d.add(.jet, at: at(middle), power: 0.4 + 0.6 * hard * far, many: many, whose: g.id)
            case .gunship, .liftHelicopter: d.add(.rotor, at: at(middle), power: 0.9, many: many, whose: g.id)
            case .quadcopter: d.add(.drone, at: at(middle), power: 0.35 + 0.65 * hard, many: many, whose: g.id)
            default: break
            }
            for f in all where f.craft == .diveBomber && f.state == .dive { d.add(.siren, at: at(f.now.at), power: min(0.4 + f.clock * 0.4, 1), whose: f.id) }
        }
        for f in s.flyers where f.craft == .missile && f.clock < 1.5 * Skies.dt { d.add(.launch, at: at(f.now.at), power: 0.8) }
        for f in s.flyers where f.state == .fall { d.add(.propeller, at: at(f.now.at), power: 0.6, whose: f.id) }
        // All that is fired up there and up at it sounds as one from each part of the field.
        var fired: [Int: (at: SIMD2<Float>, many: Float, flak: Float)] = [:]
        for p in puffs {
            let q = at(p.a), cell = Int(q.y * 6) * 16 + Int(q.x * 8)
            switch p.kind {
            case .tuft: fired[cell, default: (q, 0, 0)].flak += 1
            case .tracer: fired[cell, default: (q, 0, 0)].many += p.size < 1 ? 0.4 : 1
            case .pop: d.add(.blast, at: q, power: min(0.25 + p.size / 20, 1))
            default: break
            }
        }
        for (_, f) in fired.sorted(by: { $0.key < $1.key }) {
            if f.many > 0 { d.add(.automatic, at: f.at, power: 0.4, many: f.many) }
            if f.flak > 0 { d.add(.gun, at: f.at, power: 0.3, many: f.flak) }
        }
        // The large ones are heard to come for their last second. Where they burst the soldiers hear them, and count them with every other burst.
        for b in s.drops where b.kind != .chute && b.size > 18 && b.lands - s.ticks == 6 { d.add(.incoming, at: at(b.to), power: 0.6) }
    }
}
