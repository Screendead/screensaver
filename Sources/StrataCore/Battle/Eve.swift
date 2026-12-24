import Foundation
import simd

/// The night before a battle. Each army lies in camp about its seat; its general looks, weighs and orders, and by sunrise every unit stands where his plan
/// wants it. All of it happens before the battle's clock begins: in seconds below nothing.
package struct Eve: Codable {
    /// Seconds of battle from the first fire to sunrise; how long before sunrise the councils begin to lay their plans on the map, they are heard and the
    /// orders go out, and the sky begins to lighten.
    package static let night: Float = 114, weighs: Float = -96, heard: Float = -58, greys: Float = -12
    /// Units a second that a scout rides, and from joint to joint of his way and of a plan's.
    package static let gallop: Float = 110, joint: Float = 8
    /// Men round a fire and units from fire to fire; horses on a picket line, units from horse to horse and from line to line; units from gun to gun in
    /// their park (Shaders/Battle/EveCamp.metal).
    package static let hearth = 32, pitch: Float = 15, line = 30, tether: Float = 2.3, picket: Float = 8, park: Float = 4.5

    /// Where a unit lies: the middle of its camp's front and the way that looks; how many fires, or horses or guns, it has in a row, how far apart, and its fires in all.
    package struct Bivouac: Codable { package var at: SIMD2<Float>, face: SIMD2<Float>, row: Int, pitch: Float, fires: Int }
    package internal(set) var bivouacs: [Bivouac] = []
    /// When each unit's order reaches it, and when it leaves its fires for its place, in seconds: infinite until that is known. And whether it has come there.
    package internal(set) var told: [Float], left: [Float], come: [Bool]
    /// Whether it marches without torches, so as not to be seen.
    package internal(set) var dark: [Bool]
    /// Of each of the staff's squares, the moment at which somebody's scouts first see it, in seconds; an army knows the ground it lies on.
    package internal(set) var opens: [Float] = []
    /// Whether the councils have been heard, and what they need to sit again should the night be put away before they have finished.
    package internal(set) var heard = false
    var wits: [Wit], men: Int
    /// What they came to, once that is known.
    var choices: [Choice]?

    /// A party of scouts: the way it rides out, from its general's tent to where it sees the enemy's fires, when it sets out, and how many of his units it finds.
    package struct Scout: Codable {
        package var side: Int, way: [SIMD2<Float>], sets: Float, found = 0
        /// When it comes to the end of its way.
        package var there: Float { sets + Float(way.count - 1) * Eve.joint / Eve.gallop }
    }
    /// What scouts found, as their general learns of it: the camp of an enemy's corps, how far it reaches, and when the word of it comes home.
    package struct Find: Codable { package var side: Int, foe: Int, corps: Int, at: SIMD2<Float>, reach: Float, since: Float }
    /// A plan that a general weighed, as it lies on the map for a while: the road of the body that was to carry it out; whether that goes unseen; how far along
    /// it the body got on the table, 0 to 1, and whether it broke there; when it is laid on the map and when it is struck out, which the one he takes never is.
    package struct Sketch: Codable {
        package var side: Int, way: [SIMD2<Float>], secret: Bool, got: Float, broke: Bool, laid: Float, struck: Float
        /// What it is, in a few words; nothing for the second body of a plan that has two.
        package var words: String
    }
    package internal(set) var scouts: [Scout] = [], finds: [Find] = [], sketches: [Sketch] = []
    /// A work that a unit raises once it has come to its place.
    struct Dig: Codable { var work: Int, unit: Int }
    var digs: [Dig] = []
    /// A marshal who has his orders, and when: then he passes them on to his captains.
    struct Bidden: Codable { var side: Int, corps: Int, at: Float }
    var bidden: [Bidden] = []

    init(units: Int, wits: [Wit], men: Int) {
        (told, left, come, dark) = (Array(repeating: .infinity, count: units), Array(repeating: .infinity, count: units), Array(repeating: false, count: units), Array(repeating: false, count: units))
        (self.wits, self.men) = (wits, men)
    }
    /// A unit's camp, for as long as it lies in it.
    func lodging(_ i: Int, at time: Float) -> Bivouac? { time < left[i] ? bivouacs[i] : nil }
}

