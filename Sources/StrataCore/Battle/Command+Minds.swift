import Foundation
import simd

/// The decisions. Nothing here says what is wise: it lists the places a commander could go and what he knows of each, and his network
/// (Minds) scores them.
extension Command {
    private func squash(_ x: Float) -> Float { x / (1 + abs(x)) }
    /// The hyperbolic tangent of the logarithm of one strength over the other: 0 when they are even, 0.6 at two to one.
    private func odds(_ own: Float, _ foe: Float) -> Float { let a = (own + 0.2) * (own + 0.2), b = (foe + 0.2) * (foe + 0.2); return (a - b) / (a + b) }
    /// 1 at a distance of nothing, a half at `scale`.
    private func near(_ far: Float, _ scale: Float) -> Float { 1 / (1 + far * far / (scale * scale)) }

    /// The general tells each marshal what he wants of him.
    func general(_ s: Staff, _ c: Int) {
        let staff = officers.firstIndex { $0.side == s.side && $0.rank == 0 }!, corps = s.corps[c]
        guard officers[staff].alive else { s.corps[c].plan = .zero; return }
        let ahead = field.camps[s.side].face, right = SIMD2(-ahead.y, ahead.x), w = UnsafePointer(s.minds.w), net = Minds.general
        let d = corps.at - s.at, foes = s.foesAt - s.at, m = s.chart.read(corps.at)
        let x: [Float] = [simd_dot(d, right) / 500, simd_dot(d, ahead) / 300, corps.strength / corps.whole, corps.nerve, corps.engaged, corps.horse ? 1 : 0, corps.phantom ? 1 : 0, corps.strength / 10,
                          s.strength / s.whole, odds(s.strength, s.foes), simd_dot(foes, right) / 500, s.foesSpread / 400, simd_dot(foes, ahead) / 900, squash(m[3] / 4), squash(m[1] / 4), squash(m[4] / 3),
                          time / 300, will[s.side] - ((0..<sides).filter { $0 != s.side && !beaten[$0] }.map { will[$0] }.max() ?? 0), s.held, Float(sides - 2), s.mood.x, s.mood.y]
        var sum = net.begin(w)
        for i in 0..<net.inputs { net.add(w, x[i], i, &sum) }
        var y = net.finish(w, sum)
        for i in 0..<8 { y[i] = i < Minds.plan ? tanh(y[i]) : 0 }
        bid(s, c, plan: y)
    }

    /// What a corps's marshal knows of his own.
    private func inputs(_ s: Staff, _ c: Int, _ m: SIMD8<Float>) -> [Float] {
        let k = s.corps[c], p = k.plan
        return [p[0], p[1], p[2], p[3], p[4], p[5], k.strength / k.whole, k.nerve, k.engaged, k.horse ? 1 : 0, k.phantom ? 1 : 0, k.strength / 10, k.spread / 200,
                odds(s.strength, s.foes), squash(m[2]), squash(m[3] / 4), squash(m[1] / 4), time / 300]
    }

