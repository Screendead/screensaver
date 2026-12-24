import Foundation
import simd

/// A plan in outline. Its ways are counted from the left, as its general looks towards the enemy he means to strike.
struct Idea: Codable, Equatable {
    /// What the main blow does once it is through: goes on to the enemy's seat, or turns and rolls up his line from the side.
    enum After: Int, Codable, CaseIterable { case seat, roll }
    /// What the others do meanwhile: hold the gates, hold their own mouths of the ways, or press on as well.
    enum Rest: Int, Codable, CaseIterable { case gate, mouth, press }
    /// Where the horse goes: behind the main blow, round by the outermost way on the left or the right or both, nowhere until it is called, or past everyone to the enemy's seat.
    enum Horse: Int, Codable, CaseIterable { case main, left, right, both, keep, raid }
    /// The main way, how many corps of foot take it, and when the blow falls, in seconds from when the plan was made.
    var foe: Int, main: Int, mass: Int, hour: Float
    var after = After.seat, rest = Rest.gate, horse = Horse.main
    /// Whether a corps is kept back; the way where phantoms make a show; whether the enemy is to be drawn through the main gate and shut in.
    var reserve = false, feint: Int, lure = false

    /// In words, of `ways` ways.
    func words(_ ways: Int) -> String {
        func way(_ k: Int) -> String { ways == 1 ? "straight on" : k == 0 ? "left" : k == ways - 1 ? "right" : 2 * k == ways - 1 ? "centre" : 2 * k < ways - 1 ? "centre left" : "centre right" }
        var s = lure ? "draw them in \(way(main)) and close the bag" : hour >= 34 ? "stand, then strike \(way(main)) at \(Int(hour)) s" : hour >= 8 ? "strike \(way(main)) at \(Int(hour)) s" : "storm \(way(main))"
        s += " with \(mass)"
        if after == .roll { s += ", then roll them up" }
        if feint != main { s += "; a show \(way(feint))" }
        s += ["; horse behind it", "; horse round the left", "; horse round the right", "; horse round both sides", "; horse in hand", "; horse to their seat"][horse.rawValue]
        s += ["; pin the rest", "; hold back elsewhere", "; press everywhere"][rest.rawValue]
        return s + (reserve ? "; a corps in reserve" : "")
    }
}

/// A plan as a general settles on it: its outline, what each corps is to do, and what he expects of it.
struct Choice: Codable {
    var idea: Idea?
    var legs: [[Leg]]
    var value: Float
}

/// How a house likes to win. Two plans may be as good as each other; which one it is tells whose they are.
struct Temper {
    var bold: Float = 0, sly: Float = 0, wide: Float = 0, firm: Float = 0, massed: Float = 0
    static let of: [String: Temper] = [
        "Rosalind": Temper(bold: 0.4, wide: 1), "Vesper": Temper(sly: 1, wide: 0.3), "Indigo": Temper(sly: 0.4, firm: 0.8), "Cobalt": Temper(bold: 0.5, massed: 1),
        "Cyane": Temper(firm: 1, massed: 0.3), "Viridian": Temper(sly: 1, firm: 0.3), "Citrine": Temper(sly: 0.3, wide: 0.9), "Ember": Temper(bold: 1, massed: 0.4),
    ]
    func fancy(_ i: Idea, foot: Int) -> Float {
        var x = bold * (i.hour < 15 ? 1 : 0) + sly * ((i.feint != i.main && i.hour >= 10 ? 0.6 : 0) + (i.lure ? 0.8 : 0))
        x += wide * (i.after == .roll || [.left, .right, .both].contains(i.horse) ? 1 : 0) + firm * (i.hour >= 34 || i.rest == .mouth ? 1 : 0) + massed * (i.mass >= foot - 1 ? 1 : 0)
        return 0.05 * x
    }
}

/// Makes plans by playing them out: many of his own against many the enemy may have, until neither would gain by thinking again. Then a
/// general draws one of the good ones, so that nobody can know which. It counts on nothing but what it is told, and comes out the same every time.
final class Strategist {
    let atlas: Atlas, game: Wargame
    init(_ atlas: Atlas) { self.atlas = atlas; game = Wargame(atlas) }

    // MARK: From an idea to orders

