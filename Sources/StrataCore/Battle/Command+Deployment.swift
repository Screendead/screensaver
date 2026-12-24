import Foundation
import simd

/// A battle line: a front of `width` through `centre`, each part of it moved forward or back to where the ground is good to hold.
struct Front {
    static let step: Float = 16
    let centre: SIMD2<Float>, face: SIMD2<Float>, width: Float, offsets: [Float]
    var right: SIMD2<Float> { SIMD2(-face.y, face.x) }

    private func offset(_ x: Float) -> Float {
        let q = min(max((x + width / 2) / Front.step, 0), Float(offsets.count - 1)), i = min(Int(q), max(offsets.count - 2, 0))
        return offsets.count > 1 ? offsets[i] + (offsets[i + 1] - offsets[i]) * (q - Float(i)) : offsets[0]
    }
    /// The place `x` units to the right of its middle and `back` behind it, and the way a unit there looks.
    func place(_ x: Float, back: Float) -> (at: SIMD2<Float>, face: SIMD2<Float>) {
        let lean = (offset(x + 32) - offset(x - 32)) / 64
        return (centre + right * x + face * (offset(x) - back), simd_normalize(face - right * lean * 0.8))
    }
}

extension Command {
    /// Units of open ground between one line and the next, and between neighbours in a line.
    static let space: Float = 6
    /// What there is to know of a place as ground for a line that looks one way.
    private func ground(_ p: SIMD2<Float>, _ face: SIMD2<Float>) -> SIMD8<Float> {
        let q = lie.square(p), h = field.height(at: p)
        return SIMD8(tanh((h - field.height(at: p + face * 56)) / 7), tanh((h - field.height(at: p - face * 56)) / 7), tanh(lie.prominence[q] / 9),
                     min(max(lie.wet[lie.square(p + face * 30)], lie.wet[lie.square(p + face * 48)]), 1), min(max(lie.wet[lie.square(p - face * 30)], lie.wet[lie.square(p - face * 48)]), 1),
                     lie.cover[q], lie.cover[lie.square(p + face * 60)], lie.going[q] - 0.7)
    }
    /// Scores ground as this side's commanders see it: for a corps, or for light troops who stand alone.
    private func judge(_ s: Staff, _ c: Int?) -> (_ p: SIMD2<Float>, _ face: SIMD2<Float>, _ off: Float) -> Float {
        let w = UnsafePointer(s.minds.w), net = Minds.ground, k = c.map { s.corps[$0] }, orders = k?.orders ?? .zero
        var base = net.begin(w)
        for (i, x) in [k?.horse == true ? 1 : 0, k == nil ? 1 : 0, orders[0], orders[1], orders[2], orders[3]].enumerated() { net.add(w, x, 10 + i, &base) }
        return { [self] p, face, off in
            guard all(p .> 12), all(p .< SIMD2<Float>(field.size) - 12), lie.going[lie.square(p)] > 0.15 else { return -9 }
            let g = ground(p, face)
            var sum = base
            for i in 0..<8 { net.add(w, g[i], i, &sum) }
            net.add(w, off, 8, &sum)
            net.add(w, off * off, 9, &sum)
            return net.finish(w, sum)[0]
        }
    }

    /// The line on the best ground there is within `reach` of a straight front, as its commander judges ground, without a break in it.
    func front(_ s: Staff, _ c: Int, _ centre: SIMD2<Float>, _ face: SIMD2<Float>, _ width: Float, reach: Float) -> Front {
        let right = SIMD2(-face.y, face.x), n = max(Int(width / Front.step) + 1, 2), half = max(Int(reach / 12), 1), k = 2 * half + 1, value = judge(s, c)
        func score(_ i: Int, _ j: Int) -> Float { let o = Float(j - half) * 12; return value(centre + right * (Float(i) * Front.step - width / 2) + face * o, face, o / reach) }
        // How much a bend in the line costs him.
        let stiff = 0.3 * exp(s.minds.trait(11))
        var best = (0..<k).map { score(0, $0) }, from: [[Int]] = []
        for i in 1..<n {
            var next = best, came = [Int](repeating: 0, count: k)
            for j in 0..<k {
                var top = -Float.infinity
                for l in max(j - 2, 0)...min(j + 2, k - 1) {
                    let v = best[l] - stiff * Float((j - l) * (j - l))
                    if v > top { top = v; came[j] = l }
                }
                next[j] = top + score(i, j)
            }
            best = next
            from.append(came)
        }
        var j = best.indices.max { best[$0] < best[$1] }!, line = [Float(j - half) * 12]
        for came in from.reversed() { j = came[j]; line.append(Float(j - half) * 12) }
        line.reverse()
        // A straight front has no corners.
        let smooth = line.indices.map { i in (max(i - 1, 0)...min(i + 1, n - 1)).reduce(Float(0)) { $0 + line[$1] } / Float(min(i + 1, n - 1) - max(i - 1, 0) + 1) }
        return Front(centre: centre, face: face, width: width, offsets: smooth)
    }

