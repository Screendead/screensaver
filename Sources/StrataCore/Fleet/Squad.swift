import Foundation
import simd

/// What a squadron is to do once it has come along its route.
package enum Act: UInt8, Codable {
    /// Keep a course of its own, up and down; range alongside the enemy's line; get across the head of it; go through it.
    case course, abeam, cross, pierce
    /// Keep in the wake of another squadron of its own side, as one line with it.
    case follow
    /// Close and fight ship to ship; run in with torpedoes and out again; lie still and let them come; lie in wait.
    case charge, dash, stand, lurk
    /// Keep about those it guards; see and be gone; make for the far shore; run for home.
    case screen, scout, land, run
    /// After those who run; about, every ship at once and where she is, and away.
    case chase, about
}
package struct Order: Codable {
    package var act: Act, route: [SIMD2<Float>] = []
    /// The squadron it is about, or -1 for whichever is nearest; how far off to keep, and on which hand of it (1 left, -1 right, 0 as it comes).
    var target = -1, range: Float = 0, hand: Float = 0
    /// Not before the fight's clock says so.
    package var hour: Float = 0
    var pace: Float = 1
}

/// Some ships under one flag.
package struct Squad: Codable {
    package let side: Int, first: Int, count: Int, duty: Duty, name: String
    var form: Form, ranks: Int, gap: Float
    package internal(set) var order = Order(act: .course), leg = 0
    /// What it has been told and has not yet read, and the tick at which it does.
    var next: Order?, reads = 0
    /// Its first ship that still fights; which way it goes; where its lead ship has been, newest first; its middle, and how many still fight.
    package internal(set) var lead: Int, face: Float, trail: [SIMD2<Float>], at: SIMD2<Float>, left: Int
    /// Its captains fight each for himself.
    package internal(set) var loose = false
    /// When it broke through, or let go its torpedoes.
    var done: Float?
    /// Which way the lead ship is bringing the line about; and where it goes first, if land lies in its way.
    var back: SIMD2<Float>?, via: SIMD2<Float>?
    /// For how long nobody has been near it while others fight; how often it has let go its torpedoes; of those who keep beside the line, on which side.
    var idle: Float = 0, runs = 0
    /// The line goes on with its last ship first, since all turned together.
    var turned = false
    package var ships: Range<Int> { first..<(first + count) }

    init(side: Int, first: Int, count: Int, duty: Duty, form: Form, ranks: Int, gap: Float, name: String, at: SIMD2<Float>, face: Float) {
        (self.side, self.first, self.count, self.duty, self.form, self.ranks, self.gap, self.name, self.at, self.face) = (side, first, count, duty, form, ranks, gap, name, at, face)
        (lead, left) = (first, count)
        let back = heading(face)
        trail = (0..<260).map { at - back * Float($0) * 6 }
    }
    /// Where the k-th ship belongs, ahead of the lead ship and to its left.
    func station(_ k: Int, of n: Int, _ rig: Rig) -> SIMD2<Float> {
        switch form {
        case .ahead: return SIMD2(-Float(k) * rig.long * gap, 0)
        case .abreast:
            let files = (count + ranks - 1) / ranks, f = k % files, r = k / files
            return SIMD2(-Float(r) * rig.long * 1.3 - Float((f + 1) / 2) * rig.long * 0.10, Float((f + 1) / 2) * (f % 2 == 1 ? 1 : -1) * rig.long * gap + (r % 2 == 1 ? rig.long * gap * 0.5 : 0))
        case .ring: let a = (Float(k) + 0.5) / Float(max(n, 1)) * 2 * .pi; return SIMD2(cos(a) * gap * 1.15, sin(a) * gap)
        case .loose: return SIMD2(-abs(Float(k) - Float(count - 1) / 2) * rig.long * 0.8, (Float(k) - Float(count - 1) / 2) * rig.long * gap)
        }
    }
}

/// Which ships are near a place: chains through a net of squares, made anew each tick.
struct Mesh {
    static let square: Float = 72
    let wide: Int, high: Int
    private var head: [Int32], next: [Int32]
    init(_ size: SIMD2<Float>, _ ships: [Armada.Ship]) {
        (wide, high) = (Int(size.x / Mesh.square) + 3, Int(size.y / Mesh.square) + 3)
        head = Array(repeating: -1, count: wide * high)
        next = Array(repeating: -1, count: ships.count)
        for i in ships.indices.reversed() where ships[i].state != .gone { let c = cell(ships[i].at); next[i] = head[c]; head[c] = Int32(i) }
    }
    @inline(__always) private func cell(_ p: SIMD2<Float>) -> Int { min(max(Int(p.x / Mesh.square) + 1, 0), wide - 1) + min(max(Int(p.y / Mesh.square) + 1, 0), high - 1) * wide }
    /// All in the squares about a place, in the order of their numbers within each. Into a list, as a closure would be handed a copy of the whole battle.
    @inline(__always) func near(_ p: SIMD2<Float>, _ reach: Float, _ out: inout [Int]) {
        out.removeAll(keepingCapacity: true)
        let x0 = min(max(Int((p.x - reach) / Mesh.square) + 1, 0), wide - 1), x1 = min(max(Int((p.x + reach) / Mesh.square) + 1, 0), wide - 1)
        let y0 = min(max(Int((p.y - reach) / Mesh.square) + 1, 0), high - 1), y1 = min(max(Int((p.y + reach) / Mesh.square) + 1, 0), high - 1)
        for y in y0...y1 { for x in x0...x1 { var i = head[y * wide + x]; while i >= 0 { out.append(Int(i)); i = next[Int(i)] } } }
    }
}

extension Armada {
    /// Who sees whom. What one ship sees its fleet knows.
    mutating func look(_ sea: Sea) {
        let rigs = navy.rigs, now = clock, eyes = squads.map { $0.duty == .scouts || $0.duty == .hunters }
        var nearest: Float = 9999
        for i in ships.indices where afloat(i) {
            var sees = false
            let a = ships[i], covert = a.under > 0.5
            for j in ships.indices where ships[j].side != a.side && fights(j) {
                let d = simd_distance(ships[j].at, a.at)
                if !eyes[Int(a.squad)], !eyes[Int(ships[j].squad)], fights(i) { nearest = min(nearest, d) }
                if !sees, d < (covert ? 60 : rigs[Int(ships[j].rig)].sight * (eyes[Int(ships[j].squad)] ? 1.5 : 1)), d < 90 || !sea.hides(ships[j].at, a.at) { sees = true }
            }
            if !sees, !covert { for r in runners where r.kind != .none && Int(r.side) != Int(a.side) && r.kind.rawValue >= Runner.Kind.fighter.rawValue && simd_distance(r.at, a.at) < (r.kind == .spy ? 230 : 130) { sees = true; break } }
            // Who fires is seen by his flash.
            if a.heat > 0.7, !covert { sees = true }
            if sees {
                if ships[i].heard < 0 { ships[i].heard = now }
                ships[i].known = a.at
                ships[i].heard = now
            }
            ships[i].seen += ((sees ? 1 : 0) - ships[i].seen) * (sees ? 0.25 : 0.03)
        }
        gap = nearest
        if gap < navy.near * 0.55, met == nil { met = clock }
    }
    /// The nearest squadron of the other side that still counts.
    func rival(_ q: Int) -> Int? {
        let me = squads[q]
        func counts(_ k: Int) -> Bool { squads[k].side != me.side && squads[k].left > 0 && squads[k].duty != .scouts && squads[k].duty != .fire && squads[k].duty != .hunters }
        if me.order.target >= 0, counts(me.order.target) { return me.order.target }
        let all = squads.indices.filter(counts)
        return (all.isEmpty ? squads.indices.filter { squads[$0].side != me.side && squads[$0].left > 0 } : all).min { simd_distance(squads[$0].at, me.at) < simd_distance(squads[$1].at, me.at) }
    }

