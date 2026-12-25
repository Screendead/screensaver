import simd

extension Era {
    /// The battle of the age of powder is as it was watched and passed, to the bit. What armies and their generals do beyond it, they do in the other ages.
    package var passed: Bool { self == .powder }
}

/// How a side's day goes, beside who is still alive: when each of its corps gave way; when it stopped attacking; when its retreat was sounded, and which corps covers
/// that; when it went after an enemy who is leaving; and what it has tried and will not try again.
struct Fortune: Codable {
    /// What a corps was told, whenever that was.
    struct Told: Codable, Equatable {
        var corps: Int, legs: [Leg]
        init(_ corps: Int, _ legs: [Leg]) { (self.corps, self.legs) = (corps, legs.map { Leg(spot: $0.spot, kind: $0.kind) }) }
    }
    /// Why a corps gave way: nobody was left of it; it had lost too many; its nerve went; it was taken in the flank or cut off; whoever stood beside it had gone; or it left as it was told.
    enum Why: Int, Codable { case gone, losses, nerve, turned, beside, left }
    var gave: [Float?], why: [Why?], spent: Float? = nil, retreat: Float? = nil, rearguard: Int? = nil, pursues: Float? = nil, quarry: Int? = nil
    /// Where each corps stood when it gave way, and whether another was sent there; and when each corps that stood whole behind the others was sent in.
    var fell: [SIMD2<Float>?], answered: [Bool], sent: [Float?]
    /// Horse that was thrown back comes again, once: whether a corps has, and when it began to gather.
    var rallied: [Bool], rallies: [Float?]
    /// Where there are more enemies than one: the one that most of its men are locked with, if its plan is against another, and for how many seconds now.
    var locked: Int? = nil, lockedFor = 0
    init(corps: Int) {
        (gave, why, fell, sent, rallies) = (Array(repeating: nil, count: corps), Array(repeating: nil, count: corps), Array(repeating: nil, count: corps), Array(repeating: nil, count: corps), Array(repeating: nil, count: corps))
        (answered, rallied) = (Array(repeating: false, count: corps), Array(repeating: false, count: corps))
    }
    var failed: [Idea] = [], told: [Told] = []
}

/// Armies that break and leave as armies do, in the open field of any age but powder's: a wing that has lost too many, or is taken in the flank, gives way, and the
/// rout spreads to whoever stood beside it; an army that has lost a third stops attacking; the one that is worse off sounds the retreat and goes, corps by corps from
/// the rear, behind a rearguard; and whoever is left on the field goes after it and stands in its camp.
extension Command {
    /// Whether this is such a battle.
    var mortal: Bool { !fortunes.isEmpty }
    /// Whether a unit's men run: its side is beaten, or its corps has given way.
    package func runs(_ i: Int) -> Bool {
        let u = units[i]
        // Whoever gives up a siege goes in his ranks.
        if besieging?.leaving != nil, u.side == 0 { return false }
        guard !beaten[u.side], mortal else { return beaten[u.side] }
        let f = fortunes[u.side]
        return f.gave.indices.contains(u.corps) && u.arm != .raiders ? f.gave[u.corps] != nil : f.retreat != nil && f.gave.allSatisfy { $0 != nil }
    }
    /// Whether a place is another army's ground: in or about its camp, or nearer to what it fights to keep than to one's own.
    func foreign(_ side: Int, _ p: SIMD2<Float>, about: Float = 200) -> Bool {
        (0..<sides).contains { $0 != side && (field.camps[$0].off(p) < about || simd_distance_squared(p, seats[$0].at) < simd_distance_squared(p, seats[side].at)) }
    }

    /// What a general hears, and what he says to it, where he need not think it over.
    private func herald(_ side: Int, _ hears: Word, _ says: Word?, at: SIMD2<Float>, weight: Int, lasts: Float = 12) {
        guard !mute, staffed else { return }
        telling.tell(Telling.News(side: side, words: hears.said(era), says: says?.said(era), at: simd_clamp(at, SIMD2(64, 64), SIMD2<Float>(field.size) - 64), weight: weight, stale: clock + lasts), to: { [self] s in officers.first { $0.side == s && $0.rank == 0 }?.at ?? seats[s].at }, now: clock)
    }