extension Eve {
    /// A way with a joint every so many units, its ends where they were and its corners drawn out into curves.
    static func eased(_ way: [SIMD2<Float>]) -> [SIMD2<Float>] {
        var out = [way[0]], left = joint
        for (a, b) in zip(way, way.dropFirst()) {
            let far = simd_distance(a, b)
            var at = left
            while at <= far { out.append(simd_mix(a, b, SIMD2(repeating: at / far))); at += joint }
            left = at - far
        }
        guard out.count > 2 else { return [way[0], way[way.count - 1]] }
        for _ in 0..<40 {
            var last = out[0]
            for i in 1..<(out.count - 1) { let here = out[i]; out[i] = 0.25 * last + 0.5 * here + 0.25 * out[i + 1]; last = here }
        }
        return out
    }
}

/// A council of war that sits on another thread while the camps are seen, to be heard at a set moment however long it took.
final class Sitting {
    private let made = DispatchGroup()
    private var found: (choices: [Choice], weighed: [[Weighed]]) = ([], [])
    init(_ sit: @escaping () -> (choices: [Choice], weighed: [[Weighed]])) { DispatchQueue.global(qos: .userInitiated).async(group: made) { self.found = sit() } }
    var verdict: (choices: [Choice], weighed: [[Weighed]]) { made.wait(); return found }
    var ready: Bool { made.wait(timeout: .now()) == .success }
}

extension Command {
    /// How high the sun stands: 1 at noon, 0 on the horizon. After a night it comes up as the battle's clock begins, and is soon as high as armies find it that meet
    /// an hour or two after sunrise; it is towards noon when the last of them have had enough.
    package var sun: Float {
        guard time >= Eve.greys else { return -0.4 }
        guard time >= 0 else { let x = 1 - time / Eve.greys; return -0.4 + 0.44 * x * x * (3 - 2 * x) }
        return 0.36 - (night > 0 ? 0.32 * exp(-time / 9) : 0) + 0.5 * (1 - exp(-time / 80))
    }
    /// How far the armies are from each other: a tenth of the foot has an enemy's formed men within so many units.
    package var apart: Float {
        let formed = units.filter { $0.fights && ($0.arm == .foot || $0.arm == .rifles || $0.arm == .horse) }
        let near = formed.filter { $0.arm == .foot }.map { u in formed.reduce(Float.infinity) { $1.side == u.side ? $0 : min($0, simd_distance_squared($1.report.at, u.report.at)) } }.sorted()
        return near.isEmpty ? 0 : near[near.count / 10].squareRoot()
    }

    /// Every unit's camp as its men's post there, for whoever draws its fires.
    package var camps: [Post] {
        units.enumerated().map { i, u in
            var p = Post()
            if let b = eve?.bivouacs[i] { (p.at, p.face, p.files, p.gap, p.arm, p.men, p.first) = (b.at, b.face, Float(b.row), b.pitch, u.arm.rawValue, UInt32(u.men), UInt32(u.first)) }
            return p
        }
    }

    /// How the setting up goes, in a line, for the workbench: units told, out of their camps and come to their places, and how far the others still have to go.
    package var setting: String {
        guard let e = eve else { return "no night" }
        let out = units.indices.filter { e.left[$0] <= time && !e.come[$0] }, far = out.map { simd_distance(units[$0].at, units[$0].station) }, lag = out.map { simd_distance(units[$0].report.at, units[$0].middle) }
        return String(format: "%d told, %d out, %d come; %.0f to go on average, %.0f at most; men %.0f behind their posts", e.told.filter { $0 <= time }.count, out.count, e.come.filter { $0 }.count,
                      far.reduce(0, +) / Float(max(far.count, 1)), far.max() ?? 0, lag.reduce(0, +) / Float(max(lag.count, 1)))
    }

    /// What a tick of the night adds to what there is to hear: the fires of each camp for as long as men lie by them, and spades wherever they dig.
    package func vigil(heard d: inout Din) {
        guard let e = eve, time < 0 else { return }
        let size = SIMD2<Float>(field.size)
        for s in staffs {
            let lying = units.indices.filter { units[$0].side == s.side && e.left[$0] > time }, digging = e.digs.filter { units[$0.unit].side == s.side && e.come[$0.unit] && works[$0.work].stands < 1 }
            if !lying.isEmpty { d.add(.fire, at: lying.reduce(SIMD2<Float>()) { $0 + e.bivouacs[$1].at } / Float(lying.count) / size, power: 0.2, many: Float(lying.reduce(0) { $0 + e.bivouacs[$1].fires }) / 60) }
            if !digging.isEmpty { d.add(.digging, at: digging.reduce(SIMD2<Float>()) { $0 + works[$1.work].a } / Float(digging.count) / size, power: 0.6, many: Float(digging.count)) }
        }
    }