    /// A marshal chooses where his corps is to be: a place worth holding, an enemy corps, its flank or its rear, a corps in need, where he is, or home.
    func marshal(_ s: Staff, _ c: Int) {
        let k = s.corps[c]
        guard k.strength > 0 else { return }
        guard officers[k.marshal].alive else { s.corps[c].orders = .zero; return }
        let w = UnsafePointer(s.minds.w), net = Minds.goal, here = k.at
        enum Kind { case place, foe, flank, friend, here, home }
        // Where, what is there, how much of it, and whose it is: 1 our own, -1 an enemy's.
        var goals: [(SIMD2<Float>, Kind, Float, Float)] = [(here, .here, 0, 0), (k.objective, .here, 0, 0), (field.camps[s.side].at, .home, 0, 0)]
        for (i, p) in field.places.enumerated() { goals.append((p.at, .place, p.worth, holders[i] == s.side ? 1 : holders[i] < 0 ? 0 : -1)) }
        for o in staffs where o.side != s.side && !beaten[o.side] {
            for e in o.corps {
                var sum = SIMD2<Float>(), look = SIMD2<Float>(), size: Float = 0
                for j in e.units { let g = s.sightings[j], v = weight(g); sum += g.at * v; look += g.face * v; size += v }
                guard size > 0.3 else { continue }
                let at = sum / size, face = simd_length(look) > 0.01 ? simd_normalize(look) : simd_normalize(here - at + 0.01), side = SIMD2(-face.y, face.x)
                goals.append((at, .foe, size / 10, 0))
                for q in [at + side * 210, at - side * 210, at - face * 200] where all(q .> 20) && all(q .< SIMD2<Float>(field.size) - 20) { goals.append((q, .flank, size / 10, 0)) }
            }
        }
        for o in s.corps.indices where o != c && s.corps[o].engaged > 0.05 && !s.corps[o].phantom { goals.append((s.corps[o].at, .friend, 1 - s.corps[o].strength / s.corps[o].whole, 0)) }

        let own = inputs(s, c, s.chart.read(here))
        var base = net.begin(w)
        for i in 0..<Minds.corpsInputs { net.add(w, own[i], i, &base) }
        let far = UnsafeMutablePointer<Float>.allocate(capacity: field.ways.stand.count)
        defer { far.deallocate() }
        router.distances(to: here, into: far)
        let home = homes[s.side], theirs = staffs.filter { $0.side != s.side && !beaten[$0.side] }.map { field.camps[$0.side].at }
        var best = -Float.infinity, chosen = goals[0]
        // Phantoms are for showing: they may not stay where no one sees them.
        if k.phantom, goals.contains(where: { $0.1 == .place && $0.3 <= 0 || $0.1 == .foe }) { goals.removeAll { $0.1 == .here || $0.1 == .home || $0.1 == .friend || $0.1 == .place && $0.3 > 0 } }
        for g in goals {
            let sq = lie.square(g.0), way = far[field.ways.footing(g.0)]
            guard way < 4000 else { continue }
            let m = s.chart.read(g.0)
            var bound: Float = 0
            for o in s.corps.indices where o != c && simd_distance(s.corps[o].objective, g.0) < 160 { bound += s.corps[o].strength }
            let x: [Float] = [min(way / 600, 3), squash(m[2]), squash(m[3] / 4), squash(m[0]), squash(m[1] / 4), squash(m[4] / 3), odds(m[1] + k.strength, m[3]), lie.prominence[sq] / 12,
                              g.1 == .place ? g.2 : 0, g.1 == .foe ? 1 : 0, g.1 == .flank ? 1 : 0, g.1 == .friend ? 1 : 0, near(simd_distance(g.0, k.objective), 60), g.1 == .home ? 1 : 0,
                              bound / 10, simd_distance(g.0, home) / 1000, (theirs.map { simd_distance($0, g.0) }.min() ?? 0) / 1000, lie.cover[sq],
                              g.1 == .place ? g.2 * max(g.3, 0) : 0, g.1 == .place ? g.2 * max(-g.3, 0) + (g.3 == 0 ? 0.7 * g.2 : 0) : 0]
            var sum = base
            for i in 0..<Minds.goalInputs { net.add(w, x[i], Minds.corpsInputs + i, &sum) }
            let v = net.finish(w, sum)[0]
            if v > best { best = v; chosen = g }
        }
        instruct(s, c)

        // It draws up there facing whoever is nearest, or whoever is expected.
        var look = SIMD2<Float>(), size: Float = 0
        for g in s.known {
            let v = weight(s.sightings[g.unit]) * self.near(simd_distance(g.at, chosen.0), 160)
            look += (g.at - chosen.0) / max(simd_distance(g.at, chosen.0), 20) * v
            size += v
        }
        let face = size > 0.02 && simd_length(look) > 0.2 * size ? simd_normalize(look) : simd_normalize(s.foesAt - chosen.0 + SIMD2(0.01, 0))
        let moved = simd_distance(chosen.0, k.objective) > 40 || simd_dot(face, k.face) < 0.8
        guard moved else { return }
        march(s, c, to: chosen.0, face: face, reach: chosen.1 == .foe ? 12 : 54)
    }
    /// What a marshal tells his captains: numbers that mean what the captains have come to make of them.
    func instruct(_ s: Staff, _ c: Int) {
        guard officers[s.corps[c].marshal].alive else { s.corps[c].orders = .zero; return }
        let order = Minds.order, w = UnsafePointer(s.minds.w), own = inputs(s, c, s.chart.read(s.corps[c].at))
        var sum = order.begin(w)
        for i in 0..<Minds.corpsInputs { order.add(w, own[i], i, &sum) }
        let y = order.finish(w, sum)
        s.corps[c].orders = SIMD4(tanh(y[0]), tanh(y[1]), tanh(y[2]), tanh(y[3]))
    }

