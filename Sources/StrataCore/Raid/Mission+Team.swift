import simd

// What a team is made of, and what it means to do.
extension Mission {
    /// How an element gets into the house: by a door, a window, a hole it blows in a wall, down ropes into the stairwell; or not at all, if what it is after stands
    /// in the open. `edge`: a cell twice, and one more for its west edge. `stack`: where it forms up outside. `from`: which of the ways to the place it comes by.
    package struct Entry: Codable {
        package enum Kind: UInt8, Codable { case door, window, wall, roof, open }
        /// What it goes in for: to get to what the team has come for; to hold the way in behind those who do; to keep whoever is elsewhere from coming to
        /// help (`watch`: the door or the gate they would come by); or to wait until it is needed.
        package enum Job: UInt8, Codable { case strike, hold, contain, reserve }
        package var kind: Kind, door = -1, edge = -1, room = -1, stack: SIMD2<Float>, from = 0, name: String, job = Job.strike, watch = SIMD2<Float>()
    }
    /// A plan: how each element goes in, and whether the lights go out first. And what the leader made of it: how often it came off in his head, at what cost.
    package struct Gambit: Codable {
        package var name: String, entries: [Entry], cut: Bool, odds: Float = 0, cost: Float = 0
        /// As somebody would say it.
        var said: String {
            let by = entries.map { "the " + $0.name.lowercased() }
            switch name {
            case "ONE DOOR", "A WINDOW": return "By \(by[0])"
            case "TWO DOORS": return by[0] == by[1] ? "By both \(by[0].dropFirst(4))s at once" : "By \(by[0]) and \(by[1]) at once"
            case "THE WALL": return "Through \(by[0])"
            case "THE ROOF": return "From the roof"
            case "ONE WAY IN": return "From one side"
            case "FROM TWO SIDES": return "From two sides"
            default: return "On foot"
            }
        }
        static func plain(_ site: Site, _ m: Mission) -> Gambit { m.options(site).first ?? Gambit(name: "ON FOOT", entries: [Entry(kind: .open, stack: site.near(site.prize, room: -1), name: "IN")], cut: false) }
    }
    /// Four or so of the team who move, cover and go through doors as one. Colour 7 is the marksmen's.
    package struct Element: Codable {
        package enum Task: UInt8, Codable { case lands, creeps, stacks, waits, enters, clears, chases, secures, leaves, watches, holds }
        package static let names = ["RED", "BLUE", "GOLD", "GREEN", "GREY", "BLACK", "ROSE", "WHITE"]
        package var men: [Int], colour: Int, task = Task.lands, entry: Entry, from: Int
        /// Its way to where it forms up, from where that begins, and how far along it each half has got; which half moves while the other covers.
        package var way: [SIMD2<Float>] = [], start = SIMD2<Float>(), fronts: [Float] = [0, 0], mover = 0
        /// The rooms it is to go through, the one it is at, the door it is at, how far it has got with that, and since when it does what it does.
        package var rooms: [Int] = [], at = 0, door = -1, stage = 0, since = 0
        /// When it last got a room further.
        package var moved = 0
        /// Whether it has been told that nobody of it is left.
        package var spent = false
        /// Where it pulls its wounded back to, and where it leaves by.
        package var safe = SIMD2<Float>(), exit = SIMD2<Float>()
        package var name: String { Element.names[colour] }
    }
}

extension Mission {
    private func length(_ way: [SIMD2<Float>], from a: SIMD2<Float>) -> Float { way.reduce((a, Float(0))) { ($1, $0.1 + simd_distance($0.0, $1)) }.1 }
    /// The point `s` metres along a way that begins at `a`.
    private func point(_ way: [SIMD2<Float>], from a: SIMD2<Float>, at s: Float) -> SIMD2<Float> {
        var last = a, left = s
        for p in way { let d = simd_distance(last, p); if left <= d { return last + (p - last) * (d > 0 ? left / d : 0) }; left -= d; last = p }
        return last
    }
    package var leader: SIMD2<Float> { people.first { $0.side == 0 && $0.duty == Person.leader && $0.mode != .gone }?.at ?? people.first { $0.side == 0 && $0.able }?.at ?? prize }
    /// The gap an element goes through next, and the way through it.
    private func opening(_ site: Site, _ e: Element) -> (at: SIMD2<Float>, into: SIMD2<Float>) {
        if e.door >= 0 { let d = site.doors[e.door], r = e.at < e.rooms.count ? e.rooms[e.at] : d.b; return (d.at, d.through * (d.b == r ? 1 : -1)) }
        let c = e.entry.edge / 2, n_ = e.entry.edge & 1 == 0, at = SIMD2(Float(c % site.w), Float(c / site.w)) + (n_ ? SIMD2(0.5, 0) : SIMD2(0, 0.5))
        return (at, (n_ ? SIMD2(0, 1) : SIMD2(1, 0)) * (Int(site.room[c]) == e.entry.room ? 1 : -1))
    }
    /// Where each man ends up in a room he goes into: the first in the near corner, the second in the far one, the rest a step in on either side of the door,
    /// nobody in it. In a corridor two look each way down it.
    /// `ends`: in a corridor, at its two ends and looking down it, as whoever is to hold it does.
    private func corners(_ site: Site, _ r: Int, _ o: (at: SIMD2<Float>, into: SIMD2<Float>), _ count: Int, ends: Bool = false) -> [(SIMD2<Float>, SIMD2<Float>)] {
        let b = site.rooms[r].box, t = SIMD2(-o.into.y, o.into.x), mid = b.mid
        let lo = SIMD2(Float(b.x0) + 0.6, Float(b.y0) + 0.6), hi = SIMD2(Float(b.x1) - 0.6, Float(b.y1) - 0.6)
        func inside(_ p: SIMD2<Float>) -> SIMD2<Float> { site.near(simd_clamp(p, lo, hi), room: r) }
        let plus = max(simd_dot(hi - o.at, t), simd_dot(lo - o.at, t)), minus = -min(simd_dot(hi - o.at, t), simd_dot(lo - o.at, t)), near: Float = plus <= minus ? 1 : -1
        return (0..<count).map { j in
            let side = (j % 2 == 0 ? near : -near), base = o.at + o.into * 0.8
            if site.rooms[r].use == .corridor { let p = inside(base + t * side * (ends ? 60 - Float(j / 2) * 1.1 : 1.2 + Float(j / 2) * 1.1)); return (p, ends ? p - t * side * 20 : p + t * side * 20) }
            if j < 2 { let p = inside(base + t * side * 60); return (p, mid + (mid - p) * 0.6) }
            let p = inside(base + o.into * (0.6 + Float(j / 2) * 0.9) + t * side * 1.7)
            return (p, p + o.into * 8)
        }
    }