    /// How many men each of so many armies brings: as many in all as the field has room to draw up.
    package static func men(_ sides: Int) -> Int { [100_000, 84_000, 68_000][min(max(sides, 2), 4) - 2] / max(sides, 1) }

    /// What a side brings: about as many men as it is given, in the arms its house favours; corps of foot with rifles, guns and light troops,
    /// horse in one corps or two, a corps of phantoms, and the saboteurs, who belong to none.
    static func army(_ side: Int, _ minds: Minds, men: Int) -> ([Unit], [(units: Range<Int>, horse: Bool, phantom: Bool)]) {
        let budget = Float(men) * 1.28, large = budget > 30000
        // The usual army, by its strength, and what more of an arm costs a house in all the others. The prices were found at the table, so that none
        // of the five wins by itself (`market`), and go with the soldiers' odds: guns do far more than they count for, horse and rifles less.
        let usual: [(arm: Arm, share: Float, price: Float)] = [(.foot, 0.515, 0.88), (.rifles, 0.186, 0.76), (.horse, 0.186, 0.9), (.guns, 0.082, 1.85), (.rangers, 0.031, 3.4)]
        let lean = usual.indices.map { exp(0.6 * minds.trait($0)) }
        let costs = usual.map { $0.share * $0.price }, dear = zip(costs, lean).map { $0 * $1 }.reduce(0, +) / costs.reduce(0, +)
        let n = zip(usual, lean).map { usual, lean in
            let share = budget * usual.share * lean / dear, unit = usual.arm.worth * usual.arm.drill.men
            return max(1, Int((share / unit).rounded()))
        }
        let corps = min(max(Int((budget / 4700).rounded()), 2), 5), wings = n[2] >= 4 ? 2 : 1
        var units: [Unit] = [], parts: [(units: Range<Int>, horse: Bool, phantom: Bool)] = []
        func raise(_ arm: Arm, _ count: Int, _ c: Int, phantom: Bool = false) {
            for _ in 0..<count {
                var u = Unit(side: side, corps: c, arm: arm, men: Int(arm.drill.men), first: 0, at: .zero, face: SIMD2(1, 0), shape: arm == .rangers || arm == .raiders ? .loose : .line)
                u.phantom = phantom
                units.append(u)
            }
        }
        for c in 0..<corps {
            let first = units.count
            for (k, arm) in [(4, Arm.rangers), (1, .rifles), (0, .foot), (3, .guns)] { raise(arm, n[k] / corps + (c < n[k] % corps ? 1 : 0), c) }
            parts.append((first..<units.count, false, false))
        }
        for w in 0..<wings {
            let first = units.count
            raise(.horse, n[2] / wings + (w < n[2] % wings ? 1 : 0), corps + w)
            parts.append((first..<units.count, true, false))
        }
        let first = units.count
        raise(.foot, large ? 5 : 2, corps + wings, phantom: true)
        parts.append((first..<units.count, false, true))
        raise(.raiders, large ? 5 : 2, corps + wings + 1)
        return (units, parts)
    }

