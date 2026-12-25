import Foundation
import simd

/// A place on the map of a fight that somebody's words can name. What it is called there is what is written on the map, so the two never differ.
package struct Label {
    /// As the words have it, "the" and all; its middle; and half of what it takes up either way, or nothing if it is written on the place itself.
    package var name: String, at: SIMD2<Float>, half: SIMD2<Float>
    /// Whose it is, if it is ours to one side and theirs to the other.
    var side: Int?
    /// What else it is called, some of it only for as long as it is true.
    package var also: [String]
    package init(_ name: String, at: SIMD2<Float>, half: SIMD2<Float> = .zero, side: Int? = nil, also: [String] = []) { (self.name, self.at, self.half, self.side, self.also) = (name, at, half, side, also) }

    private var bare: String { name.hasPrefix("the ") ? String(name.dropFirst(4)) : name }
    package var written: String { bare.uppercased() }
    /// Whether it is called after where it lies: then the compass shows that too.
    private var bears: Bool { name.hasSuffix(" wall") || name.hasSuffix(" gate") || Label.compass.contains(name) }
    /// The points of the compass, from the north round by the east; and what lies between them all.
    package static let compass = ["the north", "the north-east", "the east", "the south-east", "the south", "the south-west", "the west", "the north-west", "the middle"]

    /// Which of the places some words name, and which points of the compass (Label.compass); and what is left of the words. `side`: who says or hears them. `about`: where that is.
    package static func named(in words: String, by side: Int, among labels: [Label], about: SIMD2<Float>? = nil) -> (labels: [Int], points: [Int], rest: String) {
        var text = " " + String(words.lowercased().map { $0.isLetter || $0 == "-" || $0 == "'" ? $0 : " " }) + " ", found = Set<Int>(), points = Set<Int>()
        func point(_ s: String) { for (k, p) in compass.enumerated() where s.contains(" \(p) ") { points.insert(k) } }
        var phrases: [String: [Int]] = [:]
        for (i, l) in labels.enumerated() {
            for n in [l.name] + l.also {
                guard let whose = l.side else { phrases[n, default: []].append(i); continue }
                let noun = n.hasPrefix("the ") ? String(n.dropFirst(4)) : n
                for said in whose == side ? ["our \(noun)", "the \(noun)", noun] : ["their \(noun)"] { phrases[said, default: []].append(i) }
            }
        }
        for (said, all) in phrases.sorted(by: { ($0.key.count, $0.key) > ($1.key.count, $1.key) }) where text.contains(" \(said) ") {
            text = text.replacingOccurrences(of: " \(said) ", with: " . ")
            // Of several enemies' camps it is the one that the words are about.
            if let about, labels[all[0]].side != nil { found.insert(all.min { simd_distance(labels[$0].at, about) < simd_distance(labels[$1].at, about) }!) } else { found.formUnion(all) }
            if all.contains(where: { labels[$0].bears }) { point(" \(said) ".replacingOccurrences(of: " wall ", with: " ").replacingOccurrences(of: " gate ", with: " ")) }
        }
        point(text)
        return (found.sorted(), points.sorted(), text)
    }
    /// What some words call a place that is not on the map, if they do: for the workbench.
    package static func missing(from words: String, by side: Int, among labels: [Label]) -> String? {
        let rest = named(in: words, by: side, among: labels).rest.split(separator: " ").map(String.init)
        return zip(rest, rest.dropFirst()).first { ["the", "our", "their", "that"].contains($0) && places.contains($1) }.map { "\($0) \($1)" }
            ?? rest.first { ["hill", "ridge", "dune", "ford", "bridge", "island", "shore", "barracks", "headquarters"].contains($0) }
    }
    private static let places: Set = ["ground", "crossing", "causeway", "fort", "square", "town", "pass", "narrows", "street", "crossroads", "road", "plain", "camp", "command", "wall", "gate", "breach", "keep", "trench", "wire", "wood", "river", "water", "village", "redoubt",
                                      "station", "factory", "house", "strait", "coast", "huts", "window", "roof", "room", "radar", "gun", "wagons", "yard", "building"]
}

