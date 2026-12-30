import simd

// What there is to hear of a fight at sea. Whatever flashes, strikes or splashes is heard because it is seen, and when it is seen: sound and picture are made of the same records (`bangs`,
// `shots`), so that neither can run ahead of the other. Nobody who fires or strikes says anything of it himself.
extension Armada {
    /// How long before it is seen a flash is told of, if it is bound to come, as a broadside's second gun is with its first: earphones without a wire take a fifth of a second to make a sound.
    private static let ahead: Float = 0.3

    /// Once a tick is over and all of it is known. `new`: the first of the `bangs` that it added.
    mutating func sound(_ sea: Sea, _ rigs: [Rig], new: Int) {
        func add(_ s: Din.Sound, _ at: SIMD2<Float>, power: Float = 1, many: Float = 1, whose: Int = 0, moment: Float = -1, size: Float = 0, flight: Float = 0) {
            din.add(s, at: simd_clamp(at / sea.size, .zero, SIMD2(1, 1)), power: power, many: many, whose: whose, moment: moment, size: size, flight: flight)
        }
        // While this tick is shown the picture goes from the last one's second to its own.
        let from = Float(n - 1) / 30, due = bangs.enumerated().filter { k, b in b.born <= time + Armada.ahead && (k >= new || b.born > from + Armada.ahead) }.compactMap { _, b in voice(b).map { (b: b, says: $0) } }
        for (k, x) in due.enumerated() {
            // Of what goes up at once in one place the largest is heard: a hull stove in, and not the water about it.
            if due.enumerated().contains(where: { j, o in j != k && o.b.born == x.b.born && simd_distance(o.b.at, x.b.at) < 2 && (o.b.size, -j) > (x.b.size, -k) }) { continue }
            // A burst opens somewhere in the tick after its own (Blast.metal).
            let opens: Float = x.b.kind == Bang.Kind.burst.rawValue || x.b.kind == Bang.Kind.magazine.rawValue ? 0.5 : 0
            add(x.says, x.b.at, power: x.b.light == 1 ? 0.5 : 1, whose: Int(x.b.gun), moment: (x.b.born - from) * 30 + opens, size: x.b.size)
        }
        // Arrows as they leave the string and, told of in the tick before while they are still in the air, as they come down; and guns too small for a flash,
        // whose streaks are seen.
        let tick = clock - clocked
        for s in shots where s.kind == .arrows && s.lands > clock && s.lands <= clock + tick { add(.arrowfall, s.to, power: 0.3, moment: 1 + (s.lands - clock) / tick) }
        for s in shots where s.born > clocked && s.born <= clock {
            if s.kind == .arrows { add(.arrows, s.from, power: 0.3, flight: (s.lands - s.born) / tick) }
            if s.kind == .flak { add(.automatic, s.from, power: 0.4, whose: Int(s.by) + 1, moment: (s.born - clocked) / tick) }
        }
        if n % 6 == 0 { for (i, s) in ships.enumerated() where Int(s.held) > i { add(.clash, s.at, power: 0.35, many: 60) } }

        // What goes on and on is said anew in every tick.
        for q in squads where q.left > 0 {
            let rig = rigs[Int(ships[q.lead].rig)]
            add(rig.drive == .oars ? .oars : rig.drive == .sail ? .timber : .engine, q.at, power: 0.15 + 0.35 * ships[q.lead].speed / rig.speed, many: Float(q.left))
        }
        add(.sea, sea.size / 2, power: 0.35)
        if rigs[0].drive == .sail { add(.wind, sea.size / 2, power: 0.3) }
        if let worst = ships.filter({ $0.state != .gone }).max(by: { $0.fire < $1.fire }), worst.fire > 0.3 { add(.fire, worst.at, power: worst.fire * 0.6) }
        for k in sorties.indices.suffix(40) {
            guard let r = runners.first(where: { $0.kind.rawValue >= Runner.Kind.fighter.rawValue && Int($0.group) == k % 256 && $0.born <= clock }) else { continue }
            add(r.kind == .helicopter ? .rotor : era == .jets ? .jet : era == .drones ? .drone : .propeller, r.at, power: 0.4, many: Float(min(sorties[k].sent, 12)), whose: k + 1)
        }
    }

    /// What a thing that is seen sounds like. Signs, which are only on the map, and the water that closes over a ship make no sound.
    private func voice(_ b: Bang) -> Din.Sound? {
        let timber = era.number <= Era.powder.number
        switch Bang.Kind(rawValue: b.kind)! {
        case .muzzle: return timber ? .cannon : .gun
        case .launch: return .launch
        case .hit: return timber ? .crash : .blast
        case .ram: return .crash
        case .splash: return .splash
        case .burst, .flak: return .blast
        case .plume: return .bomb
        case .magazine: return .magazine
        case .boil, .melee, .arrows: return nil
        }
    }
}