    /// The general draws his army up in its camp. For each corps he weighs every stretch of the front, in the first line and behind it; his staff
    /// only sees to it that no two stand in the same place.
    func deploy(_ s: Staff) {
        let camp = field.camps[s.side], right = SIMD2(-camp.face.y, camp.face.x), w = UnsafePointer(s.minds.w), net = Minds.site
        s.mood = SIMD2(dice.uniform(-1, 1), dice.uniform(-1, 1))
        s.rockets = dice.uniform(25, 60)
        let foe = (0..<sides).filter { $0 != s.side }.map { field.camps[$0].at }.min { simd_distance($0, camp.at) < simd_distance($1, camp.at) } ?? camp.at + camp.face * 500
        func area(_ c: Int) -> Float { s.corps[c].units.reduce(Float(0)) { let u = units[$1], e = u.extent; return $0 + (u.arm == .rangers ? 0 : (e.x + Command.space) * (2 * e.y + Command.space)) } }
        /// Where each corps is to stand: along the front, how wide, and how gladly.
        struct Stand { let corps: Int; var x: Float, wide: Float, line: Int, value: Float }
        var stands: [Stand] = []
        for c in s.corps.indices where !s.corps[c].units.isEmpty && !s.corps[c].deep {
            let k = s.corps[c], size = area(c), arms = k.units.filter { units[$0].arm == .rifles || units[$0].arm == .guns }.count
            var base = net.begin(w)
            for (i, x) in [k.horse ? 1 : 0, k.phantom ? 1 : 0, size / 60000, Float(arms) / Float(k.units.count), Float(stands.count) / Float(s.corps.count), s.mood.x, s.mood.y].enumerated() { net.add(w, x, i, &base) }
            var best = Stand(corps: c, x: 0, wide: 0, line: 0, value: -.infinity)
            for line in 0..<2 { for step in -4...4 {
                let x = Float(step) / 4 * 0.44, p = camp.at + right * (x * camp.width) + camp.face * camp.depth * (line == 0 ? 0.4 : -0.1), g = ground(p, camp.face)
                let near = field.places.reduce(Float(0)) { max($0, $1.worth * exp(-simd_distance($1.at, p) / 250)) }
                var beside: Float = 0
                for o in stands { beside += o.line == line ? exp(-abs(o.x / camp.width - x) * 6) : 0 }
                var sum = base
                for (i, v) in [2 * x, 2 * abs(x), line == 0 ? 0 : 1, beside, near, simd_distance(p, foe) / 1000, g[0], g[1], g[2], g[3], g[4], g[5], g[6], g[7], lie.height[lie.square(p)] / 60].enumerated() {
                    net.add(w, v, 7 + i, &sum)
                }
                var y = net.finish(w, sum)
                // Near the way his plan sends it.
                if let b = berth(s, c) { y[0] -= 7 * abs(2 * x - b.across) + (b.behind == (line == 1) ? 0 : 3) }
                if y[0] > best.value { best = Stand(corps: c, x: x * camp.width, wide: min(max((size * 2 * exp(0.7 * tanh(y[1]))).squareRoot(), 90), camp.width), line: line, value: y[0]) }
            } }
            stands.append(best)
        }
        let army = front(s, stands[0].corps, camp.at + camp.face * camp.depth * 0.42, camp.face, camp.width, reach: camp.depth * 0.3)
        /// How far back from the line a corps may stand, `x` along it.
        func room(_ x: Float) -> Float {
            var back: Float = 0
            while case let p = army.place(x, back: back).at, p.x > 14, p.y > 14, p.x < Float(field.size.x) - 14, p.y < Float(field.size.y) - 14 { back += 8 }
            return back
        }
        // The first line holds as many as there is room for, those he most wants there. No corps stands deeper than the field allows: it widens.
        let deep = (-2...2).map { room(Float($0) * camp.width * 0.2) }.reduce(0, +) / 5
        var first = stands.filter { $0.line == 0 }.sorted { $0.value > $1.value }, second = stands.filter { $0.line == 1 }
        if first.isEmpty { first = second; second = [] }
        func fit(_ row: [Stand], _ depth: Float) -> [Stand] { row.map { var k = $0; k.wide = min(max(k.wide, 1.15 * area(k.corps) / max(depth, 60)), camp.width); return k } }
        func wide(_ row: [Stand]) -> Float { row.reduce(0) { $0 + $1.wide } }
        while first.count > 1, wide(fit(first, deep * 0.5)) > camp.width * 1.05 { var last = first.removeLast(); last.line = 1; second.append(last) }
        func pack(_ row: [Stand]) -> [Stand] {
            var row = row.sorted { $0.x < $1.x }
            let all = wide(row)
            for i in row.indices where all > camp.width { row[i].wide *= camp.width / all }
            var edge = -camp.width / 2
            for i in row.indices { row[i].x = max(row[i].x, edge + row[i].wide / 2); edge = row[i].x + row[i].wide / 2 }
            edge = camp.width / 2
            for i in row.indices.reversed() { row[i].x = min(row[i].x, edge - row[i].wide / 2); edge = row[i].x - row[i].wide / 2 }
            return row
        }
        var behind: Float = 0
        for (line, row) in [fit(first, second.isEmpty ? deep * 0.95 : deep * 0.5), fit(second, deep * 0.42)].enumerated() {
            var reaches = behind
            for k in pack(row) {
                let p = army.place(k.x, back: behind), look = simd_normalize(p.face + camp.face)
                (s.corps[k.corps].objective, s.corps[k.corps].face, s.corps[k.corps].standard, s.corps[k.corps].heading, s.corps[k.corps].wide) = (p.at, look, p.at, look, k.wide)
                reaches = max(reaches, arrange(s, k.corps, on: army, middle: k.x, wide: k.wide, back: behind, room: room(k.x), now: true))
                if s.corps[k.corps].legs.isEmpty { router.distances(to: p.at, into: s.far[k.corps]) }
            }
            behind = reaches + (line == 0 ? 10 : 0)
        }
        // The second echelon stands between the line and the seat, each corps on the openest ground there is, foot in the middle and horse at the wings.
        let line = camp.at + camp.face * camp.depth / 2, seat = seats[s.side].at
        var taken: [(at: SIMD2<Float>, half: SIMD2<Float>)] = []
        for (n, c) in s.corps.indices.filter({ s.corps[$0].deep && !s.corps[$0].units.isEmpty }).sorted(by: { !s.corps[$0].horse && s.corps[$1].horse }).enumerated() {
            let size = area(c), wide = min(max((size * 1.6).squareRoot(), 130), 400), half = SIMD2(wide, size / wide * 1.1) / 2
            var best: (Float, SIMD2<Float>, SIMD2<Float>) = (-.infinity, seat, seat)
            for back in [0.4, 0.55, 0.7, 0.85] as [Float] { for x in stride(from: Float(-520), through: 520, by: 40) {
                let q = SIMD2(x, back * simd_distance(line, seat)), p = simd_mix(line, seat, SIMD2(repeating: back)) + right * x
                var open: Float = 0
                for u in -2...2 { for v in -2...2 {
                    let e = p + right * (Float(u) / 2 * half.x) + camp.face * (Float(v) / 2 * half.y)
                    if all(e .> 16), all(e .< SIMD2<Float>(field.size) - 16), field.going[field.index(e)] > 0.25 { open += 1 / 25 }
                } }
                var clash: Float = 0
                for t in taken { let d = abs(t.at - q), r = t.half + half + 14; clash += max(0, 1 - d.x / r.x) * max(0, 1 - d.y / r.y) }
                let want: Float = s.corps[c].horse ? (n % 2 == 0 ? -330 : 330) : 0, v = 5 * open - 9 * clash - abs(x - want) / 450 - abs(back - 0.55)
                if v > best.0 { best = (v, p, q) }
            } }
            taken.append((best.2, half))
            let p = field.ways.stand[field.ways.footing(best.1)], f = front(s, c, p, camp.face, wide, reach: 24)
            (s.corps[c].objective, s.corps[c].face, s.corps[c].standard, s.corps[c].heading, s.corps[c].wide) = (p, camp.face, p, camp.face, wide)
            arrange(s, c, on: f, room: 2 * half.y + 20, now: true)
        }
        // The saboteurs wait at the flanks; mines lie where he thinks the enemy will pass.
        for (k, i) in units.indices.filter({ units[$0].side == s.side && units[$0].arm == .raiders }).enumerated() {
            station(i, army.place((k % 2 == 0 ? -1 : 1) * camp.width * (0.5 - 0.06 * Float(k / 2)), back: -20).at, camp.face, now: true)
            s.raids.append(Raid(unit: i))
        }
        outposts(s, army)
        func hope(_ p: Field.Place) -> Float {
            let d = p.at - camp.at, on = simd_dot(d, camp.face) / 600, across = abs(simd_dot(d, right)) / camp.width
            return p.worth * (1 + s.minds.trait(12)) - on * (1 + s.minds.trait(13)) - across * (1 + s.minds.trait(14))
        }
        let ahead = field.places.filter { let on = simd_dot($0.at - camp.at, camp.face); return on > camp.depth * 0.6 && on < camp.depth * 0.6 + 420 }
        s.mines = ahead.sorted { hope($0) > hope($1) }.prefix(3).map { Mine(at: $0.at) }
        gather(s)
        s.whole = s.strength
        for c in s.corps.indices { s.corps[c].whole = max(s.corps[c].strength, 0.1) }
    }

