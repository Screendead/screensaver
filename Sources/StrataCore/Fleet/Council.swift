import Foundation
import simd

extension Armada {
    /// The first orders of a side, before anybody has seen anybody: on, slowly, with eyes ahead.
    mutating func assemble(_ s: Int, _ sea: Sea) {
        let gate = sea.gates[s], left = leftOf(gate.face), navy = navy
        admirals[s].flag = squads.first { $0.side == s && ($0.duty == .carriers && era != .drones || $0.duty == .line) }.map { $0.first + ($0.form == .ahead && $0.count > 4 ? 2 : 0) }
        for q in squads.indices where squads[q].side == s {
            let at = squads[q].at, sq = squads[q]
            var o = Order(act: .stand, pace: navy.rigs[0].drive == .oars ? 0.3 : era == .greatWar ? 0.2 : 0.24)
            switch sq.duty {
            case .scouts: o = Order(act: .scout, route: Array(sea.way(at, gate.at + gate.face * sea.size.x * 0.62 + left * dice.uniform(-90, 90)).dropFirst()))
            case .screen: o = Order(act: .screen)
            case .hunters: o = Order(act: .lurk, route: Array(sea.way(at, gate.at + gate.face * sea.size.x * 0.5 + left * dice.uniform(-130, 130)).dropFirst()))
            case .carriers where era == .worldWar || era == .jets: o = Order(act: .course, route: [at + gate.face * 120 + left * 40, at + gate.face * 150 + left * (at.y > sea.size.y / 2 ? -1 : 1) * 300 * (gate.face.x > 0 ? 1 : -1)], pace: 0.55)
            case .line where sq.form == .ahead && q > 0 && squads[q - 1].side == s && squads[q - 1].duty == .line: o = Order(act: .follow, target: q - 1)
            default: o.route = Array(sea.way(at, at + gate.face * 340).dropFirst())
            }
            squads[q].order = o
        }
        // Those who can fly send somebody to look.
        if era == .worldWar || era == .drones || era == .jets, let home = squads.first(where: { $0.side == s && ($0.duty == .screen || $0.duty == .line) })?.first {
            let many = era == .worldWar ? 5 : 2
            for k in 0..<many {
                let a = (Float(k) - Float(many - 1) / 2) * 0.34, way = SIMD2(gate.face.x * cos(a) - gate.face.y * sin(a), gate.face.y * cos(a) + gate.face.x * sin(a))
                send(Sortie(side: s, errand: .search, home: min(home + k, ships.count - 1), fighters: 1, bombers: 0, torpedoes: 0, next: 1 + Float(k) * 0.7, leaves: 0, to: gate.at + way * sea.size.x * (era == .worldWar ? 0.95 : 0.72)))
            }
        }
    }

    /// Where a side believes the other's great ships to be, which way they go, and whether that is more than a guess.
    private func belief(_ s: Int, _ sea: Sea) -> (at: SIMD2<Float>, face: SIMD2<Float>, sure: Bool) {
        let seen = ships.indices.filter { Int(ships[$0].side) != s && fights($0) && ships[$0].heard >= 0 && ships[$0].under < 0.5 && squads[Int(ships[$0].squad)].duty != .scouts }, gate = sea.gates[1 - s]
        guard seen.count > 1 else { return (gate.at + gate.face * 190, gate.face, false) }
        let at = seen.reduce(SIMD2<Float>()) { $0 + ships[$1].known } / Float(seen.count), face = seen.reduce(SIMD2<Float>()) { $0 + heading(ships[$1].head) }
        return (at, simd_length(face) > 0.1 ? simd_normalize(face) : gate.face, true)
    }