    /// What each corps of `side` is to do for this idea, from where it stands now.
    func orders(_ idea: Idea, _ side: Int, _ all: [Counter], now: Float) -> [[Leg]] {
        let mine = all.filter { $0.side == side }, seat = atlas.spots[side], to = simd_normalize(atlas.spots[idea.foe] - seat + SIMD2(1e-3, 0)), right = SIMD2(-to.y, to.x)
        let ways = atlas.approaches(of: side, to: idea.foe), main = min(idea.main, ways.count - 1), hour = now + (knobs["hour"] == 0 ? 0 : idea.hour)
        var legs = [[Leg]](repeating: [], count: (mine.map(\.corps).max() ?? -1) + 1)
        guard !ways.isEmpty else { return legs }
        var idea = idea
        if knobs["hour"] == 0 { idea.hour = 0 }
        if knobs["reserve"] == 0 { idea.reserve = false; if idea.horse == .keep { idea.horse = .main } }
        if knobs["press"] == 1 { idea.rest = .press }
        if knobs["lure"] == 0 { idea.lure = false }
        func across(_ c: Counter) -> Float { simd_dot(c.at - seat, right) }
        func leg(_ spot: Int, _ kind: Scheme.Kind, _ wait: Float = 0) -> Leg { Leg(spot: Int32(spot), kind: kind, wait: wait) }
        /// What it has already passed it need not go back to.
        func give(_ c: Counter, _ list: [Leg]) {
            var list = list
            while list.count > 1, case let on = atlas.far[Int(list[1].spot)], on[Int(c.square)] < on[atlas.footing(atlas.spots[Int(list[0].spot)])] - 20 { list.removeFirst() }
            legs[c.corps] = list
        }
        var foot = mine.filter { !$0.horse && !$0.show && $0.strength > 0 }.sorted { across($0) < across($1) }
        let horse = mine.filter { $0.horse && $0.strength > 0 }.sorted { across($0) < across($1) }
        let centre = ways.indices.min { abs(ways[$0].across) < abs(ways[$1].across) }!
        // With enemies elsewhere too, someone has to look that way.
        for k in 0..<atlas.sides where k != side && k != idea.foe && foot.count > 1 && all.contains(where: { $0.side == k && $0.strength > 0 }) {
            guard let guarded = atlas.approaches(of: side, to: k).min(by: { atlas.far[$0.near][atlas.footing(seat)] < atlas.far[$1.near][atlas.footing(seat)] }) else { continue }
            let i = foot.indices.min { atlas.far[guarded.near][Int(foot[$0].square)] < atlas.far[guarded.near][Int(foot[$1].square)] }!
            give(foot.remove(at: i), [leg(guarded.near, .hold)])
        }
        if idea.reserve, foot.count > 1 {
            let i = foot.indices.min { atlas.far[ways[centre].near][Int(foot[$0].square)] < atlas.far[ways[centre].near][Int(foot[$1].square)] }!
            give(foot.remove(at: i), [leg(ways[centre].near, .reserve)])
        }
        // Those nearest the main way take it.
        let mass = min(max(idea.mass, 1), foot.count)
        var from = 0
        if mass > 0 {
            from = (0...(foot.count - mass)).min { a, b in
                func cost(_ i: Int) -> Float { foot[i..<(i + mass)].reduce(0) { $0 + abs(across($1) - ways[main].across) } }
                return cost(a) < cost(b)
            }!
        }
        let turn = main > 0 && (main == ways.count - 1 || main > centre) ? main - 1 : min(main + 1, ways.count - 1), foe = idea.foe
        let through: [Leg] = idea.after == .roll && turn != main ? [leg(ways[turn].beyond, .strike), leg(foe, .strike)] : [leg(foe, .strike)]
        for (n, c) in foot.enumerated() where n >= from && n < from + mass {
            if idea.lure {
                // One stands in the gate and gives way; the others wait on either side and shut it behind whoever follows.
                give(c, n == from ? [leg(ways[main].gate, .lure), leg(ways[main].near, .hold)] : [leg(ways[main].near, .hold), leg(ways[main].gate, .strike, hour), leg(ways[main].beyond, .strike, hour)] + through)
            } else { give(c, [leg(ways[main].near, .strike), leg(ways[main].gate, .strike, hour), leg(ways[main].beyond, .strike, hour)] + through) }
        }
        var taken = [Int](repeating: 0, count: ways.count)
        let each = ways.count > 1 ? abs(ways[1].across - ways[0].across) : 200
        for (n, c) in foot.enumerated() where n < from || n >= from + mass {
            let k = ways.indices.filter { $0 != main || ways.count == 1 }.min { abs(ways[$0].across - across(c)) + 3 * each * Float(taken[$0]) < abs(ways[$1].across - across(c)) + 3 * each * Float(taken[$1]) }!, w = ways[k]
            taken[k] += 1
            switch idea.rest {
            case .gate: give(c, [leg(w.near, .hold), leg(w.gate, .hold)])
            case .mouth: give(c, [leg(w.near, .hold)])
            case .press: give(c, [leg(w.near, .strike), leg(w.gate, .strike, now + idea.hour * 0.5), leg(w.beyond, .strike, hour), leg(foe, .strike)])
            }
        }
        for (n, c) in horse.enumerated() {
            /// Round the end of the line, to be behind the enemy when the blow falls.
            func round(_ left: Bool, _ end: [Leg]) {
                let w = atlas.round(left, of: side, to: foe) ?? ways[left ? 0 : ways.count - 1]
                give(c, [leg(w.near, .flank), leg(w.gate, .flank), leg(w.beyond, .flank)] + end)
            }
            let rear = [leg(ways[main].beyond, .strike, hour), leg(foe, .strike)]
            switch idea.horse {
            case .main: give(c, [leg(ways[main].near, .flank), leg(ways[main].gate, .strike, hour + 8), leg(ways[main].beyond, .strike, hour + 8), leg(foe, .strike)])
            case .left: round(true, rear)
            case .right: round(false, rear)
            case .both: round(n % 2 == 0, rear)
            case .keep: give(c, [leg(ways[centre].near, .reserve)])
            case .raid: round(main > centre, [leg(foe, .strike)])
            }
        }
        let show = ways[min(idea.feint, ways.count - 1)]
        for c in mine where c.show && c.strength > 0 { give(c, [leg(show.gate, .feint), leg(show.near, .feint)]) }
        return legs
    }

