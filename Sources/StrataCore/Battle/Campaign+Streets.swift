import simd

// How a building is taken. One that commands something is worth having: a bridge, the square, the station, a crossroads. Nobody shells it, for it is wanted, and a burning house is
// nobody's. First it is cut off: small teams go round it by the yards and take windows from which they see its back and the street behind, so that nobody gets in to help or out to
// escape. Then their machine gun and a tank keep the heads of those inside down while smoke hides the street. The doors are watched, so engineers make another where nobody looks.
// Through that goes a storm group, and takes it a room at a time behind its grenades; a second follows. Whoever has the last room goes to the far windows, and what the building
// looks down on is his. It fails as often as not: by a street without smoke, a gap in the ring, or a stout garrison that throws the first group out again.
extension Campaign {
    package enum Part: Int, Codable { case ring, gun, tank, sapper, first, second, windows, inside, help, bolts, escort, back, cover, leave }

    /// Few men on either side: two squads in every building that matters, and behind it whoever could be sent to take another.
    static func quarters(_ field: Field, _ sides: Int, seed: UInt32) -> (Campaign, [([Unit], [(units: Range<Int>, horse: Bool, phantom: Bool)])]) {
        let set = field.setting!, era = field.engagement.era, mid = SIMD2<Float>(field.size) / 2
        // Each has as many as the other to begin with, those that lie nearest to him.
        let across = set.keeps.indices.sorted { simd_dot(set.keeps[$0].at - mid, field.camps[0].face) < simd_dot(set.keeps[$1].at - mid, field.camps[0].face) }
        var d = Dice(seed, 83), owners = [Int](repeating: 1, count: across.count)
        for k in across.prefix((across.count + d.below(2)) / 2) { owners[k] = 0 }
        var c = Campaign(held: [[owners]], most: 7 + d.below(2)), out: [([Unit], [(units: Range<Int>, horse: Bool, phantom: Bool)])] = []
        for s in 0..<sides {
            var units: [Unit] = [], parts: [(units: Range<Int>, horse: Bool, phantom: Bool)] = []
            let mine = owners.indices.filter { owners[$0] == s }, edge = mine.sorted { a, b in func far(_ k: Int) -> Float { owners.indices.filter { owners[$0] != s }.map { simd_distance(set.keeps[$0].at, set.keeps[k].at) }.min() ?? 0 }; return far(a) < far(b) }
            func raise(_ arm: Arm, _ men: Int, _ corps: Int, _ role: Role, _ keep: Int, _ n: Int = 0, _ part: Part? = nil) {
                guard let troop = era.troop(arm) ?? era.troop(.foot) else { return }
                units.append(Unit(side: s, corps: corps, troop: troop, men: men, first: 0, at: .zero, face: SIMD2(1, 0), shape: arm == .horse ? .line : .block))
                c.tasks.append(Task(role: role, sector: keep, of: s, line: -1, x: Float(n), back: 0, part: part))
            }
            for k in mine { raise(.foot, 5, 0, .front, k, 0, .windows); raise(.foot, 5, 0, .front, k, 1, .windows) }
            for k in edge { for n in 0..<2 { raise(.foot, 5, 0, .support, k, 10 + n) } }
            parts.append((0..<units.count, false, false))
            let first = units.count
            // Behind each of its buildings all that it takes to go for another.
            for k in edge {
                for n in 0..<6 { raise(.rangers, 4, 1, .reserve, k, 20 + n) }
                raise(era == .worldWar ? .rifles : .foot, 3, 1, .gun, k, 32)
                for n in 0..<4 { raise(.foot, 8, 1, .reserve, k, 40 + n) }
                raise(.horse, 1, 1, .reserve, k, 60)
            }
            parts.append((first..<units.count, false, false))
            out.append((units, parts))
        }
        return (c, out)
    }
}