    /// All that this admiral could do, as his age went to sea.
    func options(_ s: Int, _ sea: Sea, opening: Bool) -> [Option] {
        let foe = belief(s, sea), mine = squads.indices.filter { squads[$0].side == s && squads[$0].left > 0 }, theirs = squads.indices.filter { squads[$0].side != s && squads[$0].left > 0 }
        func all(_ d: Duty) -> [Int] { mine.filter { squads[$0].duty == d } }
        guard let main = all(.line).first ?? all(.carriers).first ?? mine.first(where: { squads[$0].duty != .scouts }) ?? mine.first else { return [] }
        let at = squads[main].at, d = foe.at - at, far = max(simd_length(d), 1), axis = d / far, left = leftOf(axis), now = clock
        func way(_ q: Int, _ stops: SIMD2<Float>...) -> [SIMD2<Float>] {
            var out: [SIMD2<Float>] = [], from = squads[q].at
            for p in stops {
                var to = simd_clamp(p, SIMD2(70, 70), sea.size - 70)
                for _ in 0..<30 where sea.depth(at: to) < sea.draught * 1.8 { to += sea.seaward(to) * 12 }
                out += sea.way(from, to).dropFirst()
                from = to
            }
            return out
        }
        let wings = all(.wing), reserve = all(.reserve), scouts = all(.scouts)
        let l = wings.max { simd_dot(squads[$0].at - at, left) < simd_dot(squads[$1].at - at, left) }, r = wings.filter { $0 != l }.first
        func edge(_ d: SIMD2<Float>) -> String { abs(d.x) > abs(d.y) ? (d.x < 0 ? "the west" : "the east") : d.y < 0 ? "the north" : "the south" }
        // Only one of the two can afford to wait to be attacked, or nobody would fight.
        let waits = s == Int(seed % 2)
        var out: [Option] = []
        func add(_ name: String, _ words: String, kind: Scheme.Kind = .strike, main m: Int? = nil, _ orders: [(Int, Order)], fires: Float = 0, sorties: [Sortie] = [], veils: Bool = false) {
            var o = Option(name: name, words: words, orders: orders.filter { mine.contains($0.0) }.map { Told(squad: $0.0, order: $0.1) }, kind: kind, main: m ?? main, fires: fires, sorties: sorties, veils: veils)
            let q = o.main, route = o.orders.first { $0.squad == q }?.order.route ?? [], end = o.orders.first { $0.squad == q }?.order
            // Where aircraft go is what matters of those that send them.
            if !sorties.isEmpty, q == all(.carriers).first { o.way = [squads[q].at, (squads[q].at + foe.at) / 2 + left * (110 + 45 * Float(out.count % 3)), foe.at]; for k in o.sorties.indices where o.sorties[k].errand == .strike { o.sorties[k].via = o.way[1] }; o.sets = sorties.filter { $0.errand == .strike }.map(\.leaves).min() ?? 0; out.append(o); return }
            o.way = [squads[q].at] + route + (end?.act == .stand || end?.act == .lurk || end?.act == .land || end?.act == .course ? [] : [foe.at])
            out.append(o)
        }

        switch era {
        case .bronze, .antiquity, .medieval:
            if !opening, mine.contains(where: { squads[$0].loose && squads[$0].duty != .scouts }) || gap < 300 { return [] }
            let v = reserve.first, line = far * 0.55
            func on(_ q: Int?, _ off: Float, _ pace: Float = 0.62, hour: Float = 0) -> [(Int, Order)] {
                q.map { [($0, Order(act: .charge, route: far > 330 ? way($0, at + axis * line + left * off) : [], hour: hour, pace: min(pace * 1.3, 1)))] } ?? []
            }
            func round(_ q: Int?, _ hand: Float, _ wide: Float = 330, hour: Float = 0) -> [(Int, Order)] {
                q.map { [($0, Order(act: .charge, route: far < 420 ? [] : way($0, at + axis * far * 0.4 + left * hand * wide, foe.at + left * hand * wide * 0.72 - axis * 20), hour: hour, pace: 0.92))] } ?? []
            }
            let after = on(v, 0, 0.62, hour: now + 24)
            add("through", era == .medieval ? "Bear down on them with the wind." : "Straight through their line.", on(main, 0).map { q, o in var o = o; o.target = theirs.first { squads[$0].duty == .line } ?? -1; return (q, o) } + on(l, 250) + on(r, -250) + after)
            add("round left", "Go round them by \(edge(left)).", kind: .flank, main: l, on(main, 0, 0.4) + round(l, 1) + on(r, -230, 0.45) + on(v, 180, 0.7, hour: now + 12))
            add("round right", "Go round them by \(edge(-left)).", kind: .flank, main: r, on(main, 0, 0.4) + round(r, -1) + on(l, 230, 0.45) + on(v, -180, 0.7, hour: now + 12))
            if waits { add("crescent", era == .medieval ? "Chain the great ships. Let them come." : "Let them in. Then close the ring.", kind: .hold,
                [(main, Order(act: .stand, route: far > 500 ? way(main, at + axis * 60) : [], pace: 0.4))] + round(l, 1, 250, hour: now + 40) + round(r, -1, 250, hour: now + 40) + [(v ?? main, Order(act: v == nil ? .stand : .charge, hour: v == nil ? 0 : now + 46))].filter { $0.0 != main }) }
            // An island that lies about half way, near the line they must take, hides a squadron.
            if opening, let v, let isle = sea.isles.filter({ let p = $0.at - at; let x = simd_dot(p, axis); return x > far * 0.2 && x < far * 0.62 && abs(simd_dot(p, left)) < 420 }).min(by: { abs(simd_dot($0.at - at, left)) < abs(simd_dot($1.at - at, left)) }) {
                let hide = isle.at - axis * (isle.half + 55), side: Float = simd_dot(isle.at - at, left) > 0 ? 1 : -1
                add("ambush", "Hide behind \(sea.labels[sea.isles.firstIndex { $0.at == isle.at }!].name) until they pass.", kind: .flank, main: v, [(v, Order(act: .lurk, route: way(v, hide), pace: 1))] + [(main, Order(act: .stand, pace: 0.4))] + on(side > 0 ? r : l, -side * 240, 0.4, hour: now + 22) + on(side > 0 ? l : r, side * 200, 0.4, hour: now + 26))
            }
        case .powder:
            if !opening, all(.line).contains(where: { squads[$0].loose }) { return [] }
            let lines = all(.line), foes = theirs.filter { squads[$0].duty == .line }, side: Float = simd_dot(at - foe.at, leftOf(foe.face)) > 0 ? 1 : -1, fire = all(.fire)
            func t(_ k: Int) -> Int { foes.isEmpty ? -1 : foes[min(k, foes.count - 1)] }
            let burn = fire.map { ($0, Order(act: .charge, target: t(1), hour: now + 42)) }, frigates = scouts.map { ($0, Order(act: .scout)) }
            // Across the way they come: with no more wind ahead than a sail will bear, and to where there is sea.
            let across = [left, -left].max { a, b in
                func room(_ d: SIMD2<Float>) -> Float { let p = at + axis * 60 + d * 420; return (sea.inside(p, 90) && sea.clear(at, p) ? 1 : 0) + simd_dot(d, simd_normalize(sea.wind)) * 0.6 }
                return room(a) < room(b)
            }!
            func line(_ lead: Order, _ from: Int = 0) -> [(Int, Order)] { lines.dropFirst(from).enumerated().map { k, q in (q, k == 0 ? lead : Order(act: .follow, target: lines[from + k - 1])) } }
            let rest = burn + frigates
            let windward = simd_dot(-sea.wind, d) < 0
            add("gauge", windward ? "We have the wind. Line against line." : "Line against line. Fire at their masts.", line(Order(act: .abeam, target: t(0), range: 88)) + rest)
            // Nobody sails up the wind through a line, or round its head: that is for whoever can bear down on them.
            let abreast = d - foe.face * simd_dot(d, foe.face), down = simd_length(abreast) > 40 ? simd_dot(simd_normalize(abreast), simd_normalize(sea.wind)) > -0.2 : windward
            if lines.count > 1, down, !foes.contains(where: { squads[$0].loose }) {
                add("break", "Cut their line in two places.", [(lines[0], Order(act: .pierce, target: t(1)))] + line(Order(act: .pierce, target: t(0)), 1) + rest)
                // Only as long as the head of their line can still be rounded.
                if let f = foes.first, simd_dot(ships[squads[lines[0]].lead].at - ships[squads[f].lead].at, heading(squads[f].face)) > 120 { add("double", "Take their first ships from both sides.", kind: .flank, [(lines[0], Order(act: .abeam, target: t(0), range: 84, hand: -side))] + line(Order(act: .abeam, target: t(0), range: 84, hand: side), 1) + rest) }
            }
            // Whoever has the wind must come down; whoever has not may wait for him.
            if waits { add("receive", "Form a line. Let them come to us.", kind: .hold, line(Order(act: .course, route: way(main, at + axis * 90 + across * 130, at + axis * 110 + across * 420), pace: 0.5)) + rest) }
            if !opening { add("chase", "After them, every ship for herself.", lines.enumerated().map { ($1, Order(act: .charge, target: t($0))) } + burn + frigates) }
        case .greatWar:
            let fast = all(.wing), boats = all(.strike), line = theirs.first { squads[$0].duty == .line } ?? -1, wing = theirs.first { squads[$0].duty == .wing } ?? line
            func dash(_ after: Float) -> [(Int, Order)] { boats.enumerated().map { ($1, Order(act: .dash, target: $0 == 0 ? line : line, range: 150, hand: $0 == 0 ? 1 : -1, hour: now + after + 9 * Float($0))) } }
            let eyes = scouts.map { ($0, Order(act: .scout)) }
            // Whoever is to cross them has to be there before they are.
            let first = squads[main].lead, van = line >= 0 ? squads[line].lead : first, bow = heading(ships[van].head), ahead = simd_dot(ships[first].at - ships[van].at, bow), across = abs(simd_dot(ships[first].at - ships[van].at, leftOf(bow)))
            if line >= 0, ahead > 560, across / rig(first).speed < (ahead - 400) / (rig(first).speed + rig(van).speed * 0.8) + 8 { add("cross", "Cut across their bows.", kind: .flank, [(main, Order(act: .cross, target: line, range: 400))] + fast.map { ($0, Order(act: .cross, target: line, range: 330)) } + dash(45) + eyes) }
            add("line", "Side by side, ship against ship.", [(main, Order(act: .abeam, target: line, range: 380))] + fast.map { ($0, Order(act: .abeam, target: wing, range: 350)) } + dash(40) + eyes)
            if opening || boats.contains(where: { squads[$0].left > 2 && squads[$0].ships.contains { fights($0) && ships[$0].stock > 0 } }) { add("torpedoes", "Torpedo boats first, through smoke.", main: boats.first ?? main, [(main, Order(act: .abeam, target: line, range: 450))] + fast.map { ($0, Order(act: .abeam, target: line, range: 400)) } + dash(20) + eyes) }
            // Not both at once: whoever sees the others turn stays.
            if !opening, line < 0 || squads[line].order.act != .about, !held.contains(where: { $0.side != s && $0.option.name == "away" }) { add("away", "Turn away, all together, behind smoke.", kind: .feint, [(main, Order(act: .about, route: way(main, squads[main].at - axis * 280)))] + fast.map { ($0, Order(act: .about, route: way($0, squads[$0].at - axis * 280))) } + dash(0) + eyes, veils: true) }
        case .worldWar, .jets:
            let decks = all(.carriers).flatMap { squads[$0].ships.filter { fights($0) } }, target = ships.indices.filter { Int(ships[$0].side) != s && fights($0) && ships[$0].heard >= 0 }.max { rig($0).worth < rig($1).worth } ?? -1, jets = era == .jets
            func fly(_ share: Float, _ guard_: Float, _ after: Float = 0, _ at_: Int? = nil) -> [Sortie] {
                decks.enumerated().compactMap { k, h in
                    let wing = Float(ships[h].wing), planes = wing * share, escorts = (planes * guard_).rounded()
                    guard planes >= 3 else { return nil }
                    let drop = jets ? 0 : ((planes - escorts) * 0.45).rounded()
                    return Sortie(side: s, errand: .strike, home: h, fighters: Int(escorts), bombers: Int(planes - escorts - drop), torpedoes: Int(drop), next: now + after + Float(k) * 0.12, leaves: now + after + planes * Armada.between + 6, to: at_.map { ships[$0].known } ?? foe.at, target: at_ ?? target)
                }
            }
            func patrol(_ share: Float) -> [Sortie] { decks.map { Sortie(side: s, errand: .patrol, home: $0, fighters: Int(Float(ships[$0].wing) * share), bombers: 0, torpedoes: 0, next: now, leaves: 0, to: ships[$0].at) } }
            let home: [(Int, Order)] = all(.carriers).map { ($0, squads[$0].order) }, ring = all(.screen).map { ($0, Order(act: .screen)) }
            let subs = all(.hunters).map { ($0, Order(act: .charge, route: way($0, (at + foe.at) / 2), pace: 0.8)) }, group = all(.strike)
            let away = era == .worldWar ? [(main, Order(act: .screen))] : []
            let hunters = jets && opening ? all(.screen).flatMap { squads[$0].ships.prefix(3) }.map { Sortie(side: s, errand: .hunt, home: $0, fighters: 0, bombers: 1, torpedoes: 0, next: now + 2, leaves: 0, to: at) } : []
            func ships_(_ side: Float, _ after: Float = 0) -> [(Int, Order)] { group.map { ($0, Order(act: .abeam, route: way($0, at + axis * far * 0.4 + left * side * 260), range: 230, hour: now + after)) } }
            let first = all(.carriers).first ?? main
            if !opening {
                // The next strike is ordered when there is somebody to fly it.
                let aloft = runners.filter { Int($0.side) == s && [.fighter, .bomber, .torpedoBomber, .jet].contains($0.kind) && $0.phase != .circles }.count
                if aloft > 5, Float(aloft) > 0.8 * decks.reduce(0, { $0 + Float(ships[$1].wing) }) { return [] }
                afterwards(s, foe.at, decks, first, home + ring + subs + away, group, ships_, fly, patrol, way) { add($0, $1, kind: $2, main: $3, $4, fires: $5, sorties: $6) }
            } else if !decks.isEmpty {
                add("all", jets ? "Everything at once, jets and missiles." : "All planes up. Hit them first.", main: first, home + ring + subs + away + ships_(1), fires: now + 14, sorties: patrol(0.12) + fly(0.88, 0.28) + hunters)
                add("wait", jets ? "Hold fire. Let them show themselves." : "Wait for the scouts. Then strike.", main: first, home + ring + subs + away + ships_(-1, 12), fires: now + 34, sorties: patrol(0.3) + fly(0.9, 0.3, 9) + hunters)
                add("waves", jets ? "Jets first. Missiles behind them." : "Two waves, one after the other.", main: first, home + ring + subs + away + ships_(-1), fires: now + 26, sorties: patrol(0.15) + fly(0.45, 0.35) + fly(0.85, 0.2, 24) + hunters)
                add("guard", "Keep the fighters. Send the bombers alone.", kind: .feint, main: first, home + ring + subs + away + ships_(1), fires: now + 14, sorties: patrol(0.4) + fly(0.95, 0) + hunters)
            }
            if opening, era == .worldWar {
                let q = all(.line).first ?? group.first ?? main
                add("guns", "Send in the battleships.", kind: .flank, main: q, home + ring.dropFirst(2) + subs + [(q, Order(act: .abeam, route: far > 700 ? way(q, at + axis * far * 0.45 + left * 230) : [], range: 250))]
                    + all(.screen).prefix(1).map { ($0, Order(act: .abeam, range: 220)) }, fires: now + 5, sorties: patrol(0.2) + fly(0.9, 0.3))
            }
        case .drones:
            if let convoy = all(.carriers).first {
                // Across, always: a new plan only says by which side of the strait, and once they are upon it there is no time for that either.
                let over = sea.gates[1 - s].at - sea.gates[1 - s].face * 140, p = squads[convoy].at, on = simd_normalize(over - p), off = leftOf(on), togo = simd_distance(over, p), guns = all(.line), ring = all(.screen).map { ($0, Order(act: .screen)) }
                for (hand, name) in [(Float(0), "straight"), (1, "left"), (-1, "right")] where hand == 0 || togo > 700 && gap > 420 {
                    let words = hand == 0 ? (opening ? "Straight across, close together." : "Straight on, whatever comes.") : "Keep to \(sea.labels.first { $0.name == edge(off * hand) + " shore" }?.name ?? edge(off * hand))."
                    let route = (hand == 0 ? [] : way(convoy, p + on * 220 + off * hand * 220, p + on * togo * 0.6 + off * hand * 260)) + way(convoy, over) + [over]
                    add(name, words, kind: hand == 0 ? .strike : .flank, main: convoy, [(convoy, Order(act: .land, route: route, pace: 0.8))] + ring + guns.map { ($0, Order(act: .screen)) }, fires: now + 4)
                }
                if !guns.isEmpty, gap > 420 { add("ahead", "Destroyers ahead. Clear the way.", main: guns.first ?? convoy, [(convoy, Order(act: .land, route: way(convoy, over) + [over], pace: 0.6))] + ring + guns.map { ($0, Order(act: .course, route: way($0, (squads[convoy].at + over) / 2, over))) }, fires: now) }
            } else {
                let boats = (all(.strike) + reserve).filter { !committed($0) }, guns = all(.line)
                guard !boats.isEmpty else { return [] }
                func swarm(_ q: Int, _ hand: Float, _ after: Float) -> (Int, Order) { (q, Order(act: .charge, route: hand == 0 ? [] : way(q, at + axis * far * 0.36 + left * hand * 300), hour: now + after, pace: 0.8)) }
                let hold = guns.map { ($0, Order(act: .course, route: way($0, at + left * 200, at - left * 200), pace: 0.5)) }
                // Who lies to one side goes by that side.
                func each(_ hands: [Float], _ hours: [Float]) -> [(Int, Order)] {
                    let mine = boats.indices.map { (hands[$0 % hands.count], hours[$0 % hours.count]) }.sorted { $0 < $1 }, lie = boats.sorted { simd_dot(squads[$0].at, left) < simd_dot(squads[$1].at, left) }
                    return zip(lie, mine).map { swarm($0, $1.0, $1.1) }
                }
                let b = boats.first ?? main, wide = boats.max { simd_dot(squads[$0].at, left) < simd_dot(squads[$1].at, left) } ?? b
                add("sides", "All swarms at once, from three sides.", kind: .flank, main: wide, each([1, 0, -1, 0], [0, 9, 0, 11]) + hold, fires: now + 9)
                add("waves", "One swarm after another.", main: b, each([0, 0.4, -0.4, 0], [0, 13, 26, 39]) + hold, fires: now + 22)
                add("missiles", "Missiles first. Then the boats.", main: b, each([0.5, 0, -0.5, 0], [14, 27, 14, 40]) + hold, fires: now)
                add("one side", "All of them, from one side.", kind: .flank, main: b, each([1, 1, 0.6, 1], [0, 12, 24, 36]) + hold, fires: now + 9)
            }
        }
        return out
    }
    static let between: Float = 0.34