extension Era {
    /// What a general's seat is called.
    var camp: String { switch self { case .bronze, .antiquity, .medieval, .powder: "camp"; case .greatWar: "headquarters"; case .worldWar, .jets, .drones: "command post" } }
}

extension Command {
    /// Every place that is named in this fight.
    package var labels: [Label] {
        if streets, let a = campaign?.attack {
            // The house is the one they are fighting for, and so are its parts.
            let house = house(a.plan.sector)
            return charted.map { l in var l = l; if l.name == house { l.also = ["the wall", "the roof", "the door", "the window"] }; return l }
        }
        guard let s = besieging, let now = s.storms.last?.storm else { return charted }
        // While they storm it, the wall is that one.
        let site = charted.firstIndex { $0.name == "the \(compass(now.site))" }
        return charted.enumerated().map { i, l in
            var l = l
            if i == site { l.also = ["the wall", "the breach"] + (now.way == .ram ? ["the gate"] : []) }
            return l
        }
    }
    func chart() -> [Label] {
        var all: [Label] = []
        if let hold = field.stronghold {
            // Those he can come at, and wherever there is a gate. Several that look the same way have one name: it stands at the one he is after, or else in the middle of them.
            let siege = besieging?.storms.first?.storm ?? besieging?.storm, after = [siege?.site, siege?.again, siege?.show]
            let walls = hold.stretches.indices.filter { hold.stretches[$0].gate != nil || simd_dot(hold.stretches[$0].out, hold.out) > 0.3 && hold.stretches[$0].long > 40 }
            for (name, same) in Dictionary(grouping: walls, by: compass).sorted(by: { $0.value[0] < $1.value[0] }) {
                let middle = same.reduce(SIMD2<Float>()) { $0 + hold.stretches[$1].mid } / Float(same.count)
                let k = after.compactMap { $0 }.first(where: same.contains) ?? same.min { simd_distance(hold.stretches[$0].mid, middle) < simd_distance(hold.stretches[$1].mid, middle) }!
                all.append(Label("the \(name)", at: hold.stretches[k].mid, half: SIMD2(repeating: 14)))
            }
            all.append(Label("the keep", at: hold.keep, half: SIMD2(repeating: 26)))
            all.append(Label("the \(era.camp)", at: field.camps[0].seat, half: SIMD2(repeating: 26), side: 0))
            return all
        }
        if !dugIn { for i in field.places.indices { let s = places.name(i); if !s.dull { all.append(Label(s.name, at: field.places[i].at, half: SIMD2(repeating: 10))) } } }
        if streets {
            for k in field.setting!.keeps.indices {
                let what = commanded(k)
                if !all.contains(where: { $0.name == what.name }) { all.append(Label(what.name, at: field.setting!.keeps[k].commands)) }
                let keep = field.setting!.keeps[k], across = SIMD2(-keep.way.y, keep.way.x)
                all.append(Label(house(k), at: keep.at, half: simd_abs(keep.way) * keep.half.x + simd_abs(across) * keep.half.y))
            }
        } else if dugIn {
            let trace = field.setting!.trace
            func front(_ s: Int, _ y: Float) -> SIMD2<Float> { trace[s][0].min { abs($0.y - y) < abs($1.y - y) }! }
            for k in 0..<Campaign.sectors {
                let y = Campaign.middle(k, field), at = (front(0, y) + front(1, y)) / 2
                all.append(Label(part(at).name, at: at))
            }
            for s in 0..<2 { all.append(Label("the trench", at: front(s, 0.1 * Float(field.size.y)), half: SIMD2(repeating: 8), side: s, also: ["wire"])) }
        } else {
            for s in 0..<sides { for foe in s + 1..<max(sides, s + 1) { if let b = between(s, foe), !all.contains(where: { $0.name == b.name }) { all.append(Label(b.name, at: b.at)) } } }
        }
        for s in 0..<sides { all.append(Label("the \(era.camp)", at: field.camps[s].seat, half: SIMD2(repeating: 26), side: s)) }
        return all
    }
    /// Where men will stand that no way over the field tells of: on the walls, before them and in the ward; and between the trenches, where they come across. No place for a name.
    package var battlegrounds: [SIMD2<Float>] {
        if let hold = field.stronghold {
            return hold.stretches.flatMap { s -> [SIMD2<Float>] in
                let along = SIMD2(-s.out.y, s.out.x) * s.long / 2, before = simd_dot(s.out, hold.out) > 0.3
                return (-3...3).flatMap { k in (before ? [-40, -20, 0, 20, 40, 60, 80, 100] : [-12, 0, 12] as [Float]).map { s.mid + along * Float(k) / 3 + s.out * $0 } }
            }
        }
        guard dugIn, let trace = field.setting?.trace else { return [] }
        return (0..<Campaign.sectors).flatMap { k -> [SIMD2<Float>] in
            let y = Campaign.middle(k, field), ends = (0..<2).map { s in trace[s][0].min { abs($0.y - y) < abs($1.y - y) }! }
            return (0...30).flatMap { i in [-60, -30, -12, 0, 12, 30, 60].map { simd_mix(ends[0], ends[1], SIMD2(repeating: Float(i) / 30)) + SIMD2(0, $0) } }
        }
    }
    /// What a building in a city looks down on, and what the building is called after it.
    func commanded(_ k: Int) -> Spot {
        let keep = field.setting!.keeps[k], plain: Spot
        switch keep.kind { case .bridge: plain = Spot("bridge", "by"); case .square: plain = Spot("square", "on"); case .station: plain = Spot("station", "by"); case .crossroads: plain = Spot("crossroads", "at") }
        let near = field.places.indices.filter { places.name($0).name.hasSuffix(plain.name) && simd_distance(field.places[$0].at, keep.commands) < 150 }.min { simd_distance(field.places[$0].at, keep.commands) < simd_distance(field.places[$1].at, keep.commands) }
        return Spot(near.map { places.name($0).name } ?? "the " + plain.name, plain.how)
    }
    func house(_ k: Int) -> String {
        let keeps = field.setting!.keeps
        return Gazetteer.told(keeps.indices.map { Spot("house " + commanded($0).at, "in") }, keeps.map(\.at), SIMD2<Float>(field.size))[k].name
    }