    /// Those of a squadron that still fight. A plain loop: what a closure is handed would be a copy of the whole battle.
    func fighting(_ q: Int) -> [Int] {
        var out: [Int] = []
        for i in squads[q].ships where ships[i].state == .fights { out.append(i) }
        return out
    }
    /// What every captain wants of his helm and of his engines, his oars or his sails.
    mutating func captains(_ sea: Sea, _ rigs: [Rig], _ dt: Float) {
        let mesh = Mesh(sea.size, ships), drive = rigs[0].drive, lined = era == .powder || era == .greatWar, group = era == .worldWar || era == .jets
        // How many already make for each ship.
        var after = [Int](repeating: 0, count: ships.count)
        for s in ships where s.state == .fights && s.target >= 0 { after[Int(s.target)] += 1 }
        for q in squads.indices {
            if let o = squads[q].next, n >= squads[q].reads || dream { (squads[q].order, squads[q].leg, squads[q].next, squads[q].loose, squads[q].done, squads[q].back, squads[q].via, squads[q].idle) = (o, 0, nil, false, o.act == .scout ? squads[q].done : nil, nil, nil, 0) }
            let all = fighting(q)
            squads[q].left = all.count
            guard let first = all.first else { continue }
            squads[q].at = all.reduce(SIMD2<Float>()) { $0 + ships[$1].at } / Float(all.count)
            // Who leads a line is not changed because he is alongside an enemy for a moment.
            if !all.contains(squads[q].lead) { squads[q].lead = squads[q].turned ? all.last! : first }
            // But a rank does not wait for one ship that is fast to another.
            if squads[q].form == .abreast, ships[squads[q].lead].held >= 0 || ships[squads[q].lead].back > 0, let free = all.first(where: { ships[$0].held < 0 && ships[$0].back <= 0 }) { squads[q].lead = free }
            let lead = squads[q].lead, rig = rigs[Int(ships[lead].rig)]
            let d = turn(squads[q].face, ships[lead].head)
            squads[q].face += d * min(dt * (squads[q].form == .abreast ? 0.5 : 1.5), 1)
            while simd_distance(squads[q].trail[0], ships[lead].at) >= 6 {
                let t = squads[q].trail[0]
                squads[q].trail.insert(t + simd_normalize(ships[lead].at - t) * 6, at: 0)
                squads[q].trail.removeLast()
            }
            if clock < squads[q].order.hour, squads[q].order.act == .charge, rig.bomb == 0, nearest(lead, 120, scouts: false) != nil { squads[q].order.hour = 0; squads[q].leg = squads[q].order.route.count }
            let s = squads[q], waits = clock < s.order.hour
            // Once all have come round, the last is the first, and the others are in her wake.
            if s.order.act == .about, s.done == nil, let to = s.order.route.last, all.allSatisfy({ simd_dot(heading(ships[$0].head), to - s.at) > 0.85 * simd_distance(to, s.at) }) {
                squads[q].done = clock
                squads[q].turned.toggle()
                let order = squads[q].turned ? Array(all.reversed()) : all
                squads[q].lead = order[0]
                squads[q].face = ships[order[0]].head
                var trail: [SIMD2<Float>] = [], from = ships[order[0]].at
                for p in order.dropFirst().map({ ships[$0].at }) + [ships[order.last!].at - heading(ships[order.last!].head) * 2000] {
                    let part = max(Int(simd_distance(p, from) / 6), 1)
                    trail += (0..<part).map { from + (p - from) * (Float($0) / Float(part)) }
                    from = p
                }
                squads[q].trail = Array(trail.prefix(squads[q].trail.count))
                continue
            }
            if s.order.act == .about, let to = s.order.route.last, s.done.map({ clock - $0 > 24 }) ?? false || simd_distance(to, s.at) < 60 || !sea.inside(ships[lead].at, 130) { squads[q].order = Order(act: .abeam, range: 430); squads[q].done = nil }
            // The lead ship goes where the order takes the squadron.
            var aim: SIMD2<Float>?, pace = s.order.pace, enemy = rival(q)
            if s.order.act == .run { enemy = nil }
            let me = ships[lead].at
            if !s.loose {
                if waits {
                    pace = 0
                    // Who waits for his moment keeps near the great ships until then.
                    if s.duty == .reserve, rig.bomb == 0, let l = squads.first(where: { $0.side == s.side && $0.duty == .line && $0.left > 0 }) {
                        let to = ships[l.lead].at - heading(l.face) * rig.long * (Float(l.ranks) * 1.3 + 2.2)
                        if simd_dot(to - me, heading(l.face)) > rig.long * 0.5 { (aim, pace) = (to + heading(l.face) * 40, min(max((ships[l.lead].speed + simd_dot(to - me, heading(l.face)) * 0.1) / rig.speed, 0.15), 1)) }
                    }
                    if s.duty == .fire, let l = squads.first(where: { $0.side == s.side && $0.duty == .line && $0.left > 0 }) {
                        let (post, along) = lee(q, l), off = post - me
                        (aim, pace) = (me + along * 30 + off, min(max((ships[l.lead].speed + simd_dot(off, along) * 0.08 + max(simd_length(off) - 60, 0) * 0.05) / rig.speed, 0.1), 1))
                    }
                    if s.order.act == .dash, let l = squads.first(where: { $0.side == s.side && $0.duty == .line && $0.left > 0 }) {
                        let way = heading(l.face), hand: Float = simd_dot(ships[lead].at - l.at, leftOf(way)) > 0 ? 1 : -1
                        (aim, pace) = (ships[l.lead].at + way * 150 + leftOf(way) * hand * 62, min(max(0.4 + simd_dot(ships[l.lead].at + way * 60 - ships[lead].at, way) * 0.006, 0.25), 1))
                    }
                }
                else if s.leg < s.order.route.count, s.order.act != .scout || s.done == nil {
                    let to = s.order.route[s.leg], d = to - me
                    if simd_length(d) < max(rig.long * 1.5, 46) || (s.leg > 0 && simd_dot(d, to - s.order.route[s.leg - 1]) < 0) { squads[q].leg += 1 }
                    aim = to
                    if s.leg + 1 < s.order.route.count, simd_length(d) < 90 { aim = to + (s.order.route[s.leg + 1] - to) * (1 - simd_length(d) / 90) * 0.4 }
                    // Oars and swarms go for whoever comes near them on the way.
                    if let e = enemy, s.order.act == .charge, simd_distance(squads[e].at, me) < 130 { squads[q].leg = s.order.route.count }
                } else { (aim, pace) = manoeuvre(q, enemy, sea, rig) }
                if !rig.dives, s.order.act == .charge || s.order.act == .pierce && s.done != nil, !waits, let e = nearest(lead, 9999, scouts: false), simd_distance(ships[e].at, me) < (drive == .oars ? 150 : 170) { squads[q].loose = true }
                if s.order.act == .lurk, let e = nearest(lead, 170, scouts: false), ships[e].seen > 0.3 { squads[q].loose = true }
            }
            if let to = aim { aim = keepOff(q, to, sea, rig) }
            // Whoever has beaten those before him goes into the flank of those who still stand.
            if !dream || n % 4 == 0, met != nil, drive == .oars || era == .medieval, s.duty != .scouts, admirals.allSatisfy({ $0.broken == nil }) {
                let near = !waits && (s.order.act == .charge || s.order.act == .stand || s.order.act == .lurk) && nearest(lead, 240, scouts: false) == nil
                squads[q].idle = near ? s.idle + dt * (dream ? 4 : 1) : 0
                if squads[q].idle > (s.order.act == .stand ? 16 : 6) { (squads[q].order, squads[q].leg, squads[q].loose, squads[q].idle) = (Order(act: .charge), 0, true, 0) }
            }
            // The guard goes where those it guards go.
            let ward = s.order.act == .screen ? squads.indices.first { squads[$0].side == s.side && squads[$0].duty == .carriers && squads[$0].left > 0 } ?? squads.indices.first { squads[$0].side == s.side && squads[$0].duty == .line && squads[$0].left > 0 } : nil
            for (k, i) in all.enumerated() {
                if ships[i].back > 0 { ships[i].back -= dt; ships[i].pace = -0.35; ships[i].course = ships[i].head; continue }
                if ships[i].held >= 0 { ships[i].pace = 0; continue }
                if s.loose, engage(i, sea, rigs, &after) { continue }
                if s.order.act == .about, !waits {
                    let to = s.order.route.last ?? me + heading(s.face) * 300
                    (ships[i].course, ships[i].pace) = (bearing(to - squads[q].at), 0.95)
                    continue
                }
                // Hove to beside the line they lie as it does.
                if lined, s.duty == .scouts, s.done != nil, let b = s.back, abs(ships[i].speed) < 3 { ships[i].head += turn(ships[i].head, bearing(b)) * min(dt * 0.3, 1) }
                if i == lead, ward == nil {
                    if let aim { ships[i].course = bearing(aim - me); ships[i].pace = pace } else { ships[i].pace = 0; if s.order.act == .stand { ships[i].course = bearing(sea.gates[s.side].face) } else if let e = enemy, waits { ships[i].course = bearing(squads[e].at - me) } }
                    continue
                }
                // The rest keep station on the lead ship: in its very wake if they go in line, else where the shape of the squadron has them.
                var base = ward.map { ships[squads[$0].lead].at } ?? me
                // Round carriers everybody keeps his bearing from them, and in a turn everybody turns where he is.
                let still = group && (ward != nil || s.duty == .carriers)
                let way = still || s.order.act == .stand && s.form == .abreast ? sea.gates[s.side].face : s.duty == .scouts && s.done != nil && lined ? s.back ?? heading(s.face) : heading(ward.map { squads[$0].face } ?? s.face), file = s.duty == .scouts && s.done != nil && lined, place = ward != nil && s.form == .ahead && era == .drones ? SIMD2(85, k % 2 == 0 ? 42 : -42) : file ? SIMD2(Float((all.firstIndex(of: lead) ?? 0) - k) * rig.long * 1.9, 0) : (ward != nil && s.form == .ahead ? SIMD2(130, 0) : .zero) + s.station(s.form == .abreast ? i - s.first : k, of: all.count, rig)
                if s.form == .abreast, lead != s.first { let own = s.station(lead - s.first, of: all.count, rig); base -= way * own.x + leftOf(way) * own.y }
                if still, let w = ward { let own = squads[w].station(squads[w].lead - squads[w].first, of: squads[w].left, rigs[Int(ships[squads[w].lead].rig)]); base -= way * own.x + leftOf(way) * own.y }
                var spot = base + way * place.x + leftOf(way) * place.y, to = still ? heading(ships[ward.map { squads[$0].lead } ?? lead].head) : way, pull = ships[ward.map { squads[$0].lead } ?? lead].speed
                if s.form == .ahead, ward == nil {
                    let far = Float(k - (all.firstIndex(of: lead) ?? 0)) * (s.turned ? -1 : 1) * rig.long * s.gap
                    guard far > 0 else { ships[i].course = ships[lead].head; ships[i].pace = 0.4; continue }
                    let j = min(max(Int(far / 6), 0), squads[q].trail.count - 4)
                    spot = squads[q].trail[j]
                    to = simd_normalize(squads[q].trail[max(j - 3, 0)] - squads[q].trail[j + 3] + SIMD2(1e-4, 0))
                }
                for _ in 0..<3 where sea.depth(at: spot) < sea.draught * 1.5 && sea.inside(spot, -200) { spot += sea.seaward(spot) * 24 }
                if s.duty == .scouts, !dream {
                    if (n + i) % 20 == 0 { ships[i].via = sea.inside(spot) && !sea.clear(ships[i].at, spot) ? sea.way(ships[i].at, spot)[1] : .zero }
                    if ships[i].via != .zero { ships[i].course = bearing(ships[i].via - ships[i].at); ships[i].pace = 0.8; continue }
                }
                let off = spot - ships[i].at, far = simd_length(off), lag = simd_dot(off, to), mine = rigs[Int(ships[i].rig)]
                // They keep their front, whoever comes and from wherever.
                if s.order.act == .stand || waits && s.form == .abreast && drive == .oars && aim == nil, far < rig.long * 3 {
                    // A rank that lies still is dressed by its oars: a little ahead, astern, to either side.
                    ships[i].course = bearing(sea.gates[s.side].face)
                    ships[i].pace = min(max(lag / 60, -0.12), 0.25)
                    if far > 3 { ships[i].at += (off - to * lag) / far * 1.6 * dt }
                    continue
                }
                if waits || pace == 0 && ward == nil && far < rig.long * 0.7 { ships[i].pace = min(far / (rig.long * 2), 0.4) * (lag > 0 ? 1 : 0); ships[i].course = far > rig.long * 0.7 ? bearing(off) : s.duty == .scouts ? bearing(way) : enemy.map { s.order.act == .stand ? bearing(squads[$0].at - ships[i].at) : s.face } ?? s.face }
                else {
                    ships[i].course = bearing(to * max(mine.long * 1.6, 40) + off * (far > mine.long * 3 ? 3 : 1))
                    ships[i].pace = min(max((pull + lag * 0.16) / mine.speed, lag < -mine.long ? 0.12 : lined && s.form == .ahead ? min(0.3, pull / mine.speed) : 0.3), 1)
                }
            }
        }
        // Those who run make for the edge they came from; those who have struck lie to.
        for i in ships.indices where ships[i].state == .runs {
            if ships[i].flees == 0 { ships[i].flees = open(i, sea) }
            let to = SIMD2(ships[i].flees < 0 ? -160 : sea.size.x + 160, simd_mix(ships[i].at.y, sea.size.y / 2, 0.3))
            ships[i].pace = 1
            ships[i].course = bearing(sea.way(ships[i].at, to)[1] - ships[i].at)
        }
        // A prize goes home under those who took her.
        for i in ships.indices where prize(i) && (n + i) % 10 == 0 { ships[i].pace = ships[i].fire > 0.3 ? 0 : 0.34; ships[i].course = bearing(sea.way(ships[i].at, home(Int(ships[i].side), ships[i].at, sea))[1] - ships[i].at) }
        // Nobody runs his friends down, nor aground.
        var by: [Int] = []
        let inLine = squads.map { $0.form == .ahead }, great = squads.map { lined && $0.duty == .line }, small = squads.map { $0.duty == .scouts || $0.duty == .fire }, loose = squads.map { $0.loose }, leaves = squads.map { $0.order.act.leaves }
        for i in ships.indices where (afloat(i) || prize(i)) && ships[i].held < 0 && ships[i].back <= 0 {
            let a = ships[i], rig = rigs[Int(a.rig)], way = heading(a.head), reach = rig.long * 1.5 + a.speed * 1.2
            var shy: Float = 0, slow: Float = 1
            let hot = loose[Int(a.squad)] && rig.bomb == 0 && a.target >= 0 && simd_distance(ships[Int(a.target)].at, a.at) < 150
            mesh.near(a.at, reach, &by)
            for j in by {
                guard j != i, ships[j].side == a.side || !afloat(j) || ships[j].held >= 0 && ships[j].side != a.side && a.target != Int32(j) else { continue }
                // The line has the right of way over those who are not of it.
                if great[Int(a.squad)], small[Int(ships[j].squad)], ships[j].side == a.side, afloat(j) { continue }
                let d = ships[j].at - a.at, far = simd_length(d), x = simd_dot(d, way), y = simd_dot(d, leftOf(way)), room = (rig.long + rigs[Int(ships[j].rig)].long) * 0.36
                guard far < reach, x > 0, abs(y) < room else { continue }
                let near = 1 - far / reach, clear = (rig.wide + rigs[Int(ships[j].rig)].wide) * 0.6
                // Ranks row side by side, and nobody rows into a scrum where there is no water.
                if ships[j].squad == a.squad, !loose[Int(a.squad)], !inLine[Int(a.squad)], abs(y) > clear, abs(turn(a.head, ships[j].head)) < 0.4 { continue }
                if hot, afloat(i), j != Int(a.target), abs(y) < clear, x < (rig.long + rigs[Int(ships[j].rig)].long) * 0.62 { slow = 0 }
                shy += (y > 0 ? -1 : 1) * near * (1 - abs(y) / room) * (inLine[Int(a.squad)] && ships[j].squad == a.squad ? 0.3 : afloat(j) ? 1 : 1.8)
                // Nobody stops for a wreck, or for one who lies still: he goes round.
                if far < rig.long * 1.25, simd_dot(heading(ships[j].head), way) > 0.2 || !afloat(j) { slow = min(slow, max((far - rig.long * 0.75) / (rig.long * 0.5), !afloat(j) || leaves[Int(a.squad)] ? 0.6 : squads[Int(a.squad)].lead == i ? 0.45 : great[Int(a.squad)] || group ? 0 : 0.1)) }
            }
            if shy != 0 { ships[i].course += min(max(shy * 1.6, -0.9), 0.9) }
            if slow < 1 { ships[i].pace *= slow }
            if n % 3 == 0 || dream {
                let out = a.at + heading(ships[i].course) * (rig.long * 1.2 + a.speed * 3)
                if sea.depth(at: out) < sea.draught * 1.5 || sea.depth(at: a.at + way * (rig.long * 0.8 + a.speed * 2)) < sea.draught * 1.4 {
                    let away = sea.seaward(out) + sea.seaward(a.at)
                    if simd_length(away) > 0.01 { ships[i].course = bearing(way * 0.35 + simd_normalize(away) * 1.0) }
                }
                if a.state == .fights, !sea.inside(a.at + heading(ships[i].course) * 60, 12), !leaves[Int(a.squad)] { ships[i].course = bearing(way * 0.3 + simd_normalize(sea.size / 2 - a.at)) }
            }
        }
        if drive == .sail { beatUp(sea, rigs) }
    }
    /// On which side the sea is open to one who runs: home if he can, but not through the enemy, and before the wind if he sails.
    private func open(_ i: Int, _ sea: Sea) -> Float {
        var press: Float = sea.gates[Int(ships[i].side)].at.x < sea.size.x / 2 ? 0.002 : -0.002
        if navy.rigs[Int(ships[i].rig)].drive == .sail { press -= simd_normalize(sea.wind).x * 0.004 }
        for e in ships where e.side != ships[i].side && e.state == .fights { let d = e.at - ships[i].at, far = simd_length(d) + 100; press += d.x / (far * far) }
        return press > 0 ? -1 : 1
    }
    /// Where a side goes when it has had enough.
    func home(_ s: Int, _ from: SIMD2<Float>, _ sea: Sea) -> SIMD2<Float> { let g = sea.gates[s]; return SIMD2(g.at.x < 1 ? -160 : sea.size.x + 160, simd_mix(from.y, g.at.y, 0.6)) }