/// Where everybody goes for one building, found from how it lies: `front` looks at what it commands.
struct Premises {
    let keep: Setting.Keep
    /// Where the storm groups gather, where the wall is opened and what room that leads to; the ends of the ring; the gun, the tank, the street behind and whoever may come by it.
    var start = SIMD2<Float>(), breach = SIMD2<Float>(), door = 0, ring: [SIMD2<Float>] = [], gun = SIMD2<Float>(), tank = SIMD2<Float>(), behind = SIMD2<Float>(), help = SIMD2<Float>()
    /// To which end of the building its wall is opened: -1 or 1, or 0 for its front door.
    var end: Float = 0
}
extension Setting.Keep {
    /// The middle of a room: rooms lie in two rows, that at the front first.
    func room(_ r: Int) -> SIMD2<Float> { at + way * ((Float(r % rooms) + 0.5) / Float(rooms) * 2 - 1) * half.x + front * (r < rooms ? 0.5 : -0.5) * half.y }
    var room: SIMD2<Float> { SIMD2(half.x / Float(rooms), half.y / 2) }
    func beside(_ r: Int) -> [Int] { [r % rooms > 0 ? r - 1 : -1, r % rooms < rooms - 1 ? r + 1 : -1, r < rooms ? r + rooms : r - rooms].filter { $0 >= 0 } }
    func holds(_ p: SIMD2<Float>, _ more: Float = 0) -> Bool { abs(simd_dot(p - at, way)) < half.x + more && abs(simd_dot(p - at, front)) < half.y + more }
    /// Whether it stands between two places.
    func bars(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool { !holds(a, 6) && !holds(b, 6) && (1..<16).contains { holds(simd_mix(a, b, SIMD2(repeating: Float($0) / 16)), 6) } }
    /// Where to go first from one place to another so as not to go through it: a corner of it, or straight on.
    func round(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> {
        guard bars(a, b) else { return b }
        let corners = [SIMD2<Float>(1, 1), SIMD2(1, -1), SIMD2(-1, 1), SIMD2(-1, -1)].map { c in at + way * (c.x * (half.x + 15)) + front * (c.y * (half.y + 15)) }
        func long(_ c: SIMD2<Float>) -> Float { simd_distance(a, c) + simd_distance(c, b) + (bars(a, c) ? 900 : 0) + (simd_distance(a, c) < 9 ? 900 : 0) }
        return corners.min { long($0) < long($1) }!
    }
    /// In which of its rooms a place lies; nil outside.
    func inside(_ p: SIMD2<Float>) -> Int? { guard holds(p) else { return nil }; return min(max(Int((simd_dot(p - at, way) / half.x + 1) / 2 * Float(rooms)), 0), rooms - 1) + (simd_dot(p - at, front) > 0 ? 0 : rooms) }
}

extension Command {
    private var set: Setting { field.setting! }
    private func owner(_ k: Int) -> Int { campaign!.held[0][0][k] }
    /// The house nearest to a place, to stand at a window of; the place itself if there is none about.
    private func window(_ p: SIMD2<Float>, but keep: Int, reach: Float = 46) -> SIMD2<Float> {
        var best = reach, at = p
        for (n, b) in set.buildings.enumerated() where n != keep && abs(b.at.x - p.x) < reach && abs(b.at.y - p.y) < reach && b.height > 9.5 { let d = simd_distance(b.at, p); if d < best { (best, at) = (d, b.at) } }
        return at
    }
    func approach(_ p: Campaign.Plan) -> Premises {
        let k = set.keeps[p.sector], w = k.way, n = k.front, h = k.half, e: Float = k.beside == nil ? (p.side == 0 ? 1 : -1) : k.end
        var a = Premises(keep: k)
        switch p.how {
        case .wall: (a.start, a.end, a.door) = (set.buildings[k.beside!].at, e, e > 0 ? 2 * k.rooms - 1 : k.rooms)
        case .side: (a.end, a.door) = (-e, e > 0 ? k.rooms : 2 * k.rooms - 1); a.start = window(k.at - w * e * (h.x + 46), but: k.house)
        default: (a.end, a.door, a.start) = (0, k.rooms / 2, window(k.at + n * (h.y + 66) - w * 12, but: k.house))
        }
        switch p.how {
        // From the air: there is nothing to be crossed.
        case .roof: (a.end, a.door) = (0, k.rooms + k.rooms / 2)
        // By a window at the back that nobody stands at.
        case .window:
            a.door = campaign?.attack.flatMap { $0.plan.sector == p.sector ? $0.door : nil } ?? 2 * k.rooms - 1
            a.start = window(k.at - n * (h.y + 60) + w * 20, but: k.house)
        default: break
        }
        a.breach = p.how == .roof ? k.room(a.door) : p.how == .window ? k.room(a.door) - n * h.y / 2 : a.end == 0 ? k.at + n * h.y + w * simd_dot(k.room(a.door) - k.at, w) : k.at + w * a.end * h.x + n * simd_dot(k.room(a.door) - k.at, n)
        let side: Float = a.end == 0 ? e : -a.end
        a.ring = [k.at - n * (h.y + 58) + w * (h.x + 4), k.at - n * (h.y + 58) - w * (h.x + 4), k.at + w * side * (h.x + 56)].map { window($0, but: k.house, reach: 34) }
        // Across the street from it; where a river is there, at the corner of it.
        a.gun = [k.at + n * (h.y + 64) + w * 20 * side, k.at + n * (h.y + 30) + w * side * (h.x + 60), k.at + n * (h.y + 30) - w * side * (h.x + 60), k.at + n * (h.y + 16) + w * 20 * side].first(where: dry).map { window($0, but: k.house) } ?? k.at + n * (h.y + 40)
        a.tank = k.at + n * (h.y + 25) + w * side * (h.x + 58)
        // Where a tank can stand.
        if !imagined { a.tank = drives.ways.stand[drives.ways.footing(a.tank)] }
        a.behind = k.at - n * (h.y + 84)
        a.help = window(k.at - n * (h.y + 128), but: k.house, reach: 60)
        return a
    }
    /// Somewhere to be when nothing is asked of him: at the windows of a building he holds, or in a house near by.
    func lodging(_ t: Campaign.Task) -> SIMD2<Float> {
        let k = set.keeps[max(t.sector, 0)], n = Int(t.x)
        if t.role == .front { return k.room(n % 2 == 0 ? 0 : k.rooms - 1) + k.front * k.half.y * 0.2 }
        // Some way behind it, for whoever goes round it goes through the houses near by.
        let a = Float(n) * 2.4, out = field.camps[t.of].face, p = k.at - out * (165 + Float(n % 5) * 24) + SIMD2(cos(a), sin(a)) * (20 + Float(n % 7) * 9)
        if n >= 60 { return street(simd_clamp(k.at - out * (190 + Float(n % 3) * 40), SIMD2(30, 30), SIMD2<Float>(field.size) - 30), from: k) }
        return window(simd_clamp(p, SIMD2(20, 20), SIMD2<Float>(field.size) - 20), but: k.house, reach: 60)
    }

    /// The place nearest to another where a tank can stand and that it can get to by the streets from before a building: not a yard with houses all round it.
    private func street(_ p: SIMD2<Float>, from k: Setting.Keep) -> SIMD2<Float> {
        guard !imagined else { return p }
        let ways = drives.ways, far = UnsafeMutablePointer<Float>.allocate(capacity: ways.stand.count)
        defer { far.deallocate() }
        drives.distances(to: k.at + k.front * (k.half.y + 26), into: far)
        return ways.stand.indices.filter { ways.stand[$0].x >= 0 && far[$0] < .infinity }.map { ways.stand[$0] }.min { simd_distance_squared($0, p) < simd_distance_squared($1, p) } ?? p
    }

    func cityOptions(_ side: Int) -> [Campaign.Plan] {
        let last = campaign!.tried.suffix(2).map(\.sector)
        // Near is what the third of his fit squads could be at soonest.
        let fit = units.indices.filter { units[$0].side == side && units[$0].men == 8 && campaign!.tasks[$0].role != .front && units[$0].report.men > 4.8 }.map { units[$0].report.at }
        func far(_ k: Int) -> Float { let d = fit.map { simd_distance($0, set.keeps[k].at) }.sorted(); return d.count > 2 ? d[2] : 9999 }
        let all = set.keeps.indices.filter { owner($0) == 1 - side }.sorted { far($0) < far($1) }, open = all.filter { !last.contains($0) }
        let sorts: [Campaign.How] = era == .drones ? [.wall, .side, .window] : era == .jets ? [.wall, .side, .roof] : [.wall, .side, .door]
        // Where one was thrown out before one need not go again: it can be brought down from afar, and nobody has it then.
        let hard = campaign!.repelled[side].last.map { k in owner(k) == 1 - side && all.count > 1 && !campaign!.tried.contains { $0.how == .fell } ? [Campaign.Plan(side: side, sector: k, how: .fell, ring: 2)] : [] } ?? []
        return hard + (open.isEmpty ? all : open).prefix(2).flatMap { k in sorts.filter { $0 != .wall || set.keeps[k].beside != nil }.flatMap { h in [3, 2].flatMap { r in [true, false].map { Campaign.Plan(side: side, sector: k, how: h, ring: r, smoke: $0) } } } }
            // The first of a day is made by the book.
            .filter { campaign!.count > 0 || $0.ring > 2 && $0.smoke && $0.how != .door && (sorts.count < 3 || [.worldWar].contains(era) || $0.how == sorts[2]) }
    }

    /// Who does what. Those of the building's garrison and whoever could come to help it are told too.
    func cityForm(_ p: Campaign.Plan) -> (waves: [[Int]], tanks: [Int]) {
        let a = approach(p), foe = 1 - p.side
        func pick(_ side: Int, _ arm: Arm, _ men: ClosedRange<Int>, _ many: Int, near q: SIMD2<Float>) -> [Int] {
            Array(units.indices.filter { units[$0].side == side && units[$0].arm == arm && men.contains(units[$0].men) && campaign!.tasks[$0].role != .front && units[$0].report.men > 0.6 * Float(units[$0].men) }
                .sorted { simd_distance_squared(units[$0].report.at, q) < simd_distance_squared(units[$1].report.at, q) }.prefix(many))
        }
        func give(_ list: [Int], _ part: Campaign.Part) -> [Int] { for (n, i) in list.enumerated() { campaign!.tasks[i] = Campaign.Task(role: .storm, sector: p.sector, of: units[i].side, line: -1, x: Float(n), back: 0, part: part) }; return list }
        let ring = give(pick(p.side, .rangers, 1...5, p.ring, near: a.keep.at), .ring), gun = give(pick(p.side, era == .worldWar ? .rifles : .foot, 3...3, 1, near: a.gun), .gun)
        var storm = p.how == .fell ? [] : pick(p.side, .foot, 8...8, 3, near: a.start)
        let sapper = give(pick(p.side, .rangers, 1...5, p.ring + 1, near: a.start).filter { !ring.contains($0) && ![.roof, .window, .fell].contains(p.how) }.prefix(1).map { $0 }, .sapper), first = give(Array(storm.prefix(1)), .first)
        storm.removeFirst(min(1, storm.count))
        let second = give(storm, .second)
        // A tank, if one is near enough by the streets, and men on foot beside it, if any are to be had.
        if !imagined { steer(p) }
        let tanks = give(p.how == .fell ? [] : pick(p.side, .horse, 1...1, 3, near: a.tank).filter { i in imagined ? simd_distance(units[i].report.at, a.tank) < 330 : staffs[p.side].far[0][drives.ways.footing(units[i].report.at)] < 330 }.prefix(1).map { $0 }, .tank)
        let escort = give(tanks.isEmpty || p.ring > 2 && p.smoke ? [] : pick(p.side, .rangers, 1...5, p.ring + 2, near: a.tank).filter { !ring.contains($0) && !sapper.contains($0) }.prefix(1).map { $0 }, .escort)
        // The other side's: whoever is in it, and a squad that will try to get in.
        for (n, i) in units.indices.filter({ units[$0].side == foe && campaign!.tasks[$0].role == .front && campaign!.tasks[$0].sector == p.sector }).enumerated() { campaign!.tasks[i].part = n < 2 ? .windows : .inside; campaign!.tasks[i].x = Float(n) }
        // One of those who come to help comes at once, and another only when the enemy is in the house.
        for (n, i) in pick(foe, .foot, 5...5, 3, near: a.keep.at).enumerated() {
            campaign!.tasks[i] = Campaign.Task(role: n == 0 ? .front : .support, sector: p.sector, of: foe, line: -1, x: n == 0 ? 2 : Float(89 + n), back: 0, part: n == 0 ? .inside : .help)
        }
        // Their tank comes to where it has the way in before its gun, and not the house itself.
        let mark = guarded(a), post = stand(near: a, mark), able = pick(foe, .horse, 1...1, 4, near: post)
        if !imagined { drives.distances(to: post, into: staffs[foe].far[0]) }
        if let i = able.first(where: { i in imagined ? simd_distance(units[i].report.at, post) < 330 : staffs[foe].far[0][drives.ways.footing(units[i].report.at)] < 560 }) {
            campaign!.tasks[i] = Campaign.Task(role: .support, sector: p.sector, of: foe, line: -1, x: 60, back: 0, part: .cover)
            units[i].station = post
        }
        if !imagined, let i = tanks.first { units[i].station = a.tank }
        if p.how == .roof { for i in first + second { units[i].aboard = !imagined } }
        return ([first, second, sapper, ring, gun, escort], tanks)
    }
    /// The way to where the tank is wanted, by the streets.
    func steer(_ p: Campaign.Plan) { drives.distances(to: approach(p).tank, into: staffs[p.side].far[0]) }
    /// All the ways there are just now for tanks, when a battle is taken up again.
    func steer() {
        guard let a = campaign?.attack else { return }
        steer(a.plan)
        for i in units.indices where units[i].arm == .horse { let part = campaign!.tasks[i].part; if part == .cover { drives.distances(to: units[i].station, into: staffs[units[i].side].far[0]) } else if part == .leave { drives.distances(to: units[i].station, into: staffs[units[i].side].far[1]) } }
    }
    /// What the garrison's tank is to have before its gun: the ground they must cross to get in.
    private func guarded(_ a: Premises) -> SIMD2<Float> { simd_distance(a.start, a.breach) > 40 ? (a.start + a.breach) / 2 : a.keep.at + a.keep.front * (a.keep.half.y + 30) }
    /// The place for it: in a street, near enough, with the house not in its way.
    private func stand(near a: Premises, _ mark: SIMD2<Float>) -> SIMD2<Float> {
        let k = a.keep, out = field.camps[campaign!.held[0][0][set.keeps.firstIndex { $0.house == k.house }!] == 0 ? 0 : 1].face, best = k.at - out * 130
        guard !imagined else { return best }
        let ways = drives.ways, far = UnsafeMutablePointer<Float>.allocate(capacity: ways.stand.count)
        defer { far.deallocate() }
        drives.distances(to: k.at + k.front * (k.half.y + 26), into: far)
        return ways.stand.indices.filter { far[$0] < .infinity }.map { ways.stand[$0] }.filter { $0.x >= 0 && simd_distance($0, mark) < 230 && simd_distance($0, mark) > 70 && !k.holds($0, 24) && !k.bars($0, mark) }.filter { p in !(a.ring + [a.gun, a.start]).contains { simd_distance($0, p) < 56 } }.min { simd_distance_squared($0, best) < simd_distance_squared($1, best) } ?? drives.ways.stand[drives.ways.footing(best)]
    }
    /// Where each is to begin with, when it is only imagined that he does.
    func cityPlace(_ i: Int) -> SIMD2<Float> {
        let t = campaign!.tasks[i], a = approach(campaign!.attack!.plan)
        switch t.part { case .ring: return a.ring[Int(t.x)]; case .gun: return a.gun; case .tank, .escort: return a.tank; case .inside: return a.keep.room(a.keep.rooms + a.keep.rooms / 2); case .help: return a.help; case .windows: return lodging(t); case .cover: return units[i].station; default: return a.start }
    }

    /// Where whoever takes part gathers while it is still quiet: near by, on his own side of it.
    func gather(_ i: Int) -> SIMD2<Float> {
        guard !imagined else { return cityPlace(i) }
        let t = campaign!.tasks[i], ap = approach(campaign!.attack!.plan), k = ap.keep, out = field.camps[units[i].side].face
        var p = cityPlace(i)
        if t.part == .ring, t.x < 2 { p = k.at + k.way * (t.x < 1 ? k.half.x + 58 : -k.half.x - 58) }
        let far: Float = t.part == .tank || t.part == .escort ? 190 : 95
        /// On his own side of it if that is not behind the building, or else further out the way his place lies.
        let own: SIMD2<Float> = p - out * far, past: SIMD2<Float> = p + simd_normalize(p - k.at + 1e-3) * far * 0.8
        // Each squad by a way of its own, not all in one street.
        let apart: SIMD2<Float> = t.part == .second ? SIMD2(-out.y, out.x) * (t.x < 1 ? 62 : -62) : .zero
        let q: SIMD2<Float> = apart + simd_clamp(k.holds(own, 34) || k.bars(own, p) || !dry(own) ? past : own, SIMD2(24, 24), SIMD2<Float>(field.size) - 24)
        return t.part == .tank ? drives.ways.stand[drives.ways.footing(q)] : window(q, but: k.house)
    }

    private func dry(_ p: SIMD2<Float>) -> Bool { let q = simd_clamp(p, SIMD2(2, 2), SIMD2<Float>(field.size) - 2); return field.shore[field.index(q)] < -4 }
    private func smoked(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        clouds.contains { c in
            guard c.smoke, c.thick(at: time) > 0.25 else { return false }
            let ab = b - a, t = min(max(simd_dot(c.at - a, ab) / max(simd_length_squared(ab), 1), 0), 1)
            return simd_distance(a + ab * t, c.at) < c.wide * 0.8
        }
    }

    func cityOrder(_ i: Int, _ a: Campaign.Attack, _ ap: Premises) {
        let t = campaign!.tasks[i], u = units[i], here = u.report.at, k = ap.keep, s = (time - a.opens) / second, blast = (a.lifts - a.opens) / second, live = a.over == nil && s >= 0
        (units[i].seenBy, units[i].foe, units[i].charges, units[i].holdsFire, units[i].target, units[i].tight) = (3, 0, false, true, nil, true)
        // Nobody goes through the building it is about but by the way that is made.
        func go(_ to: SIMD2<Float>, _ near: Float = 5) { let p = simd_distance(to, here) < near ? to : k.round(here, to), d = p - here, far = simd_length(d); units[i].way = simd_distance(to, here) < near ? [] : [p + d / max(far, 1) * u.extent.x / 2]; if far > near { units[i].look = d / far } }
        func face(_ p: SIMD2<Float>) { units[i].look = simd_normalize(p - here + 0.01) }
        /// The nearest of some of the others, if he can be seen.
        func foe(_ reach: Float, _ parts: Set<Campaign.Part>, hidden: Bool = true) -> Int? {
            var best = reach * reach, at: Int?
            for j in units.indices where units[j].side != u.side && units[j].report.men >= 1 && !units[j].aboard && units[j].arm != .horse && campaign!.tasks[j].sector == a.plan.sector {
                guard let p = campaign!.tasks[j].part, parts.contains(p), case let d = simd_distance_squared(units[j].report.at, here), d < best, !(hidden && smoked(here, units[j].report.at)) else { continue }
                (best, at) = (d, j)
            }
            return at
        }
        func shoot(_ j: Int?) { if let j { (units[i].target, units[i].holdsFire) = (j, false); face(units[j].report.at) } }
        func storm(_ j: Int) { (units[i].target, units[i].holdsFire, units[i].way, units[i].charges) = (j, false, [units[j].report.at], true); face(units[j].report.at) }
        // Down a rope, one after the other; until then they are in the air above it, and nobody sees them or touches them.
        if u.aboard { (units[i].at, units[i].way, units[i].aboard) = (k.room(ap.door) + u.face * 4, [], a.over == nil && s < blast + (t.part == .first ? 0.8 : 2 + 1.7 * t.x)); return }
        // It has the furthest to come, and sets out first.
        if t.part == .tank, a.over == nil {
            let far = simd_distance(here, ap.tank)
            // Its station is where it is to go, and then where it has come to a stop, however near that was: it would circle for ever round a place it cannot quite get to.
            if u.station == ap.tank, far < 24 || far < 60 && a.closed != nil || time > a.lifts { (units[i].station, units[i].at) = (here, here + u.face * u.extent.x / 2) }
            guard units[i].station == ap.tank else { units[i].way = []; face(k.at + k.front * k.half.y); return }
            units[i].way = imagined || far < 50 ? [ap.tank] : drives.ways.down(from: here, staffs[u.side].far[0], reach: 140)
            if let n = units[i].way.first { face(n) }
            return
        }
        if t.part == .cover || t.part == .leave {
            let far = simd_distance(here, u.station)
            // There, or as near as it gets; `line` says that it has stopped.
            if t.line < 0, far < 26 || imagined { campaign!.tasks[i].line = 0; units[i].at = here + u.face * u.extent.x / 2 }
            if campaign!.tasks[i].line < 0 {
                units[i].way = far < 50 ? [u.station] : drives.ways.down(from: here, staffs[u.side].far[t.part == .cover ? 0 : 1], reach: 140)
                if let n = units[i].way.first { face(n) }
            } else {
                units[i].way = []
                if t.part == .leave { campaign!.tasks[i].part = nil } else { face(guarded(ap)) }
            }
            return
        }
        if s < 0, a.over == nil, t.part != nil, u.side == a.plan.side { go(gather(i), 9); return }
        // A tank stays where it fought until it is sent somewhere, and goes there by the streets.
        // Thrown out, they run back the way they came, and are seen to.
        if t.part == .back {
            if let over = a.over, time - over < 7 * second { go(ap.start + (ap.start - k.at) * 0.9, 9); return }
            (campaign!.tasks[i].part, campaign!.tasks[i].sector) = (nil, t.line)
            campaign!.tasks[i].line = -1
        }
        guard live, let part = t.part else {
            if u.arm == .horse { units[i].way = []; return }
            go(lodging(t), 9)
            // Whoever is in a house next door does not look on.
            if live, u.side != a.plan.side, t.sector == a.plan.sector, t.role == .support { shoot(foe(150, [.first, .second, .sapper, .ring, .gun, .escort])) }
            return
        }
        switch part {
        case .ring:
            // Round it, not past its windows: by the end of the building first, and from there to the back.
            let to = ap.ring[Int(t.x)], past = simd_dot(here - k.at, k.front) < -k.half.y, hand: Float = Int(t.x) == 0 ? k.half.x + 58 : -k.half.x - 58
            let turn: SIMD2<Float> = k.at + k.way * hand - k.front * (k.half.y + 8)
            if Int(t.x) < 2, !past, simd_distance(here, turn) > 16 { go(turn) } else { go(to, 9) }
            if simd_distance(here, to) < 16 { face(k.at); shoot(foe(135, [.help, .bolts])) }
        case .gun:
            go(ap.gun, 9)
            if simd_distance(here, ap.gun) < 16 { face(k.at); if s > blast - 7 { shoot(foe(190, [.windows], hidden: false)) } }
        case .tank, .back, .cover, .leave: break
        case .escort:
            // Beside the tank, on the side of the houses, as fast as it goes.
            let tank = a.tanks.first.map { units[$0] }, at = tank?.report.at ?? ap.tank, face_ = tank?.face ?? k.front
            go(at - SIMD2(-face_.y, face_.x) * 17 - face_ * 8, 7)
            if simd_distance(here, at) < 40 { shoot(foe(120, [.bolts, .help])) }
        case .sapper:
            let off = ap.breach - k.at, wall: SIMD2<Float> = ap.breach + off / max(simd_length(off), 1) * 4
            go(s > blast - 4.5 && s < blast - 0.7 ? wall : ap.start, 3)
        case .first, .second:
            let leaves = blast + (part == .first ? 0.8 : a.plan.how == .roof ? 2 + 1.7 * t.x : 6 + 7 * t.x)
            let off = ap.start - ap.breach, wait: SIMD2<Float> = part == .first ? ap.start : window(ap.start + off / max(simd_length(off), 1) * (34 + 34 * t.x), but: k.house, reach: 24)
            guard s >= leaves else { go(wait, 6); return }
            // Whoever stands in the next room is dealt with; otherwise on to it.
            if k.holds(here, 2), let j = foe(26, [.windows, .inside, .help], hidden: false), k.holds(units[j].report.at, 3) { storm(j); return }
            let r = t.line < 0 ? ap.door : t.line
            go(k.holds(here, 1) || simd_distance(here, ap.breach) < 7 ? k.room(r) : ap.breach, 3)
        case .windows, .inside:
            // To slip away one must go while there is still a gap.
            if a.plan.stand == .away, a.closed == nil, s > 5 { campaign!.tasks[i].part = .bolts; return }
            // In ambush they keep out of sight, in the rooms next to where they think he must come, and let him come: that he comes by the roof, or by which window, nobody knows.
            let ambush = a.plan.stand == .ambush && s > 3, near_ = k.beside(a.plan.how == .roof || a.plan.how == .window ? k.rooms / 2 : ap.door), home = ambush ? k.room(near_[Int(t.x) % near_.count]) : part == .windows ? lodging(t) : k.room(k.rooms + k.rooms / 2)
            if ambush { if let j = foe(60, [.first, .second], hidden: false), k.holds(units[j].report.at, 1) { storm(j) } else { go(home, 4); if s > blast { face(k.room(ap.door)) } }; return }
            // They fire on whoever they see in the street; and when he is in the house, at him.
            if let j = foe(30, [.first, .second], hidden: false), k.holds(units[j].report.at, 2) { if part == .inside || simd_distance(units[j].report.at, here) < 17 { storm(j) } else { go(home); shoot(j) }; return }
            // He leaves his window when more than one room is lost, and meets them.
            if part == .windows, a.rooms.filter({ $0 == a.plan.side }).count > 1, let j = foe(200, [.first, .second], hidden: false), k.holds(units[j].report.at, 2) { storm(j); return }
            go(home)
            if part == .inside, let r = a.rooms.indices.first(where: { a.rooms[$0] == a.plan.side }), s > blast + 5 { go(k.room(r)); return }
            shoot(foe(150, [.first, .second, .sapper]))
        case .help:
            // As soon as they notice they try to get in by the back. If the ring is closed they do not.
            guard s >= 9 else { go(ap.help); return }
            if k.holds(here, 1) { campaign!.tasks[i].part = .inside; return }
            // The others come when the enemy is in the house, ring or no ring.
            if t.x > 90 { if a.rooms.contains(a.plan.side) { go(k.at - k.front * k.half.y * 0.5) } else { go(ap.help) }; return }
            if a.closed != nil && a.plan.ring > 2 || u.report.men < 0.7 * Float(u.men) { go(ap.help) } else { go(k.at - k.front * k.half.y * 0.5) }
        case .bolts: go(ap.help)
        }
    }

    /// Quickly from house to house, not at a run where nobody shoots; and in haste to be where one is wanted.
    func cityGait(_ i: Int, _ a: Campaign.Attack) {
        let u = units[i], part = campaign!.tasks[i].part, live = a.over == nil && time >= a.opens
        units[i].level = live && part != nil && campaign!.tasks[i].sector == a.plan.sector && (u.side == a.plan.side || part == .bolts || part == .help && simd_distance(u.report.at, u.station) > 1 && !u.way.isEmpty)
        if part == .back { (units[i].level, units[i].gait) = (true, 62); return }
        if part == .escort, live { units[i].gait = 56; return }
        units[i].gait = u.arm == .horse ? { let far = simd_distance(u.report.at, u.station); return u.way.isEmpty ? 1 : far > 320 ? 90 : far > 190 ? 64 : far > 60 ? 46 : 22 }() : u.charges ? max(u.drill.rush, 44) : !live ? part != nil && u.side == a.plan.side ? 150 : 100 : part == .first || part == .second || part == .sapper || part == .help || part == .bolts ? 58 : part == .ring ? 74 : part == .gun ? 66 : 50
    }

    /// What is heard and seen of it from afar: a few shells on the street behind it, a few of the tank's at the windows, smoke, and one sharp blast.
    func cityShell(_ a: Campaign.Attack, _ ap: Premises, _ dt: Float) {
        let k = ap.keep, s = (time - a.opens) / second, was = (time - dt - a.opens) / second, blast = (a.lifts - a.opens) / second
        func at(_ x: Float) -> Bool { s >= x && was < x }
        func strike(_ from: SIMD2<Float>, _ to: SIMD2<Float>, _ delay: Float, _ size: Float, _ kind: Strike.Kind = .shell) { strikes.append(Strike(from: from, to: to, delay: delay, size: size, side: a.plan.side, kind: kind)) }
        if a.closed == nil, s > 2.5 {
            // For a tank nobody waits long.
            let missing = late(a, ap), there = s > 5 && missing.allSatisfy { s > 17 && a.tanks.contains($0) }
            // Nothing else is begun before everybody is where he is needed, unless it takes too long.
            if there || s > 32 {
                campaign!.attack!.closed = time
                // By then the small drone has looked in everywhere.
                if a.plan.how == .window { campaign!.attack!.door = (k.rooms..<2 * k.rooms).max { empty($0, a.plan) < empty($1, a.plan) } }
            }
            campaign!.attack!.lifts = max(a.lifts, time + (a.plan.smoke ? 7.5 : 6) * second)
        } else if s > blast - 1, s < blast - 0.7 + dt / second, s < 44, let i = a.waves[2].first, units[i].fights, simd_distance(units[i].report.at, ap.breach) > 9 {
            // And no wall is blown before the engineers are at it.
            campaign!.attack!.lifts = a.lifts + dt
        }
        // Mortars, straight from above, at whoever is on his way to help and still in the open.
        for x in [10.5, 12, 13.5, 21, 26, 31, 36] as [Float] where at(x) {
            guard let i = units.indices.first(where: { units[$0].side != a.plan.side && campaign!.tasks[$0].part == .help && units[$0].fights && units[$0].level }) else { continue }
            let there = units[i].report.at, to: SIMD2<Float> = there + SIMD2(dice.uniform(-13, 13), dice.uniform(-13, 13))
            if !k.holds(to, 26) { strike(to, to, 0.3, 8) }
        }
        if let i = a.tanks.first, units[i].report.men >= 1, simd_distance(units[i].report.at, ap.tank) < 64 {
            for (n, x) in ([blast - 5.5, blast - 3.8, blast - 2.1] as [Float]).enumerated() where at(x) {
                let window: SIMD2<Float> = k.room(n % 2 == 0 ? 0 : k.rooms - 1) + k.front * (k.half.y * 0.45)
                strike(units[i].report.at, window, 0.1, 4)
            }
        }
        // The garrison's tank fires on whoever is in the open before its gun, unless there is smoke.
        for x in 0..<14 where at(5 + Float(x) * 3.5) {
            guard let i = units.indices.first(where: { units[$0].side != a.plan.side && campaign!.tasks[$0].part == .cover && units[$0].fights }), case let gun = units[i].report.at else { continue }
            var best: Float = 270, mark: SIMD2<Float>?
            for j in a.waves.joined() + a.tanks where units[j].fights && !units[j].aboard {
                let p = units[j].report.at, d = simd_distance(p, gun)
                if d < best, !k.holds(p, 8), !k.bars(gun, p), !smoked(gun, p) { (best, mark) = (d, p) }
            }
            guard let mark else { continue }
            strikes.append(Strike(from: gun, to: mark + SIMD2(dice.uniform(-13, 13), dice.uniform(-13, 13)), delay: 0.12, size: 4, side: 1 - a.plan.side, kind: .shell))
            units[i].look = simd_normalize(mark - gun + 0.01)
        }
        // A tank by itself in a street: somebody gets it from the side, and now and then even with men beside it.
        if at(blast - 2.6), let i = a.tanks.first, units[i].fights, a.plan.stand != .away, units[i].station != ap.tank, dice.uniform() < (a.waves[5].contains { units[$0].fights && simd_distance(units[$0].report.at, units[i].report.at) < 45 } ? 0.35 : 0.85) {
            // One rocket does not stop a tank.
            let from: SIMD2<Float> = k.at + k.front * k.half.y * 0.6 + k.way * k.half.x * 0.7 * (simd_dot(ap.tank - k.at, k.way) > 0 ? 1 : -1)
            for n in 0..<4 { strikes.append(Strike(from: from, to: units[i].report.at, delay: 0.2 + 0.22 * Float(n), size: 8, side: 1 - a.plan.side, kind: .rocket)) }
        }
        if a.plan.how == .fell {
            // Three heavy ones, or one that finds it at once; and no one goes near.
            let one = era != .worldWar, w = set.first + k.house
            for (n, x) in (one ? [blast] : [blast - 5, blast - 2.5, blast]).enumerated() where at(x) {
                let last = one || n == 2, to = k.at + k.way * (last ? 0 : k.half.x * (n == 0 ? -0.5 : 0.5))
                strike(to + field.camps[a.plan.side].face * -420, to, last ? 0 : 0.2, last ? 46 : 22, last ? .mine : .shell)
                // All of it comes down, from the middle to its ends, on whoever is in it: walls that keep a splinter off a man are what kills him here.
                if last { for n in 1..<9 { let on = to + k.way * k.half.x * Float((n + 1) / 2) * 0.24 * (n % 2 == 0 ? 1 : -1); strike(on, on, 0.04 * Float(n), 30, .mine) } }
                works[w].stands = last ? 0.04 : 0.75 - 0.25 * Float(n)
            }
            return
        }
        // Whoever has to cross open ground to where he goes in from has smoke for that too.
        if a.plan.smoke, a.plan.how != .roof, at(0.4), let i = a.waves[0].first { for x in [0.35, 0.7] as [Float] { clouds.append(Cloud(at: simd_mix(units[i].report.at, ap.start, SIMD2(repeating: x)), wide: 19, born: time, smoke: true)) } }
        if a.plan.smoke { for x in (a.plan.how == .roof ? 3 : 0)..<5 where at(blast - 6 + Float(x) * 0.5) {
            let street: SIMD2<Float> = k.at + k.front * (k.half.y + 18) + k.way * (x == 3 ? -26 : 26), p = x < 3 ? simd_mix(ap.start, ap.breach, SIMD2(repeating: 0.3 + 0.3 * Float(x))) : street
            clouds.append(Cloud(at: p + SIMD2(dice.uniform(-3, 3), dice.uniform(-3, 3)), wide: 17, born: time, smoke: true))
        } }
        if at(blast), a.plan.how != .roof, a.plan.how != .window { strike(ap.breach, ap.breach, 0.03, 9) }
    }

    /// Whoever is not yet where he is needed.
    private func late(_ a: Campaign.Attack, _ ap: Premises) -> [Int] {
        (a.waves[0] + a.waves[2] + a.waves[3] + a.waves[4] + a.tanks).filter { i in
            guard units[i].fights, !units[i].aboard, let part = campaign!.tasks[i].part else { return false }
            switch part {
            case .tank: return units[i].station == ap.tank
            case .ring: return simd_distance(units[i].report.at, ap.ring[Int(campaign!.tasks[i].x)]) > 18
            case .gun: return simd_distance(units[i].report.at, ap.gun) > 18
            default: return simd_distance(units[i].report.at, ap.start) > 22
            }
        }
    }
    /// How far it is from a room to the nearest of the garrison.
    private func empty(_ r: Int, _ p: Campaign.Plan) -> Float {
        let k = set.keeps[p.sector]
        return units.indices.filter { units[$0].side != p.side && units[$0].fights && campaign!.tasks[$0].sector == p.sector && [.windows, .inside].contains(campaign!.tasks[$0].part) }.map { simd_distance(units[$0].report.at, k.room(r)) }.min() ?? 0
    }

    /// Room by room: whose each is, which is the next, and whether it is decided.
    func cityJudge(_ a: Campaign.Attack, _ ap: Premises) {
        if a.plan.how == .fell { if time - a.lifts > 3 * second { cityFinish(a, ap, taken: true) }; return }
        let k = ap.keep, side = a.plan.side, storm = (a.waves[0] + a.waves[1]).filter { units[$0].fights && !units[$0].aboard }, hold = units.indices.filter { units[$0].side != side && units[$0].fights && campaign!.tasks[$0].sector == a.plan.sector && [.windows, .inside].contains(campaign!.tasks[$0].part) }
        var rooms = a.rooms
        func men(_ list: [Int], _ r: Int) -> Float { list.reduce(0) { $0 + (k.inside(units[$1].report.at) == r ? units[$1].report.men : 0) } }
        // Where nobody is left they go through it as fast as they can walk.
        let bare = !units.contains { $0.side != side && $0.fights && k.holds($0.report.at, 6) }
        if time - a.moved > (bare ? 0.6 : 1.5) * second {
            for r in rooms.indices {
                let ours = men(storm, r), theirs = men(hold, r), reached = r == ap.door || k.beside(r).contains { rooms[$0] == side }
                if rooms[r] != side, reached, ours > 0.9 || bare && rooms.contains(side), theirs < 0.6 * ours + (bare ? 1 : 0) { rooms[r] = side; campaign!.attack!.moved = time; break }
                if rooms[r] == side, theirs > 0.9, ours < 0.4 * theirs { rooms[r] = 1 - side; campaign!.attack!.moved = time; break }
            }
            campaign!.attack!.rooms = rooms
        }
        let next = rooms.indices.filter { r in rooms[r] != side && (r == ap.door || k.beside(r).contains { rooms[$0] == side }) }
        for (n, i) in storm.enumerated() where k.holds(units[i].report.at, 1) {
            let now = campaign!.tasks[i].line
            guard now < 0 || rooms[now] == side, let to = next.sorted(by: { simd_distance(k.room($0), units[i].report.at) < simd_distance(k.room($1), units[i].report.at) }).dropFirst(n > 0 && next.count > 1 ? 1 : 0).first else { continue }
            campaign!.tasks[i].line = to
            // A grenade first.
            if to != ap.door { strikes.append(Strike(from: units[i].report.at, to: k.room(to), delay: 0.12, size: 3.6, side: side, kind: .shell)) }
        }
        let won = rooms.filter { $0 == side }.count, inside = units.indices.filter { units[$0].side != side && units[$0].fights && campaign!.tasks[$0].sector == a.plan.sector && [.windows, .inside, .bolts].contains(campaign!.tasks[$0].part) && k.holds(units[$0].report.at, 24) }.reduce(Float(0)) { $0 + units[$1].report.men }, coming = storm.reduce(Float(0)) { $0 + units[$1].report.men }, gone = (time - a.lifts) / second
        // Those who are left look for the way out at the back.
        if won * 2 > rooms.count, inside < 0.5 * coming { for i in hold where units[i].report.men < 6 { campaign!.tasks[i].part = .bolts } }
        // Thrown out: nobody is in it any more, or hardly anybody is left who could go.
        let in_ = storm.filter { k.holds(units[$0].report.at, 3) }.reduce(Float(0)) { $0 + units[$1].report.men }
        if gone > 2, coming < 0.12 * a.men || gone > 24 && in_ < 1 { cityFinish(a, ap, taken: false) } else if won == rooms.count && inside < 1 || won * 5 >= rooms.count * 4 && inside < 1 { cityFinish(a, ap, taken: true) } else if gone > 40 { cityFinish(a, ap, taken: won * 3 > rooms.count * 2) }
    }
    private func cityFinish(_ a: Campaign.Attack, _ ap: Premises, taken: Bool) {
        let side = a.plan.side, foe = 1 - side, winner = taken ? side : foe
        (campaign!.attack!.over, campaign!.attack!.taken, campaign!.attack!.rooms) = (time, taken, a.plan.how == .fell ? [] : a.rooms.map { _ in winner })
        // A heap of rubble is nobody's, but the street before it is no longer looked down on.
        campaign!.held[0][0][a.plan.sector] = a.plan.how == .fell ? -2 - side : winner
        if !taken { campaign!.repelled[side].append(a.plan.sector); if a.plan.smoke { clouds.append(Cloud(at: ap.breach + (ap.start - ap.breach) * 0.3, wide: 19, born: time, smoke: true)) } }
        settleStreets()
        let taken_ = taken && a.plan.how != .fell, near = set.keeps.indices.filter { owner($0) == side }.min { simd_distance(set.keeps[$0].at, ap.keep.at) < simd_distance(set.keeps[$1].at, ap.keep.at) } ?? a.plan.sector
        for (n, i) in (a.waves.joined() + a.tanks).enumerated() {
            units[i].aboard = false
            // Whoever took it stays, at the windows; the others are near by when they are wanted again.
            campaign!.tasks[i] = Campaign.Task(role: taken_ && n < 2 ? .front : units[i].men == 3 ? .gun : .reserve, sector: near, of: side, line: -1, x: Float(taken_ && n < 2 ? n : units[i].arm == .horse ? 60 : 40 + n), back: 0, part: taken_ && n < 2 ? .windows : nil)
            if !taken, a.waves[0].contains(i) || a.waves[1].contains(i), !imagined { (campaign!.tasks[i].part, campaign!.tasks[i].line, campaign!.tasks[i].sector) = (.back, near, a.plan.sector) }
        }
        let back = set.keeps.indices.filter { owner($0) == foe }.min { simd_distance(set.keeps[$0].at, ap.keep.at) < simd_distance(set.keeps[$1].at, ap.keep.at) } ?? a.plan.sector
        for (n, i) in units.indices.filter({ units[$0].side == foe && campaign!.tasks[$0].sector == a.plan.sector && campaign!.tasks[$0].part != nil && campaign!.tasks[$0].part != .cover }).enumerated() {
            campaign!.tasks[i] = Campaign.Task(role: !taken && n < 2 ? .front : .support, sector: back, of: foe, line: -1, x: Float(!taken && n < 2 ? n : 10 + n), back: 0, part: !taken && n < 2 ? .windows : nil)
        }
        for i in units.indices where campaign!.tasks[i].part == .cover {
            campaign!.tasks[i].part = nil
            guard taken, !imagined else { continue }
            campaign!.tasks[i] = Campaign.Task(role: .reserve, sector: back, of: foe, line: -1, x: 60, back: 0, part: .leave)
            units[i].station = lodging(campaign!.tasks[i])
            drives.distances(to: units[i].station, into: staffs[foe].far[1])
        }
        guard !imagined else { return }
        if let g = chief(side) { send(side: side, rank: 0, up: true, from: officers[staffs[side].corps[1].marshal].at, to: officers[g].at) }
        let ground = (0..<2).map { s in campaign!.held[0][0].filter { $0 == s }.count }
        if campaign!.count >= campaign!.most || ground.contains(0) { award(to: ground[0] != ground[1] ? (ground[0] > ground[1] ? 0 : 1) : standing(0) > standing(1) ? 0 : 1) }
    }
    /// A street belongs to whoever has the building that looks down on it.
    func settleStreets() {
        for (h, b) in set.buildings.enumerated() {
            let k = set.keeps.indices.min { simd_distance_squared(set.keeps[$0].at, b.at) < simd_distance_squared(set.keeps[$1].at, b.at) }!, w = set.first + h, was = works[w].side
            // A house that was brought down is nobody's, and whoever had the street has it still.
            let now = simd_distance(set.keeps[k].at, b.at) >= 330 ? -1 : owner(k) < -1 ? set.keeps[k].house == h ? -1 : was : owner(k)
            // As long as he sits in it, it is his.
            if now != was, was >= 0, now >= 0, set.keeps[k].house != h, units.contains(where: { $0.side == was && $0.fights && abs($0.report.at.x - b.at.x) < 26 && abs($0.report.at.y - b.at.y) < 26 && simd_length_squared($0.report.at - b.at) < 24 * 24 }) { continue }
            works[w].side = now
        }
    }

    // MARK: For whoever looks on

    /// The building it is about, as it stands.
    package struct Objective {
        package var house: Int, at: SIMD2<Float>, way: SIMD2<Float>, front: SIMD2<Float>, half: SIMD2<Float>, room: SIMD2<Float>
        /// The middle of each room and whose it is; who wants it, and who had it; seconds of the onlooker's since it began, and since it was over.
        package var rooms: [(at: SIMD2<Float>, side: Int)], side: Int, seconds: Float, over: Float?, taken: Bool
        /// Which parts of the ring round it are closed: before it, at its two ends, and behind it either way.
        package var closed: [Bool]
        /// The hole in its wall, once there is one.
        package var breach: SIMD2<Float>?
        /// Whether men come down onto its roof; and the rooms in which the small drone has seen somebody.
        package var ropes: Bool, seen: [Int]
        /// For a camera. Since how many seconds the wall has been open; and of those who come by the roof, since when the helicopter has hung there, and of each party
        /// in how many seconds it will be under the roof, and how many they are.
        package var blown: Float? = nil, hangs: Float? = nil, down: [(under: Float, men: Int)] = []
    }
    package var objective: Objective? {
        guard streets, let a = campaign?.attack, time >= a.opens - 3 * second, !a.rooms.isEmpty else { return nil }
        let ap = approach(a.plan), k = ap.keep
        func there(_ part: Campaign.Part, _ n: Int) -> Bool { units.indices.contains { units[$0].fights && campaign!.tasks[$0].part == part && units[$0].side == a.plan.side && Int(campaign!.tasks[$0].x) == n && simd_distance(units[$0].report.at, part == .gun ? ap.gun : part == .ring ? ap.ring[n] : ap.start) < 20 } }
        let s = (time - a.opens) / second, blast = (a.lifts - a.opens) / second
        let own = (a.lifts <= time) || there(.first, 0), other = a.plan.ring > 2 && there(.ring, 2)
        var o = Objective(house: k.house, at: k.at, way: k.way, front: k.front, half: k.half, room: k.room, rooms: a.rooms.indices.map { (k.room($0), a.rooms[$0]) }, side: a.plan.side, seconds: s,
                         over: a.over.map { (time - $0) / second }, taken: a.taken, closed: [there(.gun, 0), ap.end == 0 ? other : ap.end > 0 ? own : other, ap.end == 0 ? other : ap.end < 0 ? own : other, there(.ring, 0), there(.ring, 1)], breach: time >= a.lifts && ![.roof, .fell].contains(a.plan.how) ? ap.breach : nil, ropes: a.plan.how == .roof && s > blast + 0.4 && s < blast + 5, seen: looked(a, ap, s)?.seen ?? [])
        if o.breach != nil { o.blown = s - blast }
        if a.plan.how == .roof, a.closed != nil, s > blast - 0.4, s < blast + 9 {
            o.hangs = s - blast + 0.4
            o.down = (a.waves[0] + a.waves[1]).filter { units[$0].report.men >= 1 }.map { i in let t = campaign!.tasks[i]; return (blast + (t.part == .first ? 0.8 : 2 + 1.7 * t.x) - s, Int(units[i].report.men)) }
        }
        return o
    }
    /// The small drone looks in at one window after another, all the way round: where it is, which way it looks, and in which rooms it has seen somebody. `s`: seconds since it began.
    private func looked(_ a: Campaign.Attack, _ ap: Premises, _ s: Float) -> (at: SIMD2<Float>, look: SIMD2<Float>, seen: [Int])? {
        guard era == .drones, a.plan.how != .fell, s > 3, a.lifts > time, a.over == nil else { return nil }
        let k = ap.keep, list = Array(0..<k.rooms) + Array((k.rooms..<2 * k.rooms).reversed()), each = max((a.closed.map { ($0 - a.opens) / second } ?? 20) - 4, 6) / Float(list.count), x = min((s - 3) / each, Float(list.count) - 0.01), n = Int(x)
        func by(_ r: Int) -> SIMD2<Float> { k.room(r) + k.front * (r < k.rooms ? 1 : -1) * (k.half.y / 2 + 13) }
        let at = n + 1 < list.count ? simd_mix(by(list[n]), by(list[n + 1]), SIMD2(repeating: simd_smoothstep(0.55, 1, x - Float(n)))) : by(list[n])
        return (at, simd_normalize(k.room(list[n]) - by(list[n])), list.prefix(n + 1).filter { r in units.contains { $0.side != a.plan.side && $0.fights && k.inside($0.report.at) == r } })
    }
    /// What hangs over it, `after` so many seconds of battle: that drone, or a helicopter from which men go down onto its roof.
    package func above(after: Float) -> Piece? {
        guard streets, let a = campaign?.attack else { return nil }
        let ap = approach(a.plan), k = ap.keep, s = (time + after - a.opens) / second, blast = (a.lifts - a.opens) / second
        if let d = looked(a, ap, s) { return Piece(.quadcopter, side: a.plan.side, at: d.at, head: d.look, aim: d.look, lift: 12, scale: 5.5, heat: 0.3, beat: s * 3) }
        guard a.plan.how == .roof, a.closed != nil, s > blast - 7, s < blast + 16 else { return nil }
        // In low from behind, where there are no windows; it hangs there while they go down, and is off again.
        let from = k.at - k.front * 560 + k.way * 90, off = k.at + k.way * 640 - k.front * 300, x = min(max((s - blast + 7) / 6.6, 0), 1), y = max((s - blast - 5.6) / 6, 0)
        let at = y > 0 ? simd_mix(k.at, off, SIMD2(repeating: y * y)) : simd_mix(from, k.at, SIMD2(repeating: 1 - (1 - x) * (1 - x))), to = simd_normalize(y > 0 ? off - k.at : k.at - from)
        return Piece(.liftHelicopter, side: a.plan.side, at: at, head: to, aim: to, lift: 40, scale: 1.1, heat: 0.8, beat: s * 2.6)
    }
    /// What there is to look at next, as soon as it is about to begin: the building, and something of what it commands.
    package var quarter: SIMD2<Float>? {
        guard let a = campaign?.attack, time >= a.opens - 3 * second else { return nil }
        return scene
    }
    /// The same for a camera, which hangs still and so is there before anything begins.
    package var scene: SIMD2<Float>? {
        guard streets, let c = campaign, let a = c.attack else { return nil }
        // It stays on the last house until the word about it has been read.
        return scene(set.keeps[time < a.opens - 3 * second && c.tried.count > 1 ? c.tried[c.tried.count - 2].sector : a.plan.sector])
    }
    private func scene(_ k: Setting.Keep) -> SIMD2<Float> { let d = k.commands - k.at, far = simd_length(d); return k.at + d / max(far, 1) * min(far * 0.35, 60) }
    /// Of every building that can be fought for.
    package var scenes: [SIMD2<Float>] { streets ? set.keeps.map(scene) : [] }
    /// How brightly a house is drawn.
    package func lit(_ house: Int) -> Float {
        guard let a = campaign?.attack, a.over == nil, time >= a.opens - second else { return 0 }
        return house == set.keeps[a.plan.sector].house ? 0.5 : 0
    }
    /// The way in: from where they gather to the room behind the wall.
    func cityPoint(_ a: Campaign.Attack) -> [SIMD2<Float>] {
        let ap = approach(a.plan), s = (time - a.opens) / second, blast = (a.lifts - a.opens) / second
        guard s > blast - 7, s < blast + 5, a.plan.how != .roof, a.plan.how != .fell else { return [] }
        // From the house next door there is no way to draw.
        guard simd_distance(ap.breach, ap.start) > 44 else { return [] }
        let from = ap.start
        return stride(from: Float(0), through: 1, by: 0.1).map { simd_mix(from, ap.breach, SIMD2(repeating: $0)) }
    }
    var cityAccount: String? {
        guard let a = campaign?.attack else { return nil }
        let k = set.keeps[a.plan.sector]
        func men(_ parts: [Campaign.Part], _ side: Int) -> Float { units.indices.filter { units[$0].side == side && campaign!.tasks[$0].sector == a.plan.sector && campaign!.tasks[$0].part.map(parts.contains) ?? false }.reduce(Float(0)) { $0 + units[$1].report.men } }
        return "\(campaign!.count) of \(campaign!.most): \(houses[a.plan.side].name) for the one at the \(k.kind), by the \(a.plan.how), ring of \(a.plan.ring), \(a.plan.smoke ? "smoke" : "no smoke"), they \(a.plan.stand)  \(a.rooms.map { $0 == a.plan.side ? "#" : "." }.joined())  \(((time - a.opens) / second * 10).rounded() / 10) s; ring \(a.closed == nil ? "open" : "closed"), late \(a.closed != nil ? [] : late(a, approach(a.plan)).map { "\(campaign!.tasks[$0].part!)\(Int(campaign!.tasks[$0].x)) \(Int(simd_distance(units[$0].report.at, cityPlace($0))))" }); "
            + "storm \(men([.first, .second], a.plan.side)), round it \(men([.ring, .gun], a.plan.side)), tank \(a.tanks.filter { units[$0].fights }.map { Int(simd_distance(units[$0].report.at, approach(a.plan).tank)) }) off; in it \(men([.windows, .inside], 1 - a.plan.side)), help \(men([.help], 1 - a.plan.side)), out \(men([.bolts], 1 - a.plan.side))"
            + "; their tank \(units.indices.filter { campaign!.tasks[$0].part == .cover }.map { "\(Int(simd_distance(units[$0].report.at, units[$0].station))) off, \(Int(simd_distance(units[$0].report.at, k.at))) from it" })" + (a.over == nil ? "" : a.taken ? "; taken" : "; thrown back") + "; buildings " + (0..<2).map { s in "\(campaign!.held[0][0].filter { $0 == s }.count)" }.joined(separator: ":")
    }
}