    /// The team takes up the plan: who goes with whom, by which way, to which door; and sets out.
    mutating func adopt(_ site: Site, _ s: Gambit) {
        let all = people.indices.filter { people[$0].side == 0 }, sharp = all.count >= 12 && !site.perches.isEmpty ? 2 : 0, each = max((all.count - sharp) / s.entries.count, 1)
        var men = all[...]
        elements = []
        for (k, entry) in s.entries.enumerated() {
            let take = k == s.entries.count - 1 ? men.count - sharp : each
            var e = Element(men: Array(men.prefix(take)), colour: k, entry: entry, from: entry.from)
            men = men.dropFirst(take)
            if entry.room >= 0, site.goal >= 0 {
                e.rooms = site.route(from: entry.room, to: site.goal)
                // Whoever holds the way in goes as far as the first corridor, and stays there.
                if entry.job == .hold { e.rooms = Array(e.rooms.prefix((e.rooms.firstIndex { site.rooms[$0].use == .corridor } ?? 0) + 1)) }
            }
            for (j, i) in e.men.enumerated() { (people[i].unit, people[i].duty) = (k, j == e.men.count - 1 ? Person.breacher : k == 0 && j == 1 ? Person.leader : 0) }
            elements.append(e)
        }
        if sharp > 0 {
            let from = site.ways.indices.min { simd_distance(site.ways[$0], site.perches[0]) < simd_distance(site.ways[$1], site.perches[0]) }!
            for i in men { (people[i].unit, people[i].duty) = (elements.count, Person.marksman) }
            elements.append(Element(men: Array(men), colour: 7, entry: Entry(kind: .open, stack: site.perches[0], from: from, name: "OVERWATCH"), from: from))
        }
        // The lights go out only if somebody is at the mains to put them out: two men, from whichever team that is not to go for the room itself has most.
        cut = false
        if s.cut, let mains = site.mains, let donor = elements.indices.filter({ elements[$0].colour != 7 && elements[$0].entry.job != .strike && elements[$0].men.count >= 4 }).max(by: { (elements[$0].men.count, -$0) < (elements[$1].men.count, -$1) }) {
            let two = Array(elements[donor].men.suffix(2)), from = site.ways.indices.min { simd_distance(site.ways[$0], mains) < simd_distance(site.ways[$1], mains) }!
            elements[donor].men.removeLast(2)
            for i in two { (people[i].unit, people[i].duty) = (elements.count, 0) }
            elements.append(Element(men: two, colour: 6, entry: Entry(kind: .open, stack: site.near(mains, room: -1), from: from, name: "THE MAINS", job: .contain, watch: site.rooms[0].box.mid), from: from))
            cut = true
        }
        for (k, e) in elements.enumerated() {
            if e.entry.kind == .roof, kit.air { continue }
            if site.rims[e.from] != site.ways[e.from] { craft.append(Vehicle(role: .boat, craft: Craft.dinghy.rawValue, side: 0, at: site.rims[e.from], head: simd_normalize(site.ways[e.from] - site.rims[e.from]), path: [site.ways[e.from]], speed: 3.4, unit: k)) }
            else { land(site, k) }
            if kit.scouts, e.colour != 7, e.entry.room >= 0 { craft.append(Vehicle(role: .scout, craft: Craft.quadcopter.rawValue, side: 0, at: site.ways[e.from], speed: 7, lift: 1.5, unit: k)) }
        }
    }
    /// An element's men stand on the ground it came to, and its way to its door is found.
    private mutating func land(_ site: Site, _ k: Int) {
        let from = site.ways[elements[k].from]
        for (j, i) in elements[k].men.enumerated() {
            let a = Float(j) * 1.3 + Float(k), at = site.near(from + SIMD2(cos(a), sin(a)) * (0.6 + 0.5 * Float(j)), room: -1)
            (people[i].mode, people[i].at, people[i].dest, people[i].home, people[i].face) = (.stands, at, at, at, simd_normalize(elements[k].entry.stack - at + 1e-3))
        }
        elements[k].way = site.way(from: from, to: elements[k].entry.stack, north, west, dear: dear, door: 9, over: 8)
        if elements[k].way.isEmpty { elements[k].way = [elements[k].entry.stack] }
        (elements[k].task, elements[k].since, elements[k].start) = (.creeps, n, from)
    }

