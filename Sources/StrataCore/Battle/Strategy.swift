import Foundation
import simd

/// A plan in outline. Every sector of the front has a corps to itself; the others, and the horse, are the general's to spend, and how he spends them is his plan.
/// Sectors are counted from the left, as he looks towards the enemy he means to strike.
package struct Idea: Codable, Equatable {
    package enum Kind: Int, Codable, CaseIterable {
        /// All he has through one sector and on to the enemy's seat; round one end of the line, into its back; round both ends while the middle gives him time; one wing
        /// overwhelms what is before it and rolls up the line, the other hangs back; pin them everywhere, make a show, and strike late where they are not
        /// looking; let them come, and strike back; press on everywhere at once.
        case through, hook, pincers, oblique, feint, counter, storm
    }
    var kind: Kind, foe: Int
    /// The sector the blow falls on, or the end it goes round: 0 the left.
    var main: Int
    /// When it falls, in seconds from when the plan was made.
    var hour: Float = 0
    /// Where the phantoms make their show.
    var feint: Int
    /// What whatever flies for him is to do first; nil where nothing does.
    var air: Skies.Want?

    /// In words, of `ways` sectors.
    func words(_ ways: Int) -> String { said(ways) + (air.map { ", " + $0.words } ?? "") }
    private func said(_ ways: Int) -> String {
        func way(_ k: Int) -> String { ways == 1 ? "the front" : k == 0 ? "the left" : k == ways - 1 ? "the right" : 2 * k == ways - 1 ? "the centre" : 2 * k < ways - 1 ? "the centre left" : "the centre right" }
        let when = hour > 0 ? " at \(Int(hour)) s" : ""
        switch kind {
        case .through: return "break through \(way(main))\(when) and on to their seat"
        case .hook: return "hook round \(main == 0 ? "the left" : "the right") into their back"
        case .pincers: return "close on them round both ends"
        case .oblique: return "crush \(way(main)) and roll them up, the other wing refused"
        case .feint: return "a show on \(way(feint)), then strike \(way(main))\(when)"
        case .counter: return "let them come, then strike back through \(way(main))\(when)"
        case .storm: return "storm the whole front, hardest on \(way(main))"
        }
    }
}

/// A plan as a general settles on it: its outline, what each corps is to do, and what he expects of it.
struct Choice: Codable {
    var idea: Idea?
    var legs: [[Leg]]
    var value: Float
    /// What a change of orders in the midst of it is for, if it is that, and the spot of the atlas it is about.
    var why: Why?, spot: Int32 = 0
    /// Help where it goes worst; push where it goes best; go round where nobody is; go for their seat; come back to one's own; take out whoever is spent; stand together; try something else;
    /// or go for the next, the last being beaten.
    enum Why: Codable { case help, push, round, seat, home, rest, stand, turn, next }
}

/// A plan that a council tried on the table: what it was worth, how often it was tried, and of each corps where it had got to in the end and what part of its
/// strength it had left, on average. `chance`: how often that wins, going by how far it came out ahead on average and how widely all trials are strewn: of a few trials of
/// one plan that says more than counting them.
struct Weighed {
    var idea: Idea, legs: [[Leg]], worth: Float, tried: Int, chance: Float, ends: [SIMD3<Float>]
    /// The same in tenths, as a general says it. Nothing is ever certain.
    var odds: Int { min(max(Int((chance * 10).rounded()), 0), 9) }
}

/// How a house likes to win: what it is glad to find as good as anything else. Two plans may be worth the same; which one it is tells whose they are.
struct Temper {
    var likes: [Idea.Kind] = [], habits: [Float] = []
    init(_ house: House) { (likes, habits) = (Temper.of[house.name] ?? [], house.habits) }
    private static let of: [String: [Idea.Kind]] = [
        "Rosalind": [.hook, .pincers], "Vesper": [.feint, .hook], "Indigo": [.counter, .feint], "Cobalt": [.through, .oblique],
        "Cyane": [.counter, .through], "Viridian": [.feint, .counter], "Citrine": [.pincers, .oblique], "Ember": [.storm, .through],
    ]
    func fancy(_ i: Idea) -> Float { (likes.first == i.kind ? 0.06 : likes.contains(i.kind) ? 0.04 : 0) + (habits.isEmpty ? 0 : habits[i.kind.rawValue]) }
}