    /// Lays every army in camp about its seat, and seats the councils.
    func encamp(_ wits: [Wit], men: Int) {
        var e = Eve(units: units.count, wits: wits, men: men), taken = [Bool](repeating: false, count: (field.size.x / 8) * (field.size.y / 8))
        e.bivouacs = Array(repeating: Eve.Bivouac(at: .zero, face: SIMD2(1, 0), row: 1, pitch: Eve.pitch, fires: 1), count: units.count)
        for s in staffs { bivouac(s, &e, &taken) }
        for s in staffs { reconnoitre(s, &e) }
        let squares = field.ways.squares
        func middle(_ q: Int) -> SIMD2<Float> { (SIMD2(Float(q % squares.x), Float(q / squares.x)) + 0.5) * Float(Field.square) }
        e.opens = field.ways.stand.indices.map { q in e.bivouacs.contains { simd_distance_squared($0.at, middle(q)) < 130 * 130 } || seats.contains { simd_distance_squared($0.at, middle(q)) < 130 * 130 } ? -1000 : .infinity }
        for scout in e.scouts { for (k, p) in scout.way.enumerated() where k % 2 == 0 {
            let passes = scout.sets + Float(k) * Eve.joint / Eve.gallop, c = SIMD2<Int>(p / Float(Field.square))
            for y in max(c.y - 6, 0)...min(c.y + 6, squares.y - 1) { for x in max(c.x - 6, 0)...min(c.x + 6, squares.x - 1) where simd_distance_squared(middle(y * squares.x + x), p) < 95 * 95 {
                e.opens[y * squares.x + x] = min(e.opens[y * squares.x + x], passes)
            } }
        } }
        eve = e
        convene()
    }
    /// Seats the councils on a thread of their own. They come to the same whenever they are begun, and however long they take.
    func convene() {
        guard let e = eve, e.choices == nil, let counsel = counsel(e.wits, men: e.men) else { return }
        var dice = Dice(seed, 13)
        sitting = Sitting { counsel(&dice) }
    }

