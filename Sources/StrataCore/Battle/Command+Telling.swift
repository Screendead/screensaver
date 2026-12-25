import simd

/// What is told of a battle by day (Telling). A general changes his orders because of something: whoever has seen it sends word, he hears it, he answers, and the answer goes to those
/// who are to act on it. All of that is so, and is looked up at the moment it is told; where a cause cannot be named, nothing is written. Nothing of the battle follows from it.
extension Command {
    /// How strong a side and its enemies truly are about a place, in battalions, how much of the enemies runs, and the middle of either.
    func about(_ p: SIMD2<Float>, _ reach: Float, _ side: Int) -> (own: Float, foes: Float, runs: Float, at: SIMD2<Float>, foesAt: SIMD2<Float>) {
        var own: Float = 0, foes: Float = 0, runs: Float = 0, at = SIMD2<Float>(), foesAt = SIMD2<Float>()
        for u in units where !u.phantom && u.report.men + u.report.broken > 0 && simd_distance_squared(u.report.at, p) < reach * reach {
            if u.side == side { own += u.strength; at += u.report.at * u.strength } else if !beaten[u.side] { foes += u.strength; foesAt += u.report.at * u.strength; runs += u.report.broken * u.drill.worth / 500 }
        }
        return (own, foes, runs, own > 0 ? at / own : p, foes > 0 ? foesAt / foes : p)
    }
    /// Whom an order is for, as whoever looks on can tell him from the others.
    private func party(_ s: Staff, _ c: Int) -> Party {
        let k = s.corps[c]
        return k.horse ? .horse : k.deep && k.engaged < 0.02 && k.strength > 0.8 * k.whole ? .reserve : .men(whereabouts(k.at))
    }
    /// Where a side's general is, or where the last one fell.
    private func tent(_ side: Int) -> SIMD2<Float> { officers.first { $0.side == side && $0.rank == 0 }?.at ?? seats[side].at }

    /// A place, but no nearer to the edge than a ring round it has room.
    private func seen(_ p: SIMD2<Float>) -> SIMD2<Float> { simd_clamp(p, SIMD2(64, 64), SIMD2<Float>(field.size) - 64) }

    /// Every tick.
    func narrate() {
        if !telling.met, time > 0, units.contains(where: { $0.fights && $0.arm != .rangers && $0.arm != .raiders && $0.report.engaged > 0.04 }) { (telling.met, telling.over) = (true, max(telling.over, clock - 5)) }
        for i in telling.passages.indices where telling.passages[i].lost == nil {
            guard let id = telling.passages[i].id, let d = dispatches.first(where: { $0.id == id }), d.lost != nil else { continue }
            (telling.passages[i].lost, telling.passages[i].gone, telling.passages[i].corps) = (clock, clock + 1.5, nil)
        }
        if streets { housed() }
        telling.tend(to: tent, now: clock)
    }

    /// Something has happened that its side's general hears of, and that needs no answer.
    func news(_ side: Int, _ word: Word, at: SIMD2<Float>, weight: Int) {
        guard !mute, staffed, telling.met || weight > 8 else { return }
        telling.tell(Telling.News(side: side, words: word.said(era), at: seen(at), weight: weight, stale: clock + 14), to: tent, now: clock)
    }