    // MARK: Ideas

    /// Everything worth a thought against one enemy, the old recipes first and then whatever comes to mind.
    private func ideas(_ side: Int, _ all: [Counter], most: Int, _ dice: inout Dice) -> [Idea] {
        let foot = all.filter { $0.side == side && !$0.horse && !$0.show && $0.strength > 0 }.count, horse = all.contains { $0.side == side && $0.horse && $0.strength > 0 }
        var sets: [[Idea]] = []
        for foe in 0..<atlas.sides where foe != side && all.contains(where: { $0.side == foe && $0.strength > 0 }) {
            let k = atlas.approaches(of: side, to: foe).count
            guard k > 0 else { continue }
            var one: [Idea] = []
            for main in 0..<k {
                let far = main < k / 2 || k == 1 ? k - 1 : 0, big = max(min(foot - k + 1, 3), min(foot, 2)), half = max(min(foot - k + 1, 2), 1)
                func idea(_ mass: Int, _ hour: Float, _ after: Idea.After, _ rest: Idea.Rest, _ horse: Idea.Horse, _ reserve: Bool, _ feint: Int, _ lure: Bool = false) {
                    one.append(Idea(foe: foe, main: main, mass: mass, hour: hour, after: after, rest: rest, horse: horse, reserve: reserve, feint: feint, lure: lure))
                }
                idea(big, 0, .seat, .press, .main, false, far)
                idea(big, 0, .roll, .press, .main, false, far)
                idea(half, 0, .seat, .press, .both, false, main)
                idea(half, 0, .roll, .press, main < k / 2 || k == 1 ? .left : .right, false, far)
                idea(half, 0, .seat, .press, main < k / 2 || k == 1 ? .right : .left, true, far)
                idea(big, 12, .seat, .gate, .main, true, far)
                idea(big, 20, .roll, .gate, .both, false, far)
                idea(half, 16, .seat, .press, .keep, false, far, true)
                idea(half, 0, .seat, .press, .raid, false, main)
            }
            sets.append(one)
        }
        guard !sets.isEmpty else { return [] }
        var out: [Idea] = []
        for i in 0..<(sets.map(\.count).max()!) { for s in sets where i < s.count { out.append(s[i]) } }
        // The recipes come in the order of the ways: a draw keeps any one way from being thought of first and last.
        for i in stride(from: out.count - 1, to: 0, by: -1) { out.swapAt(i, dice.below(i + 1)) }
        out = Array(out.prefix(most * 3 / 4))
        while out.count < most { out.append(altered(out[dice.below(out.count)], side, foot, &dice)) }
        return horse ? out : out.map { var i = $0; i.horse = .main; return i }
    }
    /// The same, but for one thing.
    private func altered(_ i: Idea, _ side: Int, _ foot: Int, _ dice: inout Dice) -> Idea {
        var j = i
        let k = atlas.approaches(of: side, to: i.foe).count
        switch dice.below(9) {
        case 0: j.main = dice.below(k)
        case 1: j.mass = 1 + dice.below(max(foot, 1))
        case 2: j.hour = [0, 0, 8, 16, 24, 34][dice.below(6)]
        case 3: j.after = j.after == .seat ? .roll : .seat
        case 4: j.rest = Idea.Rest.allCases[dice.below(3)]
        case 5, 6: j.horse = Idea.Horse.allCases[dice.below(6)]
        case 7: j.reserve.toggle()
        default: j.feint = dice.below(k); if dice.uniform() < 0.3 { j.lure.toggle() }
        }
        return j
    }