    /// What is left to an admiral of the air once both have struck: by the decks he still has, and by theirs.
    private func afterwards(_ s: Int, _ foe: SIMD2<Float>, _ decks: [Int], _ first: Int, _ stay: [(Int, Order)], _ group: [Int], _ ships_: (Float, Float) -> [(Int, Order)], _ fly: (Float, Float, Float, Int?) -> [Sortie], _ patrol: (Float) -> [Sortie],
                            _ way: (Int, SIMD2<Float>...) -> [SIMD2<Float>], _ add: (String, String, Scheme.Kind, Int, [(Int, Order)], Float, [Sortie]) -> Void) {
        let now = clock, theirs = ships.indices.filter { Int(ships[$0].side) != s && fights($0) && rig($0).wing > 0 }, hurt = theirs.filter { ships[$0].fire > 0.3 || ships[$0].hull < 0.6 * rig($0).hull }.min { ships[$0].hull < ships[$1].hull }
        let able = decks.filter { ships[$0].fire < 0.6 && ships[$0].hull > 0.3 * rig($0).hull }, planes = able.isEmpty ? 0 : able.reduce(0) { $0 + Int(ships[$1].wing) } + runners.filter { Int($0.side) == s && [.fighter, .bomber, .torpedoBomber, .jet].contains($0.kind) }.count, jets = era == .jets, guns = squads.indices.filter { squads[$0].side == s && squads[$0].left > 0 && (squads[$0].duty == .line || squads[$0].duty == .strike) }
        if planes >= 6, !fly(0.8, 0.3, 0, nil).isEmpty {
            if let hurt { add("finish", "That carrier is hit. Finish it.", .strike, first, stay + ships_(1, 0), now, patrol(0.15) + fly(0.85, 0.25, 0, hurt)) }
            if theirs.isEmpty { add("rest", "Their decks are gone. Now the rest of them.", .strike, first, stay + ships_(1, 0), now, patrol(0.1) + fly(0.9, 0.15, 0, nil)) }
            else { add("again", jets ? "Rearm. Another strike at the carrier." : "Rearm. Go for the carriers again.", .strike, first, stay + ships_(1, 0), now + 6, patrol(0.2) + fly(0.8, 0.3, 4, hurt ?? theirs.first)) }
            add("cover", "All fighters up. Cover the fleet.", .hold, first, stay, now + 6, patrol(0.6))
        }
        if !jets, let q = guns.first, theirs.isEmpty || able.isEmpty {
            add("guns", able.isEmpty ? "No deck left to fly from. In with the guns." : "They have no planes left. In with the guns.", .flank, q, stay.filter { !guns.contains($0.0) } + guns.map { ($0, Order(act: .abeam, range: era == .jets ? 200 : 240)) }, now, planes >= 3 ? patrol(0.3) : [])
        }
        // The missile ships have an arm of their own; and once there is no deck to guard, the escorts are missile ships too.
        if jets, planes < 6 || theirs.isEmpty {
            let go = squads.indices.filter { squads[$0].side == s && squads[$0].left > 0 && (squads[$0].duty == .strike || squads[$0].duty == .screen && able.isEmpty) }
            if let q = go.first {
                add(able.isEmpty ? "all in" : "salvo", able.isEmpty ? "No deck left. All missile ships, go in." : theirs.isEmpty ? "Their carrier is gone. Missile ships, go in." : "Few planes left. Send in the missile ships.", .flank, q,
                    stay.filter { !go.contains($0.0) } + go.map { ($0, Order(act: .abeam, range: 230)) }, now, able.isEmpty ? [] : patrol(0.5))
            }
        }
        if !able.isEmpty, planes < 6 { add("few", "Few planes left. Keep them over the fleet.", .hold, first, stay, now + 6, patrol(0.9)) }
        if able.isEmpty {
            let q = squads[first].left > 0 ? first : guns.first ?? first, back = sea(s)
            add("away", "No deck left. Turn away, out of their reach.", .feint, q, stay.filter { $0.0 != q } + [(q, Order(act: .course, route: way(q, squads[q].at + back * 260, squads[q].at + back * 330), pace: 0.9))], now, [])
        }
    }
    /// Which way is away from the enemy.
    private func sea(_ s: Int) -> SIMD2<Float> {
        let mine = squads.filter { $0.side == s && $0.left > 0 }.map(\.at), theirs = squads.filter { $0.side != s && $0.left > 0 }.map(\.at)
        guard let a = mine.first, !theirs.isEmpty else { return SIMD2(0, 1) }
        let d = a - theirs.reduce(.zero, +) / Float(theirs.count)
        return simd_length(d) > 1 ? simd_normalize(d) : SIMD2(0, 1)
    }