    /// Why a general is about to change his orders, and where that is to be seen; nil if it cannot be said, and no word if there is no more to it than what he orders.
    private func cause(_ s: Staff, _ new: Choice) -> (word: Word?, at: SIMD2<Float>, place: Spot)? {
        guard let atlas, let why = new.why else { return nil }
        let spot = why == .rest ? SIMD2<Float>() : atlas.spots[Int(new.spot)], here = about(spot, 260, s.side)
        switch why {
        case .help:
            guard here.foes > 1.05 * here.own, here.own > 0.3 else { return nil }
            // A place can only be lost by whoever has it.
            let held = field.places.indices.contains { holders[$0] == s.side && simd_distance(field.places[$0].at, here.at) < 110 }
            let place = held ? whereabouts(here.at) : part(here.at)
            return (.losing(place), here.at, place)
        case .push:
            guard here.own > 1.15 * here.foes, here.foes > 0.2 else { return nil }
            let place = whereabouts(here.foesAt)
            return (here.runs > 0.15 * here.foes ? .giving(place) : .thin(place), here.foesAt, place)
        case .round: return roundabout(s, new).map { (.open($0), spot, $0) }
        case .seat: return about(spot, 200, s.side).foes < 2 ? (.bare, spot, part(spot)) : nil
        case .home:
            let near = about(spot, 0.75 * simd_distance(s.at, spot), s.side)
            return near.foes > 1.5 ? (.behind, near.foesAt, part(near.foesAt)) : nil
        case .rest: let k = s.corps[Int(new.spot)]; return (.spent(whereabouts(k.at), after: 0), k.at, whereabouts(k.at))
        case .stand: return s.strength < 0.75 * s.whole ? (.weak, s.at, part(s.at)) : nil
        case .next where mortal && new.idea.map({ fortunes[$0.foe].retreat != nil }) ?? false: return (.fleeing, seats[new.idea!.foe].at, part(seats[new.idea!.foe].at))
        case .next:
            // That one is beaten has been told (triumph): now it is about who is left.
            let left = (0..<sides).filter { !beaten[$0] && $0 != s.side }
            return s.idea.map { (left.count == 1 ? .only(houses[left[0]].name) : .finished(houses[$0.foe].name), seats[$0.foe].at, part(seats[$0.foe].at)) }
        case .turn:
            // Whoever goes on with what he said he would do says nothing.
            let words = title(new, of: s)
            guard words != schemes[s.side].spoken ?? s.idea.map({ title($0, of: s.side, by: s.corps.map(\.legs)) }) else { return nil }
            // Nobody hears that it cannot be done there and then orders it done there.
            func unless(_ word: Word, _ p: Spot) -> Word? { words.contains(p.name) && !words.contains("by " + p.name) ? nil : word }
            // Where most of his men are fighting for the old plan.
            guard let main = s.corps.filter({ !$0.phantom && $0.engaged > 0.03 }).max(by: { $0.strength < $1.strength }) else { return nil }
            let there = about(main.at, 240, s.side)
            let here = whereabouts(main.at), theirs = whereabouts(there.foesAt)
            if there.foes > 1.15 * there.own { return (unless(.solid(theirs), theirs), there.foesAt, theirs) }
            return (main.strength < (new.idea?.kind == .counter ? 0.9 : 0.7) * main.whole ? unless(.costly(here), here) : unless(.stuck(theirs), theirs), main.at, here)
        }
    }

