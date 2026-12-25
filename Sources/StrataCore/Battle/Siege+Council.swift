import Foundation
import simd

/// The two councils of a siege. Each lists what could be done, and every plan of the one is fought out against every plan of the other on the staff's table, from the
/// first spadeful to the night of the storm, before a man moves: so each reckons with an enemy who thinks as well as he does.
extension Command {
    private var hold: Stronghold { field.stronghold! }
    /// The stretches he can come at that have no gate, the nearest to him first; and the one with the gate that looks at him.
    private var open: [Int] { hold.stretches.indices.filter { simd_dot(hold.stretches[$0].out, hold.out) > 0.3 && hold.stretches[$0].gate == nil }.sorted { simd_dot(hold.stretches[$0].out, hold.out) > simd_dot(hold.stretches[$1].out, hold.out) } }
    private var gated: Int? { hold.stretches.indices.filter { hold.stretches[$0].gate != nil }.max { simd_dot(hold.stretches[$0].out, hold.out) < simd_dot(hold.stretches[$1].out, hold.out) } }

    /// All he might try: a breach at each of the likeliest stretches, with a show elsewhere or without; a mine; ladders everywhere at once; the gate.
    func storms() -> [Siege.Storm] {
        let sites = Array(open.prefix(2)), engines = besieging?.engines.contains { $0.weight > 1.5 } ?? false
        guard let first = sites.first else { return [Siege.Storm(site: gated ?? 0, way: .ram)] }
        var all: [Siege.Storm] = []
        for k in sites {
            let other = hold.moat ? nil : sites.first { $0 != k }, far = hold.moat ? nil : open.last { $0 != k }
            if engines { all.append(Siege.Storm(site: k, way: .breach, show: nil, again: other)); if let far, k == first { all.append(Siege.Storm(site: k, way: .breach, show: far, again: other)) } }
            all.append(Siege.Storm(site: k, way: .mine, show: nil, again: other))
        }
        all.append(Siege.Storm(site: first, way: .escalade, show: nil, again: hold.moat ? nil : sites.first { $0 != first }))
        if let gated, era != .powder { all.append(Siege.Storm(site: gated, way: .ram, show: nil, again: hold.moat ? nil : first)) }
        return all
    }
    /// All they might: the reserve behind this stretch or that, a sally by night or none, and the outer wall held long or given up early.
    func stands() -> [Siege.Stand] {
        let behind = Array(Set([open.first ?? 0, gated ?? 0])).sorted()
        let engines = besieging?.engines.contains { $0.weight > 1.5 } ?? false
        return behind.flatMap { k in [Siege.Stand(behind: k, sally: 0, yield: 0.15), Siege.Stand(behind: k, sally: engines ? 1 : 0, yield: 0.35)] }
    }

    /// The siege from now to its end by these two plans, on the table: what each side has made of it, 1 for the place and a little for every man saved.
    private func tried(_ k: Kept, _ storm: Siege.Storm, _ stand: Siege.Stand, _ luck: UInt32, _ minds: [Minds], _ lie: Lie, _ field: Field) -> SIMD2<Float> {
        let c = Command(field: field, imagined: k, of: 0, orders: [], luck: luck, minds: minds, lie: lie, atlas: nil)
        (c.besieging!.storm, c.besieging!.stand) = (storm, stand)
        c.entrench()
        c.emplace()
        let r = Reckoning(c)
        while c.victor == nil, c.time < Siege.dawn + Siege.last + Siege.through { r.tick() }
        return c.fared
    }
    /// What each side has made of it, 1 for the place and a little for every man saved.
    private var fared: SIMD2<Float> {
        let c = self
        return SIMD2((c.victor == 0 ? 1 : 0) + 0.25 * c.standing(0), (c.victor == 0 ? 0 : 1) + 0.25 * c.standing(1))
    }