    /// Does what an option says, at once and to the letter: for a fight in somebody's head.
    private mutating func obey(_ o: Option, _ s: Int) {
        for t in o.orders { squads[t.squad].next = t.order; squads[t.squad].reads = 0 }
        admirals[s].fires = o.fires
        if o.veils { admirals[s].veils = clock + 25 }
        for k in sorties.indices where sorties[k].side == s { (sorties[k].fighters, sorties[k].bombers, sorties[k].torpedoes) = (0, 0, 0) }
        sorties += o.sorties
    }
    /// How an option turns out if the enemy does this or that, as this admiral believes things to stand.
    private func outcome(_ s: Int, _ o: Option, _ luck: UInt32, _ sea: Sea) -> Float {
        var d = self
        (d.dream, d.bangs, d.puffs, d.washes, d.pending, d.held, d.musings, d.dispatches, d.sketches, d.telling) = (true, [], [], [], [], [], [nil, nil], [], [], Telling())
        d.dice = Dice(luck, 73)
        for i in d.ships.indices { (d.ships[i].sheer, d.ships[i].ease, d.ships[i].least) = (0, 1, 0) }
        d.haste = 1
        // What nobody has seen might be somewhere else.
        for q in d.squads.indices where d.squads[q].side != s && d.squads[q].ships.allSatisfy({ d.ships[$0].heard < 0 }) {
            let off = SIMD2(d.dice.uniform(-90, 90), d.dice.uniform(-190, 190))
            for i in d.squads[q].ships where sea.depth(at: d.ships[i].at + off) > sea.draught * 1.5 { d.ships[i].at += off }
        }
        d.obey(o, s)
        if o.name == "away", era == .worldWar || era == .jets { d.breaks(s, sea) }
        let theirs = d.options(1 - s, sea, opening: false)
        if admirals[1 - s].broken == nil, !theirs.isEmpty { d.obey(theirs[d.dice.below(theirs.count)], 1 - s) }
        let end = clock + (met == nil ? 190 : 80)
        while d.clock < end, d.victor == nil { d.step(sea, 0.22) }
        func left(_ x: Int) -> Float { d.strength(x) / max(admirals[x].began, 0.01) + d.admirals[x].landed * 0.12 }
        return left(s) - left(1 - s) + (d.victor.map { $0 == s ? 0.25 : -0.25 } ?? 0)
    }
    /// Every option fought through a few times, against whatever the enemy might do.
    private func weigh(_ s: Int, _ all: [Option], _ sea: Sea) -> Musing {
        let me = self, seed = seed &+ UInt32(n) &* 31 &+ UInt32(s), lucks = 3
        return Musing(due: 0) {
            var values = [Float](repeating: 0, count: all.count * lucks)
            values.withUnsafeMutableBufferPointer { v in
                let v = UncheckedBox(v), next = Ticket(all.count * lucks)
                DispatchQueue.concurrentPerform(iterations: 3) { _ in while let k = next.take() { v.value[k] = me.outcome(s, all[k / lucks], seed &+ UInt32(k % lucks), sea) } }
            }
            // With what each came to on average, how widely all trials are strewn.
            return all.indices.map { i in values[(i * lucks)..<((i + 1) * lucks)].reduce(0, +) / Float(lucks) } + [(values.reduce(0) { $0 + $1 * $1 } / Float(max(values.count, 1))).squareRoot()]
        }
    }

