import Foundation
import simd

/// The night before a battle. Each army lies in camp about its seat; its general looks, weighs and orders, and by sunrise every unit stands where his plan
/// wants it. All of it happens before the battle's clock begins: in seconds below nothing.
package struct Eve: Codable {
    /// Seconds of battle from the first fire to sunrise; how long before sunrise the councils are heard and the orders go out, and the sky begins to lighten.
    package static let night: Float = 104, heard: Float = -60, greys: Float = -12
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
    /// Whether the councils have been heard, and what they need to sit again should the night be put away before.
    package internal(set) var heard = false
    var wits: [Wit], men: Int

    init(units: Int, wits: [Wit], men: Int) {
        (told, left, come, dark) = (Array(repeating: .infinity, count: units), Array(repeating: .infinity, count: units), Array(repeating: false, count: units), Array(repeating: false, count: units))
        (self.wits, self.men) = (wits, men)
    }
    /// A unit's camp, for as long as it lies in it.
    func lodging(_ i: Int, at time: Float) -> Bivouac? { time < left[i] ? bivouacs[i] : nil }
}

/// A council of war that sits on another thread while the camps are seen, to be heard at a set moment however long it took.
final class Sitting {
    private let made = DispatchGroup()
    private var found: [Choice] = []
    init(_ sit: @escaping () -> [Choice]) { DispatchQueue.global(qos: .userInitiated).async(group: made) { self.found = sit() } }
    var choices: [Choice] { made.wait(); return found }
}

extension Era {
    /// How a general's word reaches those under him, and how fast it goes, in units a second.
    var word: (manner: Dispatch.Manner, pace: Float) {
        switch self {
        case .bronze: return (.runner, 36)
        case .antiquity, .medieval, .powder: return (.rider, 75)
        case .greatWar: return (.wire, 3000)
        case .worldWar, .jets, .drones: return (.radio, 3000)
        }
    }
}