    /// What the leader does of his own accord: calls the mark once everybody is where he should be, and calls it off if too few are left to go on.
    mutating func command(_ site: Site) {
        guard victor == nil else { return }
        if phase == .approach {
            let going = elements.filter { $0.colour != 7 }, set = going.filter { $0.task == .waits || ($0.entry.kind == .roof && $0.task == .lands) }.count, any = going.contains { $0.task == .waits }
            if mark == nil, (set == going.count || alarmed || n > Mission.sets + 5400) && any || n > Mission.sets + 7000 {
                mark = n + (elements.contains { $0.entry.kind == .roof && $0.task == .lands } ? 200 : 100)
                say("STAND BY. STAND BY.", from: leader, to: prize, rank: 0)
                // Only if it is so: every team at its place, and nobody the wiser.
                if set == going.count, !alarmed, alarm == nil { tell("All are in place.", weight: 6) }
            }
            // Found out before it is ready: there is no more waiting for anybody, it is now or not at all.
            if mark.map({ $0 > n + 20 }) ?? true, people.contains(where: { $0.side == 1 && $0.mode == .fights && $0.foe >= 0 && $0.able }) {
                mark = n + 20
                say("COMPROMISED. GO NOW.", from: leader, to: prize, rank: 0, takes: 20)
                rushed = true
                let dark = cut && power && elements.contains { $0.colour == 6 && $0.men.contains { people[$0].able && simd_distance(people[$0].at, site.mains ?? .zero) < 3.5 } }
                tell("They have seen us.", then: dark ? "We go now. Lights out." : "We go now.", weight: 9, who: people.firstIndex { $0.side == 1 && $0.mode == .fights && $0.foe >= 0 && $0.able })
            }
            if let m = mark, n >= m {
                phase = .assault
                for k in elements.indices { elements[k].moved = n }
                say("MARK.", from: leader, to: prize, rank: 0, takes: 20)
                let dark = darken(site)
                if !rushed { if dark { tell("The power is out.", then: "They go in.", weight: 9) } else { tell("They go in.", weight: 9, voice: .says) } }
            }
        }
        // Lights that were still on when it began go out as soon as the two men get to the mains.
        if phase >= .assault, phase < .over, mark.map({ n > $0 }) ?? false, darken(site) { tell("The power is out.", weight: 8) }
        let fit = people.reduce(0) { $0 + ($1.side == 0 && $1.able ? 1 : 0) }, all = people.reduce(0) { $0 + ($1.side == 0 ? 1 : 0) }
        guard phase == .assault, secured == nil else { return }
        if fit * 10 < all * 3 || fit < 2 { say("ABORT. ABORT.", from: leader, to: site.lz, rank: 0); tell("Too few are left.", then: "We pull out.", weight: 9); withdraw(site); return }
        // Things are not going as he meant them to: those who were to go for it are spent, or have been held up for most of a minute. He thinks again, which
        // takes him a moment, and says what is to be done. `choices`: an element that takes over, -1 to call it off, -3 to carry on.
        func strength(_ e: Element) -> Int { e.men.reduce(0) { $0 + (people[$1].able ? 1 : 0) } }
        // The marksmen on their perch are not among those who go for it.
        let spent = !elements.contains { $0.entry.job == .strike && $0.colour != 7 && strength($0) > 1 }, stuck = !spent && elements.contains { $0.entry.job == .strike && $0.colour != 7 && strength($0) > 0 && n > $0.moved + 1500 && ($0.task == .stacks || $0.task == .enters || $0.task == .clears || $0.task == .chases) }
        if wonders == nil, spent || stuck {
            choices = Array(elements.indices.filter { elements[$0].entry.job != .strike && elements[$0].colour != 7 && strength(elements[$0]) > 2 }.sorted { (strength(elements[$0]), -$0) > (strength(elements[$1]), -$1) }.prefix(2)) + (stuck ? [-3, -1] : [-1])
            if dreamt { act(site, stuck ? -3 : choices[0]) } else { wonders = n; say("WAIT ONE.", from: leader, to: prize, rank: 0) }
        } else if let w = wonders, n >= w + 90 {
            let choice = choices[min(answer ?? 0, choices.count - 1)]
            (wonders, answer, choices) = (nil, nil, [])
            act(site, choice)
        }
    }
    /// What he settles on.
    mutating func act(_ site: Site, _ choice: Int) {
        for k in elements.indices where elements[k].entry.job == .strike { elements[k].moved = n }
        let cause = elements.contains { e in e.entry.job == .strike && e.colour != 7 && e.men.reduce(0) { $0 + (people[$1].able ? 1 : 0) } > 1 } ? "They are held up." : "Those who went for it are down."
        if choice == -3 { say("CARRY ON.", from: leader, to: prize, rank: 0); tell(cause, then: "We go on.", weight: 9); return }
        guard choice >= 0, let first = elements.firstIndex(where: { $0.entry.job == .strike }) else { say("ABORT. ABORT.", from: leader, to: site.lz, rank: 0); tell(cause, then: "We pull out.", weight: 9); withdraw(site); return }
        let k = choice, held = elements[first].rooms.isEmpty ? -1 : elements[first].rooms[min(elements[first].at, elements[first].rooms.count - 1)]
        say("\(elements[k].name): TAKE OVER FROM \(elements[first].name).", from: leader, to: elements[first].entry.stack, rank: 0)
        tell(cause, then: "Team \(Mission.number(k + 1)) takes over.", weight: 9)
        var entry = elements[first].entry
        entry.name = elements[k].entry.name
        (elements[first].entry.job, elements[k].entry, elements[k].moved) = (.hold, entry, n)
        // By the door it stands at, if it is in the house already, and not through the room the others could not get through; else from where they set out.
        let here = elements[k].men.first { people[$0].able }.map { site.roomAt(people[$0].at) } ?? -1
        var rooms = here >= 0 && site.goal >= 0 && elements[k].task == .holds ? site.route(from: here, to: site.goal, barred: held >= 0 && held != here && held != site.goal ? [held] : []) : []
        if rooms.count < 2, here >= 0, site.goal >= 0, elements[k].task == .holds { rooms = site.route(from: here, to: site.goal) }
        if rooms.count > 1, let d = site.door(between: rooms[0], and: rooms[1]) {
            (elements[k].rooms, elements[k].at, elements[k].door, elements[k].stage, elements[k].task, elements[k].since) = (rooms, 1, d, 0, .stacks, n)
        } else if entry.kind == .open { (elements[k].task, elements[k].since) = (.chases, n) } else {
            elements[k].rooms = entry.room >= 0 && site.goal >= 0 ? site.route(from: entry.room, to: site.goal) : []
            let from = elements[k].men.first { people[$0].able }.map { people[$0].at } ?? entry.stack
            (elements[k].way, elements[k].start, elements[k].fronts, elements[k].at, elements[k].task, elements[k].since) = (site.way(from: from, to: entry.stack, north, west, over: 8), from, [0, 0], 0, .creeps, n)
        }
    }
    /// The mains are cut, if they are still on and one of the two men sent there stands at them.
    private mutating func darken(_ site: Site) -> Bool {
        guard cut, power, let at = site.mains, elements.contains(where: { $0.colour == 6 && $0.men.contains { people[$0].able && simd_distance(people[$0].at, at) < 3.5 } }) else { return false }
        power = false
        bangs.append(Bang(at: at, born: n, kind: .mains))
        noise(site, .breach, at: at, reach: 30, loud: false, power: 0.5)
        return true
    }
    /// Everybody out, by the way each element came or by air.
    mutating func withdraw(_ site: Site) {
        (phase, called, escort) = (.out, n, elements.firstIndex { $0.task == .secures } ?? -1)
        var air = false
        // A helicopter that has not yet put its men down takes them home again.
        for c in craft.indices where craft[c].role == .lift && craft[c].state >= 3 { (craft[c].state, craft[c].path) = (2, [craft[c].at + simd_normalize(craft[c].at - site.size / 2 + 1e-3) * simd_length(site.size)]) }
        for k in elements.indices {
            let boat = site.rims[elements[k].from] != site.ways[elements[k].from]
            elements[k].exit = boat ? site.ways[elements[k].from] : kit.air ? site.lz : site.rims[elements[k].from]
            if !boat, kit.air { air = true }
            (elements[k].task, elements[k].since) = (.leaves, n + (escort >= 0 ? 0 : 45 * k))
        }
        if air {
            let rim = site.lz + simd_normalize(site.lz - site.size / 2 + 1e-3) * simd_length(site.size) * 0.7
            craft.append(Vehicle(role: .lift, craft: Craft.liftHelicopter.rawValue, side: 0, at: rim, head: simd_normalize(site.lz - rim), path: [site.lz], speed: 9, lift: 40))
            say("LIFT INBOUND.", from: rim, to: leader, rank: 0, up: true)
        }
    }