    /// No sail goes straight up the wind: it goes by the nearer of the two courses that will.
    private mutating func beatUp(_ sea: Sea, _ rigs: [Rig]) {
        let up = bearing(-sea.wind), close: Float = 1.08
        for i in ships.indices where afloat(i) && rigs[Int(ships[i].rig)].drive == .sail {
            let d = turn(up, ships[i].course)
            guard abs(d) < close else { ships[i].tack = 0; continue }
            if ships[i].tack == 0 { ships[i].tack = turn(up, ships[i].head) > 0 ? 1 : -1 }
            if d * ships[i].tack < -0.45 { ships[i].tack = -ships[i].tack }
            ships[i].course = up + ships[i].tack * close
        }
    }

    /// The lead ship looks well ahead, for all that follow it: it goes round an island, and before shallow water or the edge of the sea it leads the line back the way it came.
    private mutating func keepOff(_ q: Int, _ to: SIMD2<Float>, _ sea: Sea, _ rig: Rig) -> SIMD2<Float> {
        let s = squads[q], me = ships[s.lead].at, mine = heading(ships[s.lead].head)
        if s.form == .ahead, s.count > 2, s.order.act == .abeam || s.order.act == .cross || s.order.act == .pierce && s.done == nil {
            // Until it has come round it does nothing else.
            if let back = s.back { if simd_dot(mine, back) > 0.92 { squads[q].back = nil } else { return me + back * 60 + leftOf(back) * (simd_dot(mine, leftOf(back)) > 0 ? 34 : -34) } }
            let d = to - me, way = simd_length(d) > 1 ? d / simd_length(d) : mine, look = min(max(Float(s.left) * rig.long * s.gap * 0.4, rig.long * rig.turn * 2.6), 230)
            func bars(_ w: SIMD2<Float>) -> Bool { [Float(0.35), 0.7, 1].contains { x in let p = me + w * look * x; return sea.depth(at: p) < sea.draught * 1.7 || !sea.inside(p, 40) } }
            if bars(way), bars(simd_normalize(way + mine * 0.8)) {
                // Back, and a little to the side where the water is deep.
                let off = sea.seaward(me + way * look), open = sea.inside(me + way * look, 40) ? off : simd_normalize(sea.size / 2 - me)
                squads[q].back = simd_normalize(-way * 0.75 + (simd_length(open) > 0.1 ? open : -way) * 0.65)
                squads[q].done = squads[q].done ?? clock
                return me + squads[q].back! * 60
            }
            return to
        }
        // No course is laid for where she would lie aground.
        var to = to
        for _ in 0..<16 where sea.inside(to) && sea.depth(at: to) < sea.draught * 1.9 { to += sea.seaward(to) * 14 }
        guard !dream, simd_distance(to, me) > 60 else { return to }
        if n % 15 == q % 15 { squads[q].via = sea.inside(to, 0) && !sea.clear(me, to) ? sea.way(me, to)[1] : nil }
        return squads[q].via ?? to
    }