    // MARK: Weighing them

    private struct Mind { var ideas: [Idea?], plans: [Int], value: [Float], tried: [Float], weight: [Float] }
    private struct Job { var side: Int, idea: Int, pick: SIMD4<Int32> }

    private func weigh(_ m: inout Mind, _ fancy: (Int) -> Float, heat: Float) {
        let v = m.value.indices.map { m.tried[$0] > 0 ? m.value[$0] / m.tried[$0] + fancy($0) : -9 }, top = v.max() ?? 0
        let w = v.map { exp(($0 - top) / heat) }, all = w.reduce(0, +)
        for i in w.indices { m.weight[i] = 0.4 * m.weight[i] + 0.6 * w[i] / all }
    }
    private func draw(_ w: [Float], _ dice: inout Dice) -> Int {
        var x = dice.uniform() * w.reduce(0, +)
        for i in w.indices { x -= w[i]; if x <= 0 { return i } }
        return w.count - 1
    }
    /// Plays every idea of the sides in `who` against `each` hands of the others', and notes how it did.
    private func play(_ minds: inout [Mind], who: [Int], each: Int, _ all: [Counter], _ book: Wargame.Book, now: Float, seconds: Float, threads: Int, _ dice: inout Dice) {
        var jobs: [Job] = []
        for _ in 0..<each {
            // The same hand for every idea, so that luck favours none of them.
            let hand = minds.map { $0.plans.isEmpty ? 0 : draw($0.weight, &dice) }
            for s in who { for i in minds[s].plans.indices {
                var pick = SIMD4<Int32>()
                for k in minds.indices where !minds[k].plans.isEmpty { pick[k] = Int32(minds[k].plans[k == s ? i : hand[k]]) }
                jobs.append(Job(side: s, idea: i, pick: pick))
            } }
        }
        let worth = UnsafeMutablePointer<Float>.allocate(capacity: jobs.count)
        defer { worth.deallocate() }
        let list = jobs, game = game
        DispatchQueue.concurrentPerform(iterations: threads) { t in
            for j in stride(from: t, to: list.count, by: threads) { worth[j] = game.play(all, book, list[j].pick, from: now, seconds: seconds)[list[j].side] }
        }
        for (j, job) in jobs.enumerated() { minds[job.side].value[job.idea] += worth[j]; minds[job.side].tried[job.idea] += 1 }
    }
    private func mind(_ ideas: [Idea?], _ plans: [Int]) -> Mind {
        Mind(ideas: ideas, plans: plans, value: Array(repeating: 0, count: plans.count), tried: Array(repeating: 0, count: plans.count), weight: Array(repeating: 1 / Float(max(plans.count, 1)), count: plans.count))
    }