    /// What every corps is about: its orders, at which of them it is, where it stands and where its standard is, how strong it still is, and what it is made of. For the workbench.
    package func corps(each: Bool) -> [String] {
        staffs.flatMap { s in s.corps.indices.filter { !s.corps[$0].phantom }.map { c in
            let k = s.corps[c], legs = k.legs.enumerated().map { "\($0 == k.leg ? "*" : "")\($1.kind) \($1.spot)\($1.wait > time ? " at \(Int($1.wait))" : "")" }.joined(separator: ", ")
            let made = Dictionary(grouping: k.units.filter { units[$0].report.men >= 1 }) { units[$0].drill.tank ? "tank" : "\(units[$0].arm)" }.map { "\($1.count) \($0)" }.sorted().joined(separator: " ")
            return "\(houses[s.side].name) \(c)\(k.horse ? " horse" : "")\(k.deep ? " deep" : ""): [\(legs)]\(k.mail.isEmpty ? "" : ", mail") at \(Int(k.at.x)),\(Int(k.at.y)) standard \(Int(k.standard.x)),\(Int(k.standard.y))\(k.there ? " there" : "")\(pours(k) ? " pours" : ""), \(Int(100 * k.strength / max(k.whole, 0.01)))%, engaged \(Int(100 * k.engaged))%, \(made)" + (each ? "; each " + k.units.filter { units[$0].report.men >= 1 }.map(step).joined(separator: " ") : "")
        } }
    }
    /// A unit as tools/battle/pace.py reads it: where it is, where it is going, how far its men are behind, the nearest enemy, whether it aims, its shape, how the ground goes in hundredths and its pace.
    private func step(_ i: Int) -> String {
        let u = units[i], to = u.way.last ?? u.at
        return "\(i)\("\(u.arm)".prefix(2)):\(Int(u.at.x)),\(Int(u.at.y)):\(Int(to.x)),\(Int(to.y)):\(Int(simd_distance(u.report.at, u.middle))):\(Int(min(u.foe, 9999))):\(u.target == nil ? 0 : 1):\(u.shape):\(Int(100 * field.going[field.index(u.at)])):\(Int(pace(u)))"
    }
    /// How each side's day has gone, a line for each thing that befell it, with its second: for the workbench.
    package var annals: [(at: Float, words: String)] {
        var out: [(Float, String)] = []
        for (s, f) in zip(staffs, fortunes) {
            let name = houses[s.side].name
            for c in s.corps.indices where !s.corps[c].phantom { if let t = f.gave[c], let why = f.why[c] { out.append((t, "\(name): corps \(c)\(s.corps[c].horse ? " (horse)" : "")\(c == f.rearguard ? ", the rearguard," : "") \(why == .left ? "has left" : "gives way: \(why)")")) } }
            if let t = f.spent, t != f.retreat { out.append((t, "\(name): a third gone, no further")) }
            if let t = f.retreat { out.append((t, "\(name): the retreat is sounded")) }
            if let t = f.pursues { out.append((t, "\(name): after them")) }
            for i in f.failed { out.append((0, "\(name) will not try again: \(i.words(3))")) }
        }
        return out.sorted { $0.0 < $1.0 }
    }

    /// What is told of a corps that has given way there. Each part of the field is named once: what has broken there has broken.
    private func yielded(_ side: Int, _ at: SIMD2<Float>) -> Word? {
        let parts = ["the middle", "the north", "the south", "the east", "the west"].map { $0 == part(at).name }, told = parts.indices.reduce(0) { $0 + (heard.said[side * 64 + 40 + $1] == nil ? 0 : 1) }
        return fresh(side, 40 + (parts.firstIndex(of: true) ?? 0), every: 1000) ? .spent(whereabouts(at), after: told) : nil
    }
    /// That he has too few men left, which he says once, and after that where he is losing them.
    private func waning(_ side: Int, _ at: SIMD2<Float>) -> Word { fresh(side, 18, every: 1000) ? .weak : .losing(whereabouts(at)) }
    /// Another corps takes over an attack from one that can go no further.
    func relieved(_ s: Staff, _ c: Int) {
        let k = s.corps[c]
        guard !mute, staffed, fresh(s.side, 17, every: 1000) else { return }
        herald(s.side, .relieve(k.horse ? .horse : .men(whereabouts(k.at))), nil, at: k.at, weight: 6)
    }

    /// The spot of the atlas nearest a place: to be told to hold it is, for whoever is near, to stand where he stands.
    private func spot(near p: SIMD2<Float>) -> Int32 {
        guard let atlas else { return 0 }
        return Int32(atlas.spots.indices.min { simd_distance_squared(atlas.spots[$0], p) < simd_distance_squared(atlas.spots[$1], p) } ?? 0)
    }