    func firm(_ p: SIMD2<Float>) -> SIMD2<Float> {
        let p = simd_clamp(p, SIMD2(12, 12), SIMD2<Float>(field.size) - 12)
        return field.going[field.index(p)] <= 0.1 ? field.ways.stand[field.ways.footing(p)] : p
    }
    /// Gives a unit its place in the line; `now`: it stands there already, or by night has yet to march there from its fires.
    func station(_ i: Int, _ p: SIMD2<Float>, _ face: SIMD2<Float>, now: Bool) {
        let p = firm(p)
        (units[i].post, units[i].facing) = (p, face)
        guard now else { return }
        (units[i].station, units[i].front) = (p, face)
        guard time >= 0 else { return }
        (units[i].at, units[i].face, units[i].look) = (p, face, face)
        units[i].report = Report(men: units[i].report.men, at: units[i].middle)
    }

    /// Light troops go ahead of the line, each to the best ground of what he has looked at.
    private func outposts(_ s: Staff, _ army: Front) {
        let value = judge(s, nil)
        var taken: [SIMD2<Float>] = []
        for i in units.indices where units[i].side == s.side && units[i].arm == .rangers {
            var best = -Float.infinity, spot = units[i].at
            for _ in 0..<24 {
                let p = army.place(dice.uniform(-0.5, 0.5) * army.width, back: -dice.uniform(24, 190)).at
                guard all(p .> 20), all(p .< SIMD2<Float>(field.size) - 20), field.going[field.index(p)] > 0.2 else { continue }
                let v = value(p, army.face, 0) - taken.reduce(Float(0)) { $0 + 2 * max(0, 1 - simd_distance($1, p) / 90) }
                if v > best { best = v; spot = p }
            }
            taken.append(spot)
            station(i, spot, army.face, now: true)
            units[i].berth = SIMD2((dice.uniform() - 0.5) * 180, -dice.uniform(20, 70))
        }
    }