    /// Where the lead ship makes for once its route is run, and how fast; nil: it lies to.
    private mutating func manoeuvre(_ q: Int, _ enemy: Int?, _ sea: Sea, _ rig: Rig) -> (SIMD2<Float>?, Float) {
        let s = squads[q], me = ships[s.lead].at, mine = heading(ships[s.lead].head)
        switch s.order.act {
        case .stand, .lurk: return (nil, 0)
        case .follow:
            // In the wake of the last ship of those ahead; on its own once they are no line any more.
            let o = s.order.target
            guard o >= 0, squads[o].left > 0, !squads[o].loose, admirals[s.side].broken == nil else { squads[q].order.act = o >= 0 && squads[o].order.act == .course ? .course : .charge; squads[q].order.target = -1; return (me + mine * 60, 0.6) }
            let t = squads[o], back = Float(t.left) * rig.long * t.gap, j = min(max(Int(back / 6), 0), t.trail.count - 6), spot = t.trail[j], to = simd_normalize(t.trail[max(j - 4, 0)] - t.trail[j + 4] + SIMD2(1e-4, 0)), off = spot - me, far = simd_length(off)
            // While they are still far ahead it cuts the corner to where they are going.
            if far > 200 { return (t.trail[max(j - 14, 0)], 1) }
            return (me + to * 50 + off * (far > 70 ? 3 : 1), min(max((ships[t.lead].speed + simd_dot(off, to) * 0.12) / rig.speed, 0.2), 1))
        case .screen: return (nil, 0)
        case .chase:
            // The nearest that runs, or the way they went.
            let prey = ships.indices.filter { ships[$0].side != UInt8(s.side) && ships[$0].state == .runs && sea.inside(ships[$0].at) }.min { simd_distance(ships[$0].at, me) < simd_distance(ships[$1].at, me) }
            return (prey.map { ships[$0].at } ?? me + (sea.gates[1 - s.side].at.x < 1 ? SIMD2(-120, 0) : SIMD2(120, 0)), prey == nil ? 0.3 : 1)
        case .about: return (nil, 0.9)
        case .land, .run: return (s.order.act == .run ? home(s.side, me, sea) : s.order.route.last.map { me + ($0 - me) * 3 }, 1)
        case .scout:
            // Once it has seen them its work is to say so: home with it, and out of the way behind its own great ships.
            if s.done != nil || gap < navy.near, let l = squads.first(where: { $0.side == s.side && $0.duty == .line && $0.left > 0 }) {
                // Beside a line that is under way, never across it: on the side where there is no enemy.
                if l.form == .ahead {
                    let (post, along) = lee(q, l), off = post - me
                    squads[q].back = along
                    return (post + along * 40, min(max((ships[l.lead].speed + simd_dot(off, along) * 0.08 + max(simd_length(off) - 90, 0) * 0.05) / rig.speed, simd_dot(off, along) > -25 ? 0.1 : 0), 1))
                }
                let to = l.at - heading(l.face) * 150 + leftOf(heading(l.face)) * 70
                return (to, simd_distance(to, me) > 140 ? 1 : simd_distance(to, me) > 46 ? 0.4 : 0)
            }
            guard let e = enemy else { return (me + mine * 100, 0.5) }
            // It keeps them in sight, and out of reach.
            let d = me - squads[e].at, far = max(simd_length(d), 1), keep = max(rig.sight * 0.45, 170)
            return (squads[e].at + d / far * keep + leftOf(d / far) * 120, far < keep * 0.8 ? 1 : 0.6)
        case .course:
            if era == .powder {
                // The line is formed: it waits with hardly any way on, and takes them as they come.
                if let e = enemy, simd_distance(ships[squads[e].lead].at, me) < 330 { squads[q].order = Order(act: .abeam, target: e, range: 88) }
                return (me + mine * 100, 0.2)
            }
            // Up and down across the way the enemy comes, until told otherwise.
            guard let last = s.order.route.last else { return (nil, 0) }
            let from = s.order.route.count > 1 ? s.order.route[s.order.route.count - 2] : me
            squads[q].order.route = [last, from + (from - last) * 0.15 + leftOf(simd_normalize(last - from + SIMD2(1e-3, 0))) * (last.y > from.y ? 60 : -60)]
            squads[q].order.route = squads[q].order.route.map { simd_clamp($0, SIMD2(130, 110), sea.size - SIMD2(130, 110)) }
            squads[q].leg = 1
            return (squads[q].order.route[1], s.order.pace)
        case .abeam, .cross:
            guard let e = enemy else { return (me + mine * 100, 0.5) }
            let t = squads[e], range = s.order.range
            if s.duty == .wing, let l = squads.first(where: { $0.side == s.side && $0.duty == .line && $0.left > 0 }) {
                // The fast ones are the head of the line, a little way on in front of it.
                let way = heading(l.face), post = ships[l.lead].at + way * (Float(s.left) * rig.long * s.gap + 100), off = post - me
                return (post + way * 70, min(max((ships[l.lead].speed + simd_dot(off, way) * 0.08 + max(simd_length(off) - 120, 0) * 0.04) / rig.speed, 0.15), 1))
            }
            if s.order.act == .cross, s.done == nil {
                // Across the head of their line, and then along it.
                let at = ships[t.lead].at, way = heading(t.face), left = leftOf(way), side: Float = s.order.hand != 0 ? s.order.hand : simd_dot(me - at, left) > 0 ? 1 : -1
                // They come on while it gets there.
                let over = left * -side, x = simd_dot(me - at, over), pace = ships[t.lead].speed
                var secs: Float = 0
                for _ in 0..<8 { secs = (secs + simd_distance(at + way * (pace * secs + range), me) / rig.speed) / 2 }
                let point = at + way * (pace * secs + range)
                if x < 150, simd_dot(me - at, way) > 60 { return (point + over * min(max(x + 170, -200), 330), 1) }
                squads[q].done = clock
            }
            if s.order.act == .abeam, s.order.hand != 0, s.done == nil {
                // Round the head of their line, to its far side.
                let way = heading(t.face), far = leftOf(way) * s.order.hand, d = me - ships[t.lead].at, x = simd_dot(d, far), ahead = simd_dot(d, way)
                if x < range * 0.6, ahead > 30 { return (ships[t.lead].at + way * (range + max(80 - x, 0) * 0.5) + far * min(max(x + 150, -120), range * 1.4), 1) }
                squads[q].done = clock
            }
            // The nearest of their great ships that is not already behind: two lines may go the same way or pass each other, but keep so far apart.
            var near: Int?, best: Float = 1e9
            for k in squads.indices where squads[k].side == t.side && (squads[k].duty == t.duty || k == e || squads[k].duty == .wing) {
                for j in squads[k].ships where fights(j) {
                    let d = ships[j].at - me, far = simd_length(d) + (simd_dot(d, mine) < 0 ? 160 : 0)
                    if far < best { (best, near) = (far, j) }
                }
            }
            guard let j = near else { return (me + mine * 100, 0.5) }
            let its = heading(ships[j].head), d = me - ships[j].at, far = simd_length(d)
            if far > max(range * 1.7, 340) {
                // Still far off: to where they will be, on the side that was chosen.
                let left = leftOf(its), side: Float = s.order.hand != 0 ? s.order.hand : simd_dot(d, left) > 0 ? 1 : -1
                return (ships[j].at + left * side * range + its * 60, 1)
            }
            var along = simd_dot(its, mine) >= 0 ? its : -its
            // Past the last of them it goes about, towards them.
            if simd_dot(d, along) > 70 + rig.long { along = -along }
            let n = leftOf(along) * (simd_dot(d, leftOf(along)) > 0 ? 1 : -1), off = range - simd_dot(d, n), pull = simd_dot(its, along) > 0 ? min(max(0.62 - simd_dot(d, along) * 0.006, 0.35), 1) : 0.62
            // Far too near, it turns away hard.
            return (me + along * (far < range * 0.62 ? 45 : 100) + n * min(max(off * 1.1, -130), 130), pull)
        case .pierce:
            guard let e = enemy else { return (me + mine * 100, 0.6) }
            if s.done != nil { return (me + mine * 60, 1) }
            let alive = fighting(e)
            guard let first = alive.first else { return (me + mine * 100, 0.6) }
            // Between two of their ships: the first gap from a third of the way down that has not gone by yet; and to where it will be by the time she is there.
            let its = heading(ships[alive.first { ships[$0].held < 0 } ?? first].head)
            func gap(_ k: Int) -> SIMD2<Float> { ships[alive[k]].at - its * rig.long * 0.7 }
            let k = (min(alive.count / 3, alive.count - 1)..<alive.count).first { simd_dot(me - gap($0), its) > 10 } ?? alive.count - 1, at = gap(k), pace = ships[alive[k]].speed
            if abs(simd_dot(me - at, leftOf(its))) < 12, simd_distance(at, me) < 70 { squads[q].done = clock }
            var secs: Float = 0
            for _ in 0..<6 { secs = min((secs + simd_distance(at + its * pace * secs, me) / max(rig.speed * 0.7, 1)) / 2, 25) }
            let to = at + its * pace * secs
            return (to + simd_normalize(to - me + SIMD2(1e-3, 0)) * 60, 1)
        case .charge:
            guard let e = enemy else { return (me + mine * 60, 0.5) }
            let t = ships[squads[e].lead], far = simd_distance(squads[e].at, me)
            if rig.dives, far < 120 { return (squads[e].at, 0.3) }
            return (squads[e].at + heading(t.head) * t.speed * min(far / (rig.speed + 6), 6), s.order.pace)
        case .dash:
            guard let e = enemy else { return (me + mine * 60, 0.5) }
            let t = ships[squads[e].lead], far = simd_distance(t.at, me)
            // In at the van, let go, and out behind smoke.
            if s.done == nil, far < s.order.range || s.ships.allSatisfy({ !fights($0) || ships[$0].stock <= 0 }) { squads[q].done = clock }
            if let done = squads[q].done {
                if clock - done < 6 { return (me + leftOf(mine) * 60 * (s.order.hand == 0 ? 1 : s.order.hand) + mine * 30, 1) }
                guard let l = squads.first(where: { $0.side == s.side && $0.duty == .line && $0.left > 0 }) else { return (sea.gates[s.side].at, 0.7) }
                // Then beside its own great ships, on the side away from the enemy, never through their line, and clear of their guns; and in once more when the tubes are full again.
                let way = heading(l.face), hand: Float = simd_dot(t.at - ships[l.lead].at, leftOf(way)) > 0 ? -1 : 1, second = squads.firstIndex { $0.side == s.side && $0.duty == .strike } != q, post = ships[l.lead].at - way * (second ? 210 : 40) + leftOf(way) * hand * 125, off = post - me
                if clock - done > 34, squads[q].runs < 2, simd_length(off) < 150 {
                    squads[q].done = nil
                    squads[q].runs += 1
                    for i in s.ships where fights(i) { ships[i].stock = max(ships[i].stock, 1) }
                }
                // Round the head of the line, if the post lies beyond it.
                let across = simd_dot(me - ships[l.lead].at, leftOf(way)) * hand, ahead = simd_dot(me - ships[l.lead].at, way), to = across < 0 && ahead < 150 ? ships[l.lead].at + way * (squads.contains { $0.side == s.side && $0.duty == .wing && $0.left > 0 } ? 390 : 230) - leftOf(way) * hand * 90 : post
                return (to + way * 50, min(max((ships[l.lead].speed + simd_dot(off, way) * 0.06 + max(simd_length(off) - 160, 0) * 0.05) / rig.speed, 0.25), 1))
            }
            return (t.at + heading(t.head) * t.speed * min(far / rig.speed, 9), 1)
        }
    }