    /// The standard goes on towards the corps's objective, no faster than the corps can follow, and every unit's place goes with it: the line
    /// marches as a line, and closes up where the way is narrow. At the end of the way each takes the place chosen for it there.
    func bear(_ s: Staff, _ c: Int, _ dt: Float, look: Bool) {
        let k = s.corps[c]
        guard !k.there else { return }
        if !k.legs.isEmpty { flow(s, c, dt, look: look); return }
        var lag: Float = 0, count: Float = 0
        // Who fights is not waited for: the rest go on round him or push up behind.
        for i in k.units where units[i].report.men >= 1 && units[i].arm != .guns && units[i].arm != .rangers && units[i].report.engaged < 0.05 { lag += min(simd_distance(units[i].at, units[i].station), 200); count += 1 }
        lag /= max(count, 1)
        if look || k.way.isEmpty { s.corps[c].way = router.way(from: k.standard, down: s.far[c], reach: 120) }
        var at = k.standard, heading = k.heading, left = 0.92 * (era.troop(k.horse ? .horse : .foot) ?? units[k.units.lowerBound].troop).drill.pace * max(field.going[field.index(at)], 0.4) * min(max(1.7 - lag / 45, 0.12), 1) * dt
        while left > 0, let next = s.corps[c].way.first {
            let go = next - at, far = simd_length(go)
            if far > 0.01 { let t = heading + (go / far - heading) * min(dt * 0.9, 1); heading = simd_length(t) > 0.05 ? simd_normalize(t) : go / far }
            if far <= left { at = next; left -= far; s.corps[c].way.removeFirst() } else { at += go / far * left; left = 0 }
        }
        (s.corps[c].standard, s.corps[c].heading) = (at, heading)
        if simd_distance(at, k.objective) < 45 || s.corps[c].way.isEmpty {
            s.corps[c].there = true
            for i in k.units { (units[i].station, units[i].front) = (units[i].post, units[i].facing) }
            return
        }
        guard look else { return }
        // Room to either side of the way.
        let right = SIMD2(-heading.y, heading.x)
        func room(_ side: Float) -> Float { var x: Float = 0; while x < k.wide / 2 + 20, field.going[field.index(at + right * (x + 12) * side)] > 0 { x += 12 }; return x }
        let clear = room(1) + room(-1), aside = clear < k.wide ? (room(1) - room(-1)) / 2 : 0, squeeze = min(max(clear / max(k.wide, 1), 0.2), 1)
        for i in k.units where units[i].report.men >= 1 {
            units[i].station = firm(at + right * (units[i].berth.x * squeeze + aside) - heading * (units[i].berth.y / squeeze))
            units[i].front = heading
        }
    }

