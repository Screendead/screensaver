import simd

// What is told of a raid, as Telling tells a battle: one thing at a time, large, in the team's one place for words, in sentences somebody would say, so that whoever
// glances at it can follow it without knowing anything. None of it changes what happens.
extension Mission {
    static func number(_ k: Int) -> String { k >= 0 && k < 13 ? ["no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"][k] : "\(k)" }
    static func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    /// One thing told. `then`: what is answered to it, under it, a moment later. `weight`, as Telling.room has it: 9 turns the raid and waits for nothing, 8 waits for what is being
    /// read, 6 for a silence after that. What finds no room is not told at all: it was not worth interrupting for. `about`: the place it is about, which gets a ring.
    /// `who`: whom it is about, who has all his light while it stands.
    mutating func tell(_ words: String, then answer: String? = nil, weight: Int = 6, about: SIMD2<Float>? = nil, who: Int? = nil, voice: Telling.Line.Voice = .news) {
        let now = Float(n) / 30
        guard !dreamt, telling.room(weight, at: now) else { return }
        let from = now + (now < telling.over + 0.4 ? 0.5 : 0.1), second = from + 1.5
        if now < telling.over { telling.hush(now) }
        let until = max(from + Telling.stands(words), answer.map { second + Telling.stands($0) } ?? 0)
        telling.write(0, answer == nil ? voice : .hears, words, row: 0, from: from, until: until)
        if let answer { telling.write(0, .says, answer, row: 1, from: second, until: until) }
        if let about { telling.marks.append(Telling.Mark(side: 0, at: about, reach: 3.2, born: from, gone: until)) }
        (spoken, spokenUntil) = (who ?? -1, until)
        if about == prize { roomUntil = until }
        telling.over = until
        telling.forget(before: now)
    }

    /// The council as it is told: each way in with its odds while it is laid over the plan, the poorer ones struck out, and then the one it is to be.
    private mutating func weigh() {
        guard !schemes.isEmpty else { return }
        let first = Mission.survey + 20, each = (Mission.sets - 240 - first) / schemes.count
        telling.hush(Float(n) / 30)
        for (k, s) in schemes.enumerated() {
            let from = Float(first + k * each) / 30 + 0.45, until = min(Float(first + (k + 1) * each) / 30 - 0.15, from + 8)
            // And what it would cost, which is why one that comes off as often may still be the poorer.
            let lost = Int((s.cost * Float(people.reduce(0) { $0 + ($1.side == 0 ? 1 : 0) })).rounded())
            telling.write(0, .odds, "\(s.said). \(Int((s.odds * 10).rounded())) in 10" + (lost > 0 ? ", \(Mission.number(lost)) \(lost == 1 ? "man" : "men") lost." : "."), row: 0, from: from, until: until, struck: k == chosen ? nil : until - 1.3)
        }
        let from = Float(first + schemes.count * each) / 30 + 0.45, until = Float(Mission.sets) / 30 - 0.4
        telling.write(0, .says, "\(schemes[chosen].said), then.", row: 0, from: from, until: until)
        if schemes[chosen].cut { telling.write(0, .news, "The lights go out as they go in.", row: 1, from: from + 1.8, until: until) }
        telling.over = until
    }