    /// What a unit's camp takes: fires, or horses or guns, in a row, how far apart, its fires in all, and the ground, across and back. `wide`: how many times
    /// as wide as it likes to lie.
    private func lodging(_ u: Unit, wide: Float = 1) -> (row: Int, pitch: Float, fires: Int, ground: SIMD2<Float>) {
        switch u.arm {
        case .horse:
            let row = Int(Float(Eve.line) * wide), lines = (u.men + row - 1) / row
            return (row, Eve.tether, lines, SIMD2(Float(row) * Eve.tether + 12, Float(lines) * Eve.picket + 4))
        case .guns: return (u.men, Eve.park, 1, SIMD2(Float(u.men) * Eve.park + 4, 14))
        default:
            let fires = (u.men + Eve.hearth - 1) / Eve.hearth, row = max(Int((Float(fires) * 1.5).squareRoot().rounded(.up) * wide), 1)
            return (row, Eve.pitch, fires, SIMD2(Float(row), Float((fires + row - 1) / row)) * Eve.pitch)
        }
    }
    /// A side's camp: each corps by itself between the ground the army is to draw up on and its seat, every unit on firm ground of its own, as near
    /// the middle of its corps as there is room. `taken`: squares of 8 units that some camp has already.
    private func bivouac(_ s: Staff, _ e: inout Eve, _ taken: inout [Bool]) {
        let camp = field.camps[s.side], face = camp.face, right = camp.along, seat = seats[s.side].at, whole = SIMD2<Float>(field.size), wide = field.size.x / 8
        let rear = camp.at - face * camp.depth / 2, mine = units.indices.filter { units[$0].side == s.side }
        func square(_ p: SIMD2<Float>) -> Int { min(Int(p.y / 8), field.size.y / 8 - 1) * wide + min(Int(p.x / 8), wide - 1) }
        func middle(_ q: Int) -> SIMD2<Float> { (SIMD2(Float(q % wide), Float(q / wide)) + 0.5) * 8 }
        // Ground an army may lie on: firm, behind where it is to draw up, clear of its seat, and nearer to that than to anybody else's.
        let free = taken.indices.map { q -> Bool in
            let p = middle(q)
            guard all(p .> 12), all(p .< whole - 12), simd_dot(p - camp.at, face) < 0.5 * camp.depth, simd_distance(p, seat) > 36 else { return false }
            guard [SIMD2<Float>(0, 0), SIMD2(3, 3), SIMD2(-3, 3), SIMD2(3, -3), SIMD2(-3, -3)].allSatisfy({ field.going[field.index(p + $0)] > 0.3 }) else { return false }
            return (0..<sides).allSatisfy { $0 == s.side || field.camps[$0].off(p) > 30 && simd_distance(p, seats[$0].at) > simd_distance(p, seat) }
        }
        let foot = s.corps.indices.filter { !s.corps[$0].horse && !s.corps[$0].phantom }, wings = s.corps.indices.filter { s.corps[$0].horse }
        for c in Set(mine.map { units[$0].corps }).sorted() {
            // Foot from the left to the right, horse beyond it at either end; the phantoms and the saboteurs lie nearest the seat.
            let k = c < s.corps.count ? s.corps[c] : nil
            let across: Float = k.map { $0.phantom ? 0 : $0.horse ? (wings.count < 2 ? 0 : wings.first == c ? -0.56 : 0.56) : (Float(foot.firstIndex(of: c)!) + 0.5) / Float(foot.count) - 0.5 } ?? 0
            let back: Float = k.map { $0.phantom ? 0.8 : $0.horse ? 0.55 : 0.45 } ?? 0.92
            let heart = rear + (seat - rear) * back + right * across * camp.width * 0.85
            // From the middle of its corps outwards; the ground it is to draw up on itself comes last.
            let near = free.indices.filter { free[$0] }.map { q -> (q: Int, far: Float) in
                let p = middle(q)
                return (q, simd_distance(p, heart) + (simd_dot(p - camp.at, face) < 0.05 * camp.depth ? 0 : 2000))
            }.sorted { ($0.far, $0.q) < ($1.far, $1.q) }.map(\.q)
            for i in mine where units[i].corps == c {
                var need = lodging(units[i])
                func covers(_ p: SIMD2<Float>, by margin: Float, _ each: (SIMD2<Float>) -> Bool) -> Bool {
                    for v in stride(from: -need.ground.y / 2 - margin, through: need.ground.y / 2 + margin, by: 5) { for u in stride(from: -need.ground.x / 2 - margin, through: need.ground.x / 2 + margin, by: 5) {
                        guard each(p + right * u + face * v) else { return false }
                    } }
                    return true
                }
                func open(_ p: SIMD2<Float>) -> Bool { all(p .> 0) && all(p .< whole) && free[square(p)] && !taken[square(p)] }
                // Where there is no room for a camp as it should be it lies longer or deeper, and where there is none for that, on as few others as can be.
                var q: Int?
                for shape in [1, 1.5, 0.6, 2.2] as [Float] where q == nil {
                    need = lodging(units[i], wide: shape)
                    q = near.first { !taken[$0] && covers(middle($0), by: -2, open) }
                }
                if q == nil {
                    need = lodging(units[i])
                    var fewest = Int.max
                    for (k, n) in near.enumerated() where k % 3 == 0 {
                        var lain = 0
                        _ = covers(middle(n), by: -2) { if !open($0) { lain += 1 }; return lain < fewest }
                        if lain < fewest { (fewest, q) = (lain, n) }
                    }
                }
                let at = q.map(middle) ?? firm(heart)
                _ = covers(at, by: 3) { if all($0 .> 0), all($0 .< whole) { taken[square($0)] = true }; return true }
                // No two camps look quite the same way.
                let turn = (Float(i &* 37 % 16) / 15 - 0.5) * 0.3, looks = SIMD2(face.x * cos(turn) - face.y * sin(turn), face.x * sin(turn) + face.y * cos(turn)), front = at + looks * need.ground.y / 2
                e.bivouacs[i] = Eve.Bivouac(at: front, face: looks, row: need.row, pitch: need.pitch, fires: need.fires)
                (units[i].at, units[i].face, units[i].look, units[i].station, units[i].front, units[i].post, units[i].facing) = (front, looks, looks, front, looks, front, looks)
                units[i].report = Report(men: units[i].report.men, at: at)
            }
        }
    }