    /// Under a general's plan a corps goes like a wave: drawn up as it is to stand when it comes, every unit keeping its distance from the next, and
    /// broadside to the enemy whichever way it goes. It does not wheel, so nobody waits for anybody.
    private func flow(_ s: Staff, _ c: Int, _ dt: Float, look: Bool) {
        let k = s.corps[c]
        if pours(k) {
            s.corps[c].standard = k.at
            let go = k.objective - k.at, far = simd_length(go)
            if far > 60 { s.corps[c].heading = go / far }
            return
        }
        var lag: Float = 0, come: Float = 0, all: Float = 0
        // Blocks do not wait for bowmen who have stopped to shoot: they go past them.
        for i in k.units where units[i].report.men >= 1 && units[i].arm != .guns && units[i].arm != .rangers && !(k.drawn && units[i].arm == .rifles) {
            let w = max(units[i].strength, 0.02)
            all += w
            if simd_distance(units[i].at, units[i].post) < 70 { come += w }
            lag += w * (units[i].report.engaged > 0.05 ? 0 : min(simd_distance(units[i].at, units[i].station), 160))
        }
        guard all > 0 else { s.corps[c].there = true; return }
        if come > 0.6 * all {
            s.corps[c].there = true
            for i in k.units { (units[i].station, units[i].front) = (units[i].post, units[i].facing) }
            return
        }
        if look || k.way.isEmpty { s.corps[c].way = router.way(from: k.standard, down: s.far[c], reach: 120) }
        var at = k.standard, left = 0.95 * (era.troop(k.horse ? .horse : .foot) ?? units[k.units.lowerBound].troop).drill.pace * max(field.going[field.index(at)], 0.4) * min(max(1.6 - lag / all / 70, 0.25), 1) * dt * (!k.drawn || k.horse ? 1 : k.met ? 0.35 : Command.quick * 0.9)
        while left > 0, let next = s.corps[c].way.first {
            let go = next - at, far = simd_length(go)
            if far <= left { at = next; left -= far; s.corps[c].way.removeFirst() } else { at += go / far * left; left = 0 }
            if far > 0.01 { s.corps[c].heading = go / far }
        }
        s.corps[c].standard = at
        guard look else { return }
        // Where the way is narrow the wave draws in, and is the deeper for it.
        let right = SIMD2(-k.face.y, k.face.x), squeeze = k.drawn ? 1 : min(max(atlas!.room[field.ways.footing(at)] / max(k.wide, 1), 0.3), 1)
        for i in k.units where units[i].report.men >= 1 {
            units[i].station = firm(at + right * (units[i].berth.x * squeeze) - k.face * (units[i].berth.y / squeeze))
            units[i].front = k.face
        }
    }

    func open(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        let d = b - a, n = max(Int(simd_length(d) / 9), 1)
        guard all(b .> 8), all(b .< SIMD2<Float>(field.size) - 8) else { return false }
        for k in 1...n where field.going[field.index(a + d * (Float(k) / Float(n)))] <= 0 { return false }
        if !burning.isEmpty, !burns(a) { for k in 1...n where burns(a + d * (Float(k) / Float(n))) { return false } }
        return true
    }