    /// What one element does with this tick.
    mutating func direct(_ site: Site, _ k: Int) {
        var e = elements[k]
        defer { elements[k] = e }
        let fit = e.men.filter { people[$0].able }, hot = alarmed || phase >= .assault
        // A team of which nobody is left standing is told of, once.
        if fit.isEmpty, !e.spent, e.task != .lands, !e.men.isEmpty, !e.men.contains(where: { people[$0].mode == .gone }), let fallen = e.men.first {
            e.spent = true
            tell("Team \(Mission.number(k + 1)) is lost.", weight: 8, about: people[fallen].at)
        }
        guard e.task == .lands || !fit.isEmpty else { return }
        // A man who is hit is pulled out of the fire by the last of those still standing, back to where the element last formed up.
        var busy: [Int] = []
        if e.task != .lands, e.task != .creeps, fit.count > 1 || e.task == .leaves {
            // load -2: one who could not be got to, and is left.
            for j in e.men where people[j].mode == .down && people[j].load != -2 && (!people[j].marked || e.task == .leaves) {
                if people[j].wait == 0, let m = fit.last(where: { i in people[i].load < 0 && !e.men.contains { people[$0].wait == i + 1 } && !people.contains { $0.mode == .led && $0.unit == i } }), e.task == .leaves ? simd_distance(people[m].at, people[j].at) < 10 : m != fit[0] {
                    (people[j].wait, people[j].work) = (m + 1, n + 600)
                }
                guard people[j].wait > 0 else { continue }
                let m = people[j].wait - 1
                guard people[m].able, n < people[j].work || people[m].load == j else { (people[j].wait, people[j].load) = (0, people[m].able ? -2 : -1); continue }
                busy.append(m)
                if people[m].load != j {
                    (people[m].dest, people[m].gait, people[m].crouch) = (people[j].at, 3, false)
                    if simd_distance(people[m].at, people[j].at) < 1.1 { people[m].load = j }
                } else if e.task != .leaves {
                    people[m].dest = e.safe
                    if simd_distance(people[m].at, e.safe) < 1 { (people[m].load, people[j].marked, people[j].wait) = (-1, true, 0) }
                } else { busy.removeLast() }
            }
        }
        func order(_ i: Int, to: SIMD2<Float>, gait: Float, crouch: Bool = false, look: SIMD2<Float>? = nil) {
            if busy.contains(i) { return }
            (people[i].dest, people[i].gait, people[i].crouch, people[i].look) = (to, gait, crouch, look)
        }
        switch e.task {
        case .lands:
            if e.entry.kind == .roof, kit.air {
                // Down the ropes into the stairwell, one after another, as the mark is called.
                let over = site.rooms[e.entry.room].box.mid
                guard let c = craft.firstIndex(where: { $0.role == .lift && $0.unit == k && $0.state == 4 }) else {
                    if let m = mark, n >= m - 160, !craft.contains(where: { $0.role == .lift && $0.unit == k }) {
                        let rim = over + simd_normalize(over - site.size / 2 + 1e-3) * simd_length(site.size) * 0.7
                        craft.append(Vehicle(role: .lift, craft: Craft.liftHelicopter.rawValue, side: 0, at: rim, head: simd_normalize(over - rim), path: [over], speed: simd_distance(rim, over) / 5, lift: 40, state: 3, unit: k))
                    }
                    return
                }
                let down = min((n - craft[c].until) / 12 + 1, e.men.count), spots = corners(site, e.entry.room, (over, SIMD2(0, 0.01)), e.men.count)
                for (j, i) in e.men.prefix(down).enumerated() where people[i].mode == .gone { (people[i].mode, people[i].at, people[i].dest, people[i].look, people[i].gait) = (.stands, site.near(over + SIMD2(Float(j % 2), Float(j / 2)) - 0.5, room: e.entry.room), spots[j].0, spots[j].1, 3) }
                if down == e.men.count { (craft[c].state, craft[c].path, e.task, e.since, e.safe) = (2, [over + simd_normalize(over - site.size / 2 + 1e-3) * simd_length(site.size)], .clears, n, over) }
            } else if let c = craft.firstIndex(where: { $0.role == .boat && $0.unit == k }), craft[c].state == 1 { elements[k] = e; land(site, k); e = elements[k] }
        case .creeps:
            // Far from any guard it knows of, all of it together and quickly: the whole way is to take half a minute, not two. Near them by bounds: one half goes on
            // while the other kneels and covers, and then the other. Once it is all in the open, at a run.
            let total = length(e.way, from: e.start), home = site.rooms.isEmpty ? prize : site.rooms[0].box.mid, lead = point(e.way, from: e.start, at: max(e.fronts[0], e.fronts[1]))
            let far = !people.contains { $0.side == 1 && $0.known && $0.able && simd_distance($0.at, lead) < 26 }
            func slot(_ j: Int) -> SIMD2<Float> { point(e.way, from: e.start, at: max(e.fronts[j % 2] - 1.2 * Float(j / 2), 0)) }
            if hot { e.fronts = [total, total - 0.6] }
            let there = fit.enumerated().allSatisfy { !far && $0.offset % 2 != e.mover || simd_distance(people[$0.element].at, people[$0.element].dest) < (far ? 3 : 0.8) }
            if !hot, there, n > e.since + (far ? 0 : 20) {
                let next = 1 - e.mover, to = min(max(e.fronts[0], e.fronts[1]) + (far ? 5 : 7), total), goal = point(e.way, from: e.start, at: to)
                // Not into a sentry's eyes: it waits for them to pass, and if they do not, he is to be taken.
                let watcher = people.indices.first { let g = people[$0]; return g.side == 1 && g.known && g.able && simd_distance(g.at, goal) < 20 && simd_dot(simd_normalize(goal - g.at + 1e-4), g.face) > 0.5 && site.clear(g.at, goal, north, west) }
                // He is to be taken if he is alone; if he is not, it lies still and lets them pass, for as long as that takes within reason.
                if let watcher, n < e.since + (alone(site, watcher) ? 200 : 360) {
                    if n > e.since + 60, alone(site, watcher) { people[watcher].marked = true }
                    // Why they lie still is said, once.
                    if !halted, n > e.since + 40 { halted = true; tell(people[watcher].duty == Site.Post.Duty.patrol.rawValue ? "Wait. The patrol first." : "Wait. A sentry looks this way.", weight: 6, about: people[watcher].at, who: watcher) }
                } else if e.fronts[next] < total || e.fronts[e.mover] < total { if far { e.fronts = [to, max(to - 0.6, 0)] } else { e.fronts[next] = to }; (e.mover, e.since) = (next, n) }
            }
            for (j, i) in fit.enumerated() {
                let moving = hot || far || j % 2 == e.mover
                order(i, to: site.near(slot(j), room: site.roomAt(slot(j))), gait: hot ? 3.2 : far ? 2.6 : 2.4, crouch: !moving, look: moving ? nil : home)
            }
            if e.fronts[0] >= total, e.fronts[1] >= total - 1, fit.allSatisfy({ simd_distance(people[$0].at, e.entry.stack) < 5 }) || n > e.since + 300 {
                if e.entry.kind == .open { (e.task, e.since) = (e.colour == 7 ? .watches : .waits, n) } else { (e.task, e.since, e.door, e.stage, e.safe) = (.stacks, n, e.entry.door, 0, e.entry.stack) }
            }
        case .stacks:
            // Either side of the door, close to the wall, out of whatever comes through it.
            let o = opening(site, e), back = o.at - o.into * 0.7, t = SIMD2(-o.into.y, o.into.x), here = site.roomAt(back)
            var set = true
            for (j, i) in fit.enumerated() {
                var spot = back + t * (j % 2 == 0 ? 1 : -1) * (0.9 + 0.75 * Float(j / 2))
                if site.roomAt(spot) != here || !site.free(site.cell(spot)) || !site.clear(back, spot, north, west, walk: true) { spot = site.near(back - o.into * (0.8 + 0.8 * Float(j)), room: here) }
                order(i, to: spot, gait: hot ? 3 : 1.6, look: o.at)
                if simd_distance(people[i].at, spot) > 0.5 { set = false }
            }
            if set || n > e.since + 300 {
                if e.at == 0, e.entry.kind != .roof, phase < .assault { e.task = .waits; say("\(e.name) IN POSITION.", from: o.at, to: leader, up: true) } else { (e.task, e.since, e.stage) = (.enters, n + 50 + dice.below(40), 0) }
            }
        case .waits:
            for i in fit { people[i].crouch = e.entry.kind == .open }
            guard phase >= .assault else { break }
            if e.entry.kind == .open { (e.task, e.since) = (site.goal < 0 && e.entry.job == .strike ? .chases : .holds, n); break }
            // The reserve goes in once those ahead of it have lost every other man, or have been at it for most of a minute.
            if e.entry.job == .reserve {
                guard secured == nil, let m = mark, n > m + 1500 || elements.contains(where: { $0.entry.job == .strike && $0.men.filter { people[$0].able }.count * 2 <= $0.men.count }) else { break }
                say("\(e.name): GO.", from: leader, to: e.entry.stack, rank: 0)
            }
            (e.task, e.since, e.stage) = (.enters, n + 6 * k, 0)
        case .enters:
            guard n >= e.since else { break }
            let o = opening(site, e), r = e.rooms.isEmpty ? e.entry.room : e.rooms[min(e.at, e.rooms.count - 1)]
            if e.stage == 0 {
                e.stage = 1
                let c = Int(o.at.y) * site.w + Int(o.at.x), north_ = o.into.x == 0
                if e.door >= 0 {
                    // A charge on an outer door that is shut; a boot to one inside.
                    if doors[e.door] == 0 {
                        if e.at == 0 { doors[e.door] = 2; spent[0] += Purse[era].bomb; bangs.append(Bang(at: o.at, born: n, kind: .charge)); noise(site, .breach, at: o.at, reach: 150, loud: true) } else { noise(site, .crash, at: o.at, reach: 18, loud: false, power: 0.5) }
                        open(site, cell: c, north: north_)
                    }
                } else {
                    open(site, cell: c, north: north_)
                    if e.entry.kind == .wall { spent[0] += Purse[era].bomb; bangs.append(Bang(at: o.at, born: n, kind: .charge)); noise(site, .breach, at: o.at, reach: 200, loud: true) } else { noise(site, .crash, at: o.at, reach: 25, loud: false, power: 0.6) }
                }
                traces.append(Trace(at: o.at, born: n, kind: 0))
                // A flashbang ahead of them wherever somebody is known to be, and always into the room it is all about.
                if r == site.goal || people.contains(where: { $0.hostile && $0.known && site.roomAt($0.at) == r }) {
                    let at = site.near(o.at + o.into * 2.5, room: r)
                    bangs.append(Bang(at: at, born: n, kind: .flash))
                    traces.append(Trace(at: at, born: n, kind: 1))
                    noise(site, .blast, at: at, reach: 120, loud: true, power: 0.7)
                    for j in people.indices where people[j].side != 0 && site.roomAt(people[j].at) == r && simd_distance(people[j].at, at) < 9 && site.clear(at, people[j].at, north, west) { people[j].stun = n + 60 + dice.below(70) }
                }
            }
            let spots = corners(site, r, o, fit.count, ends: e.entry.job == .hold), gone = (n - e.since - 6) / 9
            for (j, i) in fit.enumerated() where j <= gone { order(i, to: spots[j].0, gait: 2.2, look: spots[j].1) }
            if gone >= fit.count - 1 { (e.task, e.since) = (.clears, n) }
        case .clears:
            let r = e.rooms.isEmpty ? e.entry.room : e.rooms[min(e.at, e.rooms.count - 1)], foes = people.indices.filter { people[$0].hostile && site.roomAt(people[$0].at) == r }
            // If whoever is in here keeps out of sight, the first man goes and finds him.
            if let f = foes.first, n > e.since + 90, !fit.contains(where: { people[$0].foe >= 0 }) { order(fit[0], to: site.near(people[f].at, room: r), gait: 2, look: people[f].at) }
            // In the room it is all about nobody is left standing with a gun: all of them go for him.
            if r == site.goal, let f = foes.first, n > e.since + 150 { for i in fit { order(i, to: site.near(people[f].at, room: r), gait: 2, look: people[f].at) } }
            guard foes.isEmpty ? n > e.since + 60 && (fit.allSatisfy({ simd_distance(people[$0].at, people[$0].dest) < 1 }) || n > e.since + 150) : r != site.goal && n > e.since + 600 else { break }
            e.moved = n
            if cleared[r] == 0 { (cleared[r], when[r]) = (Int16(e.colour + 1), Int32(n)); say("CLEAR.", from: site.rooms[r].box.mid, to: leader, up: true, takes: 25) }
            if r == site.goal, secured == nil { (e.task, e.since) = (.secures, n); reached(site); break }
            e.at += 1
            guard e.at < e.rooms.count, secured == nil, !(e.rooms[e.at] == site.goal && cleared[site.goal] != 0), let d = site.door(between: r, and: e.rooms[e.at]) else { (e.task, e.since) = (.holds, n); break }
            (e.task, e.since, e.door, e.stage, e.safe) = (.stacks, n, d, 0, people[fit[0]].at)
        case .chases:
            for (j, i) in fit.enumerated() { let a = Float(j) * 1.6; order(i, to: site.near(prize + SIMD2(cos(a), sin(a)) * 1.6, room: site.roomAt(prize)), gait: 3, look: prize + SIMD2(cos(a), sin(a)) * 12) }
            if fit.contains(where: { simd_distance(people[$0].at, prize) < 3 || (n > e.since + 1500 && simd_distance(people[$0].at, prize) < 9) }) { (e.task, e.since, e.safe) = (.secures, n, people[fit[0]].at); reached(site) }
        case .secures:
            for i in fit { people[i].crouch = true }
            guard n > e.since + [Site.Aim.hostages: 240, .capture: 180, .papers: 480, .demolish: 480][aim]!, secured == nil else { break }
            secured = n
            say(aim == .hostages ? "PACKAGE SECURE." : aim == .capture ? "TARGET IN HAND." : aim == .papers ? "PAPERS IN HAND." : "CHARGES SET.", from: prize, to: leader, up: true)
            tell(aim == .hostages ? "They have them." : aim == .capture ? "They have him." : aim == .papers ? "They have the papers." : "The charges are set.", then: "Now out.", weight: 9)
            for (j, h) in people.indices.filter({ people[$0].side == 2 && people[$0].mode == .bound && simd_distance(people[$0].at, prize) < 12 }).enumerated() { (people[h].mode, people[h].unit) = (.led, fit[min(1 + j % max(fit.count - 1, 1), fit.count - 1)]) }
            if aim == .demolish { fuse = n + 600 }
            elements[k] = e
            withdraw(site)
            e = elements[k]
        case .leaves:
            guard n >= e.since else { break }
            // Out in order. Those who have what they came for go first, with it in their middle; whoever is in the house holds it until they are out of doors, and
            // then follows as their rear; whoever lies outside, at the mains, before the barracks or on his perch, covers that and goes as soon as they are clear of the place.
            let with = people.first { $0.side == 2 && $0.mode == .led && people[$0.unit].side == 0 }.map { people[$0.unit].unit } ?? escort
            if with >= 0, k != with, n < (called ?? n) + 1500 {
                let first = elements[with].men.filter { people[$0].able }
                let free = fit.contains { site.roomAt(people[$0].at) >= 0 } ? first.allSatisfy { site.roomAt(people[$0].at) < 0 } : first.allSatisfy { simd_distance(people[$0].at, site.prize) > 14 && site.roomAt(people[$0].at) < 0 }
                if !free { for i in fit where !busy.contains(i) { (people[i].crouch, people[i].look) = (true, people[i].foe >= 0 ? nil : contact ?? prize) }; break }
            }
            // To where they are fetched; and aboard, once whatever fetches them is there.
            let foot = site.rims[e.from] == site.ways[e.from] && !kit.air, ready = fetched(site, e)
            // Nobody goes aboard before those they came for, unless these are too long in coming.
            let awaited = people.contains { $0.side == 2 && $0.mode == .led && simd_distance($0.at, e.exit) > 9 } && n < (called ?? n) + 2400
            for (j, i) in fit.enumerated() {
                let a = Float(j) * 1.1 + Float(k), spot = site.near(e.exit + SIMD2(cos(a), sin(a)) * (foot ? 0.5 : 3 + 0.7 * Float(k)), room: -1), near = simd_distance(people[i].at, spot) < 2.5 || simd_distance(people[i].at, e.exit) < 4
                // Whoever is to lead somebody goes to him first, and then no faster than he can follow.
                let mine = people.first { $0.side == 2 && $0.mode == .led && $0.unit == i }
                // He waits for him where he is, and goes back for him only if he has lost him.
                if let mine, simd_distance(mine.at, people[i].at) > 3 { order(i, to: simd_distance(mine.at, people[i].at) > 6 ? site.near(mine.at, room: site.roomAt(mine.at)) : people[i].at, gait: 3, look: mine.at); continue }
                order(i, to: people[i].load >= 0 || !busy.contains(i) ? spot : people[i].dest, gait: mine != nil ? 2.3 : 3, crouch: near, look: near ? prize : nil)
                if people[i].load >= 0 { people[i].dest = spot }
                guard near, ready, !awaited || people[i].load >= 0, !busy.contains(i) || people[i].load >= 0 else { continue }
                if people[i].load >= 0 { people[people[i].load].mode = .gone; left += 1 }
                (people[i].mode, people[i].load) = (.gone, -1)
                left += 1
            }
        case .watches, .holds:
            for i in fit { order(i, to: people[i].dest, gait: 1.6, crouch: true, look: people[i].foe >= 0 ? nil : e.entry.job == .contain ? e.entry.watch : contact ?? prize) }
        }
    }