    /// Each side's scouts ride out towards every enemy's camp, a few parties abreast, until they have his fires in sight; what they see there their general
    /// knows when their word has come home.
    private func reconnoitre(_ s: Staff, _ e: inout Eve) {
        let tent = seats[s.side].at
        for foe in staffs where foe.side != s.side {
            let camp = field.camps[foe.side], parties = sides == 2 ? 5 : 3
            for k in 0..<parties {
                let to = firm(camp.at + camp.face * (camp.depth / 2 + 40) + camp.along * ((Float(k) + 0.5) / Float(parties) - 0.5) * camp.width * 0.9)
                let way = field.ways.way(from: tent, down: field.ways.distances(to: [to]))
                guard way.count > 6 else { continue }
                var scout = Eve.Scout(side: s.side, way: Eve.eased([tent] + way), sets: 2 - night + 0.7 * Float(k) + 0.5 * Float(s.side))
                let sees = scout.way[scout.way.count - 1], home = 2 * scout.there - scout.sets + 1
                for c in foe.corps.indices where !foe.corps[c].units.isEmpty {
                    let lies = foe.corps[c].units.map { e.bivouacs[$0].at }, at = lies.reduce(.zero, +) / Float(lies.count), reach = lies.map { simd_distance($0, at) }.max()! + 40
                    guard simd_distance(at, sees) < 460 + reach else { continue }
                    scout.found += lies.count
                    if let old = e.finds.firstIndex(where: { $0.side == s.side && $0.foe == foe.side && $0.corps == c }) { e.finds[old].since = min(e.finds[old].since, home) }
                    else { e.finds.append(Eve.Find(side: s.side, foe: foe.side, corps: c, at: at, reach: reach, since: home)) }
                }
                e.scouts.append(scout)
            }
        }
    }

    /// The plans a council weighed, as they are laid on the map from now until it is heard: a few of the poor ones first, each struck out before the next, then
    /// the best of the rest, which lie there until the general has chosen, and last the one he takes.
    private func sketches(_ s: Staff, _ all: [Weighed], taken: Idea?) -> [Eve.Sketch] {
        guard let atlas, !all.isEmpty else { return [] }
        let order = all.indices.sorted { (all[$0].worth, $1) > (all[$1].worth, $0) }, best = order.first { all[$0].idea == taken } ?? order[0]
        var poor: [Int] = []
        for i in order.reversed() where i != best && poor.count < 3 && !poor.contains(where: { all[$0].idea.kind == all[i].idea.kind }) { poor.append(i) }
        let good = order.filter { $0 != best && !poor.contains($0) }.prefix(2).reversed(), shown = poor + good + [best], slot = (Eve.heard - Eve.weighs - 2) / Float(shown.count)
        let stand = parade().filter { $0.side == s.side }, ways = atlas.approaches(of: s.side, to: all[best].idea.foe).count
        var out: [Eve.Sketch] = []
        for (n, i) in shown.enumerated() {
            let w = all[i], round = w.idea.kind == .hook || w.idea.kind == .pincers, laid = Eve.weighs + (Float(n) + Float(s.side) / Float(sides)) * slot
            // Whoever was to attack, or go round: together, if they had the same road before them; the two strongest such bodies, or the one.
            var bands: [(secret: Bool, spots: [Int32], lead: Counter, weight: Float)] = []
            for c in stand.sorted(by: { $0.strength > $1.strength }) where !c.show && c.corps < w.legs.count {
                let legs = w.legs[c.corps].filter { $0.kind == .strike || $0.kind == .flank }
                guard let last = w.legs[c.corps].last, last.kind == .strike || last.kind == .flank else { continue }
                let secret = legs.contains { $0.kind == .flank }, spots = legs.map(\.spot)
                if let b = bands.firstIndex(where: { $0.secret == secret && oneRoad($0.spots, spots) }) { bands[b].weight += c.strength } else { bands.append((secret, spots, c, c.strength)) }
            }
            func rank(_ b: (secret: Bool, spots: [Int32], lead: Counter, weight: Float)) -> Float { b.weight * (round && b.secret ? 2.5 : 1) }
            bands.sort { rank($0) > rank($1) }
            for (k, b) in bands.prefix(2).enumerated() where k == 0 || rank(b) >= 0.6 * rank(bands[0]) {
                let way = road(atlas, from: b.lead.at, by: b.spots).way
                guard way.count > 3 else { continue }
                let joints = Eve.eased(way), end = b.lead.corps < w.ends.count ? w.ends[b.lead.corps] : SIMD3(way[0].x, way[0].y, 1)
                let near = joints.indices.min { simd_distance_squared(joints[$0], SIMD2(end.x, end.y)) < simd_distance_squared(joints[$1], SIMD2(end.x, end.y)) }!
                out.append(Eve.Sketch(side: s.side, way: joints, secret: b.secret, got: Float(near) / Float(joints.count - 1), broke: end.z < 0.5, laid: laid,
                                      struck: i == best ? .infinity : poor.contains(i) ? laid + 0.92 * slot : Eve.heard - 2.5 + 0.4 * Float(n), words: k == 0 ? w.idea.title(ways) : ""))
            }
        }
        return out
    }