    /// Where those go who are not of the line while it fights: abreast of the middle of all of it, on the side away from the enemy, and there round its head or its tail, never through it.
    /// Also which way the line goes there. On which side is settled once.
    private mutating func lee(_ q: Int, _ van: Squad) -> (SIMD2<Float>, SIMD2<Float>) {
        let side = squads[q].side, me = ships[squads[q].lead].at
        let all = squads.filter { $0.side == side && $0.duty == .line && $0.left > 0 }, mid = all[all.count / 2], k = min(mid.left * Int(rig(mid.lead).long * mid.gap / 12), mid.trail.count - 5), at = mid.trail[k]
        let along = simd_normalize(mid.trail[max(k - 4, 0)] - mid.trail[k + 4] + SIMD2(1e-4, 0)), way = heading(van.face), head = ships[van.lead].at
        if squads[q].runs == 0 {
            let foe = squads.filter { $0.side != side && $0.duty == .line && $0.left > 0 }.min { simd_distance($0.at, at) < simd_distance($1.at, at) }, there = simd_dot((foe?.at ?? at) - head, leftOf(way))
            squads[q].runs = (abs(there) > 50 ? there < 0 : simd_dot(me - head, leftOf(way)) > 0) ? 1 : -1
        }
        let hand = Float(squads[q].runs), post = at + leftOf(along) * hand * 100
        guard simd_distance(me, post) > 90, simd_dot(me - head, leftOf(way)) * hand < 60, simd_dot(me - at, leftOf(along)) * hand < 60 else { return (post, along) }
        if simd_dot(me - head, way) > -30 { return (head + way * 130 + leftOf(way) * hand * 110, along) }
        let last = all[all.count - 1], tail = last.trail[min(last.left * Int(rig(last.lead).long * last.gap / 6) + 14, last.trail.count - 1)]
        return (tail + leftOf(along) * hand * 60, along)
    }
    /// The nearest enemy that fights, within reach.
    func nearest(_ i: Int, _ reach: Float, scouts: Bool = true) -> Int? {
        var best: Int?, far = reach
        for j in ships.indices where ships[j].side != ships[i].side && fights(j) && ships[j].under < 0.5 && (scouts || squads[Int(ships[j].squad)].duty != .scouts) { let d = simd_distance(ships[i].at, ships[j].at); if d < far { (best, far) = (j, d) } }
        return best
    }