    /// Both councils sit. `wits`: who thinks; the others take the first thing that comes to mind.
    func resolve(_ wits: [Wit]) {
        guard besieging != nil else { return }
        let his = storms(), theirs = stands()
        var choice = SIMD2(dice.below(his.count), dice.below(theirs.count))
        if wits.contains(where: { $0 == .full || $0 == .quick }) {
            let k = snapshot(thoughts: false), (field, minds, lie) = (field, staffs.map(\.minds), lie), luck = dice.bits32(), n = his.count * theirs.count
            let came = UnsafeMutablePointer<SIMD2<Float>>.allocate(capacity: n)
            defer { came.deallocate() }
            // Whoever is at work on the Mac keeps half of it.
            let heads = min(max(ProcessInfo.processInfo.activeProcessorCount / 2, 2), 4)
            DispatchQueue.concurrentPerform(iterations: heads) { t in
                for h in stride(from: t, to: n, by: heads) { came[h] = tried(k, his[h / theirs.count], theirs[h % theirs.count], luck &+ UInt32(h), minds, lie, field) }
            }
            // What a plan is worth against an enemy who plays his better plans oftener.
            func worth(_ side: Int, against: [Float]?) -> [Float] {
                (0..<(side == 0 ? his.count : theirs.count)).map { i in
                    var sum: Float = 0, all: Float = 0
                    for j in 0..<(side == 0 ? theirs.count : his.count) {
                        let w = against.map { exp(($0[j] - $0.max()!) / 0.15) } ?? 1
                        sum += w * (side == 0 ? came[i * theirs.count + j].x : came[j * theirs.count + i].y)
                        all += w
                    }
                    return sum / all
                }
            }
            let plain = (worth(0, against: nil), worth(1, against: nil)), v = (worth(0, against: plain.1), worth(1, against: plain.0))
            if let minutes = Council.minutes {
                // How many of the enemy's plans each beats.
                let wins = (his.indices.map { i in Float(theirs.indices.filter { came[i * theirs.count + $0].x >= 1 }.count) / Float(theirs.count) }, theirs.indices.map { j in Float(his.indices.filter { came[$0 * theirs.count + j].y >= 1 }.count) / Float(his.count) })
                for i in v.0.indices.sorted(by: { v.0[$0] > v.0[$1] }) { minutes(0, words(his[i]), v.0[i], theirs.count, wins.0[i]) }
                for i in v.1.indices.sorted(by: { v.1[$0] > v.1[$1] }) { minutes(1, words(theirs[i]), v.1[i], his.count, wins.1[i]) }
            }
            // Of plans as good as each other, now this one and now that.
            func pick(_ v: [Float]) -> Int {
                let top = v.max()!, w = v.map { exp(($0 - top) / 0.04) }
                var x = dice.uniform() * w.reduce(0, +)
                for i in w.indices { x -= w[i]; if x <= 0 { return i } }
                return w.count - 1
            }
            if wits[0] == .full || wits[0] == .quick { choice.x = pick(v.0) }
            if wits.count > 1, wits[1] == .full || wits[1] == .quick { choice.y = pick(v.1) }
        }
        (besieging!.storm, besieging!.stand) = (his[choice.x], theirs[choice.y])
        entrench()
        emplace()
        settle()
        // What is marked out is laid on the ground before anybody looks.
        relay()
        relaid = []
        for s in schemes.indices { schemes[s].made = time }
        bid(0)
        bid(1)
        outline()
    }

