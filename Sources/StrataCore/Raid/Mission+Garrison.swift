import simd

// The garrison's night and what becomes of it; what flies, floats and drives; and who has won.
extension Mission {
    private func turned(_ v: SIMD2<Float>, _ a: Float) -> SIMD2<Float> { SIMD2(v.x * cos(a) - v.y * sin(a), v.x * sin(a) + v.y * cos(a)) }
    private func raiders(by p: SIMD2<Float>, within r: Float, _ site: Site) -> Int { people.reduce(0) { $0 + ($1.side == 0 && $1.able && simd_distance($1.at, p) < r && site.clear($1.at, p, north, west) ? 1 : 0) } }

    /// What one guard does with this tick: his post, his round, his cards; a noise to look into; a fight; a place to hold.
    mutating func garrison(_ site: Site, _ i: Int, _ dt: Float) {
        var p = people[i]
        guard p.mode != .down, p.mode != .gone, p.mode != .yields else { return }
        defer { people[i] = p }
        let post = p.unit >= 0 ? site.posts[p.unit] : nil, duty = Site.Post.Duty(rawValue: p.duty) ?? .patrol
        if (i + n) % 5 == 0, phase >= .approach {
            // Whoever is caught in bed, or dazed, or hurt and pressed by several, gives himself up, and nobody shoots him.
            let close = raiders(by: p.at, within: p.mode == .sleeps || p.mode == .rises ? 5 : 7, site)
            if close > 0, p.mode == .sleeps || p.mode == .rises || p.stun > n || (close > 1 && p.health < 0.6 && p.pinned > 0.8) {
                (p.mode, p.foe, p.crouch, p.path, p.dest) = (.yields, -1, true, [], p.at)
                return
            }
            // One who comes upon a comrade lying there knows what it means.
            if alarm == nil, p.mode == .stands || p.mode == .walks || p.mode == .seeks,
               people.contains(where: { $0.side == 1 && $0.mode == .down && simd_distance($0.at, p.at) < 10 && simd_dot($0.at - p.at, p.face) > 0 && site.clear(p.at, $0.at, north, west) }) {
                (alarm, crier, p.mode, p.wary, p.threat) = (n + 60, i, .fights, n, p.at)
            }
        }
        switch p.mode {
        case .rises:
            if n >= p.wait {
                (p.mode, p.gait, p.dest, p.wait) = (.holds, 2.4, site.near(p.at, room: site.roomAt(p.at)), n + 20 + i * 13 % 70)
                p.look = post.flatMap { $0.room >= 0 ? site.rooms[$0.room].doors.first.map { site.doors[$0].at } : nil }
                if !woke {
                    woke = true
                    if let keeper = elements.first(where: { e in e.entry.job == .contain && e.entry.name.contains("BARRACKS") && e.men.contains { people[$0].able } }) { tell("The barracks are awake.", then: "Keep them in their huts.", weight: 8, about: keeper.entry.watch) }
                }
            }
        case .stands, .sits:
            // A sentry's eyes go to and fro over what he guards.
            if let post, duty == .sentry { p.look = p.at + turned(post.face, 0.8 * sin(Float(n) / 80 + Float(i) * 1.9)) * 12 }
        case .walks:
            guard let post, !post.round.isEmpty else { break }
            p.gait = 1.1
            if simd_distance(p.at, p.dest) < 0.5 {
                p.look = p.at + turned(post.face, Float(n) / 40 + Float(i)) * 8
                if p.wait == 0 { p.wait = n + 50 + i * 37 % 100 } else if n >= p.wait {
                    (p.wait, p.leg, p.look) = (0, (p.leg + 1) % post.round.count, nil)
                    p.dest = site.near(post.round[p.leg] + SIMD2(Float(i % 2) * 0.9, 0), room: site.roomAt(post.round[p.leg]))
                }
            }
        case .seeks:
            p.gait = 1.5
            guard simd_distance(p.at, p.dest) < 0.8 else { break }
            if p.wait == 0 { p.wait = n + 150 }
            p.look = p.at + turned(SIMD2(1, 0), Float(n) / 22) * 6
            if n >= p.wait {
                (p.wait, p.look, p.mode) = (0, nil, duty == .patrol ? .walks : duty == .idler || duty == .smoker || duty == .radioman ? .sits : .stands)
                p.dest = duty == .patrol ? post?.round[p.leg] ?? p.home : p.home
            }
        case .fights, .holds:
            p.gait = 2.5
            if p.foe >= 0 { (p.dest, p.path, p.crouch) = (p.at, [], p.pinned > 0.6) }
            else if p.mode == .holds {
                p.crouch = true
                if n - p.wary < 900 { p.look = p.threat }
                // Nobody stands by his bed while his comrades die: once he has had his ten or fifteen seconds, whoever does not hold what the enemy has come for, or a gun, or a window
                // he can see them from, goes out after them. Whoever is shot at on his way out thinks again, and tries a little later.
                if alarmed, n >= p.wait, p.shy != 2, duty != .captor, duty != .gunner, duty != .radioman, !(duty == .sentry && site.roomAt(p.at) < 0), let c = contact, !site.clear(p.at, c, north, west),
                   !(site.goal >= 0 && secured == nil && simd_distance(p.at, site.prize) < 9) {
                    (p.mode, p.threat, p.wary, p.crouch) = (.fights, c, n, false)
                }
                // Whoever holds a room with a window on the side the enemy is on goes to that window, and shoots from it.
                let room = site.roomAt(p.at)
                if alarmed, duty != .captor, duty != .gunner, room >= 0, (n + i * 7) % 90 < max(Int(dt * 30 + 0.5), 1), let c = contact, site.roomAt(c) != room {
                    let b = site.rooms[room].box
                    var best = Float.infinity
                    for y in b.y0..<b.y1 { for x in b.x0..<b.x1 where x == b.x0 || y == b.y0 || x == b.x1 - 1 || y == b.y1 - 1 {
                        let k = y * site.w + x, q = SIMD2(Float(x) + 0.5, Float(y) + 0.5), d = simd_distance(q, p.at)
                        guard site.free(k), d < best, site.north[k] == Site.Edge.window || site.north[k + site.w] == Site.Edge.window || site.west[k] == Site.Edge.window || site.west[k + 1] == Site.Edge.window,
                              !people.contains(where: { $0.side == 1 && simd_distance_squared($0.dest, q) < 0.01 }), site.clear(q, c, north, west) else { continue }
                        (best, p.dest, p.look) = (d, q, c)
                    } }
                }
            }
            else if n - p.wary < 900 {
                // Some go for where the enemy was; the others wait for him to show himself.
                if p.shy == 1 { if simd_distance(p.at, p.dest) < 2 || p.path.isEmpty { p.shy = 0 }; break }
                if let c = contact, (n + i * 11) % 60 < max(Int(dt * 30 + 0.5), 1) { (p.threat, p.wary) = (c, n) }
                // Nobody runs into fire. Where two of his own lie before him he goes no farther that way: most step into the nearest doorway and shoot from there at
                // whoever comes past, and every fourth goes round by a way on which nobody lies.
                if (n + i * 5) % 15 < max(Int(dt * 30 + 0.5), 1),
                   people.reduce(0, { $0 + ($1.side == 1 && $1.mode == .down && simd_distance($1.at, p.at) < 11 && simd_dot($1.at - p.at, p.threat - p.at) > 0 && site.clear(p.at, $1.at, north, west) ? 1 : 0) }) >= 2 {
                    p.shy = 2
                    if i % 4 == 0 {
                        var deadly = [Float](repeating: 0, count: site.w * site.h)
                        for q in people where q.side == 1 && q.mode == .down {
                            let c = SIMD2(Int(q.at.x), Int(q.at.y))
                            for y in max(c.y - 6, 0)...min(c.y + 6, site.h - 1) { for x in max(c.x - 6, 0)...min(c.x + 6, site.w - 1) { deadly[y * site.w + x] += 40 } }
                        }
                        let way = site.way(from: p.at, to: site.near(p.threat, room: site.roomAt(p.threat)), north, west, dear: deadly, door: 3)
                        if let end = way.last, way.count > 1 { (p.shy, p.dest, p.path, p.crouch) = (1, end, way, false); break }
                    }
                    // The nearest door into another room, and a step inside it, out of the line of fire.
                    let here = site.roomAt(p.at)
                    var best = Float.infinity, spot = p.at
                    for d in site.doors where simd_distance(d.at, p.at) < best {
                        for (r, side) in [(d.a, Float(-1.2)), (d.b, Float(1.2))] where r >= 0 && r != here {
                            let q = site.near(d.at + d.through * side, room: r)
                            if !site.clear(q, p.threat, north, west), !people.contains(where: { $0.side == 1 && simd_distance_squared($0.dest, q) < 0.3 }) { (best, spot) = (simd_distance(d.at, p.at), q) }
                        }
                    }
                    (p.mode, p.dest, p.look, p.crouch) = (.holds, spot, p.at, true)
                    break
                }
                // Kept in: a man who is shot at before he is out of his door goes back in, to a window if there is one, and comes again in ten seconds.
                if p.pinned > 0.5, site.roomAt(p.at) >= 0, duty != .patrol { (p.mode, p.wait, p.dest) = (.holds, n + 300, p.at) }
                else if simd_distance(p.at, p.threat) > 4 { p.dest = site.near(p.threat, room: site.roomAt(p.threat)); p.crouch = false } else { (p.look, p.dest) = (p.threat, p.at) }
            }
        default: break
        }
    }