/// One thing a corps is told: to go to a spot of the atlas, in this manner, and not to set out for it before `wait`, in seconds of the battle.
struct Leg: Codable, Equatable { var spot: Int32, kind: Scheme.Kind, wait: Float = 0 }

/// A corps as a general thinks of it: where it is, how strong, in battalions, and whether it has its hands full. `show`: nobody is really there.
/// `spent`: it is in the thick of it and has lost heart, or half its men.
struct Counter { let side: Int, corps: Int, at: SIMD2<Float>, square: Int; var strength: Float, horse: Bool, show: Bool, busy = false, spent = false }

/// A general's council of war. It lists what could be done, and has it fought out on the staff's table, by the same officers against the same enemy, before a
/// man moves. It counts on nothing but what it is told, and comes out the same every time.
package final class Council {
    let atlas: Atlas
    init(_ atlas: Atlas) { self.atlas = atlas }
    /// Told what each side thought of, what came of it on the table and how often it was tried, for the workbench.
    nonisolated(unsafe) package static var minutes: ((_ side: Int, _ idea: String, _ worth: Float, _ tried: Int, _ chance: Float) -> Void)?

    // MARK: From an idea to orders

    /// What each corps of `side` is to do for this idea, from where it stands now.
    func orders(_ idea: Idea, _ side: Int, _ all: [Counter], now: Float) -> [[Leg]] {
        let mine = all.filter { $0.side == side && $0.strength > 0 }, seat = atlas.spots[side], to = simd_normalize(atlas.spots[idea.foe] - seat + SIMD2(1e-3, 0)), right = SIMD2(-to.y, to.x)
        let ways = atlas.approaches(of: side, to: idea.foe), hour = idea.hour > 0 ? now + idea.hour : 0, foe = idea.foe
        var legs = [[Leg]](repeating: [], count: (all.filter { $0.side == side }.map(\.corps).max() ?? -1) + 1)
        guard !ways.isEmpty else { return legs }
        func across(_ c: Counter) -> Float { simd_dot(c.at - seat, right) }
        func leg(_ spot: Int, _ kind: Scheme.Kind, _ wait: Float = 0) -> Leg { Leg(spot: Int32(spot), kind: kind, wait: wait) }
        /// What it has already passed it need not go back to.
        func give(_ c: Counter, _ list: [Leg]) {
            var list = list
            while list.count > 1, case let on = atlas.far[Int(list[1].spot)], on[c.square] < on[atlas.footing(atlas.spots[Int(list[0].spot)])] - 20 { list.removeFirst() }
            legs[c.corps] = list
        }
        func press(_ w: Approach, _ wait: Float = 0, then: [Leg] = []) -> [Leg] { [leg(w.gate, .strike, wait), leg(w.beyond, .strike, wait)] + (then.isEmpty ? [leg(foe, .strike)] : then) }
        func round(_ left: Bool, _ c: Counter, then: [Leg]) {
            guard let w = atlas.round(left, of: side, to: foe) else { give(c, press(ways[left ? 0 : ways.count - 1])); return }
            give(c, [leg(w.near, .flank), leg(w.gate, .flank), leg(w.beyond, .flank)] + then)
        }
        var foot = mine.filter { !$0.horse && !$0.show }.sorted { across($0) < across($1) }
        let horse = mine.filter { $0.horse }.sorted { across($0) < across($1) }
        // With enemies elsewhere too, someone has to look that way.
        for k in 0..<atlas.sides where k != side && k != foe && foot.count > ways.count && all.contains(where: { $0.side == k && $0.strength > 0 }) {
            guard let guarded = atlas.approaches(of: side, to: k).min(by: { atlas.far[$0.near][atlas.footing(seat)] < atlas.far[$1.near][atlas.footing(seat)] }) else { continue }
            let i = foot.indices.min { atlas.far[guarded.near][foot[$0].square] < atlas.far[guarded.near][foot[$1].square] }!
            give(foot.remove(at: i), [leg(guarded.near, .hold)])
        }
        let k = ways.count, main = min(idea.main, k - 1), left = main < k / 2 || k == 1 && idea.main == 0, turn = k == 1 ? 0 : main == 0 ? 1 : main == k - 1 ? k - 2 : (left ? main + 1 : main - 1)
        // Each sector its nearest corps, the middle ones first; whoever is over is free.
        var free = foot, line: [Int: Counter] = [:]
        for w in ways.indices.sorted(by: { abs($0 * 2 - k + 1) < abs($1 * 2 - k + 1) }) where !free.isEmpty {
            let i = free.indices.min { abs(across(free[$0]) - ways[w].across) < abs(across(free[$1]) - ways[w].across) }!
            line[w] = free.remove(at: i)
        }
        let roll = k > 1 ? [leg(ways[turn].beyond, .strike), leg(foe, .strike)] : []
        switch idea.kind {
        case .through, .storm, .feint:
            for (w, c) in line { give(c, press(ways[w], w == main && idea.kind == .feint ? hour : 0)) }
            for c in free { give(c, press(ways[main], hour)) }
            for c in horse { give(c, idea.kind == .storm ? press(ways[across(c) < ways[k / 2].across ? 0 : k - 1]) : press(ways[main], hour + 6)) }
        case .hook:
            for (w, c) in line { give(c, press(ways[w])) }
            // The free corps nearest that end goes round with the horse, the others behind the line's end.
            free.sort { left ? across($0) < across($1) : across($0) > across($1) }
            for (n, c) in free.enumerated() { if n == 0 { round(left, c, then: [leg(ways[left ? 0 : k - 1].beyond, .strike), leg(foe, .strike)]) } else { give(c, press(ways[left ? 0 : k - 1])) } }
            for c in horse { round(left, c, then: [leg(ways[k / 2].beyond, .strike), leg(foe, .strike)]) }
        case .pincers:
            for (w, c) in line { give(c, w == 0 || w == k - 1 ? press(ways[w], then: k > 2 ? [leg(ways[k / 2].beyond, .strike), leg(foe, .strike)] : []) : [leg(ways[w].near, .hold)]) }
            for (n, c) in free.enumerated() { let w = n % 2 == 0 ? 0 : k - 1; give(c, press(ways[w], then: k > 2 ? [leg(ways[k / 2].beyond, .strike), leg(foe, .strike)] : [])) }
            for (n, c) in horse.enumerated() { round(horse.count == 1 ? left : n % 2 == 0, c, then: [leg(ways[k / 2].beyond, .strike), leg(foe, .strike)]) }
        case .oblique:
            for (w, c) in line { give(c, w == main ? press(ways[w], then: roll) : abs(w - main) == 1 ? press(ways[w], now + 10) : [leg(ways[w].near, .hold)]) }
            for c in free { give(c, press(ways[main], then: roll)) }
            for c in horse { round(left, c, then: [leg(ways[main].beyond, .strike)] + (k > 1 ? [leg(ways[turn].beyond, .strike)] : [])) }
        case .counter:
            for (w, c) in line { give(c, [leg(ways[w].near, .hold)] + (w == main ? press(ways[w], hour) : [])) }
            for c in free { give(c, [leg(ways[main].near, .reserve)] + press(ways[main], hour)) }
            for c in horse { give(c, [leg(ways[main].near, .reserve)] + press(ways[main], hour + 4)) }
        }
        let show = ways[min(idea.feint, k - 1)]
        for c in mine where c.show { give(c, [leg(show.gate, .feint), leg(show.near, .feint)]) }
        return aired(legs, idea, side)
    }
    /// With what the air is to do, behind what the corps are: over the sector of the blow, at its hour.
    private func aired(_ legs: [[Leg]], _ idea: Idea, _ side: Int) -> [[Leg]] {
        let ways = atlas.approaches(of: side, to: idea.foe)
        guard let air = idea.air, !ways.isEmpty, legs.count <= Skies.row else { return legs }
        let gate = ways[min(idea.main, ways.count - 1)].gate, hour = legs.flatMap { $0 }.filter { $0.kind == .strike }.map(\.wait).max() ?? 0
        return legs + [[Leg]](repeating: [], count: Skies.row - legs.count) + [[Leg(spot: Int32(gate), kind: air.kind, wait: hour)]]
    }

    /// The corps that hold the front whatever the plan is: one for each sector. The others, and the horse, begin in the second echelon.
    func front(_ side: Int, _ all: [Counter]) -> Set<Int> {
        let foe = (0..<atlas.sides).filter { $0 != side }.min { simd_distance(atlas.spots[$0], atlas.spots[side]) < simd_distance(atlas.spots[$1], atlas.spots[side]) } ?? side
        let to = simd_normalize(atlas.spots[foe] - atlas.spots[side] + SIMD2(1e-3, 0)), right = SIMD2(-to.y, to.x), ways = atlas.approaches(of: side, to: foe)
        var foot = all.filter { $0.side == side && !$0.horse && !$0.show }, out: Set<Int> = Set(all.filter { $0.side == side && $0.show }.map(\.corps))
        for w in ways.indices.sorted(by: { abs($0 * 2 - ways.count + 1) < abs($1 * 2 - ways.count + 1) }) where !foot.isEmpty {
            let i = foot.indices.min { abs(simd_dot(foot[$0].at - atlas.spots[side], right) - ways[w].across) < abs(simd_dot(foot[$1].at - atlas.spots[side], right) - ways[w].across) }!
            out.insert(foot.remove(at: i).corps)
        }
        return out
    }

    // MARK: Ideas

    /// Everything worth a thought against each enemy, in no order.
    private func ideas(_ side: Int, _ all: [Counter], _ dice: inout Dice) -> [Idea] {
        var out: [Idea] = []
        for foe in 0..<atlas.sides where foe != side && all.contains(where: { $0.side == foe }) {
            let k = atlas.approaches(of: side, to: foe).count
            guard k > 0 else { continue }
            for main in 0..<k {
                let far = main < k / 2 ? k - 1 : 0
                out.append(Idea(kind: .through, foe: foe, main: main, feint: far))
                out.append(Idea(kind: .feint, foe: foe, main: main, hour: 12, feint: far))
                out.append(Idea(kind: .counter, foe: foe, main: main, hour: 16, feint: main))
                if k > 1, main == 0 || main == k - 1 { out.append(Idea(kind: .oblique, foe: foe, main: main, feint: far)) }
            }
            // Round the left end, or the right.
            for end in 0...1 { out.append(Idea(kind: .hook, foe: foe, main: end == 0 ? 0 : max(k - 1, 1), feint: end == 0 ? k - 1 : 0)) }
            out.append(Idea(kind: .pincers, foe: foe, main: 0, feint: k / 2))
            out.append(Idea(kind: .storm, foe: foe, main: dice.below(k), feint: 0))
        }
        for i in stride(from: out.count - 1, to: 0, by: -1) { out.swapAt(i, dice.below(i + 1)) }
        if atlas.airy { for i in out.indices { out[i].air = Skies.Want.allCases[dice.below(3)] } }
        return out
    }
    private func draw(_ w: [Float], _ dice: inout Dice) -> Int {
        var x = dice.uniform() * w.reduce(0, +)
        for i in w.indices { x -= w[i]; if x <= 0 { return i } }
        return w.count - 1
    }
    private func most(_ v: [Float], heat: Float, _ dice: inout Dice) -> Int { let top = v.max() ?? 0; return draw(v.map { exp(($0 - top) / heat) }, &dice) }

    /// The first plan of each side by its temper alone, for when there is no time to try any.
    func whims(_ all: [Counter], _ tempers: [Temper], _ dice: inout Dice) -> [Choice] {
        (0..<atlas.sides).map { s in
            let list = ideas(s, all, &dice)
            guard !list.isEmpty else { return Choice(idea: nil, legs: [], value: 0) }
            let i = most(list.map { tempers[s].fancy($0) }, heat: 0.05, &dice)
            return Choice(idea: list[i], legs: orders(list[i], s, all, now: 0), value: 0)
        }
    }

    /// Every side's opening. Each idea of each is tried against several of all the others', at first any of them and then those that have done well; so each
    /// general reckons with an enemy who thinks as well as he does. `fight`: what each side makes of a battle in which they go by these orders, and how every
    /// corps of each fares in it. With the choices, all that each side weighed.
    func openings(_ all: [Counter], _ tempers: [Temper], _ dice: inout Dice,
                  fight: @escaping (_ orders: [[[Leg]]], _ luck: UInt32) -> (SIMD4<Float>, [[SIMD3<Float>]])) -> (choices: [Choice], weighed: [[Weighed]]) {
        let sides = atlas.sides, lists = (0..<sides).map { ideas($0, all, &dice) }, plans = lists.enumerated().map { s, l in l.map { orders($0, s, all, now: 0) } }
        guard lists.allSatisfy({ !$0.isEmpty }) else { return (whims(all, tempers, &dice), []) }
        var sum = lists.map { $0.map { _ in Float(0) } }, tried = sum, stray = Array(repeating: Float(0), count: sides), ends = plans.map { $0.map { $0.map { _ in SIMD3<Float>() } } }
        /// Few trials say little: what has been tried less counts for nearer to nothing.
        func worth(_ s: Int) -> [Float] { lists[s].indices.map { sum[s][$0] / (tried[s][$0] + 0.7) + tempers[s].fancy(lists[s][$0]) } }
        for (r, each) in [3, 2, 2].enumerated() {
            var hands: [[Int]] = []
            for _ in 0..<(each * lists.map(\.count).max()!) {
                // The first time round every idea has its turn.
                hands.append((0..<sides).map { s in r == 0 ? (hands.count * (s + 1) + hands.count / lists[s].count) % lists[s].count : most(worth(s), heat: 0.09, &dice) })
            }
            let came = UnsafeMutablePointer<(SIMD4<Float>, [[SIMD3<Float>]])>.allocate(capacity: hands.count), luck = dice.bits32(), list = hands
            came.initialize(repeating: (.zero, []), count: hands.count)
            defer { came.deinitialize(count: hands.count); came.deallocate() }
            // Whoever is at work on the Mac keeps half of it.
            let heads = max(ProcessInfo.processInfo.activeProcessorCount / 2, 2)
            DispatchQueue.concurrentPerform(iterations: heads) { t in
                for h in stride(from: t, to: list.count, by: heads) { came[h] = fight((0..<sides).map { plans[$0][list[h][$0]] }, luck &+ UInt32(h)) }
            }
            for (h, hand) in hands.enumerated() { for s in 0..<sides {
                sum[s][hand[s]] += came[h].0[s]
                tried[s][hand[s]] += 1
                stray[s] += came[h].0[s] * came[h].0[s]
                for (c, end) in came[h].1[s].enumerated() where c < ends[s][hand[s]].count { ends[s][hand[s]][c] += end }
            } }
        }
        let all = tried.map { max($0.reduce(0, +), 1) }
        func chance(_ s: Int, _ i: Int) -> Float { 0.5 * (1 + erf(sum[s][i] / (tried[s][i] + 0.7) / max((stray[s] / all[s]).squareRoot(), 1e-3) / Float(2).squareRoot())) }
        if let minutes = Council.minutes { for s in 0..<sides { let v = worth(s); for i in v.indices.sorted(by: { v[$0] > v[$1] }) {
            minutes(s, lists[s][i].words(atlas.approaches(of: s, to: lists[s][i].foe).count), sum[s][i] / max(tried[s][i], 1), Int(tried[s][i]), chance(s, i))
        } } }
        let choices = (0..<sides).map { s in
            let v = worth(s), i = most(v, heat: 0.03, &dice)
            return Choice(idea: lists[s][i], legs: plans[s][i], value: v[i])
        }
        return (choices, (0..<sides).map { s in
            let v = worth(s)
            return lists[s].indices.map { i in Weighed(idea: lists[s][i], legs: plans[s][i], worth: v[i], tried: Int(tried[s][i]), chance: chance(s, i), ends: ends[s][i].map { $0 / max(tried[s][i], 1) }) }
        })
    }

    /// Whether one side should change something in the midst of it: send one corps elsewhere, or, if it is `turning`, the whole army. Each change is tried against
    /// a few things the enemy may be up to, and the likeliest again against others, since the best of many tries is mostly lucky. Nil if none is clearly better than going on.
    func again(_ side: Int, _ all: [Counter], going now: [[Leg]], idea: Idea?, at time: Float, turning: Bool, barred: [Idea] = [], _ dice: inout Dice, fight: (_ orders: [[[Leg]]], _ luck: UInt32) -> SIMD4<Float>) -> Choice? {
        var changes = errands(side, all, now, idea).map { e in var l = now; l[e.corps] = e.legs; return Choice(idea: idea, legs: l, value: 0.03, why: e.why, spot: Int32(e.spot)) }
        if turning { changes += turns(side, all, now, idea, at: time, barred: barred, &dice) }
        /// What each of these is worth more than going on. The enemy goes on as he does, or does anything he might still think of.
        func gains(_ list: [Int], _ hands: [Bool]) -> [Float] {
            var gain = [Float](repeating: 0, count: list.count)
            for on in hands {
                let luck = dice.bits32()
                var hand = (0..<atlas.sides).map { s -> [[Leg]] in
                    if s != side, on { return onward(s, all, against: side) }
                    let list = ideas(s, all, &dice)
                    return s == side || list.isEmpty ? [] : orders(list[0], s, all, now: time)
                }
                hand[side] = now
                let was = fight(hand, luck)[side]
                for (n, i) in list.enumerated() { hand[side] = changes[i].legs; gain[n] += (fight(hand, luck)[side] - was) / Float(hands.count) }
            }
            return gain
        }
        guard !changes.isEmpty else { return nil }
        let first = gains(Array(changes.indices), [true, false]), best = Array(first.indices.filter { first[$0] > 0 }.sorted { first[$0] - changes[$0].value > first[$1] - changes[$1].value }.prefix(3))
        guard !best.isEmpty else { return nil }
        let again = gains(best, [true, true, true, false, false]), i = again.indices.max { again[$0] - changes[best[$0]].value < again[$1] - changes[best[$1]].value }!
        guard again[i] > changes[best[i]].value else { return nil }
        var taken = changes[best[i]]
        taken.value = again[i]
        return taken
    }

    /// What the whole army might do instead, and as `value` what that must be worth: one or two other plans; for whoever is the weaker, to let them come, or to stand
    /// together about its seat; or to go on, but with a corps that has had enough taken out of the line.
    private func turns(_ side: Int, _ all: [Counter], _ now: [[Leg]], _ idea: Idea?, at time: Float, barred: [Idea], _ dice: inout Dice) -> [Choice] {
        let mine = all.filter { $0.side == side && !$0.show && $0.corps < now.count }, home = [Leg(spot: Int32(side), kind: .strike)]
        guard let foe = idea?.foe, foe != side, !mine.isEmpty else { return [] }
        func strength(_ s: Int) -> Float { all.reduce(0) { $0 + ($1.side == s && !($1.show && s == side) ? $1.strength : 0) } }
        let k = atlas.approaches(of: side, to: foe).count, even = strength(side) / max((0..<atlas.sides).filter { $0 != side }.map(strength).max() ?? 0, 0.1)
        var out: [Choice] = []
        if even < 0.7 {
            var stand = now
            for c in mine { stand[c.corps] = home }
            out.append(Choice(idea: idea, legs: stand, value: 0.05, why: .stand, spot: Int32(side)))
        }
        if k > 0 {
            let wait = even < 0.9 ? [Idea(kind: .counter, foe: foe, main: dice.below(k), hour: 12, feint: 0)] : []
            // What has failed already is not tried again.
            for i in wait + ideas(side, all, &dice).filter({ $0.kind != .counter }).prefix(2) where i != idea && !barred.contains(where: { $0.kind == i.kind && $0.foe == i.foe && $0.main == i.main }) {
                var legs = orders(i, side, all, now: time)
                while legs.count < now.count { legs.append([]) }
                out.append(Choice(idea: i, legs: legs, value: 0.05, why: .turn, spot: Int32(foe)))
            }
        }
        for c in mine.filter({ $0.spent }).sorted(by: { $0.strength < $1.strength }).prefix(2) where now[c.corps] != home {
            var legs = now
            legs[c.corps] = home
            out.append(Choice(idea: idea, legs: legs, value: 0.03, why: .rest, spot: Int32(c.corps)))
        }
        return out
    }

    /// A new plan in the midst of it, for whoever has beaten the enemy his last one was against.
    func anew(_ side: Int, _ all: [Counter], _ temper: Temper, at time: Float, only: Int? = nil, _ dice: inout Dice, fight: (_ orders: [[[Leg]]], _ luck: UInt32) -> SIMD4<Float>) -> Choice? {
        let list = Array(ideas(side, all, &dice).filter { only == nil || $0.foe == only }.prefix(10)), luck = dice.bits32()
        guard !list.isEmpty else { return nil }
        var hand = (0..<atlas.sides).map { $0 == side ? [] : onward($0, all, against: side) }
        let plans = list.map { orders($0, side, all, now: time) }, v = list.indices.map { i in hand[side] = plans[i]; return fight(hand, luck)[side] + temper.fancy(list[i]) }, i = v.indices.max { v[$0] < v[$1] }!
        return Choice(idea: list[i], legs: plans[i], value: v[i], why: .next, spot: Int32(list[i].foe))
    }

    /// Every corps of a side straight on from where it is seen.
    private func onward(_ s: Int, _ all: [Counter], against foe: Int) -> [[Leg]] {
        let mine = all.filter { $0.side == s }, ways = atlas.approaches(of: s, to: foe)
        var legs = [[Leg]](repeating: [], count: (mine.map(\.corps).max() ?? -1) + 1)
        for c in mine {
            let w = ways.min { simd_distance(atlas.spots[$0.beyond], c.at) < simd_distance(atlas.spots[$1.beyond], c.at) }
            legs[c.corps] = (w.map { atlas.far[foe][c.square] > atlas.far[foe][atlas.footing(atlas.spots[$0.beyond])] ? [Leg(spot: Int32($0.beyond), kind: .strike)] : [] } ?? []) + [Leg(spot: Int32(foe), kind: .strike)]
        }
        return legs
    }

    /// What a corps that has its hands free might do instead of what it was told, the likeliest few: help where it goes worst, push where it goes best, meet whoever
    /// has come round, go for their seat, or come back to its own.
    private func errands(_ side: Int, _ all: [Counter], _ now: [[Leg]], _ idea: Idea?) -> [(corps: Int, legs: [Leg], why: Choice.Why, spot: Int)] {
        let foe = idea?.foe ?? side
        let ways = atlas.approaches(of: side, to: foe), free = all.filter { $0.side == side && !$0.show && !$0.busy && $0.corps < now.count }
        guard foe != side, !ways.isEmpty, !free.isEmpty else { return [] }
        func leg(_ spot: Int, _ kind: Scheme.Kind) -> Leg { Leg(spot: Int32(spot), kind: kind) }
        func far(_ c: Counter, _ spot: Int) -> Float { atlas.far[spot][c.square] / (c.horse ? 2 : 1) }
        var out: [(corps: Int, legs: [Leg], why: Choice.Why, spot: Int)] = []
        func send(_ spot: Int, _ why: Choice.Why, _ legs: (Counter) -> [Leg], horse: Bool? = nil) {
            guard let c = free.filter({ horse == nil || $0.horse == horse! }).min(by: { far($0, spot) < far($1, spot) }) else { return }
            let l = legs(c)
            if l != now[c.corps], !out.contains(where: { $0.corps == c.corps && $0.legs == l }) { out.append((c.corps, l, why, spot)) }
        }
        // How strong each side is in each sector.
        let even = ways.map { w -> Float in
            var own: Float = 0.5, their: Float = 0.5
            for c in all where !(c.show && c.side == side) { let near = 1 / (1 + simd_distance_squared(c.at, atlas.spots[w.gate]) / 40000); if c.side == side { own += c.strength * near } else { their += c.strength * near } }
            return own / their
        }
        let worst = even.indices.min { even[$0] < even[$1] }!, best = even.indices.max { even[$0] < even[$1] }!
        func push(_ k: Int) -> (Counter) -> [Leg] { { [self] c in atlas.far[ways[k].beyond][c.square] < 150 ? [leg(foe, .strike)] : [leg(ways[k].gate, .strike), leg(ways[k].beyond, .strike), leg(foe, .strike)] } }
        send(ways[worst].gate, .help, push(worst))
        if best != worst { send(ways[best].gate, .push, push(best)); if ways.count > 1 { let next = best == 0 ? 1 : best - 1; send(ways[best].beyond, .push, { _ in [leg(ways[next].beyond, .strike), leg(foe, .strike)] }) } }
        for left in [true, false] { if let w = atlas.round(left, of: side, to: foe) { send(w.near, .round, { _ in [leg(w.near, .flank), leg(w.gate, .flank), leg(w.beyond, .flank), leg(ways[ways.count / 2].beyond, .strike), leg(foe, .strike)] }, horse: true) } }
        send(foe, .seat, { _ in [leg(foe, .strike)] }, horse: true)
        // What flies can be sent elsewhere sooner than any of them.
        if atlas.airy, now.count > Skies.row {
            for (k, want, why) in [(worst, Skies.Want.calls, Choice.Why.help), (best, .breach, .push), (best, .guns, .push)] where now[Skies.row].first.map({ $0.spot != ways[k].gate || $0.kind != want.kind }) ?? true { out.append((Skies.row, [leg(ways[k].gate, want.kind)], why, ways[k].gate)) }
        }
        // Whoever of them has come nearer to his seat than his own line is.
        let line = free.map { atlas.far[side][$0.square] }.reduce(0, +) / Float(free.count)
        if all.contains(where: { $0.side != side && $0.strength > 2 && atlas.far[side][$0.square] < 0.8 * line }) { for h in [true, false] { send(side, .home, { _ in [leg(side, .strike)] }, horse: h) } }
        return Array(out.prefix(atlas.airy ? 10 : 7))
    }
}