    /// What he could do now that he has been thrown back: the same way again with a fresh division, as long as it is open, or ladders where the plan has them.
    private func retries() -> [Siege.Storm] {
        guard let s = besieging, s.storms.count < 3, time < Siege.dawn + 0.7 * Siege.last, let last = s.storms.last else { return [] }
        let bearers = units.indices.contains { units[$0].side == 0 && s.tasks[$0].role == .ladder && units[$0].report.men > 25 }, rams = units.indices.contains { s.tasks[$0].role == .ram && s.tasks[$0].step < 9 && units[$0].report.men > 30 }
        var all: [Siege.Storm] = []
        let site = hold.stretches[last.storm.site], gap = site.works.contains { works[$0].fallen || works[$0].kind == .gate && works[$0].open }
        // A gate with a burnt ram lying in it is no way in while there are ladders.
        let plugged = bearers && last.storm.way == .ram && s.wrecks.contains { $0.craft == .ram }
        if !plugged, gap || last.storm.way == .ram && rams { all.append(Siege.Storm(site: last.storm.site, way: last.storm.way == .escalade ? .breach : last.storm.way)) }
        let elsewhere = hold.moat ? nil : last.storm.again ?? s.storms[0].storm.again ?? open.first { $0 != last.storm.site }
        if bearers { for k in [elsewhere, gap && !plugged || last.end == .shut && elsewhere != nil ? nil : last.storm.site].compactMap({ $0 }) where !all.contains(where: { $0.site == k && $0.way == .escalade }) { all.append(Siege.Storm(site: k, way: .escalade)) } }
        return all
    }
    /// Why he does it, from what can be seen: they are few, they are all where he was, or the way is open; or nobody is fresh, no way is open, or it costs too many.
    private func why(_ storm: Siege.Storm?) -> Siege.Why {
        let s = besieging!, site = s.storms.last!.storm.site
        guard let storm else { return s.storms.count > 2 ? .noMen : time > Siege.dawn + 0.7 * Siege.last ? .late : retries().isEmpty ? .noWay : .odds }
        var left: Float = 0, all: Float = 0, here: Float = 0, held: Float = 0
        for (i, u) in units.enumerated() where u.side == 1 { left += u.report.men; all += Float(u.men); if s.tasks[i].role == .reserve { held += u.report.men; if simd_distance(u.report.at, hold.stretches[site].mid) < 110 { here += u.report.men } } }
        return left < 0.62 * all ? .few : storm.site != site && here > 0.6 * held ? .drawn : .open
    }
    /// He thinks it over: each of these fought out on the table four times from how things stand. None of them if not one of the best comes off; but
    /// nobody leaves after one storm while he has fresh men, nor if he can see that they are few by now, or it was only that no way was open and has cost him little.
    func reconsider() -> () -> Siege.Verdict {
        let all = retries(), k = snapshot(thoughts: false), (field, minds, lie) = (field, staffs.map(\.minds), lie), luck = seed &* 2_654_435_761 &+ UInt32(time * 10), reasons = all.map(why), none = why(nil), spent = besieging!.storms.last!.end == .broken && besieging!.storms.count > 1
        guard !all.isEmpty else { return { Siege.Verdict(storm: nil, why: none) } }
        return {
            let n = all.count * 4, came = UnsafeMutablePointer<SIMD2<Float>>.allocate(capacity: n)
            defer { came.deallocate() }
            DispatchQueue.concurrentPerform(iterations: 4) { t in for h in stride(from: t, to: n, by: 4) {
                let c = Command(field: field, imagined: k, of: 0, orders: [], luck: luck &+ UInt32(h), minds: minds, lie: lie, atlas: nil), r = Reckoning(c)
                c.again(all[h / 4])
                while c.victor == nil, c.time < Siege.dawn + Siege.last + Siege.through { r.tick() }
                came[h] = c.fared
            } }
            let worth = all.indices.map { a in (0..<4).reduce(Float(0)) { $0 + came[4 * a + $1].x } / 4 }, best = worth.indices.max { worth[$0] < worth[$1] }!
            let wins = (0..<4).filter { came[4 * best + $0].x >= 1 }.count
            return wins == 0 && reasons[best] != .few && spent ? Siege.Verdict(storm: nil, why: .odds) : Siege.Verdict(storm: all[best], why: reasons[best])
        }
    }
    /// And at the table, where there is no time for that: as the plan says, or the same way again.
    func offhand() -> Siege.Verdict {
        let all = retries(), next = all.first { $0.way == .escalade && $0.site != besieging!.storms.last!.storm.site } ?? all.first
        return Siege.Verdict(storm: next, why: why(next))
    }

    /// What a stretch is called: the south wall, or by its gate if it has one.
    func compass(_ k: Int) -> String {
        let o = hold.stretches[k].out, a = atan2(-o.y, o.x) / (.pi / 4)
        return ["east", "north-east", "north", "north-west", "west", "south-west", "south", "south-east"][(Int(a.rounded()) + 8) % 8] + (hold.stretches[k].gate == nil ? " wall" : " gate")
    }
    func words(_ p: Siege.Storm) -> String {
        let wall = "the \(compass(p.site))"
        var s: String
        switch p.way {
        case .breach: s = "batter \(wall) down and storm the breach"
        case .mine: s = "spring a mine under \(wall) and storm what falls"
        case .escalade: s = "ladders to \(wall), at dawn"
        case .ram: s = "a ram at \(wall)"
        }
        if let show = p.show { s += ", with a show on the \(compass(show))" }
        if let again = p.again { s += "; thrown back, ladders on the \(compass(again))" }
        return s
    }
    func words(_ p: Siege.Stand) -> String {
        "the reserve behind the \(compass(p.behind)), " + ["no sally", "a sally by night"][p.sally] + (p.yield > 0.25 ? ", the outer wall given up early" : ", the outer wall held to the last")
    }
}