    /// A captain picks his enemy and lays his ship as his age did; false if there is none for him.
    private mutating func engage(_ i: Int, _ sea: Sea, _ rigs: [Rig], _ after: inout [Int]) -> Bool {
        let a = ships[i], rig = rigs[Int(a.rig)]
        var t = Int(a.target)
        // Two lie side by side or ram, three make a knot: the others look for water.
        let most = rig.bomb > 0 ? 99 : 2
        if t < 0 || !fights(t) || ships[t].side == a.side || (n + i) % 45 == 0 || after[t] > most {
            var best: Float = 3000, found = -1
            let scouts = squads.map { $0.duty == .scouts }
            // The nearest, the one ahead rather than behind, and not the one everybody is after.
            for j in ships.indices where ships[j].side != a.side && fights(j) && ships[j].under < 0.5 {
                let d = ships[j].at - a.at, far = simd_length(d)
                guard far < best * 1.3, after[j] - (t == j ? 1 : 0) < most else { continue }
                let score = far * (1.35 - 0.35 * simd_dot(d / max(far, 1), heading(a.head))) + (rig.bomb > 0 ? -220 * rigs[Int(ships[j].rig)].worth / 4 : 0) + (ships[j].held >= 0 ? (rig.ram > 0 ? 90 : 30) : 0) + (t == j ? -30 : 0) + (scouts[Int(ships[j].squad)] ? 160 : 0) + Float(after[j] - (t == j ? 1 : 0)) * 34
                if score < best { (best, found) = (score, j) }
            }
            if t >= 0 { after[t] -= 1 }
            if found >= 0 { after[found] += 1 }
            t = found
            ships[i].target = Int32(t)
        }
        guard t >= 0 else {
            // Nobody left for him: he lies on his oars, bow towards them.
            guard let e = nearest(i, 420) else { return false }
            (ships[i].pace, ships[i].course) = (0, bearing(ships[e].at - a.at))
            return true
        }
        let e = ships[t], foe = rigs[Int(e.rig)], d = e.at - a.at, far = max(simd_length(d), 0.1), to = d / far, its = heading(e.head)
        ships[i].pace = 1
        // Round an island, not at it.
        if n % 30 == i % 30, !dream { ships[i].via = far < 60 || sea.clear(a.at, e.at) ? .zero : sea.way(a.at, e.at)[1] }
        if ships[i].via != .zero { ships[i].course = bearing(ships[i].via - a.at); return true }
        if rig.bomb > 0 {
            // Fast, straight, and never quite straight.
            let lead = e.at + its * e.speed * far / rig.speed
            ships[i].course = bearing(lead - a.at) + (far > 60 ? 0.42 * sin(clock * 1.7 + Float(i) * 2.4) : 0)
        } else if rig.drive == .oars, rig.ram > 0 {
            // Into its side or its stern, never bow to bow: round it first if need be.
            let beam = abs(to.x * its.y - to.y * its.x), side: Float = simd_dot(a.at - e.at, leftOf(its)) > 0 ? 1 : -1
            let point = beam > 0.55 || far < rig.long * 0.8 ? e.at + its * e.speed * far / rig.speed * 0.8 : e.at + leftOf(its) * side * rig.long * 1.7 - its * foe.long * 0.3
            ships[i].course = bearing(point - a.at)
            if beam < 0.55, far < rig.long * 2 { ships[i].pace = 0.8 }
        } else if rig.boards, rig.drive == .oars || era == .medieval {
            ships[i].course = bearing(e.at + its * e.speed * min(far / rig.speed, 4) - a.at)
            if far < rig.long { ships[i].pace = 0.6 }
        } else {
            // Alongside, on whichever hand it is, going its way; and right up to one that has no fight left.
            let side: Float = simd_dot(a.at - e.at, leftOf(its)) > 0 ? 1 : -1, weak = rig.boards && e.crew < 0.45 && a.crew > 0.5, off = weak ? foe.wide * 0.7 : max(rig.long * 0.8, 34)
            let same: Float = simd_dot(heading(a.head), its) > -0.2 ? 1 : -1
            ships[i].course = bearing(e.at + leftOf(its) * side * off + its * same * rig.long * 0.9 - a.at)
            ships[i].pace = far < rig.long * 1.6 ? 0.5 : 0.9
        }
        return true
    }