    /// Gives each unit of a corps its place on a front, line behind line, round `middle` of it: light troops and rifles first, then foot, with the
    /// guns behind the first of it; horse in lines of its own. How far back that reaches.
    /// If it would reach further than `room`, its lines close up on each other.
    @discardableResult func arrange(_ s: Staff, _ c: Int, on f: Front, middle: Float = 0, wide width: Float? = nil, back: Float = 0, room: Float = .infinity, now: Bool = false) -> Float {
        let mine = s.corps[c].units.filter { units[$0].report.men >= 1 && !(now && units[$0].arm == .rangers) }, most = width ?? f.width
        func of(_ arm: Arm) -> [Int] { mine.filter { units[$0].arm == arm } }
        func size(_ i: Int) -> SIMD2<Float> {
            var u = units[i]
            if u.shape == .column || u.shape == .ring || u.shape == .wedge { u.shape = u.arm == .rangers ? .loose : .line }
            return u.extent * SIMD2(1, 2) + Command.space
        }
        let foot = of(.foot), abreast = foot.first.map { max(1, Int(most / size($0).y)) } ?? 0
        var rows: [[Int]] = [], wide: Float = .infinity
        for (k, group) in [of(.rangers), of(.rifles), Array(foot.prefix(abreast)), of(.guns), Array(foot.dropFirst(abreast)), of(.horse)].enumerated() {
            if k > 1 { wide = .infinity }
            for i in group {
                let w = size(i).y
                if wide + w > max(most, w) { rows.append([]); wide = 0 }
                rows[rows.count - 1].append(i)
                wide += w
            }
        }
        let start = back, all = rows.reduce(Float(0)) { $0 + ($1.map { size($0).x }.max() ?? 0) }, close = min(max((room - start) / max(all, 1), 0.7), 1)
        var back = back
        for row in rows {
            // Each keeps the side of the line it is on, so that none crosses another's front.
            let across = now ? row : row.sorted { simd_dot(units[$0].report.at, f.right) < simd_dot(units[$1].report.at, f.right) }
            let all = across.reduce(Float(0)) { $0 + size($1).y }, spare = now ? max(most - all, 0) / Float(across.count) : 0
            var x = middle - (all + spare * Float(across.count)) / 2
            for i in across {
                let w = size(i).y + spare, p = f.place(x + w / 2, back: back)
                station(i, p.at, p.face, now: now)
                units[i].berth = SIMD2(x + w / 2 - middle, back - start)
                x += w
            }
            back += across.map { size($0).x }.max()! * close
        }
        return back
    }
}