    /// Where a small drone hovers to look into a room: out of doors, before the window of it nearest to `from`.
    func window(_ site: Site, of r: Int, nearest from: SIMD2<Float>) -> SIMD2<Float>? {
        let b = site.rooms[r].box
        var best: (far: Float, at: SIMD2<Float>)?
        for y in b.y0..<b.y1 { for x in b.x0..<b.x1 where x == b.x0 || y == b.y0 || x == b.x1 - 1 || y == b.y1 - 1 {
            let k = y * site.w + x, q = SIMD2(Float(x) + 0.5, Float(y) + 0.5)
            for (edge, out) in [(site.north[k], SIMD2<Float>(0, -1)), (site.north[k + site.w], SIMD2(0, 1)), (site.west[k], SIMD2(-1, 0)), (site.west[k + 1], SIMD2(1, 0))] where edge == Site.Edge.window {
                let spot = q + out * 1.5, far = simd_distance(spot, from)
                if site.roomAt(spot) < 0, best.map({ far < $0.far }) ?? true { best = (far, spot) }
            }
        } }
        return best?.at
    }

    /// The alarm: the house wakes, and every man goes to his place. Those who hold what the team has come for stay with it, others fall back on them.
    mutating func rouse(_ site: Site) {
        alarmed = true
        din.add(.bell, at: site.radio / site.size)
        say("ALARM", from: site.radio, to: prize, rank: 1, side: 1)
        let key = site.goal >= 0 ? site.rooms[site.goal].doors.first.map { site.doors[$0] } : nil
        var fallen = 0
        for i in people.indices where people[i].side == 1 && people[i].mode != .down && people[i].mode != .gone && people[i].mode != .yields && people[i].mode != .fights && people[i].mode != .rises {
            var p = people[i]
            let post = p.unit >= 0 ? site.posts[p.unit] : nil, duty = Site.Post.Duty(rawValue: p.duty) ?? .patrol
            if p.mode == .sleeps { (people[i].mode, people[i].wait) = (.rises, n + 300 + dice.below(150)); continue }
            if p.wary < n - 900 { (p.threat, p.wary) = (contact ?? p.at, n) }
            // Ten to fifteen seconds to take in what is happening, each in his own time.
            (p.mode, p.wait) = (.holds, n + 300 + i * 53 % 150)
            switch duty {
            case .captor: p.look = key?.at
            case .gunner: if let post { p.dest = post.round[0]; p.look = p.dest + post.face * 12 }
            case .patrol: p.mode = .fights
            case .radioman: break
            // A sentry at his post stays at it; of the others who stand guard two in five go for where the enemy is.
            case .sentry: if i % 5 < 2, contact != nil { p.mode = .fights }
            default:
                let own = post?.room ?? -1
                if let key, own >= 0, site.rooms[own].house == site.rooms[site.goal].house, i % 2 == 0, fallen < 4 {
                    fallen += 1
                    let out = key.through * (key.b == site.goal ? -1 : 1), spot = site.near(key.at + out * (2 + Float(i % 3)) + SIMD2(out.y, out.x) * (Float(i % 5) - 2), room: key.other(site.goal))
                    (p.dest, p.look) = (spot, spot + (spot - key.at) * 4)
                } else if i % 5 < 2, contact != nil { p.mode = .fights } else if own >= 0, let d = site.rooms[own].doors.first { p.look = site.doors[d].at }
            }
            people[i] = p
        }
        if site.road.count > 1, people.contains(where: { $0.side == 1 && $0.duty == Site.Post.Duty.radioman.rawValue && $0.able }) {
            help = n + 1100 + dice.below(600)
            say("SEND HELP", from: site.radio, to: site.road[0], rank: 0, up: true, side: 1, takes: 90)
        }
    }