    /// What is told because of the hour, and how it ended. Called at the end of every tick of the raid itself.
    mutating func narrate(_ site: Site, _ step: Int) {
        func now(_ t: Int) -> Bool { n >= t && n - step < t }
        let team = people.reduce(0) { $0 + ($1.side == 0 ? 1 : 0) }, held = people.reduce(0) { $0 + ($1.side == 2 ? 1 : 0) }
        if now(75) {
            let place = ["A compound in the desert.", "An embassy.", "A ship at her quay.", "A villa.", "A rail yard.", "An office floor.", "A radar station.", "A chateau.", "A gun battery."][site.theme.rawValue]
            tell(place, weight: 9, voice: .name)
        }
        if now(Mission.survey - 150) {
            let guards = people.reduce(0) { $0 + ($1.side == 1 ? 1 : 0) }
            let what = aim == .hostages ? (held == 1 ? "One hostage" : Mission.capital(Mission.number(held)) + " hostages") : aim == .capture ? "One man to take" : aim == .papers ? "Papers to take"
                : site.theme == .island ? "A radar to blow up" : site.theme == .battery ? "A gun to blow up" : site.theme == .railyard ? "Fuel wagons to blow up" : "Something to blow up"
            tell("\(what), \(guards) guards. We are \(team).", weight: 9, about: prize)
        }
        if now(Mission.survey + 20) { weigh() }
        if now(Mission.sets + 40) { tell(craft.contains { $0.role == .boat } ? "They come by boat." : "They come on foot, by night.", weight: 8) }
        guard let victor, !concluded else { return }
        concluded = true
        let won = aim == .hostages ? (saved == held ? (held == 1 ? "The hostage is home." : held == 2 ? "Both are home." : "All \(Mission.number(held)) are home.") : "\(Mission.capital(Mission.number(saved))) of \(Mission.number(held)) are home.")
            : aim == .capture ? "He is ours." : aim == .papers ? "The papers are ours." : "Done, and gone again."
        let lost = ended.contains("got away") ? "They got away with them." : ended.contains("without") ? "We came back without them." : ended.contains("nobody") ? "Nobody came back."
            : ended.contains("driven") ? "We were driven off." : ended.contains("time") ? "It took too long." : "The team is lost."
        // And what it cost.
        let gone = team - left
        let end = (victor == 0 ? won : lost) + (victor == 0 || left > 0 ? (gone == 0 ? " None of us is lost." : " We lost \(Mission.number(gone)).") : "")
        if victor == 0, left > 0 { tell("The last man is out.", then: end, weight: 9) } else { tell(end, weight: 9, voice: .says) }
    }
    /// What the team has come for is before it: said once, however many of its parts come into the room.
    mutating func reached(_ site: Site) {
        guard !found else { return }
        found = true
        tell(aim == .hostages ? "They have found them." : aim == .capture ? "They have found him." : aim == .papers ? "They are in the room." : "They are at it.", weight: 8, about: prize)
    }
    /// What is named of a place in all that is told of a raid on it: the ways in that are weighed, the gate, the quarters of the garrison, and what it is about, if that is not somebody.
    package func labels(_ site: Site) -> [Label] {
        var all: [Label] = []
        for e in schemes.flatMap(\.entries) where e.job == .strike {
            let at: SIMD2<Float>
            switch e.kind {
            case .door: at = site.doors[e.door].at
            case .roof: at = site.rooms[e.room].box.mid
            case .window, .wall: at = SIMD2(Float(e.edge / 2 % site.w), Float(e.edge / 2 / site.w)) + (e.edge & 1 == 0 ? SIMD2(0.5, 0) : SIMD2(0, 0.5))
            case .open: continue
            }
            let name = "the " + e.name.lowercased()
            if !all.contains(where: { $0.at == at }) { all.append(Label(name, at: at, half: e.kind == .roof ? .zero : SIMD2(repeating: 0.6), also: e.kind == .door ? ["both \(name.dropFirst(4))s"] : [])) }
        }
        func house(_ rooms: [Site.Room]) -> (SIMD2<Float>, SIMD2<Float>) {
            let low = SIMD2(Float(rooms.map(\.box.x0).min()!), Float(rooms.map(\.box.y0).min()!)), high = SIMD2(Float(rooms.map(\.box.x1).max()!), Float(rooms.map(\.box.y1).max()!))
            return ((low + high) / 2, (high - low) / 2)
        }
        for (_, r) in Dictionary(grouping: site.rooms.filter { $0.use == .barracks }, by: \.house).sorted(by: { $0.key < $1.key }) where site.goal < 0 || r[0].house != site.rooms[site.goal].house {
            let h = house(site.rooms.filter { $0.house == r[0].house })
            all.append(Label("the barracks", at: h.0, half: h.1, also: ["their huts"]))
        }
        if site.gated { all.append(Label("the gate", at: site.road[1], half: SIMD2(repeating: 3))) }
        if aim == .papers, site.goal >= 0 { let h = house([site.rooms[site.goal]]); all.append(Label("the room", at: h.0, half: h.1)) }
        if aim == .demolish {
            let what = site.theme == .island ? "radar" : site.theme == .battery ? "gun" : site.theme == .railyard ? "wagons" : ""
            if !what.isEmpty { all.append(Label("the " + what, at: site.prize, half: SIMD2(repeating: 4.5), also: ["a " + what, "fuel " + what])) }
        }
        return all
    }
    /// What the thing it blew up is called once it is gone.
    func gone(_ site: Site) -> String { site.theme == .island ? "The radar is gone." : site.theme == .battery ? "The gun is gone." : site.theme == .railyard ? "The wagons burn." : "It is gone." }
    /// Time has run out on the team: the theatre's verdict.
    package mutating func timeout(to side: Int) {
        guard victor == nil else { return }
        (victor, ended, phase) = (side, "time ran out on the team", .over)
    }
}