    /// A little before a general's second thoughts are heard he hears what has set him thinking; or with them, if they were not ready sooner.
    func foretell(_ s: Staff, _ t: Thought) {
        telling.awaits[s.side] = t.due
        guard telling.met, telling.open == nil, let new = t.choice, new.why != nil, heeded(s, new), telling.room(new.idea != s.idea ? 9 : 6, at: clock),
              s.corps.indices.contains(where: { $0 < new.legs.count && !new.legs[$0].isEmpty && new.legs[$0] != bidden(s.corps[$0]) }), let (word, at, place) = cause(s, new) else { return }
        let to = tent(s.side), comes = clock + (simd_distance(at, to) < 30 ? 0 : 1), answers = clock + Telling.ahead
        guard let word else { telling.open = Telling.Open(side: s.side, until: answers + 1, place: place, late: nil, at: at); return }
        if time >= t.due || telling.lines.contains(where: { $0.born > clock - 4 && $0.gone > clock }) { telling.open = Telling.Open(side: s.side, until: answers + 1, place: place, late: word.said(era), at: at); return }
        telling.hush(clock)
        if comes > clock { telling.passages.append(Telling.Passage(side: s.side, way: [at, to], sent: clock, comes: comes, gone: answers)) }
        telling.mark(s.side, at: seen(at), reach: 46, born: clock, gone: answers + 1.5)
        telling.write(s.side, .hears, word.said(era), row: 0, from: comes, until: answers + 1.5)
        (telling.open, telling.over) = (Telling.Open(side: s.side, until: answers + 1, place: place, late: nil, at: at), answers + 1.5)
    }
    /// And here he answers: `c` is the corps that his new orders turn on.
    func answer(_ s: Staff, _ new: Choice, _ c: Int) {
        guard let open = telling.open, open.side == s.side, let why = new.why else { return }
        telling.open = nil
        schemes[s.side].told = why == .turn || why == .next ? nil : c
        if why == .turn, new.idea?.kind == .counter { heard.said[s.side * 64 + 19] = nil }
        let who = party(s, c), place = open.place
        let words: String
        switch why {
        case .help: words = Word.go(who, place).said(era)
        case .push: words = Word.after(who, place).said(era)
        case .round: words = Word.round(who, place).said(era)
        case .seat: words = Word.seize(who).said(era)
        case .home: words = Word.back(who).said(era)
        case .rest: words = Word.home(place).said(era)
        case .stand: words = Word.stand.said(era)
        case .next where mortal && new.idea.map({ fortunes[$0.foe].retreat != nil }) ?? false: words = Word.pursue.said(era)
        case .turn, .next:
            words = title(new, of: s)
            schemes[s.side].spoken = words
        }
        guard let late = open.late else { say(s, c, words, at: clock); return }
        telling.hush(clock)
        telling.mark(s.side, at: seen(open.at), reach: 46, born: clock, gone: clock + 4)
        telling.write(s.side, .hears, late, row: 0, from: clock, until: clock + 5)
        say(s, c, words, at: clock + 1.6)
    }
    /// What a general says goes where his message goes, and stands until it has come and been read.
    private func say(_ s: Staff, _ c: Int, _ words: String, at: Float) {
        guard !words.isEmpty else { return }
        let heard = telling.lines.indices.filter { telling.lines[$0].side == s.side && telling.lines[$0].voice == .hears && telling.lines[$0].gone > clock }
        if heard.isEmpty { telling.hush(clock) }
        var until = at + Telling.stands(words)
        if let d = dispatches.last(where: { $0.side == s.side && $0.rank == 0 && !$0.up && $0.sent == ticks && $0.whom == s.corps[c].marshal }) {
            let comes = clock + Float(d.comes - d.sent) / tempo
            until = min(max(until, comes + 1.5), at + 9)
            telling.passages.append(Telling.Passage(side: s.side, way: d.way.isEmpty ? [d.from, d.to] : d.way, sent: clock, comes: comes, gone: comes + 1.5, corps: c, id: d.id))
        }
        for i in telling.lines.indices where heard.contains(i) { telling.lines[i].gone = until }
        telling.write(s.side, .says, words, row: heard.isEmpty ? 0 : 1, from: at, until: until)
        telling.over = until
    }
    /// No answer has come from a corps, whose orders never reached it: another goes.
    func unheard(_ s: Staff, _ c: Int) {
        guard telling.met, telling.open == nil, telling.room(7, at: clock) else { return }
        telling.hush(clock)
        telling.write(s.side, .hears, Word.silence(whereabouts(s.corps[c].at)).said(era), row: 0, from: clock, until: clock + 5)
        say(s, c, Word.again.said(era), at: clock + 2)
    }

    // MARK: News