extension Command {
    /// How high the sun stands: 1 at noon, 0 on the horizon. It comes up as the battle's clock begins, and climbs all morning.
    package var sun: Float {
        guard time >= Eve.greys else { return -0.4 }
        guard time >= 0 else { let x = 1 - time / Eve.greys; return -0.4 + 0.44 * x * x * (3 - 2 * x) }
        return 0.04 + 0.9 * (1 - exp(-time / 90))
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

    /// Lays every army in camp about its seat, and seats the councils.
    func encamp(_ wits: [Wit], men: Int) {
        var e = Eve(units: units.count, wits: wits, men: men), taken = [Bool](repeating: false, count: (field.size.x / 8) * (field.size.y / 8))
        e.bivouacs = Array(repeating: Eve.Bivouac(at: .zero, face: SIMD2(1, 0), row: 1, pitch: Eve.pitch, fires: 1), count: units.count)
        for s in staffs { bivouac(s, &e, &taken) }
        e.opens = field.ways.stand.indices.map { q in
            let p = (SIMD2(Float(q % field.ways.squares.x), Float(q / field.ways.squares.x)) + 0.5) * Float(Field.square)
            return e.bivouacs.contains { simd_distance_squared($0.at, p) < 130 * 130 } || seats.contains { simd_distance_squared($0.at, p) < 130 * 130 } ? -1000 : .infinity
        }
        eve = e
        convene()
    }
    /// Seats the councils on a thread of their own. They come to the same whenever they are begun, and however long they take.
    func convene() {
        guard let e = eve, let counsel = counsel(e.wits, men: e.men) else { return }
        var dice = Dice(seed, 13)
        sitting = Sitting { counsel(&dice) }
    }

    /// What a unit's camp takes: fires, or horses or guns, in a row, how far apart, its fires in all, and the ground, across and back.
    private func lodging(_ u: Unit) -> (row: Int, pitch: Float, fires: Int, ground: SIMD2<Float>) {
        switch u.arm {
        case .horse:
            let lines = (u.men + Eve.line - 1) / Eve.line
            return (Eve.line, Eve.tether, lines, SIMD2(Float(Eve.line) * Eve.tether + 12, Float(lines) * Eve.picket + 4))
        case .guns: return (u.men, Eve.park, 1, SIMD2(Float(u.men) * Eve.park + 4, 14))
        default:
            let fires = (u.men + Eve.hearth - 1) / Eve.hearth, row = Int((Float(fires) * 1.5).squareRoot().rounded(.up))
            return (row, Eve.pitch, fires, SIMD2(Float(row), Float((fires + row - 1) / row)) * Eve.pitch)
        }
    }
    /// A side's camp: each corps by itself between the ground the army is to draw up on and its seat, every unit on firm ground of its own, as near
    /// the middle of its corps as there is room. `taken`: squares of 8 units that some camp has already.
    private func bivouac(_ s: Staff, _ e: inout Eve, _ taken: inout [Bool]) {
        let camp = field.camps[s.side], face = camp.face, right = camp.along, seat = seats[s.side].at, whole = SIMD2<Float>(field.size), wide = field.size.x / 8
        let rear = camp.at - face * camp.depth / 2, mine = units.indices.filter { units[$0].side == s.side }
        func square(_ p: SIMD2<Float>) -> Int { min(Int(p.y / 8), field.size.y / 8 - 1) * wide + min(Int(p.x / 8), wide - 1) }
        // Ground an army may lie on: firm, behind where it is to draw up, clear of its seat, and nearer to that than to anybody else's.
        let free = taken.indices.map { q -> Bool in
            let p = (SIMD2(Float(q % wide), Float(q / wide)) + 0.5) * 8
            guard all(p .> 12), all(p .< whole - 12), simd_dot(p - camp.at, face) < 0.05 * camp.depth, simd_distance(p, seat) > 36 else { return false }
            guard [SIMD2<Float>(0, 0), SIMD2(3, 3), SIMD2(-3, 3), SIMD2(3, -3), SIMD2(-3, -3)].allSatisfy({ field.going[field.index(p + $0)] > 0.3 }) else { return false }
            return (0..<sides).allSatisfy { $0 == s.side || field.camps[$0].off(p) > 30 && simd_distance(p, seats[$0].at) > simd_distance(p, seat) }
        }
        let foot = s.corps.indices.filter { !s.corps[$0].horse && !s.corps[$0].phantom }, wings = s.corps.indices.filter { s.corps[$0].horse }
        for c in Set(mine.map { units[$0].corps }).sorted() {
            // Foot from the left to the right, horse beyond it at either end; the phantoms and the saboteurs lie nearest the seat.
            let k = c < s.corps.count ? s.corps[c] : nil
            let across: Float = k.map { $0.phantom ? 0 : $0.horse ? (wings.count < 2 ? 0 : wings.first == c ? -0.56 : 0.56) : (Float(foot.firstIndex(of: c)!) + 0.5) / Float(foot.count) - 0.5 } ?? 0
            let back: Float = k.map { $0.phantom ? 0.8 : $0.horse ? 0.55 : 0.45 } ?? 0.92
            let middle = rear + (seat - rear) * back + right * across * camp.width * 0.85
            let near = free.indices.filter { free[$0] }.sorted { a, b in
                let d = (simd_distance_squared((SIMD2(Float(a % wide), Float(a / wide)) + 0.5) * 8, middle), simd_distance_squared((SIMD2(Float(b % wide), Float(b / wide)) + 0.5) * 8, middle))
                return d.0 < d.1 || d.0 == d.1 && a < b
            }
            for i in mine where units[i].corps == c {
                let need = lodging(units[i])
                func covers(_ p: SIMD2<Float>, by margin: Float, _ each: (Int) -> Bool) -> Bool {
                    for v in stride(from: -need.ground.y / 2 - margin, through: need.ground.y / 2 + margin, by: 5) { for u in stride(from: -need.ground.x / 2 - margin, through: need.ground.x / 2 + margin, by: 5) {
                        let at = p + right * u + face * v
                        guard all(at .> 0), all(at .< whole), each(square(at)) else { return false }
                    } }
                    return true
                }
                // Where there is no room for all of it, it lies wherever its middle may.
                let q = near.first { q in !taken[q] && covers((SIMD2(Float(q % wide), Float(q / wide)) + 0.5) * 8, by: -2) { free[$0] && !taken[$0] } } ?? near.first { !taken[$0] }
                let at = q.map { (SIMD2(Float($0 % wide), Float($0 / wide)) + 0.5) * 8 } ?? firm(middle)
                _ = covers(at, by: 3) { taken[$0] = true; return true }
                // No two camps look quite the same way.
                let turn = (Float(i &* 37 % 16) / 15 - 0.5) * 0.3, looks = SIMD2(face.x * cos(turn) - face.y * sin(turn), face.x * sin(turn) + face.y * cos(turn)), front = at + looks * need.ground.y / 2
                e.bivouacs[i] = Eve.Bivouac(at: front, face: looks, row: need.row, pitch: need.pitch, fires: need.fires)
                (units[i].at, units[i].face, units[i].look, units[i].station, units[i].front, units[i].post, units[i].facing) = (front, looks, looks, front, looks, front, looks)
                units[i].report = Report(men: units[i].report.men, at: at)
            }
        }
    }

    /// A tick of the night.
    func vigil(_ was: Float) {
        func due(_ every: Float, _ phase: Int) -> Bool { let p = Float(phase) * 0.618; return ((time / every + p).rounded(.down)) != ((was / every + p).rounded(.down)) }
        if was < Eve.heard, time >= Eve.heard { hear() }
        for d in dispatches where d.sent == ticks { signals.append(Signal(from: d.from, to: d.to, side: d.side, rank: d.rank)) }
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
        if let sitting { adopt(sitting.choices, eve!.wits) }
        sitting = nil
        eve!.heard = true
        for s in staffs {
            deploy(s)
            for c in s.corps.indices { router.distances(to: s.corps[c].objective, into: s.far[c]) }
            schemes[s.side].made = time
        }
        sketch()
        for s in staffs { order(s) }
    }

    /// The general's word goes to each marshal, and theirs to each captain. Nobody moves before it has reached him.
    private func order(_ s: Staff) {
        let word = era.word, tent = seats[s.side].at
        func takes(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Int { Int(simd_distance(a, b) / word.pace * 30) + 2 }
        func tell(_ i: Int, from: SIMD2<Float>, rank: Int, sent: Int) {
            let comes = sent + takes(from, units[i].at)
            send(Dispatch(from: from, to: units[i].at, side: s.side, rank: rank, sent: sent, comes: comes, manner: word.manner))
            eve!.told[i] = Float(comes) / 30 - night
        }
        // Whoever has longest to march is told first.
        func hours(_ i: Int) -> Float { simd_distance(units[i].at, units[i].station) / units[i].drill.pace }
        var n = 0
        for c in s.corps.indices.filter({ !s.corps[$0].units.isEmpty }).sorted(by: { a, b in (s.corps[a].units.map(hours).max()!, b) > (s.corps[b].units.map(hours).max()!, a) }) {
            let k = s.corps[c], marshal = officers[k.marshal].at, sent = ticks + 10 * n, comes = sent + takes(tent, marshal)
            send(Dispatch(from: tent, to: marshal, side: s.side, rank: 0, sent: sent, comes: comes, manner: word.manner, words: bidding(k)))
            for (m, i) in k.units.sorted(by: { hours($0) > hours($1) }).enumerated() { tell(i, from: marshal, rank: 1, sent: comes + 3 + 2 * m) }
            n += 1
        }
        // The saboteurs have no marshal: the general tells them himself.
        for i in units.indices where units[i].side == s.side && eve!.told[i] == .infinity { tell(i, from: tent, rank: 0, sent: ticks + 10 * n) }
    }
    /// What a marshal is told, in few words.
    private func bidding(_ k: Corps) -> String {
        guard let leg = k.legs.first else { return "Draw up, and hold" }
        switch leg.kind {
        case .strike: return k.legs.contains { $0.wait > 0 } ? "Form for the attack, and wait for the hour" : "Form for the attack at sunrise"
        case .hold: return "Hold your ground, and dig in"
        case .feint: return "Make a show of strength"
        case .flank: return "Go round by night, unseen"
        case .reserve: return "Stand in reserve"
        case .lure: return "Draw them on"
        }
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