    mutating func fly(_ site: Site, _ dt: Float) {
        for k in craft.indices {
            var v = craft[k]
            let was = v.at
            v.beat += dt * (v.role == .boat ? 0.6 : 7)
            if v.role == .eye {
                // A spy drone goes round and round overhead for as long as it lasts; in the forties one aeroplane goes over once, taking photographs.
                if v.craft == Craft.fighter.rawValue { v.at += v.head * 42 * dt } else {
                    let c = site.size / 2, r = site.size.y * 0.46, a = Float(n) / 30 * v.speed / r
                    (v.at, v.head) = (c + SIMD2(cos(a), sin(a)) * r, SIMD2(-sin(a), cos(a)))
                    din.add(.drone, at: v.at / site.size, power: 0.12)
                }
            } else if v.role == .scout {
                // A small drone goes ahead of its element into whatever room is next, and whoever is in there is known.
                guard v.unit < elements.count, let lead = elements[v.unit].men.first(where: { people[$0].able }), phase < .out else { v.state = 9; craft[k] = v; continue }
                // It flies ahead of them to the room they are to take next and looks in at its window; it goes in only once they have.
                let e = elements[v.unit], inside = e.task == .enters || e.task == .clears, r = e.rooms.isEmpty ? -1 : e.rooms[min(e.at, e.rooms.count - 1)]
                var to = people[lead].at + people[lead].face * 1.5
                if r >= 0, e.task != .lands, simd_distance(people[lead].at, site.rooms[r].box.mid) < 45 {
                    if inside { to = site.rooms[r].box.mid } else if let w = window(site, of: r, nearest: people[lead].at) {
                        to = w
                        if !peeked, phase == .approach, !alarmed, simd_distance(v.at, w) < 1 { peeked = true; tell("A drone looks in at a window.", weight: 7, about: w) }
                    }
                }
                let d = to - v.at, far = simd_length(d)
                if far > 0.3 { v.head = d / far; v.at += v.head * min(7 * dt, far) }
                if n % 15 < 4 {
                    for j in people.indices where people[j].side == 1 && !people[j].known && people[j].mode != .gone && simd_distance(people[j].at, v.at) < 12 && site.clear(v.at, people[j].at, north, west) {
                        people[j].known = true
                    }
                }
                din.add(.drone, at: v.at / site.size, power: 0.2)
            } else {
                if let to = v.path.first {
                    let d = to - v.at, far = simd_length(d)
                    if far <= v.speed * dt { v.at = to; v.path.removeFirst() } else { v.head = d / far; v.at += v.head * v.speed * dt }
                }
                let ahead = v.path.reduce((v.at, Float(0))) { ($1, $0.1 + simd_distance($0.0, $1)) }.1
                switch v.role {
                case .lift:
                    v.lift = v.state == 1 ? 0 : v.state == 4 ? 9 : v.state == 2 ? min(v.lift + 14 * dt, 40) : min(ahead * 0.45 + (v.state == 3 ? 9 : 0), 40)
                    din.add(.rotor, at: v.at / site.size, power: 0.9)
                    if v.path.isEmpty { if v.state == 0 { v.state = 1; v.until = n } else if v.state == 3 { v.state = 4; v.until = n; noise(site, .rotor, at: v.at, reach: 200, loud: true) } else if v.state == 2 { v.state = 9 } }
                    // Away once nobody is left to wait for.
                    if v.state == 1, n > v.until + 60, !people.contains(where: { $0.side == 0 && $0.able }) { (v.state, v.path) = (2, [v.at + simd_normalize(v.at - site.size / 2 + 1e-3) * simd_length(site.size)]) }
                case .boat:
                    if v.path.isEmpty { if v.state == 0 { v.state = 1 } else if v.state == 2 { v.state = 9 } }
                    if v.state == 1, phase >= .out, !people.contains(where: { $0.side == 0 && $0.able && $0.unit == v.unit }) || !people.contains(where: { $0.side == 0 && $0.able }) { (v.state, v.path) = (2, [site.rims[elements[v.unit].from]]) }
                default:
                    din.add(.engine, at: v.at / site.size, power: 0.7)
                    guard v.path.isEmpty, v.state == 0 else { break }
                    // Help has come: a lorry load of them, who go straight for where the fight is.
                    v.state = 1
                    for j in 0..<(6 + dice.below(4)) {
                        let a = Float(j) * 0.9, at = site.near(v.at + SIMD2(cos(a), sin(a)) * 3.5, room: -1)
                        var g = Person(side: 1, mode: .fights, duty: Site.Post.Duty.patrol.rawValue, at: at, dest: at, gait: 2.5, home: at)
                        (g.threat, g.wary) = (contact ?? prize, n)
                        people.append(g)
                    }
                    say("HELP IS HERE", from: v.at, to: site.radio, rank: 1, side: 1)
                }
            }
            v.step = v.at - was
            craft[k] = v
        }
        craft.removeAll { $0.state == 9 }
    }