    /// The admirals: what they see, weigh, decide and signal.
    mutating func command(_ sea: Sea) {
        dispatches.removeAll { n - $0.comes > 300 }
        if n == 15 { introduce() }
        telling.tend(to: { [self] in flagship($0) }, now: time)
        let moment = time
        sketches.removeAll { $0.ends > 0 && moment - $0.ends > 1.7 }
        for s in 0..<2 where admirals[s].broken == nil && victor == nil {
            sight(s, sea)
            // Both think at the same time, once the scouts have had theirs.
            let start = 270
            // Nor does he order anything more once both have shot their bolt.
            if admirals[s].ponders == n, spent != nil { admirals[s].ponders = n + 30 * 6; continue }
            if n == start || admirals[s].ponders == n, !held.contains(where: { $0.side == s }), pending.allSatisfy({ $0.side != s }) {
                // One order is carried out before the next is thought of.
                if n != start, sketches.contains(where: { $0.side == s && $0.bold && $0.ends == 0 && $0.filled > 0.1 }) { admirals[s].ponders = n + 30 * 6; continue }
                let opening = n == start, all = options(s, sea, opening: opening)
                // Where nothing can be ordered any more nothing is said, and it is fought out.
                guard !all.isEmpty else { admirals[s].ponders = n + 30 * (navy.radio ? 8 : 20); continue }
                pending.append(Pending(side: s, due: n + (opening ? 150 : 110), opening: opening, options: all, values: nil, made: clock))
                musings[s] = weigh(s, all, sea)
            }
            if let k = pending.firstIndex(where: { $0.side == s && $0.due == n }) {
                let p = pending.remove(at: k), values = p.values ?? musings[s]?.found ?? []
                musings[s] = nil
                decide(s, p, values, sea)
            }
        }
        // Two who have only just been heard set out at the same moment.
        if held.count == 2, held.allSatisfy(\.opening), held[0].goes != held[1].goes { for k in 0..<2 { held[k].goes = max(held[0].goes, held[1].goes) } }
        for h in held where h.goes <= n { act(h, sea) }
        held.removeAll { [n] in $0.goes <= n }
        if n % 15 == 0 { for s in 0..<2 where admirals[s].broken == nil && victor == nil { watch(s, sea) } }
        // The great arrow fills as they go, and goes out when they have done it, or when nothing comes of it.
        for k in sketches.indices where sketches[k].bold && sketches[k].ends == 0 {
            let a = sketches[k], q = squads[a.squad]
            guard q.left > 0, admirals.allSatisfy({ $0.broken == nil }), victor == nil else { sketches[k].ends = time; continue }
            guard time >= a.sets else { sketches[k].stirs = time; continue }
            var there = [q.form == .ahead && q.order.act != .about ? ships[q.lead].at : q.at]
            if a.flies > 0 {
                there = runners.filter { $0.kind.rawValue >= Runner.Kind.fighter.rawValue && $0.kind != .spy && Int($0.side) == q.side && ($0.phase == .goes || $0.phase == .attacks || $0.phase == .forms) }.map(\.at)
                if there.isEmpty { if clock > a.flies + 4 { sketches[k].ends = time }; continue }
            } else if q.next != nil || clock < q.order.hour && q.order.act != .dash { sketches[k].stirs = time; continue }
            let far = there.map { a.gone(to: $0) }.max()!
            if far > a.filled { sketches[k].filled = far }
            if far > a.filled + 0.0005 { sketches[k].stirs = time }
            if a.flies == 0, far > 0.95 || q.done != nil && q.order.act != .about || time - sketches[k].stirs > (far < 0.04 ? 30 : 10) { sketches[k].ends = time }
        }
    }