    /// A captain chooses his unit's next step: to stay, a step in any of eight directions, a longer one ahead, on along the way to his place in the
    /// line, or straight at the nearest enemy. Then how it stands, whether it charges, and whether it holds its fire.
    func captain(_ s: Staff, _ c: Int, _ i: Int) {
        if streets { return prowl(s, c, i) }
        if afield {
            if escape(i) { return }
            if units[i].drill.tank || units[i].drill.rifle { return duel(s, c, i) }
            if units[i].drill.chariot { return sweep(s, c, i) }
            if units[i].drill.elephant { return trample(s, c, i) }
            if arrayed, units[i].arm == .foot { return block(s, c, i) }
            if arrayed, units[i].arm == .rifles || units[i].drill.craft == Craft.bombard.rawValue { return volley(s, c, i) }
        }
        let u = units[i], k = s.corps[c], w = UnsafePointer(s.minds.w), net = Minds.step, here = u.at, d = u.drill
        var foe = -1, close = Float.infinity, about: Float = 0.01, turned: Float = 0
        for g in s.known where time - g.time < 25 {
            let to = g.at - here, far = simd_length(to)
            if far < close { close = far; foe = g.unit }
            if far < 170 { about += g.strength; if simd_dot(to, u.face) < 0.35 * far { turned += g.strength } }
        }
        let enemy = foe >= 0 ? s.sightings[foe] : Sighting(), foeArm = foe >= 0 ? units[foe].arm : .foot
        let m = s.chart.read(here), sq = lie.square(here), orders = k.orders
        let arms = (u.arm == .foot ? Float(1) : 0, u.arm == .rifles ? Float(1) : 0, u.arm == .horse ? Float(1) : 0, u.arm == .guns ? Float(1) : 0, u.arm == .rangers ? Float(1) : 0)
        // Chariots and elephants shoot as they go, but they are there to go through.
        let rams = u.arm == .horse && d.armour < 1.9 && d.missile <= Missile.arrow.rawValue
        let strength = u.report.men / Float(u.men), size = max(u.strength, 0.05)
        var base = net.begin(w)
        do {
            let x = (arms.0, arms.1, arms.2, arms.3, arms.4, strength, u.report.nerve, u.report.engaged, u.phantom ? Float(1) : 0, orders[0], orders[1], orders[2], orders[3],
                     odds(s.strength, s.foes), squash(m[4] / 3), squash(m[2]), squash(max(m[0] - size, 0)), near(close, 60), u.seen ? Float(1) : 0, time / 300)
            withUnsafeBytes(of: x) { let v = $0.assumingMemoryBound(to: Float.self); for n in 0..<Minds.unitInputs { net.add(w, v[n], n, &base) } }
        }
        // Far from its corps's ground it goes by the roads and passes; near it, straight for its own place in the line.
        let pours = pours(k), assault = pours && k.legs[k.leg].kind == .strike && (u.arm == .foot || u.arm == .horse) && !u.phantom, axis = assault ? k.heading : .zero
        let far = UnsafePointer(s.far[c]), left = far[sq], away = pours ? 0 : simd_distance(here, u.station), direct = !pours && (!(left > 170) || (away < 120 || !k.legs.isEmpty) && open(here, u.station))
        func toGo(_ p: SIMD2<Float>) -> Float { direct ? simd_distance(p, u.station) : pours ? max(min(far[lie.square(p)], 6000), 150) : min(far[lie.square(p)], 6000) }
        let ahead: Route = direct && open(here, u.station) ? [u.station] : router.way(from: here, down: far, reach: 130)
        let goal = ahead.last ?? here, way = goal - here, along = simd_length(way) > 1 ? simd_normalize(way) : u.front, now = toGo(here)
        let going = u.way.last ?? here

        var friends = SIMD32<Float>(repeating: 1e6), wide = SIMD16<Float>(), count = 0
        var beside = SIMD8<Int32>(repeating: -1), gaps = SIMD8<Float>(repeating: 170 * 170)
        for f in s.own where f.unit != i {
            let gap = simd_distance_squared(f.at, here)
            if gap < gaps.max() { var k = 0; for n in 1..<8 where gaps[n] > gaps[k] { k = n }; (gaps[k], beside[k]) = (gap, Int32(f.unit)) }
            guard count < 16, gap < 150 * 150 else { continue }
            (friends[2 * count], friends[2 * count + 1], wide[count]) = (f.at.x, f.at.y, f.half)
            count += 1
        }
        (units[i].beside, units[i].foe) = (beside, close)
        let mine = u.extent

        // How far from his place in the line a captain may go of his own accord depends on what his corps is for. Beyond it he comes back, unless
        // he has an enemy on his hands.
        let rein = self.leash(k), leash = close < 220 ? max(2.5 * rein, 180) : rein, strays = away > leash && u.report.engaged < 0.05 && close > 50
        let zeal = self.zeal(k)
        var best = -Float.infinity, chosen = strays ? 14 : 0, place = here
        for n in 0..<(strays ? 15 : 16) {
            var p = here
            switch n {
            case 0: break
            case 1...8: let a = Float(n - 1) * .pi / 4; p = here + 48 * SIMD2(along.x * cos(a) - along.y * sin(a), along.x * sin(a) + along.y * cos(a))
            case 9...13: let a = Float(n - 11) * .pi / 6; p = here + 115 * SIMD2(along.x * cos(a) - along.y * sin(a), along.x * sin(a) + along.y * cos(a))
            case 14: p = goal
            default:
                guard foe >= 0, close < 260 else { continue }
                // Those who shoot go as near as they need to; horse goes on through and out on the far side.
                p = d.range > 0 && !rams ? enemy.at + (here - enemy.at) * min(0.75 * d.range / max(close, 1), 1) : u.arm == .horse ? enemy.at + (enemy.at - here) * (80 / max(close, 40)) : enemy.at
                if u.arm == .horse, !open(enemy.at, p) { p = enemy.at }
            }
            guard n == 0 || n == 14 || (strays || pours || simd_distance(p, u.station) < max(leash, away)) && open(here, p) else { continue }
            let q = lie.square(p), v = s.chart.read(p), fromFoe = p - enemy.at, gap = max(simd_length(fromFoe), 1), h = field.height(at: p)
            var crowd: Float = 0
            for f in 0..<count { crowd += max(0, 1 - simd_distance(SIMD2(friends[2 * f], friends[2 * f + 1]), p) / (0.7 * (wide[f] + mine.y) + 8)) }
            let nearest = foe >= 0 ? gap : 1000
            let x = (min(max((now - toGo(p)) / 110, -2), 2), squash(v[2]), squash(v[3] / 4), squash(max(v[0] - size, 0)), squash(v[1] / 4), odds(v[0] + size, v[2]), lie.prominence[q] / 12,
                     foe >= 0 ? (h - field.height(at: enemy.at)) / 20 * near(gap, 150) : 0, lie.cover[q], lie.going[q] - 0.7, squash(v[4] / 3), near(nearest, 45),
                     d.range > 0 && nearest < d.range * 0.92 && nearest > d.range * 0.3 ? Float(1) : 0, foe >= 0 ? simd_dot(enemy.face, fromFoe / gap) * near(gap, 90) : 0,
                     n == 0 ? Float(1) : 0, n == 15 ? Float(1) : 0, min(crowd, 3), near(simd_distance(p, going), 30))
            var sum = base
            withUnsafeBytes(of: x) { let v = $0.assumingMemoryBound(to: Float.self); for f in 0..<Minds.placeInputs { net.add(w, v[f], Minds.unitInputs + f, &sum) } }
            // What he was told weighs with what he sees. Out of place he only goes where he belongs, and keeps clear of the others as he does; and in an
            // assault he pushes on wherever there is a gap.
            let score = strays ? 3 * x.0 - 1.6 * x.16 : pours ? 1.4 * x.0 + 1.4 * simd_dot(p - here, axis) / 110 - 1.5 * x.16 + 0.35 * net.finish(w, sum)[0] : net.finish(w, sum)[0] + zeal * x.0
            // Where something is built he likes to have it between him and them; and who has been struck from above keeps under the trees where he can.
            let safe = field.built.isEmpty || foe < 0 ? score : score + (pours ? 0.15 : 0.6) * field.sheltered(p, from: enemy.at), liked = u.wary > 0 && !assault && close > 150 ? safe + 1.5 * u.wary * lie.cover[q] : safe
            if liked > best { best = liked; chosen = n; place = p }
        }
        // Foot and horse sent to break through each go for an enemy of their own, so that they lap round his flanks and nobody waits his turn.
        units[i].quarry = assault && close < 270 ? self.quarry(s, i) : nil
        if let q = units[i].quarry {
            let g = s.sightings[q], to = g.at - here, far = max(simd_length(to), 1), flank = SIMD2(-g.face.y, g.face.x), side: Float = simd_dot(here - g.at, flank) > 0 ? 1 : -1
            // Not all into the same front: whoever comes second goes round.
            let round = units.indices.contains { units[$0].quarry == q && $0 != i && units[$0].side == u.side } && far > 70 && simd_dot(g.face, -to / far) > 0.3
            let p = round ? g.at + flank * side * 85 - g.face * 10 : u.arm == .horse ? g.at + to / far * 70 : g.at
            units[i].way = open(here, p) ? [p] : ahead
            units[i].look = to / far
        } else { switch chosen {
        case 0: units[i].way = []
        case 14: units[i].way = ahead
        default: units[i].way = [place]
        } }
        // An engine that has something to shoot at stays where it is set up.
        if u.arm == .guns, d.long > 0, u.target != nil, u.shape == .line { units[i].way = [] }
        if units[i].quarry == nil { units[i].look = foe >= 0 && close < 320 ? simd_normalize(enemy.at - here + 0.01) : u.front }

        let stance = Minds.stance
        var sum = stance.begin(w)
        let x = (arms.0, arms.1, arms.2, arms.3, arms.4, strength, u.report.nerve, u.report.engaged, orders[0], orders[1], orders[2], orders[3], near(close, 45),
                 foeArm == .horse ? near(close, 90) : Float(0), foeArm == .foot ? near(close, 90) : Float(0), squash(m[2]), squash(max(m[0] - size, 0)), squash(m[4] / 3), turned / about,
                 lie.prominence[sq] / 12, field.cover[field.index(here)], u.target != nil ? Float(1) : 0, u.seen ? Float(1) : 0, min(away / 100, 3), chosen == 0 ? Float(0) : 1, u.phantom ? Float(1) : 0)
        withUnsafeBytes(of: x) { let v = $0.assumingMemoryBound(to: Float.self); for n in 0..<Minds.stanceInputs { stance.add(w, v[n], n, &sum) } }
        let y = stance.finish(w, sum)
        var shape = Shape.line, top = -Float.infinity
        // What it is already is worth a little, or it would never be done changing. Shapes count from the line on. By the drill book no one
        // stands in a ring but against horse, or when he is all but surrounded, and foot forms a wedge only to charge.
        func fit(_ shape: Shape) -> Bool {
            switch shape {
            // Before there were muskets to fire out of it nobody stood in a hollow square, unless they were all round him.
            case .ring where afield: return u.beset > 1.5 && turned > 0.5 * about && close < 120
            case .ring: return foeArm == .horse && close < 170 || turned > 0.5 * about && close < 120
            case .wedge: return u.arm == .horse || close < 120
            default: return true
            }
        }
        for n in 0..<5 where d.knows(Shape(rawValue: UInt32(n) + 1)!) && fit(Shape(rawValue: UInt32(n) + 1)!) { let to = Shape(rawValue: UInt32(n) + 1)!, v = y[n] + (to == u.shape ? 0.3 : 0); if v > top { top = v; shape = to } }
        // Nobody marches any distance in line.
        units[i].shape = close > 280 && away > 130 && chosen == 14 ? .column : u.arm == .guns ? .line : shape
        // Whoever is sent to break through goes in; the others charge when their captain sees fit.
        units[i].charges = (y[5] > 0 || assault) && close < (assault ? 140 : 110) && u.arm != .guns
        units[i].holdsFire = y[6] > 0
    }