    /// Whether what is to fetch an element is where it is fetched.
    private func fetched(_ site: Site, _ e: Element) -> Bool {
        site.rims[e.from] == site.ways[e.from] && !kit.air || craft.contains { $0.state == 1 && ($0.role == .lift || ($0.role == .boat && simd_distance($0.at, e.exit) < 6)) }
    }
    /// Those who are led keep behind whoever leads them, and go aboard with him. If he falls, they stay where they are until the nearest man still standing has come for them.
    mutating func shepherd(_ site: Site) {
        for h in people.indices where people[h].side == 2 && people[h].mode == .led && people[people[h].unit].side == 0 {
            if !outside, site.roomAt(people[h].at) < 0 { outside = true; tell(aim == .hostages ? "The first hostage is out." : "He is out.", weight: 9) }
            var l = people[h].unit
            if people[l].mode == .gone { people[h].mode = .gone; saved += 1; continue }
            if !people[l].able {
                guard let other = people.indices.filter({ people[$0].side == 0 && people[$0].able }).min(by: { (simd_distance(people[$0].at, people[h].at), $0) < (simd_distance(people[$1].at, people[h].at), $1) }) else { people[h].dest = people[h].at; continue }
                (people[h].unit, l) = (other, other)
            }
            let e = elements[people[l].unit]
            if e.task == .leaves, fetched(site, e), simd_distance(people[h].at, e.exit) < 6, simd_distance(people[l].at, e.exit) < 9 { people[h].mode = .gone; saved += 1; continue }
            // Straight to whoever leads him, and a step short of him: a place behind his back is on the other side of him whenever he turns round.
            let far = simd_distance(people[h].at, people[l].at)
            (people[h].dest, people[h].gait) = (far < 7 && far > 1.3 ? people[l].at : people[h].at, 2.6)
        }
        // Each of those it came for is told as he goes aboard.
        if saved > aboard {
            aboard = saved
            let all = people.reduce(0) { $0 + ($1.side == 2 ? 1 : 0) }
            tell(aim != .hostages ? "He is aboard." : saved == all ? (all == 1 ? "The hostage is aboard." : all == 2 ? "Both are aboard." : "All \(Mission.number(all)) are aboard.") : "\(Mission.capital(Mission.number(saved))) of \(Mission.number(all)) aboard.", weight: 9)
        }
    }
}