    /// Whether this may be said again: not within `every` seconds of battle since it last was.
    func fresh(_ side: Int, _ thing: Int, every: Float) -> Bool {
        let key = side * 64 + thing
        guard heard.said[key].map({ time - $0 }) ?? .infinity >= every else { return false }
        heard.said[key] = time
        return true
    }
    /// What there is to report of the last half second. Most of it goes its way without a word.
    func tidings(_ s: Staff) {
        guard !mute, let g = chief(s.side) else { return }
        if heard.units.count != units.count { (heard.units, heard.corps, heard.holders, heard.places) = (Array(repeating: 0, count: units.count), Array(repeating: 0, count: officers.count), holders, Array(repeating: -100, count: holders.count)) }
        for k in s.corps where !k.phantom && k.strength > 0.3 && officers[k.marshal].alive {
            let marshal = officers[k.marshal]
            var cut: Float = 0, beset: Float = 0
            for i in k.units where units[i].fights {
                let u = units[i], now: UInt8 = (u.report.engaged > 0.05 ? 1 : 0) | (u.beset > 2 ? 2 : 0) | (u.lost ? 4 : 0)
                if u.lost { cut += u.strength }
                if u.beset > 2 { beset += u.strength }
                // A captain sends to his marshal when it comes to blows and when things go wrong, and the marshal to the general.
                if now & ~heard.units[i] != 0 { send(side: s.side, rank: 2, up: true, from: u.report.at, to: marshal.at) }
                heard.units[i] = now | (heard.units[i] & 1)
                if u.report.engaged <= 0.05, (time * 2 + Float(i)).truncatingRemainder(dividingBy: 40) < 0.5 { heard.units[i] &= ~1 }
            }
            let now: UInt8 = (k.engaged > 0.06 ? 1 : 0) | (beset > 0.4 * k.strength ? 2 : 0) | (cut > 0.5 * k.strength ? 4 : 0) | (k.strength < 0.42 * k.whole ? 8 : 0), new = now & ~heard.corps[k.marshal]
            if new != 0 { send(side: s.side, rank: 0, up: true, from: marshal.at, to: officers[g].at) }
            if new & 4 != 0 { news(s.side, .cut(whereabouts(k.at)), at: k.at, weight: 6) }
            heard.corps[k.marshal] |= now
        }
        let own = seats[s.side]
        if own.threat > 0.12, fresh(s.side, 1, every: 40) { news(s.side, .camp, at: own.at, weight: 8) }
        // What each held before it came to blows is no news.
        if time < 5 { heard.holders = holders }
        for p in holders.indices where holders[p] != heard.holders[p] && time - heard.places[p] > 12 {
            // One of the two tells of it: whoever has won it, if it is what he was after, or else whoever has lost it.
            let at = field.places[p].at, won = holders[p], lost = heard.holders[p], spot = places.name(p)
            guard won >= 0 else { heard.holders[p] = won; continue }
            let sought = staffs[won].corps.contains { k in !k.phantom && k.legs.contains { $0.kind == .strike && simd_distance(atlas?.spots[Int($0.spot)] ?? .zero, at) < 130 } }
            guard s.side == (lost < 0 || beaten[lost] || sought ? won : lost) else { continue }
            if !spot.dull { news(s.side, s.side == won ? .taken(spot) : .gone(spot), at: at, weight: 5) }
            (heard.holders[p], heard.places[p]) = (won, time)
        }
        // Men who are none, seen through; not where one also sees some who are.
        if let j = s.sightings.indices.first(where: { j in s.sightings[j].empty && !beaten[units[j].side] && (!mortal || fortunes[units[j].side].retreat == nil) && units[j].seen && units[j].phantom && time - s.sightings[j].time < 3
            && !units.contains { $0.side != s.side && $0.fights && !$0.phantom && simd_distance_squared($0.report.at, s.sightings[j].at) < 170 * 170 } }), fresh(s.side, 13, every: 1000) {
            news(s.side, .straw, at: s.sightings[j].at, weight: 6)
        }
    }