    /// Units a captain may stray: a reserve keeps together, and so does whoever waits for the hour, marches in secret or only makes a show.
    private func leash(_ k: Corps) -> Float {
        guard !k.legs.isEmpty else { return .infinity }
        switch k.legs[k.leg].kind {
        case .strike: return time < k.legs[k.leg].wait || k.leg + 1 < k.legs.count && time < k.legs[k.leg + 1].wait && k.there ? 70 : 280
        case _ where k.relieves != nil: return 280
        case .hold: return 110
        case .lure, .feint: return 80
        case .flank, .reserve: return 45
        }
    }

    /// Whom a unit goes for: someone near whom not too many others have picked already; horse likes guns, rifles and backs, and nobody rides at pikes.
    func quarry(_ s: Staff, _ i: Int) -> Int? {
        let u = units[i], here = u.at
        var best: Float = 330, chosen: Int?
        for g in s.known where time - g.time < 5 {
            let to = g.at - here, far = simd_length(to)
            guard far < 280, units[g.unit].report.men >= 1 else { continue }
            var cost = far + (g.unit == u.quarry ? -40 : 0)
            for j in s.corps[u.corps < s.corps.count ? u.corps : 0].units where j != i && units[j].quarry == g.unit && units[j].report.men >= 1 { cost += 55 }
            let faced = simd_dot(g.face, -to / max(far, 1))
            if u.arm == .horse {
                cost += g.arm == .guns || g.arm == .rifles || g.arm == .rangers ? -90 : g.arm == .foot && faced > 0.3 ? 120 : 0
                if units[g.unit].shape == .ring { cost += 200 }
            }
            cost += 25 * faced
            if cost < best { best = cost; chosen = g.unit }
        }
        return chosen
    }