    /// What lies all along between two camps: water, or a wood.
    func between(_ a: Int, _ b: Int) -> (name: String, at: SIMD2<Float>, water: Bool)? {
        let own = field.camps[min(a, b)], camp = field.camps[max(a, b)], from = own.at + own.face * own.depth / 2, to = camp.at + camp.face * camp.depth / 2, right = camp.along
        var wet = 0, wooded = 0, at = (from + to) / 2, broad = 0
        for x in [-0.3, -0.15, 0, 0.15, 0.3] as [Float] {
            let line = stride(from: Float(0), through: 1, by: 0.02).map { simd_mix(from, to, SIMD2(repeating: $0)) + right * x * camp.width }.filter { all($0 .> 0) && all($0 .< SIMD2<Float>(field.size)) }
            let water = line.filter { field.water[field.index($0)] > 0 }
            if !water.isEmpty { wet += 1; broad = max(broad, water.count) }
            if x == 0, !water.isEmpty { at = water[water.count / 2] }
            if line.filter({ field.cover[field.index($0)] > 0.4 }).count * 3 > line.count { wooded += 1 }
        }
        return wet >= 4 ? (Float(broad) * 0.02 * simd_distance(from, to) < 160 ? "the river" : "the water", at, true) : wooded >= 4 ? ("the wood", at, false) : nil
    }
}