    /// A tick of the night.
    func vigil(_ was: Float) {
        func due(_ every: Float, _ phase: Int) -> Bool { let p = Float(phase) * 0.618; return ((time / every + p).rounded(.down)) != ((was / every + p).rounded(.down)) }
        // The scouts are told where to look as they set out, and what they find goes home the way they came; then their general knows it.
        for scout in eve!.scouts {
            let s = staffs.first { $0.side == scout.side }!, sees = scout.way[scout.way.count - 1], tent = seats[scout.side].at, takes = Int((scout.there - scout.sets) * 30)
            if was < scout.sets, time >= scout.sets {
                send(Dispatch(from: tent, to: sees, side: scout.side, rank: 0, sent: ticks, comes: ticks + takes, manner: Command.manner(era, small: false), words: Word.scout(whereabouts(s, sees)).said(era), weight: 2, way: scout.way))
            }
            if was < scout.there + 1, time >= scout.there + 1 {
                let word = scout.found > 0 ? Word.fires(whereabouts(s, sees)) : .nobody(whereabouts(s, sees))
                send(Dispatch(from: sees, to: tent, side: scout.side, rank: 0, up: true, sent: ticks, comes: ticks + takes, manner: Command.manner(era, small: false), words: word.said(era), weight: 3, way: scout.way.reversed()))
            }
        }
        for f in eve!.finds where was < f.since && time >= f.since {
            let s = staffs.first { $0.side == f.side }!, foe = staffs.first { $0.side == f.foe }!
            for j in foe.corps[f.corps].units { s.sightings[j] = Sighting(at: units[j].report.at, face: units[j].face, strength: units[j].phantom ? Float(units[j].men) / 500 : units[j].strength, time: time) }
        }
        // The plans are laid on the map from a set moment on, or as soon after it as the council has done: nobody waits for that but whoever is to hear it.
        if time >= Eve.weighs, let sitting, sitting.ready || patient || time > Eve.heard - 0.05 {
            let verdict = sitting.verdict
            eve!.choices = verdict.choices
            self.sitting = nil
            for s in staffs where s.side < verdict.weighed.count { eve!.sketches += sketches(s, verdict.weighed[s.side], taken: verdict.choices[s.side].idea) }
        }
        if was < Eve.heard, time >= Eve.heard { hear() }
        // A marshal who has his orders passes them on, and whoever has his falls in.
        for b in eve!.bidden where was < b.at && time >= b.at {
            let s = staffs.first { $0.side == b.side }!, from = officers[s.corps[b.corps].marshal].at
            for i in s.corps[b.corps].units { eve!.told[i] = Float(send(side: b.side, rank: 1, from: from, to: units[i].at).comes) / 30 - night }
        }
        // Whoever has come to his place digs, until the day.
        for d in eve!.digs where eve!.come[d.unit] && works[d.work].stands < 1 { labour(on: d.work, by: 1 / 270) }
        for s in staffs {
            if due(0.5, s.side) { look(s); gather(s); chart(s) }
            for i in units.indices where units[i].side == s.side && eve!.told[i] <= time && !eve!.come[i] {
                let falls = eve!.left[i] == .infinity
                if falls { eve!.left[i] = time }
                if falls || due(0.7, i) { usher(s, i) }
            }
        }
        attend(70 / 30)
        // The clock begins at nothing exactly, as it does for a battle that has no night.
        guard time > -1 / 60 else { return }
        time = 0
        for i in units.indices { eve!.left[i] = min(eve!.left[i], 0) }
        for s in staffs { look(s); gather(s); chart(s) }
        rouse()
    }