    /// A second of every side's fortunes. `parts`: what part of its strength each has in hand. True for a side that has left the field.
    func fate(_ parts: [Float]) -> [Bool] {
        var gone = [Bool](repeating: false, count: sides)
        for s in staffs where !beaten[s.side] {
            let side = s.side, lost = 1 - parts[side], best = (0..<sides).filter { $0 != side && !beaten[$0] }.map { parts[$0] }.max() ?? 0
            var f = fortunes[side]
            // Whoever he went after is off the field: if others are left, he turns to them.
            if let q = f.quarry, beaten[q] { (f.pursues, f.quarry) = (nil, nil); if !imagined { s.ponders = time } }
            func stands() -> [Int] { s.corps.indices.filter { f.gave[$0] == nil && !s.corps[$0].phantom } }
            func out(_ c: Int) -> Float { simd_distance_squared(s.corps[c].at, seats[side].at) }
            let sounded = time - (f.retreat ?? time)
            // Horse that was thrown back from its charge is horse again after a while: it gathers behind the line, and is there to be sent.
            for c in s.corps.indices where s.corps[c].horse && !f.rallied[c] && f.retreat == nil {
                guard let t = f.gave[c], let why = f.why[c], why != .gone, why != .left, time - t >= 8 else { continue }
                (f.gave[c], f.why[c], f.fell[c], f.sent[c], f.rallied[c], f.rallies[c]) = (nil, nil, nil, nil, true, time)
                (s.corps[c].legs, s.corps[c].leg, s.corps[c].sent, s.corps[c].mail) = ([Leg(spot: spot(near: (s.at + seats[side].at) / 2), kind: .reserve)], 0, false, [])
            }
            for c in s.corps.indices where f.gave[c] == nil {
                let k = s.corps[c], leaving = f.retreat != nil, gathering = f.rallies[c].map { time - $0 } ?? 99
                // What it gathers again is what it is from now on.
                if gathering >= 14, gathering < 15 { s.corps[c].whole = max(k.strength, 0.05) }
                // Nobody is left of it; and men who are none are nobody once the army goes.
                guard !k.units.isEmpty, k.phantom ? !leaving : k.strength > 0.05 || gathering < 14 else { (f.gave[c], f.why[c]) = (time, .gone); continue }
                if k.phantom || gathering < 15 && !leaving { continue }
                var turned: Float = 0
                for i in k.units where units[i].fights && (units[i].beset > 2 || units[i].lost) { turned += units[i].strength }
                let beside = s.corps.indices.contains { o in o != c && !s.corps[o].phantom && simd_distance_squared(s.corps[o].at, k.at) < 340 * 340 && f.gave[o].map { time - $0 > 1 && time - $0 < 15 } ?? false }
                let part = k.strength / max(k.whole, 0.1)
                let breaks: Fortune.Why? = part < (leaving ? 0.8 : 0.67) && k.engaged > 0.03 ? .losses : k.nerve < (leaving ? 0.6 : 0.45) ? .nerve : turned > 0.45 * k.strength ? .turned
                    : beside && k.engaged > 0.05 && part < 0.8 && k.nerve < 0.8 ? .beside : nil
                // Once the retreat is sounded the main body turns and goes at once, those nearest home first, all of it within a few seconds; the rearguard alone
                // stands, and goes when it has given them a start.
                let before = stands().filter { $0 != c && $0 != f.rearguard && out($0) < out(c) }.count
                let home = leaving && (c == f.rearguard ? sounded >= 6 : sounded >= 1 + Float(before / 3))
                guard breaks != nil || home else { continue }
                (f.gave[c], f.why[c], f.fell[c]) = (time, breaks ?? .left, k.at)
            }
            let standing = stands().filter { s.corps[$0].strength > 0.05 }, whole = s.corps.reduce(Float(0)) { $0 + ($1.phantom ? 0 : $1.whole) }
            let given = s.corps.indices.reduce(Float(0)) { $0 + (f.gave[$1] != nil && !s.corps[$1].phantom ? s.corps[$1].whole : 0) }
            // Whoever stands whole behind the others, with nothing on his hands, is what a general has left to send.
            let spare = f.retreat != nil || f.pursues != nil ? [] : standing.filter { c in let k = s.corps[c]; return f.sent[c] == nil && k.strength > 0.75 * k.whole && k.engaged < 0.03 && !pours(k) }
            func send(_ c: Int, to at: SIMD2<Float>, hears: Word?) {
                let k = s.corps[c], place = whereabouts(at)
                f.sent[c] = time
                bid(s, c, legs: [Leg(spot: spot(near: at), kind: .strike)])
                guard !mute else { return }
                let who: Party = k.horse ? .horse : k.deep ? .reserve : .men(whereabouts(k.at))
                // Whoever is there already is not sent there: he goes forward.
                if let hears { herald(side, hears, whereabouts(k.at).name == place.name ? .after(.men(place), place) : .go(who, place), at: at, weight: 8) }
            }
            // A wing has given way: the nearest of them goes there. One sees it break, hears it said, and sees who goes.
            for b in s.corps.indices where !f.answered[b] && f.retreat == nil {
                guard let at = f.fell[b], let t = f.gave[b], f.why[b] != .gone, f.why[b] != .left, time - t < 12 else { continue }
                f.answered[b] = true
                let hears = mute ? nil : yielded(side, at)
                if let c = spare.filter({ f.sent[$0] == nil }).min(by: { simd_distance_squared(s.corps[$0].at, at) < simd_distance_squared(s.corps[$1].at, at) }) { send(c, to: at, hears: hears ?? .losing(whereabouts(at))) }
                else if let hears { herald(side, hears, nil, at: at, weight: 7) }
            }
            // A third gone, or the day as good as lost: before anything else, all that is still whole goes in where the fight is.
            let failing = lost > 0.33 || will[side] <= 0 || given > 0.45 * whole
            if failing, f.retreat == nil, f.pursues == nil {
                let hot = standing.filter { s.corps[$0].engaged > 0.03 }.max { s.corps[$0].strength * s.corps[$0].engaged < s.corps[$1].strength * s.corps[$1].engaged }.map { s.corps[$0].at } ?? s.foesAt
                for (n, c) in spare.filter({ f.sent[$0] == nil }).enumerated() { send(c, to: hot, hears: n > 0 || mute ? nil : waning(side, hot)) }
            }
            // Until those have come to blows, or been thrown back, nothing is given up.
            let coming = standing.contains { c in f.sent[c].map { time - $0 < 14 && s.corps[c].engaged < 0.03 && s.corps[c].strength > 0.75 * s.corps[c].whole } ?? false }
            // No further, if nothing whole is left and the others are no better off.
            if f.spent == nil, f.retreat == nil, f.pursues == nil, lost > 0.33, !coming {
                f.spent = time
                (s.thought, s.ponders) = (nil, .infinity)
                if parts[side] >= best - 0.04, will[side] > 0, given <= 0.45 * whole {
                    for c in standing { bid(s, c, legs: [Leg(spot: spot(near: s.corps[c].at), kind: .hold)]) }
                    if !mute { herald(side, waning(side, s.at), .halt, at: s.at, weight: 8) }
                }
            }
            // Whoever is the worse off for it goes, and so does whoever has stood a while without being the better; and whoever has lost two fifths, or half his corps.
            // Not whoever is plainly the stronger of the two still: he has only to stand.
            if f.retreat == nil, f.pursues == nil, !coming, parts[side] < best + 0.08, will[side] <= 0 || given > 0.45 * whole || f.spent.map({ parts[side] < best - 0.04 || time > $0 + 8 && parts[side] <= best }) ?? false {
                // Whoever has the enemy on his hands and is still the stoutest stands between him and the others.
                func worth(_ c: Int) -> Float { s.corps[c].strength * s.corps[c].nerve * (s.corps[c].horse ? 0.9 : 1) * (s.corps[c].engaged > 0.02 ? 1.6 : 1) }
                (f.retreat, f.spent, f.rearguard) = (time, f.spent ?? time, standing.max { worth($0) < worth($1) })
                (s.thought, s.ponders) = (nil, .infinity)
                if let c = f.rearguard { bid(s, c, legs: [Leg(spot: spot(near: s.corps[c].at), kind: .hold)]) }
                // Why, unless he has said it before.
                if !mute { herald(side, given > 0.45 * whole ? .half : fresh(side, 18, every: 1000) ? .weak : .lost, .retreat, at: s.at, weight: 9) }
                // Whoever stays goes after them. Horse that is near rides in among them without waiting to be told; the line goes forward into their camp.
                for o in staffs where o.side != side && !beaten[o.side] && fortunes[o.side].retreat == nil && fortunes[o.side].pursues == nil && (sides == 2 || o.idea?.foe ?? side == side || fortunes[o.side].locked == side) {
                    (fortunes[o.side].pursues, fortunes[o.side].quarry) = (time, side)
                    (o.thought, o.ponders) = (nil, .infinity)
                    var rides = false
                    for c in o.corps.indices where fortunes[o.side].gave[c] == nil && !o.corps[c].units.isEmpty && !o.corps[c].phantom && o.corps[c].strength > 0.05 {
                        let after = [Leg(spot: Int32(side), kind: .strike)]
                        if o.corps[c].horse, simd_distance(o.corps[c].at, s.at) < 650 { (o.corps[c].legs, o.corps[c].leg, o.corps[c].sent, o.corps[c].mail, rides) = (after, 0, false, [], true) } else { bid(o, c, legs: after) }
                    }
                    // He says so when the other has had his say; and of his horse only if it is near enough to go.
                    herald(o.side, .fleeing, rides ? .pursue : .advance, at: s.at, weight: 8, lasts: 25)
                }
            }
            if sides > 2, !imagined, f.retreat == nil, f.pursues == nil { lock(s, &f) }
            fortunes[side] = f
            // It has left the field when the last of it has turned to go and few of those who run are still to be seen; if somebody is after it, when he
            // stands in its camp (which `siege` sees), or has had the time to.
            if f.retreat != nil, f.gave.allSatisfy({ $0 != nil }) {
                var running: Float = 0
                for u in units where u.side == side && !u.phantom { running += u.report.broken * u.drill.worth }
                let last = f.gave.compactMap { $0 }.max() ?? time, hunted = fortunes.contains { $0.quarry == side }
                if time > last + (hunted ? 16 : 12) || !hunted && running < 0.06 * began[side] { gone[side] = true }
            }
        }
        return gone
    }