    /// Whether a corps is in the midst of its assault, or on a secret march: then it keeps no line, and every unit pushes on for itself.
    func pours(_ k: Corps) -> Bool { !k.legs.isEmpty && !(k.drawn && !k.horse) && (k.legs[k.leg].kind == .strike || k.legs[k.leg].kind == .flank) && time >= k.legs[k.leg].wait }

    /// How much it weighs with a captain to get where his corps is going.
    private func zeal(_ k: Corps) -> Float {
        guard !k.legs.isEmpty else { return 0 }
        switch k.legs[k.leg].kind {
        case .strike: return 1.2
        case .flank: return 2
        case .hold, .lure, .feint, .reserve: return 0.5
        }
    }

    /// Whom a unit shoots at: whoever is near, thick on the ground and in view; guns fire over hills, but not into a melee.
    func aim(_ s: Staff, _ i: Int) {
        let u = units[i], here = u.report.at, range = u.drill.range, guns = u.arm == .guns
        var best: Float = 0, target: Int?
        for g in s.known where time - g.time < (guns ? 12 : 2) {
            let far = simd_distance(g.at, here)
            guard far < range, !guns || far > 60, guns || !units[g.unit].screened else { continue }
            var worth = (g.strength + 0.1) * (1.25 - far / range) * (g.unit == u.target ? 1.3 : 1)
            if guns { worth *= (units[g.unit].shape == .loose ? 0.5 : 1) / (1 + 6 * units[g.unit].report.engaged) }
            if worth > best, guns || field.clear(here, g.at) { best = worth; target = g.unit }
        }
        units[i].target = target
    }