    /// The ships go, each at its own weight.
    mutating func sail(_ sea: Sea, _ rigs: [Rig], _ dt: Float) {
        let blows = simd_normalize(sea.wind), lands = squads.map { $0.order.act == .land }
        for i in ships.indices where ships[i].state != .gone {
            let rig = rigs[Int(ships[i].rig)], live = afloat(i) || prize(i), power = ships[i].drive
            var wish = live && ships[i].held < 0 ? ships[i].pace * rig.speed * (0.25 + 0.75 * power) : 0
            if rig.drive == .sail {
                let c = simd_dot(heading(ships[i].head), blows)
                wish *= c < -0.62 ? 0.18 : c < -0.3 ? 0.62 : c < 0.75 ? 1 : 0.88
            }
            if ships[i].under > 0.5 { wish *= 0.7 }
            // Alight from end to end she goes nowhere.
            if ships[i].fire > 0.75, rig.drive != .screw, rig.bomb == 0 { wish = 0 }
            // Every rag of sail, every man at the oars.
            if ships[i].state == .runs { wish *= rig.drive == .screw ? 1.15 : 1.5 }
            let helm = live ? min(max(turn(ships[i].head, ships[i].course) * 2.4, -1), 1) : 0
            let w = helm * (abs(ships[i].speed) / (rig.turn * rig.long) + (ships[i].held < 0 ? rig.pivot * power : 0)) * (rig.drive == .sail ? 1.1 : 1)
            ships[i].head += w * dt
            wish *= 1 - 0.3 * abs(helm)
            ships[i].speed += (wish - ships[i].speed) * min(dt / (wish < ships[i].speed ? rig.gather * 1.3 : rig.gather), 1)
            var by = heading(ships[i].head) * ships[i].speed
            // What nobody steers drifts.
            if !live { by += sea.wind * 0.12 } else if rig.drive == .sail { by += sea.wind * 0.03 }
            var to = ships[i].at + by * dt
            if sea.depth(at: to) < sea.draught {
                to = ships[i].at + sea.seaward(ships[i].at) * (0.8 + abs(ships[i].speed) * 0.3) * dt
                ships[i].speed *= 1 - min(dt * 1.5, 0.5)
            }
            ships[i].at = to
            if rig.drive == .oars, live, ships[i].held < 0 { ships[i].beat += dt * (ships[i].pace == 0 ? 0.12 : 0.34 + 0.62 * abs(ships[i].speed) / rig.speed) * (ships[i].pace < 0 ? -1 : 1) }
            else if rig.drive == .screw { ships[i].beat += dt * ships[i].speed * 0.1 }
            if ships[i].state == .runs || prize(i), !sea.inside(ships[i].at, -70) { ships[i].state = .gone }
            if lands[Int(ships[i].squad)], !sea.inside(ships[i].at, -20), fights(i) { ships[i].state = .gone; admirals[Int(ships[i].side)].landed += rig.worth }
        }
    }