    /// Whom a side's men are fighting. A general whose men are nearly all locked with one enemy does not go on marching on another: after a few seconds he
    /// thinks again, about the one he has on his hands.
    private func lock(_ s: Staff, _ f: inout Fortune) {
        var with = SIMD4<Float>()
        for i in units.indices where units[i].side == s.side && units[i].fights && units[i].report.engaged > 0.04 {
            var near = Float(130 * 130), who = -1
            for u in units where u.side != s.side && u.fights && !beaten[u.side] { let d = simd_distance_squared(u.report.at, units[i].report.at); if d < near { (near, who) = (d, u.side) } }
            if who >= 0 { with[who] += units[i].strength }
        }
        let most = (0..<sides).max { with[$0] < with[$1] }!
        guard let foe = s.idea?.foe, most != foe, with[most] > 0.25 * s.strength, with[most] > 0.7 * with.sum() else { (f.locked, f.lockedFor) = (nil, 0); return }
        (f.locked, f.lockedFor) = (most, f.locked == most ? f.lockedFor + 1 : 1)
        if f.lockedFor == 4, s.thought == nil { s.ponders = min(s.ponders, time) }
    }

    /// A corps on its way round that finds as many before it as it has itself does not ride into them: it stands where it is and keeps them busy, and its general,
    /// who hears of it, thinks again. True if it has done so.
    func screens(_ s: Staff, _ c: Int) -> Bool {
        let k = s.corps[c]
        guard mortal, !k.phantom, k.strength > 0, k.legs[k.leg].kind == .flank, let atlas else { return false }
        var foes: Float = 0, at = SIMD2<Float>()
        // Only who stands in its way: that there are enemies where it is going is why it goes.
        let ahead = atlas.spots[Int(k.legs[k.leg].spot)] - k.at, to = simd_length(ahead) > 1 ? simd_normalize(ahead) : k.face
        for g in s.known where time - g.time < 8 && simd_distance_squared(g.at, k.at) < 230 * 230 && simd_dot(g.at - k.at, to) > 0 { foes += g.strength; at += g.at * g.strength }
        guard foes > k.strength else { return false }
        let near = k.legs.filter { $0.kind == .flank }.min { simd_distance_squared(atlas.spots[Int($0.spot)], k.at) < simd_distance_squared(atlas.spots[Int($1.spot)], k.at) }!.spot
        (s.corps[c].legs, s.corps[c].leg, s.corps[c].sent, s.corps[c].mail) = ([Leg(spot: near, kind: .hold)], 0, false, [])
        if let idea = s.idea { fortunes[s.side].failed.append(idea) }
        // In a general's head nobody thinks again.
        if !imagined { (s.turned, s.ponders) = (time - 100, min(s.ponders, time)) }
        // Said once: a general who goes another way every few seconds has none.
        if !mute, fresh(s.side, 16, every: 1000) { herald(s.side, .solid(whereabouts(at / foes)), .screen, at: at / foes, weight: 8) }
        return true
    }
}