    /// What has come of it: said once, and soon.
    private mutating func watch(_ s: Int, _ sea: Sea) {
        let plan = admirals[s].plan, great = navy.rigs.contains { $0.wing > 0 }
        func said(_ k: String) -> Bool { admirals[s].said.contains(k) }
        func says(_ k: String, _ words: String, _ says: String? = nil, _ at: SIMD2<Float>, _ weight: Int = 6) {
            admirals[s].said.insert(k)
            telling.tell(Telling.News(side: s, words: words, says: says, at: simd_clamp(at, SIMD2(64, 64), sea.size - 64), weight: weight, stale: time + 12, ringed: false), to: { [self] in flagship($0) }, now: time)
        }
        if held.contains(where: { $0.side == s }) { return }
        if plan.hasPrefix("round"), let k = sketches.firstIndex(where: { $0.side == s && $0.bold && $0.ends == 0 }), !said(plan) {
            let q = squads[sketches[k].squad]
            if q.next == nil, q.loose, sketches[k].filled < 0.75 { sketches[k].ends = time; says(plan, "They have stopped us \(sea.near(q.at)?.at ?? "in " + quarter(q.at - flagship(s))).", nil, q.at) }
        }
        if plan == "crescent", !said(plan), let c = squads.firstIndex(where: { $0.side == s && $0.duty == .line && $0.left > 0 }), squads[c].order.act == .stand, squads.contains(where: { $0.side == s && $0.duty == .wing && $0.loose }), nearest(squads[c].lead, 230, scouts: false) == nil {
            says(plan, "They do not come in.", "Then we go to them.", squads[c].at, 7)
            for q in squads.indices where squads[q].side == s && (squads[q].duty == .line || squads[q].duty == .reserve) { squads[q].next = Order(act: .charge); squads[q].reads = n + 90 }
        }
        if plan == "cross", !said(plan), let c = squads.first(where: { $0.side == s && $0.duty == .line && $0.left > 0 }), c.done != nil {
            let won = squads.first { $0.side != s && $0.duty == .line && $0.left > 0 }.map { abs(simd_dot(ships[c.lead].at - ships[$0.lead].at, leftOf(heading($0.face)))) < 90 && simd_dot(ships[c.lead].at - ships[$0.lead].at, heading($0.face)) > 100 } ?? false
            says(plan, won ? "We lie across their bows." : "They have turned. We cannot cross them.", nil, c.at)
        }
        if era == .greatWar, !said("boats"), let b = squads.first(where: { $0.side == s && $0.duty == .strike && ($0.done.map { clock - $0 > 9 } ?? false) }) { says("boats", admirals[s].hits > 0 ? "The torpedoes have struck home." : "The torpedoes went wide.", nil, b.at) }
        if !said("lost"), let i = ships.indices.first(where: { Int(ships[$0].first) == s && ships[$0].state == .sinks && (great ? rig($0).wing > 0 : era == .greatWar && rig($0).worth >= 1) }),
           // Of the last deck he says more than that (options).
           !great || ships.indices.contains(where: { Int(ships[$0].side) == s && rig($0).wing > 0 && fights($0) }) { says("lost", great ? "We have lost a carrier." : "We have lost a great ship.", nil, ships[i].at, 7) }
        if !said("prizes"), navy.rigs[0].boards, ships.indices.filter({ prize($0) && Int(ships[$0].side) == s && ships[$0].fire < 0.3 }).count > 2 { says("prizes", "Three of theirs are ours. Take them home.", nil, flagship(s)) }
    }