    /// The councils are heard: each general takes his plan, gives every unit its place at sunrise, and sends his orders.
    private func hear() {
        if let choices = eve!.choices { adopt(choices, eve!.wits) }
        eve!.heard = true
        for s in staffs {
            deploy(s)
            dispose(s)
            for c in s.corps.indices where !s.corps[c].wary { router.distances(to: s.corps[c].objective, into: s.far[c]) }
            if !era.lit { for i in units.indices where units[i].side == s.side { eve!.dark[i] = true } }
            schemes[s.side].made = time
        }
        sketch()
        for s in staffs { order(s) }
    }

    /// The general's word goes to each marshal, who passes it on when he has it. Nobody moves before it has reached him.
    private func order(_ s: Staff) {
        let tent = seats[s.side].at
        for c in s.corps.indices where !s.corps[c].units.isEmpty {
            let k = s.corps[c], digs = k.legs.first.map { $0.kind == .hold || $0.kind == .lure } ?? false
            let word = k.wary ? Word.hide(whereabouts(s, k.objective)) : digs ? .dig(whereabouts(s, k.objective, own: true)) : k.legs.isEmpty ? .march : word(s, c, k.legs, idea: s.idea) ?? .march
            let comes = send(word.said(era, c), weight: k.phantom ? 1 : 3, side: s.side, rank: 0, from: tent, to: officers[k.marshal].at).comes
            eve!.bidden.append(Eve.Bidden(side: s.side, corps: c, at: Float(comes) / 30 - night))
        }
        for m in s.mines { send(Word.mine(whereabouts(s, m.at)).said(era), weight: 2, side: s.side, rank: 0, from: tent, to: m.at) }
        // The saboteurs have no marshal: the general tells them himself.
        for i in units.indices where units[i].side == s.side && units[i].corps >= s.corps.count { eve!.told[i] = Float(send(side: s.side, rank: 0, from: tent, to: units[i].at).comes) / 30 - night }
    }

    /// A unit on its way from its fires to its place: by the roads until it can see its way, then straight there, in column. Come there, it draws up.
    /// In the dark, columns go through each other's camps and across each other's ways: nobody keeps clear of anybody.
    private func usher(_ s: Staff, _ i: Int) {
        let u = units[i], here = u.at, away = simd_distance(here, u.station), formed: Shape = u.arm == .rangers || u.arm == .raiders ? .loose : .line
        units[i].look = u.front
        guard away > 3 else { (eve!.come[i], units[i].way, units[i].shape) = (true, [], formed); return }
        // Whoever belongs to no corps goes with the one that is to stand nearest.
        let c = u.corps < s.corps.count ? u.corps : s.corps.indices.min { simd_distance_squared(s.corps[$0].objective, u.station) < simd_distance_squared(s.corps[$1].objective, u.station) }!
        let way = open(here, u.station) ? [u.station] : router.way(from: here, down: s.far[c], reach: 130)
        units[i].way = way.isEmpty ? [u.station] : way
        units[i].shape = away > 70 ? .column : formed
    }

    /// By night a general keeps to his tent at his seat until his army has all but drawn up, and each marshal lies and marches with his corps. `most`: how
    /// far any of them rides in a tick.
    func attend(_ most: Float) {
        for o in officers.indices {
            let side = officers[o].side, s = staffs.first { $0.side == side }!, camp = field.camps[side]
            var want = seats[side].at
            if officers[o].rank == 0 { if time > -14 { want = s.at - camp.face * 170 } } else if let k = s.corps.first(where: { $0.marshal == o }) { want = k.at - (eve?.heard == true ? k.face : camp.face) * 34 }
            let to = simd_clamp(want, SIMD2(16, 16), SIMD2<Float>(field.size) - 16) - officers[o].at, far = simd_length(to)
            if far > 0.01 { officers[o].at += to / far * min(far, most) }
        }
    }
}
