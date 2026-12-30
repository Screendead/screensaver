import simd

/// Where those who sit before a place stand while they wait: every company, party and engine on ground of its own, as wide and as deep as it is, and a lane left open to where they mean to get in.
extension Command {
    /// What a unit waits for, and so in which line it stands. Its raw value also says who chooses his ground first.
    private enum Line: Int, CaseIterable { case ladders, van, wave, next, near, far, berth, back, camp }

    /// The ground a unit takes up when it stands in a block: how deep, and half as wide.
    private func block(_ i: Int) -> SIMD2<Float> { var u = units[i]; u.shape = .block; return u.extent }
    /// The first free ground for a block in one of some rings round the place, the nearest to `about` and to the walls.
    private func seat(_ e: SIMD2<Float>, _ rings: [Float], _ about: Float, _ taken: [Plot], round most: Float = 1.5) -> Plot? {
        var best: Plot?, least = Float.infinity
        for far in rings {
            let behind = far - rings[0], step = 10 / far
            guard behind < least else { break }
            for k in 0..<Int(2 * most / step) {
                let turn = Float((k + 1) / 2) * step * (k % 2 == 0 ? 1 : -1), cost = behind + abs(turn) * far
                guard cost < least else { break }
                let at = hold.at + turned(hold.out, about + turn) * far, ahead = -turned(hold.out, about + turn)
                var p = Plot(at: at, ahead: ahead, half: SIMD2(e.x / 2 + 3, e.y + 4))
                p.reach = simd_length(p.half)
                let x = ahead * e.x / 2, y = p.aside * e.y
                guard [at, at + x + y, at + x - y, at - x + y, at - x - y].allSatisfy(firmly), taken.allSatisfy({ simd_distance_squared($0.at, at) > ($0.reach + p.reach) * ($0.reach + p.reach) || p.off($0).gap > 0 }) else { continue }
                (best, least) = (p, cost)
                break
            }
        }
        return best
    }