    /// The way that those go whom a plan is about, from where they will be when it is laid, `after` so many seconds, to where the blow falls: that is where the enemy will be by then, and
    /// not where he is. Empty for a line that sails on and shoots, and for those who are there already. `made`: the fight's clock the plan's hours are reckoned from.
    private func road(_ o: Option, made: Float, after: Float, _ sea: Sea) -> [SIMD2<Float>] {
        let q = squads[o.main]
        // Nobody draws lines to be held on the water.
        guard o.kind != .hold, q.left > 0, let t = o.orders.first(where: { $0.squad == o.main })?.order else { return [] }
        if !o.sorties.isEmpty, q.duty == .carriers { return [q.at] + o.way.dropFirst() }
        let lines = era == .powder || era == .greatWar, first = after * haste
        var from = (q.form == .ahead ? ships[q.lead].at : q.at) + heading(q.face) * ships[q.lead].speed * first
        switch t.act {
        // The far shore lies beyond the picture; the arrow does not.
        case .land: return [from] + t.route.filter { sea.inside($0, 110) } + (t.route.last.map { [simd_clamp($0, SIMD2(110, 110), sea.size - 110)] } ?? [])
        case .lurk, .run: return [from] + t.route
        case .about: return [q.at] + t.route.suffix(1)
        case .course: return [from] + t.route
        case .screen, .scout, .follow, .chase, .stand: return []
        case .abeam where t.hand == 0 && lines: return []
        case .charge where lines && nearest(q.lead, 220, scouts: false) != nil: return []
        default: break
        }
        guard let e = t.target >= 0 && squads[t.target].left > 0 ? t.target : squads.indices.filter({ squads[$0].side != q.side && squads[$0].left > 0 && squads[$0].duty != .scouts && squads[$0].duty != .fire && squads[$0].duty != .hunters })
            .min(by: { simd_distance(squads[$0].at, t.route.last ?? from) < simd_distance(squads[$1].at, t.route.last ?? from) }) else { return [] }
        let foe = squads[e], bow = heading(foe.face), pace = max(ships[foe.lead].speed, rig(foe.lead).speed * 0.5), speed = rig(q.lead).speed * max(t.pace, 0.4) * 0.85, van = ships[foe.lead].at
        // Boats that wait for their hour go up with the great ships meanwhile.
        var way = [from]
        let waits = max(t.hour - made, 0) + (t.hour > 0 ? 3 : 0)
        if t.act == .dash, waits > 0, let l = squads.first(where: { $0.side == q.side && $0.duty == .line && $0.left > 0 }) {
            let way = heading(l.face), hand: Float = simd_dot(ships[q.lead].at - l.at, leftOf(way)) > 0 ? 1 : -1
            from = ships[l.lead].at + way * (150 + max(ships[l.lead].speed, rig(l.lead).speed * 0.5) * (first + waits)) + leftOf(way) * hand * 62
        }
        // Where something that goes with them is when one gets to it from there; and how long that takes.
        func meets(_ p: SIMD2<Float>, _ from: SIMD2<Float>, _ since: Float = 0) -> (SIMD2<Float>, Float) {
            var secs: Float = 0
            for _ in 0..<12 { secs = (secs + simd_distance(p + bow * pace * (first + waits + since + secs), from) / speed) / 2 }
            return (p + bow * pace * (first + waits + since + secs), secs)
        }
        switch t.act {
        case .pierce:
            // Between two ships of theirs, and out on the other side.
            let all = fighting(e), gap = ships[all[min(all.count / 3, all.count - 1)]].at - bow * rig(foe.lead).long * 0.7, p = meets(gap, from).0
            way += [p, p + simd_normalize(p - from + SIMD2(1e-3, 0)) * 80]
        case .abeam where t.hand != 0 && lines:
            // Round the head of their line and down its far side.
            guard simd_dot(from - van, bow) > 90 else { return [] }
            let far = leftOf(bow) * t.hand, p = meets(van + bow * 120, from).0
            way += [p, p - bow * 60 + far * t.range, p - bow * 240 + far * t.range]
        case .cross:
            let over = leftOf(bow) * (simd_dot(from - van, leftOf(bow)) > 0 ? -1 : 1)
            guard simd_dot(from - van, over) < 100 else { return [] }
            let p = meets(van + bow * t.range, from).0
            way += [p, p + over * 200]
        case .dash:
            let p = meets(van, from).0
            way.append(p - simd_normalize(p - from + SIMD2(1e-3, 0)) * min(t.range * 0.4, simd_distance(p, from) * 0.3))
        default:
            // By the way he was told, as long as the enemy has not come to meet him on it.
            var gone: Float = 0
            for p in t.route {
                let secs = simd_distance(p, way.last!) / speed, there = foe.at + bow * pace * (first + waits + gone + secs)
                if simd_dot(there - p, foe.at - from) < 40 * simd_distance(foe.at, from) { break }
                way.append(p)
                gone += secs
            }
            way.append(meets(foe.at, way.last!, gone).0)
        }
        return zip(way, way.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) } < 130 ? [] : way
    }

    /// The great arrow of what will be done: an empty shape until it is.
    private mutating func draw(_ o: Option, _ s: Int, made: Float, after: Float, _ sea: Sea) {
        let way = road(o, made: made, after: after, sea)
        guard way.count > 1 else { return }
        sketches.append(Sketch(side: s, kind: o.kind, way: way, great: true, wide: 17, made: time + after, sets: time + 999, squad: o.main, bold: true, flies: o.sets > 0 ? 1e6 : 0))
    }
    private mutating func decide(_ s: Int, _ p: Pending, _ values: [Float], _ sea: Sea) {
        admirals[s].ponders = n + 30 * 60 + s * 90
        guard values.count == p.options.count + 1, let best = p.options.indices.max(by: { values[$0] < values[$1] }) else { return }
        admirals[s].weighed = zip(p.options, values).map { String(format: "%@ %+.2f", $0.name, $1) }
        let was = p.options.firstIndex { $0.name == admirals[s].plan }
        // A change of mind in the middle of a fight has to be worth its confusion.
        if !p.opening, let was, best == was || values[best] < values[was] + 0.25 {
            // Aircraft that have come home go out again, whatever else is changed.
            let o = p.options[was], late = clock - p.made
            if !o.sorties.isEmpty { fly(o, s, late: late); if o.sets > 0, !sketches.contains(where: { $0.side == s && $0.ends == 0 }) { draw(o, s, made: p.made, after: 0.2, sea); setOut(s, o, late: late) } }
            return
        }
        let o = p.options[best], before = admirals[s].plan
        admirals[s].plan = o.name
        admirals[s].said.remove(o.name)
        for k in sketches.indices where sketches[k].side == s && sketches[k].ends == 0 { sketches[k].ends = time }
        let read = p.opening ? weighs(s, p, values, best, sea) : changes(s, o, was: before)
        draw(o, s, made: p.made, after: read, sea)
        held.append(Held(side: s, option: o, opening: p.opening, made: p.made, goes: n + Int((read + (p.opening ? 3.2 : 1.8)) * 30)))
    }
    private mutating func fly(_ o: Option, _ s: Int, late: Float) {
        admirals[s].fires = o.fires + late
        for var f in o.sorties { f.next += late; f.leaves += late; sorties.append(f) }
    }
    /// The arrow fills as those it stands for set out.
    private mutating func setOut(_ s: Int, _ o: Option, late: Float) {
        for k in sketches.indices where sketches[k].side == s && sketches[k].bold && sketches[k].ends == 0 {
            sketches[k].sets = o.sets > 0 ? time + max(o.sets + late - clock, 0) / haste : time
            sketches[k].flies = o.sets > 0 ? o.sets + late : 0
        }
    }
    /// What he has said is done: the signals go up, the decks are cleared. Every hour in the plan counts from now.
    private mutating func act(_ h: Held, _ sea: Sea) {
        let (s, o, late) = (h.side, h.option, clock - h.made)
        guard admirals[s].broken == nil, victor == nil, squads[o.main].left > 0 || !o.sorties.isEmpty else { return }
        admirals[s].ponders = n + 30 * (h.opening ? 80 : 60) + s * 90
        // To turn away without a deck is to leave the sea to them.
        if o.name == "away", era == .worldWar || era == .jets { breaks(s, sea, said: true); return }
        fly(o, s, late: late)
        setOut(s, o, late: late)
        if o.veils { admirals[s].veils = clock + 30 }
        let flag = admirals[s].flag.flatMap { fights($0) ? $0 : nil } ?? squads[o.main].lead
        admirals[s].flag = flag
        for (k, t) in o.orders.enumerated() where fights(squads[t.squad].lead) && !committed(t.squad) {
            var order = t.order
            if order.hour > 0 { order.hour += late }
            signal(s, flag, t.squad, order, main: t.squad == o.main, after: 10 * k, sea)
        }
    }
    /// Boats that are on their way in go in: a new plan is for those who have not started.
    func committed(_ q: Int) -> Bool { squads[q].duty != .line && navy.rigs[Int(ships[squads[q].first].rig)].bomb > 0 && squads[q].order.act == .charge && clock > squads[q].order.hour }

    /// An order goes up at the yard, or out by wireless; a captain who cannot see it, or does not look, gets it late.
    private mutating func signal(_ s: Int, _ flag: Int, _ q: Int, _ order: Order, main: Bool, after: Int, _ sea: Sea) {
        let from = ships[flag].at, to = ships[squads[q].lead].at, far = simd_distance(from, to), radio = navy.radio && era != .greatWar || era == .greatWar && far > 260
        let lost = far > navy.hail || dice.uniform() < navy.deaf, sent = n + after, takes = radio ? 26 : 34 + Int(far / 14)
        dispatches.append(Dispatch(from: from, to: lost ? simd_mix(from, to, SIMD2(repeating: 0.6)) : to, side: s, rank: main ? 0 : 1, sent: sent, comes: sent + takes, manner: radio ? .radio : .signal))
        squads[q].next = order
        squads[q].reads = sent + takes + (lost ? 150 : 0)
        if lost { dispatches.append(Dispatch(from: from, to: to, side: s, rank: 1, sent: sent + takes + 110, comes: sent + takes * 2 + 110, manner: radio ? .radio : .signal)) }
        if after < 40 || q == 0 { hear(radio ? .radio : navy.rigs[0].drive == .oars ? .trumpet : .bell, from, sea, 0.6) }
    }

    /// What has been seen goes to the flag.
    private mutating func sight(_ s: Int, _ sea: Sea) {
        let seen = ships.indices.filter { Int(ships[$0].side) != s && ships[$0].heard >= 0 && squads[Int(ships[$0].squad)].duty != .scouts }
        guard !admirals[s].sighted, seen.count > 2, let flag = admirals[s].flag, fights(flag), let first = seen.first else { return }
        admirals[s].sighted = true
        let at = ships[first].at, eye = ships.indices.filter { Int(ships[$0].side) == s && fights($0) }.min { simd_distance(ships[$0].at, at) < simd_distance(ships[$1].at, at) } ?? flag
        let flier = runners.first { Int($0.side) == s && $0.kind == .spy && simd_distance($0.at, at) < 240 }
        for q in squads.indices where squads[q].side == s && squads[q].duty == .scouts { squads[q].done = squads[q].done ?? clock }
        guard !admirals[1 - s].sighted, n < 400 else { return }
        report(s, from: flier?.at ?? ships[eye].at, "There they are, \(sea.near(at)?.at ?? "in " + quarter(at - ships[flag].at)).", weight: 8, sea)
    }
    /// What somebody has seen goes to the flag.
    mutating func report(_ s: Int, from: SIMD2<Float>, _ words: String, weight: Int, _ sea: Sea) {
        guard !dream, let flag = admirals[s].flag else { return }
        dispatches.append(Dispatch(from: from, to: ships[flag].at, side: s, rank: 0, up: true, sent: n, comes: n + (navy.radio ? 26 : 34 + Int(simd_distance(from, ships[flag].at) / 14)), manner: navy.radio ? .radio : .signal))
        telling.tell(Telling.News(side: s, words: words, at: simd_clamp(from, SIMD2(64, 64), sea.size - 64), weight: weight, stale: time + 14), to: { [self] in flagship($0) }, now: time)
        hear(navy.radio ? .radio : .horn, from, sea, 0.6)
    }
    mutating func proclaim(_ s: Int, _ sea: Sea) {
        let flag = admirals[s].flag.flatMap { afloat($0) ? $0 : nil } ?? squads.first { $0.side == s && $0.left > 0 }?.lead
        guard let flag else { return }
        dispatches.append(Dispatch(from: ships[flag].at, to: ships[flag].at + SIMD2(60, 1), side: s, rank: 0, sent: n + 10, comes: n + 60, manner: navy.radio ? .radio : .signal))
        telling.tell(Telling.News(side: s, words: "We cannot win this. Save the ships.", at: simd_clamp(ships[flag].at, SIMD2(64, 64), sea.size - 64), weight: 9, stale: time + 4, ringed: false), to: { [self] in flagship($0) }, now: time)
    }

    // What is told of it (Telling).
    private func flagship(_ s: Int) -> SIMD2<Float> { (admirals[s].flag.flatMap { afloat($0) ? $0 : nil } ?? squads.first { $0.side == s && $0.left > 0 }?.lead).map { ships[$0].at } ?? .zero }
    private mutating func introduce() {
        for s in 0..<2 {
            telling.write(s, .name, admirals[s].name, row: 0, from: time + 0.4 + 0.5 * Float(s), until: time + 6.5)
            telling.write(s, .men, "\(ships.filter { Int($0.first) == s }.count) ships", row: 1, from: time + 1 + 0.5 * Float(s), until: time + 6.5)
        }
        telling.over = time + 7
    }
    /// How often a plan wins, in ten: by how far it came out ahead on average, and how widely all trials are strewn.
    private func odds(_ value: Float, _ strewn: Float) -> Int { min(max(Int((5 * (1 + erf(value / max(strewn, 1e-3) / Float(2).squareRoot()))).rounded()), 0), 9) }
    /// An admiral's turn: a plan that would have gone worse, struck out, and the one he takes. Returns in how many seconds that is drawn. His ships have their orders already.
    private mutating func weighs(_ s: Int, _ p: Pending, _ values: [Float], _ best: Int, _ sea: Sea) -> Float {
        let from = max(time + 0.3, telling.over), strewn = values[p.options.count], taken = odds(values[best], strewn)
        let poor = p.options.indices.filter { $0 != best && odds(values[$0], strewn) != taken && p.options[$0].way.count > 1 && road(p.options[$0], made: p.made, after: 0, sea).count > 1 }.min { values[$0] < values[$1] }
        var at = from
        if let poor {
            let o = p.options[poor]
            telling.write(s, .says, o.words, row: 0, from: at, until: at + 4.4, struck: at + 3.6)
            telling.write(s, .odds, Word.odds(odds(values[poor], strewn)).said(era), row: 1, from: at + 1.7, until: at + 4.4)
            sketches.append(Sketch(side: s, kind: o.kind, way: road(o, made: p.made, after: at - time, sea), great: true, wide: 17, made: at, sets: at + 60, ends: at + 3.6, squad: -1, bold: false))
            at += 4.7
        }
        telling.write(s, .says, p.options[best].words, row: 0, from: at, until: at + 5.6)
        telling.write(s, .odds, (taken > 3 ? Word.odds(taken) : .chance).said(era), row: 1, from: at + 1.7, until: at + 5.6)
        telling.write(s, .but, Word.agreed.said(era), row: 2, from: at + 2.8, until: at + 5.6)
        telling.turns.append(Telling.Turn(side: s, from: from, until: at + 5.8))
        telling.over = at + 6
        return at - time
    }
    /// He gives up his plan for another: why, if that can be said, and the new one. Returns in how many seconds that is drawn.
    private mutating func changes(_ s: Int, _ o: Option, was: String) -> Float {
        let left = (0..<2).map { strength($0) / max(admirals[$0].began, 0.01) }
        let shy = ["away", "cover", "few", "receive", "crescent"].contains(o.name)
        let why = shy && left[s] >= left[1 - s] - 0.08 ? "" : left[s] < left[1 - s] - 0.08 ? "We are losing more ships than they are." : left[1 - s] < left[s] - 0.08 ? "They are losing more ships than we are." : left[s] < 0.8 ? "This will not decide it." : gap < 90 && (o.name == "chase" || !navy.radio && era != .powder) ? (era == .powder && admirals[1 - s].plan == "break" && admirals[s].plan != "break" ? "They have broken into our line." : "We are in among them.") : ""
        let missed = was == "cross" && o.name != "cross" && !admirals[s].said.contains("cross")
        if missed { admirals[s].said.insert("cross") }
        telling.hush(time)
        guard missed || !why.isEmpty else {
            telling.write(s, .says, o.words, row: 0, from: time, until: time + 6)
            telling.over = time + 6
            return 0.4
        }
        telling.write(s, .hears, missed ? "They have turned. We cannot cross them." : why, row: 0, from: time, until: time + 8)
        telling.write(s, .says, o.words, row: 1, from: time + 1.8, until: time + 8)
        telling.over = time + 8
        return 1.8
    }
    private func quarter(_ d: SIMD2<Float>) -> String { ["the east", "the south-east", "the south", "the south-west", "the west", "the north-west", "the north", "the north-east"][(Int((bearing(d) / (.pi / 4)).rounded()) + 8) % 8] }
    /// Before it is put away: the councils are heard out, and what they found is kept until it is due.
    package mutating func hush() {
        for k in pending.indices where pending[k].values == nil { pending[k].values = musings[pending[k].side]?.found }
    }
}

/// Numbers handed out one by one to whoever asks first.
final class Ticket {
    private let lock = NSLock(), count: Int
    private var next = 0
    init(_ count: Int) { self.count = count }
    func take() -> Int? { lock.lock(); defer { lock.unlock() }; next += 1; return next <= count ? next - 1 : nil }
}
struct UncheckedBox<T>: @unchecked Sendable { let value: T; init(_ v: T) { value = v } }