    /// Hulls that meet: friends fend off; a bow goes in; oars are shorn off; men go over the side.
    mutating func touch(_ sea: Sea, _ rigs: [Rig], _ dt: Float) {
        let mesh = Mesh(sea.size, ships), lined = era == .powder || era == .greatWar
        var near: [Int] = []
        for i in ships.indices where ships[i].state != .gone && ships[i].under < 0.5 {
            let li = rigs[Int(ships[i].rig)]
            mesh.near(ships[i].at, li.long + 60, &near)
            meets: for j in near {
                guard j > i, ships[j].under < 0.5 else { continue }
                let lj = rigs[Int(ships[j].rig)], a = ships[i], b = ships[j]
                guard simd_distance_squared(a.at, b.at) < pow((li.long + lj.long) * 0.5, 2) else { continue }
                let (p, u, w) = Armada.between(a.at, heading(a.head) * (li.long - li.wide) * 0.5, b.at, heading(b.head) * (lj.long - lj.wide) * 0.5), far = simd_length(p), room = (li.wide + lj.wide) * 0.5 + (li.bomb > 0 || lj.bomb > 0 ? (abs(a.speed) + abs(b.speed)) * dt * 0.5 : 0)
                guard far < room else { continue }
                let out = far > 0.01 ? p / far : leftOf(heading(a.head)) * (simd_dot(b.at - a.at, leftOf(heading(a.head))) < 0 ? -1 : 1), press = room - far, share = lj.long * lj.wide / (li.long * li.wide + lj.long * lj.wide), foes = a.side != b.side && afloat(i) && afloat(j)
                if a.side == b.side, afloat(i), afloat(j), lined, let small = [i, j].first(where: { [.scouts, .fire].contains(squads[Int(ships[$0].squad)].duty) }), case let big = small == i ? j : i, squads[Int(ships[big].squad)].duty == .line {
                    // Whoever is in the way of the line is put aside by it, and it keeps its way.
                    let bow = heading(ships[big].head), off = ships[small].at - ships[big].at
                    ships[small].at += (out * (small == j ? 1 : -1) + leftOf(bow) * (simd_dot(off, leftOf(bow)) > 0 ? 1 : -1)) * press * 0.8
                    continue
                }
                ships[i].at -= out * press * share * (a.held == Int32(j) ? 0.3 : 0.7)
                ships[j].at += out * press * (1 - share) * (a.held == Int32(j) ? 0.3 : 0.7)
                if !foes {
                    // A burning ship is no neighbour.
                    if a.fire > 0.5, afloat(j) { ships[j].fire = min(ships[j].fire + 0.05 * dt, 1) }
                    if b.fire > 0.5, afloat(i) { ships[i].fire = min(ships[i].fire + 0.05 * dt, 1) }
                    if simd_dot(heading(a.head), out) > 0.5 { ships[i].speed *= 1 - min(dt * 2, 0.5) }
                    if simd_dot(heading(b.head), out) < -0.5 { ships[j].speed *= 1 - min(dt * 2, 0.5) }
                    continue
                }
                for (x, y, on, rx, ry, dir) in [(i, j, u, li, lj, out), (j, i, w, lj, li, -out)] {
                    if rx.bomb > 0, fights(x) { burst(x, y, sea); continue meets }
                    // `on`: how far along itself it is touched, 1 its very bow. A blow counts for the way it has on, across the other's side.
                    let bow = heading(ships[x].head), hit = simd_dot(bow, dir), way = ships[x].speed
                    if rx.ram > 0, on > 0.8, hit > 0.5, way > rx.speed * 0.42, ships[x].back <= 0, ships[x].held < 0 {
                        let side = abs(bow.x * heading(ships[y].head).y - bow.y * heading(ships[y].head).x), blow = rx.ram * (way / rx.speed) * (0.25 + 0.85 * side) * (0.75 + 0.5 * dice.uniform())
                        if side > 0.35 {
                            ships[y].hull -= blow
                            ships[y].speed *= 0.3
                            ships[y].at += dir * 2
                            ships[x].speed = 0
                            ships[x].back = 3.4
                            bang(.ram, ships[x].at + bow * rx.long * 0.5, 15, side: Int(ships[x].side), way: bow)
                            hear(.crash, ships[x].at, sea, 0.9)
                            continue meets
                        }
                    }
                    if rx.drive == .oars, ry.drive == .oars, abs(on) < 0.9, way > rx.speed * 0.5, hit < 0.4, ships[y].drive > 0.4, rx.ram > 0 {
                        // Along its side with the oars in: its own are matchwood.
                        ships[y].drive -= 0.5 * dt * 4
                        if ships[y].drive < 0.4 { bang(.ram, ships[y].at, 9, side: Int(ships[x].side), way: bow); hear(.crash, ships[y].at, sea, 0.4) }
                    }
                }
                if li.boards || lj.boards, ships[i].held < 0, ships[j].held < 0, ships[i].back <= 0, ships[j].back <= 0, fights(i), fights(j), simd_length(heading(a.head) * a.speed - heading(b.head) * b.speed) < (li.drive == .oars ? 15 : 9) {
                    ships[i].held = Int32(j)
                    ships[j].held = Int32(i)
                    hear(.shout, ships[i].at, sea, 0.6, 40)
                }
            }
        }
        if !dream { apart(mesh, rigs) }
        // Those who are fast to each other lie still, and their crews fight it out.
        for i in ships.indices where ships[i].held >= 0 {
            let j = Int(ships[i].held)
            guard ships[j].held == Int32(i), afloat(i), afloat(j), ships[i].side != ships[j].side, simd_distance(ships[i].at, ships[j].at) < (rigs[Int(ships[i].rig)].long + rigs[Int(ships[j].rig)].long) * 0.62 else { ships[i].held = -1; continue }
            guard i < j else { continue }
            // Side by side: whichever way round is nearer.
            let bend = turn(ships[i].head, ships[j].head), over = abs(bend) < .pi / 2 ? bend : bend - (bend > 0 ? .pi : -.pi), h = heading(ships[i].head), off = ships[j].at - ships[i].at
            ships[i].head += over * min(dt * 0.35, 0.5)
            ships[j].head -= over * min(dt * 0.35, 0.5)
            let slide = h * simd_dot(off, h) * min(dt * 0.12, 0.3)
            ships[i].at += slide
            ships[j].at -= slide
            let ci = max(ships[i].crew, 0.01), cj = max(ships[j].crew, 0.01), hot = 0.013 * dt * (0.7 + 0.6 * dice.uniform())
            ships[i].crew -= hot * cj * 0.75 + hot * 0.12
            ships[j].crew -= hot * ci * 0.75 + hot * 0.12
            if !dream, dice.uniform() < dt * 5 { bang(.melee, (ships[i].at + ships[j].at) / 2 + heading(ships[i].head) * dice.uniform(-0.35, 0.35) * rigs[Int(ships[i].rig)].long, 5, side: dice.uniform() < ci / (ci + cj) ? Int(ships[i].side) : Int(ships[j].side)) }
            if n % 6 == 0 { hear(.clash, ships[i].at, sea, 0.35, 60) }
            for (x, y) in [(i, j), (j, i)] where ships[x].crew < 0.18 * rigs[Int(ships[x].rig)].crew && ships[y].crew > ships[x].crew {
                // Taken: the victors put a few men aboard, and go on.
                ships[x].state = .struck
                ships[x].side = ships[y].side
                ships[x].crew = 0.1
                (ships[x].held, ships[y].held, ships[y].back) = (-1, -1, 1.5)
                hear(.shout, ships[x].at, sea, 0.8, 60)
                break
            }
        }
    }
    /// The shortest way from one hull to another, each a line either way of its middle; and how far along each it starts and ends, -1 the stern and 1 the bow.
    /// No hull lies across another: whoever overlaps is put apart, and turned by it, until nobody does.
    private mutating func apart(_ mesh: Mesh, _ rigs: [Rig]) {
        var near: [Int] = [], pairs: [(Int, Int)] = []
        for i in ships.indices where ships[i].state != .gone && ships[i].state != .sinks && ships[i].under < 0.5 {
            let li = rigs[Int(ships[i].rig)]
            mesh.near(ships[i].at, li.long + 60, &near)
            for j in near where j > i && ships[j].state != .sinks && ships[j].under < 0.5 {
                let lj = rigs[Int(ships[j].rig)]
                if ships[i].side != ships[j].side, li.bomb > 0 || lj.bomb > 0 { continue }
                if simd_distance(ships[i].at, ships[j].at) < (li.long + lj.long) * 0.5 + 12 { pairs.append((i, j)) }
            }
        }
        for _ in 0..<5 {
            for (i, j) in pairs {
                let a = ships[i], b = ships[j], li = rigs[Int(a.rig)], lj = rigs[Int(b.rig)]
                let (p, u, w) = Armada.between(a.at, heading(a.head) * (li.long - li.wide) * 0.5, b.at, heading(b.head) * (lj.long - lj.wide) * 0.5), far = simd_length(p)
                // Oars need water too, but for those who close to fight: they have them in.
                let held = a.held == Int32(j), oars: Float = li.drive == .oars && lj.drive == .oars ? (held ? 1.5 : a.side == b.side ? 2.2 : 1) : 1
                let room = (li.wide + lj.wide) * 0.5 * oars + (li.drive == .screw && a.side == b.side && li.bomb == 0 ? 8 : 0)
                guard far < room else { continue }
                let out = far > 0.01 ? p / far : leftOf(heading(a.head)) * (simd_dot(b.at - a.at, leftOf(heading(a.head))) < 0 ? -1 : 1), press = room - far, share = lj.long * lj.wide / (li.long * li.wide + lj.long * lj.wide)
                ships[i].at -= out * press * share
                ships[j].at += out * press * (1 - share)
                let ra = heading(a.head) * u * li.long * 0.5, rb = heading(b.head) * w * lj.long * 0.5
                ships[i].head -= (ra.x * out.y - ra.y * out.x) * press * share / (li.long * li.long) * 0.8
                ships[j].head += (rb.x * out.y - rb.y * out.x) * press * (1 - share) / (lj.long * lj.long) * 0.8
            }
        }
    }
    private static func between(_ a: SIMD2<Float>, _ u: SIMD2<Float>, _ b: SIMD2<Float>, _ v: SIMD2<Float>) -> (SIMD2<Float>, Float, Float) {
        let d = b - a, uu = simd_length_squared(u), vv = simd_length_squared(v), uv = simd_dot(u, v), ud = simd_dot(u, d), vd = simd_dot(v, d), det = uu * vv - uv * uv
        var s: Float = det > 1e-3 * uu * vv ? min(max((ud * vv - vd * uv) / det, -1), 1) : 0
        var t = min(max((s * uv - vd) / max(vv, 1e-3), -1), 1)
        s = min(max((ud + t * uv) / max(uu, 1e-3), -1), 1)
        t = min(max((s * uv - vd) / max(vv, 1e-3), -1), 1)
        return (d + v * t - u * s, s, t)
    }
}
extension Act { var leaves: Bool { self == .run || self == .land || self == .chase } }