    /// Gives a place to whoever has come to wait for something else than before. The others keep theirs.
    func quarter(_ siege: inout Siege, about: Float) {
        let lines = front(siege.storm.site), tries = siege.storms.count, thrown = siege.thrown
        let since = siege.began == nil ? -1 : time - siege.storms.last!.from
        var column = [0, 0, 0], moved: [Line: [Int]] = [:], taken: [Plot] = [], fixed: [Int] = []
        func bearing(_ i: Int, _ line: Line) -> Float {
            guard line == .ladders else { return line == .camp ? 0 : about }
            if siege.tasks[i].role == .ram, let g = hold.stretches.filter({ $0.gate != nil }).max(by: { simd_dot($0.out, hold.out) < simd_dot($1.out, hold.out) })?.gate { return round(foot(g, 0)) }
            return siege.tasks[i].mark >= 0 ? round(foot(siege.tasks[i].mark, 0)) : about
        }
        for i in units.indices where units[i].side == 0 {
            let t = siege.tasks[i], line: Line
            if t.role == .storm { column[t.site] += 1 }
            guard units[i].report.men >= 1 else { continue }
            switch t.role {
            case .shot: line = time > 1.9 * Siege.day ? .near : time > 1.3 * Siege.day ? .far : .camp
            case .storm:
                if (2..<9).contains(t.step) { siege.tasks[i].line = nil; continue }
                if t.step == 9 { line = .back }
                else if t.site == siege.turn, time > Siege.dawn - 30 { line = column[t.site] <= 3 ? .van : .wave }
                else if t.site == siege.turn + 1, siege.began != nil, since > 7 { line = .next }
                else { line = .camp }
            case .ladder, .belfry, .ram:
                if (1..<9).contains(t.step) { siege.tasks[i].line = nil; continue }
                let goes = t.step == 0 && !thrown && (t.role == .ram ? siege.storm.way == .ram : t.site == 1 || siege.storm.way == .escalade)
                line = time <= Siege.dawn - 50 ? .camp : goes ? .ladders : .berth
            case .crew: fixed.append(i); continue
            default: line = .camp
            }
            // Before another wall they stand elsewhere.
            let code = line == .camp || line == .back ? line.rawValue : line.rawValue + 16 * (tries + 1) + 256 * (siege.storm.site + 1)
            if t.line == code, let to = t.to, let face = t.face {
                let e = block(i)
                var p = Plot(at: to, ahead: face, half: SIMD2(e.x / 2 + 3, e.y + 4))
                p.reach = simd_length(p.half)
                taken.append(p)
            } else { siege.tasks[i].line = code; moved[line, default: []].append(i) }
        }
        guard !moved.isEmpty else { return }
        for e in siege.engines where e.at != .zero {
            var p = Plot(at: e.at - e.head * 4, ahead: e.head, half: SIMD2(17, 13))
            p.reach = simd_length(p.half)
            taken.append(p)
        }
        // Nobody who only waits stands where the columns go.
        var lane = Plot(at: before(lines + 190, about), ahead: turned(hold.out, about), half: SIMD2(150, 46))
        lane.reach = simd_length(lane.half)
        // The further back, the wider, for there they come together.
        var fan = Plot(at: before(lines + 235, about), ahead: lane.ahead, half: SIMD2(115, 130))
        fan.reach = simd_length(fan.half)
        for line in Line.allCases {
            guard var who = moved[line] else { continue }
            // In camp whoever is called first lies in front, so that nobody has to go out through the others.
            if line == .camp {
                func called(_ i: Int) -> Int { let t = siege.tasks[i]; return switch t.role { case .shot: 0; case .ladder, .belfry, .ram: 1; case .storm: 2 + t.site; default: 9 } }
                who.sort { (called($0), $0) < (called($1), $1) }
            }
            let rings: [Float] = switch line {
            case .ladders: [62, 92, 122, 152].map { lines + $0 }
            case .van: [74, 120, 166, 212].map { lines + $0 }
            case .wave: [150, 196, 242, 288, 334].map { lines + $0 }
            case .next: [196, 242, 288, 334, 380].map { lines + $0 }
            case .near: [66, 104, 142, 180, 218, 256].map { lines + $0 }
            case .far: [150, 188, 226, 264, 302].map { lines + $0 }
            case .berth: [205, 235, 265, 295, 325, 365, 405, 445].map { lines + $0 }
            case .back: [290, 336, 382, 428, 474].map { lines + $0 }
            case .camp: [265, 311, 357, 403, 449, 495, 541, 587, 633].map { hold.reach + $0 }
            }
            let open = [.ladders, .van, .wave, .next].contains(line) || line == .camp ? [] : [lane, fan]
            for i in who {
                let from = bearing(i, line), p = seat(block(i), rings, from, taken + open) ?? seat(block(i), rings, from, taken, round: 2.8)
                if let p { taken.append(p) }
                (siege.tasks[i].to, siege.tasks[i].face) = (p?.at ?? siege.tasks[i].to ?? units[i].report.at, p?.ahead ?? -turned(hold.out, from))
            }
            // Of two alike, each takes the place that spares them crossing.
            guard line != .ladders else { continue }
            for _ in 0..<6 {
                var any = false
                for (n, i) in who.enumerated() { for j in who[(n + 1)...] where units[i].men == units[j].men && siege.tasks[i].role == siege.tasks[j].role {
                    let a = units[i].report.at, b = units[j].report.at, p = siege.tasks[i].to!, q = siege.tasks[j].to!
                    guard simd_distance_squared(a, q) + simd_distance_squared(b, p) + 1 < simd_distance_squared(a, p) + simd_distance_squared(b, q) else { continue }
                    (siege.tasks[i].to, siege.tasks[j].to) = (q, p)
                    (siege.tasks[i].face, siege.tasks[j].face) = (siege.tasks[j].face, siege.tasks[i].face)
                    any = true
                } }
                if !any { break }
            }
        }
    }
    /// Sends a unit to its place among those who wait, in column if that is any distance.
    func settle(_ i: Int, _ t: Siege.Task) {
        guard let to = t.to, let face = t.face else { return }
        let goal = to + face * block(i).x / 2, far = simd_distance(units[i].at, goal)
        units[i].way = far > 4 ? [goal] : []
        // Not through the place, but round it.
        let from = units[i].at, d = goal - from, near = from + d * simd_clamp(simd_dot(hold.at - from, d) / max(simd_length_squared(d), 1), 0, 1), clear = hold.reach + 50
        if far > 60, simd_distance(near, hold.at) < clear {
            let a = round(from), turn = remainder(round(goal) - a, 2 * .pi)
            if abs(turn) > 0.3 { units[i].way = [before(max(simd_distance(from, hold.at), clear + 12), a + min(max(turn, -0.35), 0.35)), goal] }
        }
        (units[i].look, units[i].charges) = (face, false)
        units[i].shape = far > (units[i].shape == .column ? 45 : 110) ? .column : .block
    }
}