    /// Officers keep behind their men. One who is overrun falls, and it is a while before another gives his orders.
    func lead(_ s: Staff, _ dt: Float) {
        for o in officers.indices where officers[o].side == s.side {
            let general = officers[o].rank == 0, c = general ? -1 : s.corps.firstIndex { $0.marshal == o }!
            guard general || s.corps[c].strength > 0 else { officers[o].alive = false; continue }
            let want = simd_clamp(general ? s.at - field.camps[s.side].face * 170 : s.corps[c].at - s.corps[c].face * 34, SIMD2(16, 16), SIMD2<Float>(field.size) - 16)
            if !officers[o].alive {
                guard (general ? s.quiet : s.corps[c].silent) < time else { continue }
                // Whoever takes over does it where the men are, not where the last one fell.
                (officers[o].alive, officers[o].at) = (true, want)
                succeed(o)
            }
            let to = want - officers[o].at, far = simd_length(to)
            if time < 1 { officers[o].at += to } else if far > 1 { officers[o].at += to / far * min(far, 32 * dt) }
            var foe = false, friend = false
            for u in units where u.heads >= 8 && !u.phantom {
                let near = simd_distance(u.report.at, officers[o].at)
                if u.side == s.side { friend = friend || near < 45 } else if near < 20 { foe = true }
            }
            if foe && !friend { fall(o) }
        }
    }
    func fall(_ o: Int) {
        officers[o].alive = false
        mourn(o)
        guard let s = staffs.first(where: { $0.side == officers[o].side }) else { return }
        guard let c = s.corps.firstIndex(where: { $0.marshal == o }) else {
            s.quiet = time + 25
            for c in s.corps.indices { s.corps[c].plan = .zero }
            return
        }
        s.corps[c].silent = time + 20
        (s.corps[c].plan, s.corps[c].orders) = (.zero, .zero)
    }
}