    /// An officer has fallen: his own hear of it.
    func mourn(_ o: Int) {
        let f = officers[o]
        guard !mute, time > 1, !beaten[f.side], besieging == nil || f.rank == 0 else { return }
        news(f.side, f.rank == 0 ? .general : .marshal(whereabouts(f.at)), at: f.at, weight: f.rank == 0 ? 9 : 5)
    }
    /// Another has taken over from a general who fell.
    func succeed(_ o: Int) { if !mute, time > 1, officers[o].rank == 0 { news(officers[o].side, .lead, at: officers[o].at, weight: 8) } }
    /// What went off without a gun.
    func boast(_ s: Staff) {
        guard !mute else { return }
        for k in strikes where k.side == s.side {
            if k.kind == .mine, fresh(0, 14, every: 90) { news(s.side, .mine(whereabouts(k.to)), at: k.to, weight: 6) }
            if k.kind == .magazine, k.size > 20, fresh(s.side, 15, every: 90) { news(s.side, .powder, at: k.to, weight: 8) }
        }
    }
    /// A side is beaten: whoever fought it hears so, and the last of all that the field is his.
    func triumph(over side: Int) {
        guard !mute, time > 1, staffed else { return }
        let left = (0..<sides).filter { !beaten[$0] && $0 != side }
        if left.count == 1 { news(left[0], besieging == nil ? .victory : left[0] == 1 ? .kept : .stormed, at: seats[side].at, weight: 10) }
        // He says it who stands there.
        else if case let own = left.map({ about(seats[side].at, 400, $0).own }), let w = own.max() ?? 0 > 0.3 ? left[own.firstIndex(of: own.max()!)!] : left.first(where: { staffs[$0].idea?.foe == side }) ?? left.first { news(w, .finished(houses[side].name), at: seats[side].at, weight: 9) }
    }

    // MARK: A city

    /// How a building is being taken, which takes about a minute: what it is worth and how he means to have it, and then three or four things that turn it, each once it is seen to be so.
    private func housed() {
        guard let a = campaign?.attack, telling.met, time >= a.opens - 2.6 * second else { return }
        if heard.house != campaign!.count { (heard.house, heard.told, heard.rooms) = (campaign!.count, 0, 0) }
        let side = a.plan.side, keep = field.setting!.keeps[a.plan.sector], ours = a.rooms.filter { $0 == side }.count
        let what: String
        switch keep.kind { case .bridge: what = "the bridge"; case .square: what = "the square"; case .station: what = "the station"; case .crossroads: what = "the crossroads" }
        /// Once, as soon as there is room for it, if it is still so by then.
        func tell(_ bit: Int, _ word: Word, _ says: Word? = nil, weight: Int = 6) {
            guard heard.told & bit == 0, weight > 8 || telling.open == nil && telling.room(weight, at: clock) else { return }
            heard.told |= bit
            telling.tell(Telling.News(side: side, words: word.said(era), says: says?.said(era), later: 3, at: keep.at, weight: weight, stale: clock + 1, ringed: false), to: tent, now: clock)
        }
        // One that threw them out before is brought down from afar, and is nobody's then.
        if a.plan.how == .fell { if a.over != nil { tell(32, .felled, weight: 9) } else if time < a.lifts { tell(1, .hard, .fell, weight: 8) }; return }
        if ours > 0, a.over == nil { heard.told |= 16 }
        if a.over != nil { tell(32, a.taken ? .held(what) : a.men * 0.3 > a.waves.prefix(2).joined().reduce(Float(0)) { $0 + units[$1].report.men } ? .nobody : heard.told & 16 != 0 ? .thrownOut : .keptOut, weight: 9); return }
        if time < a.lifts { tell(1, .house(what), .storm(a.plan.how), weight: 8) }
        // Whether they really are where they were sent, and not only that it took too long to wait for them.
        if a.closed != nil, time < a.lifts, let o = objective, o.closed[3], o.closed[4] { if a.plan.ring < 3 { tell(2, .gap) } else if o.closed[0] { tell(2, .cutOff) } }
        if time >= a.lifts, ours > 0, ours * 2 <= a.rooms.count {
            // What the garrison meant to do is its secret until they see it.
            let within = units.contains { $0.side != side && $0.fights && keep.holds($0.report.at) }
            tell(4, a.plan.stand == .away && !within ? .slipped : a.plan.stand == .ambush && within ? .lurking : .inside(a.plan.how))
        }
        heard.rooms = max(heard.rooms, ours)
        if ours > 0, ours < heard.rooms { tell(8, .room) }
    }