    /// Whether the alarm goes, help comes, the charges go up; and whether it is over.
    mutating func umpire(_ site: Site) {
        if let a = alarm, !alarmed, n >= a { if crier >= 0, !people[crier].able { (alarm, crier) = (nil, -1) } else { rouse(site) } }
        if let h = help, n >= h { help = nil; tell(site.gated ? "Help is coming for the guards, by the gate." : "Help is coming for the guards.", weight: 8); craft.append(Vehicle(role: .lorry, craft: (era == .worldWar ? Craft.halftrack : .truck).rawValue, side: 1, at: site.road[0], path: Array(site.road.dropFirst()), speed: 9)) }
        // What has been mined goes up twenty seconds after it was set, or as soon as nobody of the team is near it any more.
        if let f = fuse, n >= f || (n > (secured ?? n) + 240 && !people.contains { $0.side == 0 && $0.able && simd_distance($0.at, prize) < 25 }) {
            fuse = nil
            tell(gone(site), weight: 9, about: prize)
            // That brings them out of their rooms.
            for i in people.indices where people[i].side == 1 && people[i].mode == .holds && i % 2 == 0 && people[i].duty != Site.Post.Duty.captor.rawValue { (people[i].mode, people[i].threat, people[i].wary, people[i].crouch) = (.fights, prize, n, false) }
            bangs.append(Bang(at: prize, born: n, kind: .blast))
            traces.append(Trace(at: prize, born: n, kind: 2))
            noise(site, .blast, at: prize, reach: 400, loud: true)
        }
        // Captors who have been left alone long enough with the alarm ringing take those they hold and go.
        if alarmed, !fled, secured == nil, aim == .hostages || aim == .capture, let a = alarm, n > a + 1200 + Int(site.seed % 750), site.road.count > 1, raiders(by: prize, within: 14, site) == 0,
           let captor = people.indices.first(where: { people[$0].side == 1 && people[$0].duty == Site.Post.Duty.captor.rawValue && people[$0].able }) {
            fled = true
            (people[captor].mode, people[captor].dest, people[captor].wary, people[captor].leg) = (.fights, site.road[0], -100_000, -7)
            for j in people.indices where people[j].side == 2 && people[j].mode == .bound { (people[j].mode, people[j].unit) = (.led, captor) }
            say("MOVE THEM", from: site.radio, to: prize, rank: 1, side: 1)
            tell(aim == .hostages ? "They are taking the hostages away." : "They are taking him away.", weight: 9, about: prize)
        }
        if fled, victor == nil {
            for j in people.indices where people[j].side == 2 && people[j].mode == .led && people[people[j].unit].side == 1 {
                let c = people[j].unit
                people[j].dest = people[c].at - people[c].face * 1.2
                if !people[c].able { people[j].mode = .bound; people[j].dest = people[j].at; prize = people[j].at } else { prize = people[c].at }
                if simd_distance(people[c].at, site.road[0]) < 2.5 { (people[j].mode, victor, ended) = (.gone, 1, "the captors got away with them") }
            }
        }
        // Whoever has not got to where the team is fetched in two minutes and a half is left, and taken.
        if let c = called, n > c + 4500 { for i in people.indices where people[i].side == 0 && people[i].able { (people[i].mode, people[i].crouch) = (.yields, true) } }
        guard victor == nil, phase >= .approach, !elements.isEmpty, !elements.contains(where: { $0.task == .lands }) else { if victor != nil { phase = .over }; return }
        if !people.contains(where: { $0.side == 0 && $0.able }) {
            // What the team has mined goes up before anybody says how it ended, while there is light to see it by.
            if let f = fuse { fuse = min(f, n + 45); return }
            let team = people.reduce(0) { $0 + ($1.side == 0 ? 1 : 0) }, held = people.reduce(0) { $0 + ($1.side == 2 ? 1 : 0) }
            if secured != nil, left > 0, held == 0 || saved > 0 { (victor, ended) = (0, "out with \(held > 0 ? "\(saved) of \(held), and " : "")\(left) of \(team) of its own") }
            else { (victor, ended) = (1, secured != nil && left > 0 ? "the team got out without those it came for" : secured != nil ? "nobody got out" : left > 0 ? "the team was driven off" : "the team was lost") }
        }
    }
}