    /// Any plan that comes to mind, unweighed.
    func whims(_ all: [Counter], _ dice: inout Dice) -> [Choice] {
        (0..<atlas.sides).map { s in
            let list = ideas(s, all, most: 12, &dice)
            guard !list.isEmpty else { return Choice(idea: nil, legs: [], value: 0) }
            let i = list[dice.below(list.count)]
            return Choice(idea: i, legs: orders(i, s, all, now: 0), value: 0)
        }
    }
    /// Every side's opening, all of them thinking of all the others at once.
    func openings(_ all: [Counter], _ tempers: [Temper], breadth: Int = 36, each: Int = 8, threads: Int = 4, _ dice: inout Dice) -> [Choice] {
        let sides = atlas.sides, corps = (all.map(\.corps).max() ?? 0) + 1, book = Wargame.Book(corps: corps, most: sides * (breadth + 24) + 1)
        _ = book.add([])
        let foot = (0..<sides).map { s in all.filter { $0.side == s && !$0.horse && !$0.show }.count }
        var minds = (0..<sides).map { s in
            let list = ideas(s, all, most: breadth, &dice)
            return mind(list, list.map { book.add(orders($0, s, all, now: 0)) })
        }
        func fancy(_ s: Int) -> (Int) -> Float { { minds[s].ideas[$0].map { tempers[s].fancy($0, foot: foot[s]) } ?? 0 } }
        for round in 0..<3 {
            play(&minds, who: Array(0..<sides), each: each, all, book, now: 0, seconds: 140, threads: threads, &dice)
            for s in 0..<sides {
                let f = minds[s].ideas.indices.map(fancy(s))
                weigh(&minds[s], { f[$0] }, heat: 0.07)
            }
            guard round < 2 else { break }
            // The best of them, a little changed, may be better still.
            for s in 0..<sides where !minds[s].plans.isEmpty {
                let best = minds[s].weight.indices.sorted { minds[s].weight[$0] > minds[s].weight[$1] }.prefix(4)
                for i in best { for _ in 0..<3 {
                    let new = altered(minds[s].ideas[i]!, s, foot[s], &dice)
                    guard !minds[s].ideas.contains(new) else { continue }
                    minds[s].ideas.append(new)
                    minds[s].plans.append(book.add(orders(new, s, all, now: 0)))
                    minds[s].value.append(0)
                    minds[s].tried.append(0)
                    minds[s].weight.append(0.02)
                } }
            }
        }
        return (0..<sides).map { s in
            let m = minds[s]
            guard !m.plans.isEmpty else { return Choice(idea: nil, legs: [[Leg]](repeating: [], count: corps), value: 0) }
            let v = m.value.indices.map { m.tried[$0] > 0 ? m.value[$0] / m.tried[$0] + tempers[s].fancy(m.ideas[$0]!, foot: foot[s]) : -9 }, top = v.max()!
            let i = draw(v.map { exp(($0 - top) / 0.03) }, &dice)
            return Choice(idea: m.ideas[i], legs: orders(m.ideas[i]!, s, all, now: 0), value: v[i])
        }
    }

    /// Whether one side should think again, with its own corps where they are and the enemy's where it believes them. `now`: what each of its corps
    /// has still to do. Nil if nothing is clearly better than going on.
    func again(_ side: Int, _ all: [Counter], going now: [[Leg]], at time: Float, _ temper: Temper, breadth: Int = 26, each: Int = 7, margin: Float = 0.07, threads: Int = 1, _ dice: inout Dice) -> Choice? {
        let sides = atlas.sides, corps = max((all.map(\.corps).max() ?? 0) + 1, now.count), book = Wargame.Book(corps: corps, most: breadth + sides * 12 + 2)
        _ = book.add([])
        let foot = all.filter { $0.side == side && !$0.horse && !$0.show && $0.strength > 0 }.count
        var minds = (0..<sides).map { s in
            let list = ideas(s, all, most: s == side ? breadth : 12, &dice)
            return mind((s == side ? [nil] : []) + list.map(Optional.some), (s == side ? [book.add(now)] : []) + list.map { book.add(orders($0, s, all, now: time)) })
        }
        guard minds[side].plans.count > 1, minds.indices.contains(where: { $0 != side && !minds[$0].plans.isEmpty }) else { return nil }
        // What they would do about him if they knew him; then what he had best do about that.
        play(&minds, who: (0..<sides).filter { $0 != side && !minds[$0].plans.isEmpty }, each: 4, all, book, now: time, seconds: 90, threads: threads, &dice)
        for s in 0..<sides where s != side && !minds[s].plans.isEmpty { weigh(&minds[s], { _ in 0 }, heat: 0.1) }
        play(&minds, who: [side], each: each, all, book, now: time, seconds: 90, threads: threads, &dice)
        let m = minds[side], v = m.value.indices.map { m.value[$0] / max(m.tried[$0], 1) + (m.ideas[$0].map { temper.fancy($0, foot: foot) } ?? 0) }
        let i = v.indices.max { v[$0] < v[$1] }!
        guard i > 0, v[i] > v[0] + margin, let idea = m.ideas[i] else { return nil }
        return Choice(idea: idea, legs: orders(idea, side, all, now: time), value: v[i])
    }
}
