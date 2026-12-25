import Foundation
import simd

/// The night before a battle. Each army lies in camp about its seat; its general looks, weighs and orders, and by sunrise every unit stands where his plan
/// wants it. All of it happens before the battle's clock begins: in seconds below nothing.
package struct Eve: Codable {
    /// When the parts of a night begin, in seconds of battle since its first fire: two of them to one of the onlooker's (Battle.haste). First it is seen who is who, then scouts
    /// ride out, and then the generals have their turns, one after another: each hears what his scouts have found, weighs a few plans, one at a time, and takes the last;
    /// and his army falls in while the next still weighs. Where there are more of them each weighs less, so that a night is never longer than a minute and a quarter.
    package struct Hours: Codable {
        package let sides: Int, opens: Float
        /// How long he hears before he weighs; a plan that comes to nothing, and how much longer if it would have been the best; the one he takes; and what is left when the last has spoken, for his army to draw up in.
        package let hears: Float, poor: Float, but: Float, best: Float, plans: Int, march: Float
        package init(_ sides: Int) {
            (self.sides, opens) = (sides, 16)
            (hears, poor, but, best, plans, march) = sides < 3 ? (6, 9.4, 3.6, 12, 3, 58) : sides == 3 ? (5, 9, 3, 11, 2, 50) : (4, 7.6, 2.4, 9.2, 2, 42)
        }
        package var turn: Float { hears + poor * Float(plans - 1) + but + best }
        package var night: Float { opens + turn * Float(sides) + march }
        /// On the battle's clock, which is below nothing until sunrise: when a general's turn begins, and when he gives his orders, while his last words still stand.
        package func begins(_ side: Int) -> Float { opens + turn * Float(side) - night }
        package func orders(_ side: Int) -> Float { begins(side) + turn - 3 }
    }
    package let hours: Hours
    /// How long before sunrise the sky begins to lighten.
    package static let greys: Float = -12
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
    /// How many of the generals have given their orders, in the order of their sides; and what the councils need to sit again should the night be put away before they have finished.
    package internal(set) var spoken = 0
    package func ordered(_ side: Int) -> Bool { side < spoken }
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
    /// A plan that a general weighs, as it lies on the map for a while: whoever was to carry it out, on his road; how far along it he got on the table, 0 to 1, and whether he
    /// was beaten there; when it is laid on the map, when its men go up it, and when it is struck out, which the one he takes never is. In seconds of battle.
    package struct Sketch: Codable {
        package var side: Int, body: Scheme.Body, corps: [Int], got: Float, broke: Bool, laid: Float, goes: Float, struck: Float
        package var taken: Bool { struck == .infinity }
    }
    package internal(set) var scouts: [Scout] = [], finds: [Find] = [], sketches: [Sketch] = []
    /// A work that a unit raises once it has come to its place.
    struct Dig: Codable { var work: Int, unit: Int }
    var digs: [Dig] = []
    /// A marshal who has his orders, and when: then he passes them on to his captains.
    struct Bidden: Codable { var side: Int, corps: Int, at: Float }
    var bidden: [Bidden] = []

    init(units: Int, sides: Int, wits: [Wit], men: Int) {
        hours = Hours(sides)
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
            if let b = eve?.bivouacs[i] { (p.at, p.face, p.files, p.gap, p.kind, p.men, p.first) = (b.at, b.face, Float(b.row), b.pitch, u.kind, UInt32(u.men), UInt32(u.first)) }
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

    /// Lays every army in camp about its seat, and seats the councils.
    func encamp(_ wits: [Wit], men: Int) {
        var e = Eve(units: units.count, sides: sides, wits: wits, men: men), taken = [Bool](repeating: false, count: (field.size.x / 8) * (field.size.y / 8))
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
        // Whatever is longer than a man stands side by side, with a fire at the end of the row.
        if u.drill.long > 0 { return (u.men, 2 * u.drill.wide + 5, 1, SIMD2(Float(u.men) * (2 * u.drill.wide + 5) + 12, 2 * u.drill.long + 8)) }
        switch u.arm {
        case .horse:
            let row = Int(Float(Eve.line) * wide), lines = (u.men + row - 1) / row
            return (row, Eve.tether, lines, SIMD2(Float(row) * Eve.tether + 12, Float(lines) * Eve.picket + 4))
        case .guns where u.parks: return (u.men, Eve.park, 1, SIMD2(Float(u.men) * Eve.park + 4, 14))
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
                var scout = Eve.Scout(side: s.side, way: Eve.eased([tent] + way), sets: 6 - night + 0.7 * Float(k) + 0.5 * Float(s.side))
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

    /// A tick of the night.
    func vigil(_ was: Float) {
        func due(_ every: Float, _ phase: Int) -> Bool { let p = Float(phase) * 0.618; return ((time / every + p).rounded(.down)) != ((was / every + p).rounded(.down)) }
        if was < 0.5 - night, time >= 0.5 - night { introduce() }
        for scout in eve!.scouts where was < scout.there + 1 && time >= scout.there + 1 {
            send(Dispatch(from: scout.way[scout.way.count - 1], to: seats[scout.side].at, side: scout.side, rank: 0, up: true, sent: ticks, comes: ticks + Int((scout.there - scout.sets) * 30), manner: Command.manner(era, small: false), way: scout.way.reversed()))
        }
        for f in eve!.finds where was < f.since && time >= f.since {
            let s = staffs.first { $0.side == f.side }!, foe = staffs.first { $0.side == f.foe }!
            for j in foe.corps[f.corps].units { s.sightings[j] = Sighting(at: units[j].report.at, face: units[j].face, strength: units[j].phantom ? Float(units[j].men) / 500 : units[j].strength, time: time) }
        }
        // What came of the councils is told from a set moment on, or as soon after it as they have done: nobody waits for that but whoever is to hear it.
        let hours = eve!.hours
        if time >= hours.begins(0), let sitting, sitting.ready || patient || time > hours.orders(0) - 0.05 {
            let verdict = sitting.verdict
            eve!.choices = verdict.choices
            self.sitting = nil
            for s in staffs where s.side < verdict.weighed.count { turn(s, verdict.weighed[s.side], taken: verdict.choices[s.side].idea) }
        }
        for s in staffs where was < hours.orders(s.side) && time >= hours.orders(s.side) { hear(s) }
        // A marshal who has his orders passes them on, and whoever has his falls in.
        for b in eve!.bidden where was < b.at && time >= b.at {
            let s = staffs.first { $0.side == b.side }!, from = officers[s.corps[b.corps].marshal].at
            for i in s.corps[b.corps].units { eve!.told[i] = Float(send(side: b.side, rank: 1, from: from, to: units[i].at).comes) / 30 - night }
        }
        // Whoever has come to his place digs, until the day.
        for d in eve!.digs where eve!.come[d.unit] && works[d.work].stands < 1 { labour(on: d.work, by: 1 / 270) }
        for s in staffs {
            if due(0.5, s.side) { look(s); gather(s); chart(s) }
            // Nobody leaves his fires before the last of the councils has risen: the armies march up in the dark.
            for i in units.indices where eve!.spoken == sides && units[i].side == s.side && eve!.told[i] <= time && !eve!.come[i] {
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

    /// A general takes his plan, gives every unit its place at sunrise, and sends his orders.
    private func hear(_ s: Staff) {
        if let choices = eve!.choices { adopt([choices[s.side]], eve!.wits, [s]) }
        eve!.spoken = s.side + 1
        deploy(s)
        dispose(s)
        for c in s.corps.indices where !s.corps[c].wary { router.distances(to: s.corps[c].objective, into: s.far[c]) }
        if !era.lit { for i in units.indices where units[i].side == s.side { eve!.dark[i] = true } }
        schemes[s.side].made = time
        sketch()
        order(s)
    }

    /// The general's word goes to each marshal, who passes it on when he has it. Nobody moves before it has reached him.
    private func order(_ s: Staff) {
        let tent = seats[s.side].at
        for c in s.corps.indices where !s.corps[c].units.isEmpty {
            let comes = send(side: s.side, rank: 0, from: tent, to: officers[s.corps[c].marshal].at).comes
            eve!.bidden.append(Eve.Bidden(side: s.side, corps: c, at: Float(comes) / 30 - night))
        }
        for m in s.mines { send(side: s.side, rank: 0, from: tent, to: m.at) }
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
            if officers[o].rank == 0 { if time > -14 { want = s.at - camp.face * 170 } } else if let k = s.corps.first(where: { $0.marshal == o }) { want = k.at - (eve?.ordered(side) == true ? k.face : camp.face) * 34 }
            let to = simd_clamp(want, SIMD2(16, 16), SIMD2<Float>(field.size) - 16) - officers[o].at, far = simd_length(to)
            if far > 0.01 { officers[o].at += to / far * min(far, most) }
        }
    }
}