    // MARK: Trenches

    /// The part of the front that an attack is about.
    private func ground(_ a: Campaign.Attack) -> (spot: Spot, at: SIMD2<Float>) {
        let p = place(a.plan.how == .counter ? a.plan.side : 1 - a.plan.side, 0, middle(a.plan.sector))
        return (part(p), p)
    }
    /// The map of the trenches is calm, and nothing is ringed on it.
    private func tell(_ side: Int, _ word: Word, _ says: Word? = nil, at: SIMD2<Float>, weight: Int, after: Float = 0, stale: Float) {
        guard !mute else { return }
        telling.tell(Telling.News(side: side, words: word.said(era), says: says?.said(era), at: at, weight: weight, after: after, stale: stale, ringed: false), to: tent, now: clock)
    }
    /// An attack has been ordered: why so, if there is a reason, and what is to be done. As soon as the last line has been read, for it does not begin before (Campaign.swift).
    func ordered(_ a: Campaign.Attack, soon: Bool = false) {
        guard !streets else { return }
        let (p, at) = ground(a), how: (Word, Word?)
        switch a.plan.how {
        case .short:
            // Where they are thinnest, if that is so; and it is short so that they do not see it coming.
            func men(_ k: Int) -> Float { units.indices.reduce(Float(0)) { let t = campaign!.tasks[$1]; return $0 + (units[$1].side != a.plan.side && t.role == .front && t.sector == k ? units[$1].report.men : 0) } }
            let here = men(a.plan.sector)
            how = ((0..<Campaign.sectors).allSatisfy { $0 == a.plan.sector || men($0) > 1.15 * here } ? .fewest(p) : .brief, .over(p))
        case .long: how = (.wire(p), .shells(p))
        case .gas: how = (.wind, .gas(p))
        case .tanks: how = (.alone, .tanks(p))
        case .raid: how = (.dark, .across(p))
        case .counter: how = (.theirs(p), .retake)
        default: return
        }
        tell(a.plan.side, how.0, how.1, at: at, weight: 8, after: telling.over, stale: clock + 30)
    }
    /// And how it ended, as he hears of it who ordered it. `left`: how many of its men there still are.
    func decided(_ a: Campaign.Attack, taken: Bool, left: Float) {
        guard !streets else { return }
        let (p, at) = ground(a)
        tell(a.plan.side, taken ? (a.plan.how == .counter ? .regained(p) : .won(p)) : left < 0.3 * a.men ? .nobody : .thrownBack(p), at: at, weight: 9, stale: clock + 6)
    }

    /// A battle that has no night begins with who is who, and with what each general means to do.
    func overture(_ chances: [Int?]) {
        introduce()
        var from = clock + 7.4
        for s in staffs {
            let siege = besieging.map { s.side == 0 ? Word.assault($0.storm.way, compass($0.storm.site)).said(era) : Word.defence($0.stand).said(era) }
            guard let words = siege ?? s.idea.map({ title($0, of: s.side, by: s.corps.map(\.legs)) }), !words.isEmpty else { continue }
            if let siege = besieging, s.side == 0 { telling.mark(0, at: field.stronghold!.stretches[siege.storm.site].mid, reach: 46, born: from + 0.3, gone: from + 5) }
            telling.turns.append(Telling.Turn(side: s.side, from: from, until: from + 6))
            telling.write(s.side, .says, words, row: 0, from: from, until: from + 5.8)
            if let n = chances[s.side] { telling.write(s.side, .odds, (n > 3 ? Word.odds(n) : .chance).said(era), row: 1, from: from + 1.5, until: from + 5.8) }
            from += 6.2
        }
        // A siege has met from the first day, and so have trenches.
        (telling.over, telling.met) = (from, besieging != nil || campaign != nil)
        if let a = campaign?.attack { ordered(a, soon: true) }
    }
}
