import AppKit
import Foundation
import StrataCore
import simd

// Raids without a picture of their own: the place alone, and many fought through for their numbers.

var engagement: Engagement { Engagement(Wish(era: a.era ?? .drones, action: a.action ?? .rescue), seed: a.seed) }

/// A place as its seed makes it, eight pixels to the metre: walls white, windows blue, fences green, the garrison red, the ways in yellow.
func place() {
    let s = Site.make(seed: a.seed, grid: a.size, engagement, place: a.set["place"].map { Int($0) }), k = 8
    let c = CGContext(data: nil, width: s.w * k, height: s.h * k, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(s.h * k))
    c.scaleBy(x: CGFloat(k), y: -CGFloat(k))
    let tints: [Site.Ground: (CGFloat, CGFloat, CGFloat)] = [.sand: (0.13, 0.11, 0.07), .grass: (0.05, 0.10, 0.04), .scrub: (0.08, 0.09, 0.04), .tarmac: (0.07, 0.07, 0.08), .concrete: (0.12, 0.12, 0.12), .gravel: (0.11, 0.10, 0.09),
                                                              .water: (0.01, 0.04, 0.10), .deck: (0.12, 0.09, 0.06), .floor: (0.16, 0.14, 0.12), .tile: (0.18, 0.18, 0.17), .wood: (0.15, 0.10, 0.06), .rail: (0.09, 0.08, 0.08)]
    for y in 0..<s.h { for x in 0..<s.w {
        let t = tints[s.ground[y * s.w + x]]!, l = CGFloat(0.5 + min(s.lit[y * s.w + x], 1))
        c.setFillColor(red: t.0 * l, green: t.1 * l, blue: t.2 * l, alpha: 1)
        c.fill(CGRect(x: x, y: y, width: 1, height: 1))
    } }
    for l in s.lines {
        let (r, g, b, wide): (CGFloat, CGFloat, CGFloat, CGFloat) = [(1, 1, 1, 0.3), (0.3, 0.6, 1, 0.2), (0.3, 0.9, 0.4, 0.12), (0.7, 0.7, 0.5, 0.2), (0.3, 0.3, 0.3, 0.1), (0.6, 0.5, 0.4, 0.12), (0.5, 0.4, 0.3, 0.1), (0.2, 0.5, 0.8, 0.12), (0.3, 0.3, 0.2, 0.1), (1, 0.8, 0.3, 0.15), (0.2, 0.5, 0.2, 0.12)][Int(l.kind)]
        c.setStrokeColor(red: r, green: g, blue: b, alpha: 1)
        c.setLineWidth(wide)
        c.move(to: CGPoint(x: CGFloat(l.a.x), y: CGFloat(l.a.y)))
        c.addLine(to: CGPoint(x: CGFloat(l.b.x), y: CGFloat(l.b.y)))
        c.strokePath()
    }
    func dot(_ p: SIMD2<Float>, _ r: CGFloat, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) {
        c.setFillColor(red: red, green: green, blue: blue, alpha: 1)
        c.fillEllipse(in: CGRect(x: CGFloat(p.x) - r, y: CGFloat(p.y) - r, width: 2 * r, height: 2 * r))
    }
    for d in s.doors { dot(d.at, 0.3, 1, 0.5, 0) }
    for p in s.posts { dot(p.at, 0.35, p.duty == .sleeper ? 0.5 : 1, 0.1, p.duty == .captor ? 0.8 : 0.1) }
    for p in s.parked { dot(p.at, 1, 0.5, 0.5, 0.6) }
    for p in s.ways { dot(p, 0.8, 1, 1, 0) }
    for p in s.perches { dot(p, 0.5, 0, 1, 1) }
    dot(s.lz, 1.5, 0, 1, 0); dot(s.prize, 0.7, 1, 0, 1)
    if let m = s.mains { dot(m, 0.5, 1, 1, 1) }
    let to = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a.file) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(to, c.makeImage()!, nil)
    CGImageDestinationFinalize(to)
    print("\(s.theme) \(s.aim), \(s.w) by \(s.h) m: \(s.rooms.count) rooms, \(s.doors.count) doors, \(s.posts.count) guards (\(s.posts.filter { $0.duty == .sleeper }.count) asleep) against \(s.team), \(s.held) held; uses \(Dictionary(grouping: s.rooms, by: \.use).map { "\($0.key) \($0.value.count)" }.sorted().joined(separator: ", "))")
}

/// Many raids fought through without a picture: who wins, how long it takes on the screen, and how each ended.
func raids() {
    let e = engagement, lock = NSLock(), group = DispatchGroup(), threads = min(a.threads, 4), start = Date()
    var lines = [String](repeating: "", count: a.count), odds: Float = 0, again = 0.0, wins = 0, lasted: [Double] = [], ends: [String: Int] = [:], thought = 0.0, fought = 0.0
    for t in 0..<threads {
        DispatchQueue.global().async(group: group) {
            for i in stride(from: t, to: a.count, by: threads) {
                let seed = a.seed &+ UInt32(i), began = Date()
                var (site, m) = Mission.begin(seed: seed, grid: a.size, e, place: a.set["place"].map { Int($0) }, plays: Int(a.set["plays"] ?? 8), threads: 1)
                let met = Date()
                var was = "", slowest = 0.0, read: Float = -1
                while m.victor == nil, m.n < 12600 {
                    m.tick(site)
                    if m.wonders == m.n { let t = Date(); m.answer = m.pondered(site); slowest = max(slowest, Date().timeIntervalSince(t)) }
                    // --marks 1: what every element does, whenever one of them does something else.
                    let now = m.elements.map { "\($0.name) \($0.task) \($0.at)/\($0.rooms.count) \($0.men.filter { m.people[$0].able }.count)" }.joined(separator: ", ")
                    if a.marks, now != was { was = now; print(String(format: "%6.1f s  ", Double(m.n) / 30) + now) }
                    // --set who=250: at that second, every one of the team still there and whoever he leads: where, where to, and what holds him.
                    if a.marks, let who = a.set["who"], m.n == Int(who * 30) {
                        for (i, p) in m.people.enumerated() where p.side == 0 && p.able || p.side == 2 && p.mode == .led {
                            print(String(format: "         %@ %d %@ at %.1f %.1f to %.1f %.1f, %d corners, room %d, %@, foe %d, pinned %.1f, stun %d, leads or follows %d", p.side == 0 ? "man" : "led", i, "\(p.mode)", p.at.x, p.at.y, p.dest.x, p.dest.y, p.path.count, site.roomAt(p.at), site.free(site.cell(p.at)) ? "free" : "blocked", p.foe, p.pinned, max(p.stun - m.n, 0), p.unit))
                            if p.side == 2 {
                                let k = site.cell(p.at), l = m.people[p.unit].at
                                print("           ways: to dest \(site.way(from: p.at, to: p.dest, m.north, m.west, door: 3, over: 8).count), to him \(site.way(from: p.at, to: l, m.north, m.west, door: 3, over: 8).count), dest free \(site.free(site.cell(p.dest))) room \(site.roomAt(p.dest)); edges n \(m.north[k]) s \(m.north[k + site.w]) w \(m.west[k]) e \(m.west[k + 1]); site's n \(site.north[k]) s \(site.north[k + site.w]) w \(site.west[k]) e \(site.west[k + 1])")
                            }
                        }
                    }
                    // And what is told of it, as it is written.
                    if a.marks { for l in m.telling.lines.sorted(by: { ($0.born, $0.row) < ($1.born, $1.row) }) where l.born > read { read = l.born; print(String(format: "%6.1f s  told from %.1f to %.1f%@: %@", Double(m.n) / 30, l.born, l.gone, l.struck == nil ? "" : ", struck out", l.words)) } }
                }
                let down = m.people.filter { $0.side == 0 && $0.mode == .down }.count, guards = m.people.filter { $0.side == 1 }
                let end = m.victor == nil ? "nothing came of it: \(m.phase), \(m.elements.map { "\($0.name) \($0.task)" }.joined(separator: ", "))" : m.ended
                let line = String(format: "seed %4d  %@ %@  %2d against %2d  %@ (%.0f in 10 of %@)  %@ in %3.0f s: %@; %d of the team down, %d guards down, %d gave up%@", Int(seed), "\(site.theme)".padding(toLength: 9, withPad: " ", startingAt: 0),
                                  "\(site.aim)".padding(toLength: 8, withPad: " ", startingAt: 0), site.team, site.posts.count, m.schemes.isEmpty ? "-" : m.schemes[m.chosen].name, (m.schemes.isEmpty ? 0 : m.schemes[m.chosen].odds) * 10,
                                  m.schemes.map { String(format: "%.0f", $0.odds * 10) }.joined(separator: "/"), m.victor == 0 ? "won " : "lost", Double(m.n) / 30, end, down,
                                  guards.filter { $0.mode == .down }.count, guards.filter { $0.mode == .yields }.count, (m.alarm ?? .max) < (m.mark ?? .max) ? ", found out" : "")
                lock.lock()
                lines[i] = line
                if m.victor == 0 { wins += 1 }
                odds += m.schemes.isEmpty ? 0 : m.schemes[m.chosen].odds
                again = max(again, slowest)
                lasted.append(Double(m.n) / 30)
                ends[m.victor == nil ? "nothing came of it" : m.ended.components(separatedBy: CharacterSet.decimalDigits).joined(), default: 0] += 1
                thought += met.timeIntervalSince(began); fought += Date().timeIntervalSince(met) / Double(m.n)
                lock.unlock()
            }
        }
    }
    group.wait()
    lines.forEach { print($0) }
    lasted.sort()
    print(String(format: "the team won %d of %d, and its leaders had reckoned with %.0f; on the screen %.0f s at least, %.0f in the middle, %.0f at most; the council took %.2f s, the longest second thoughts %.2f s, and a tick %.3f ms; all of it %.0f s", wins, a.count, odds, lasted[0], lasted[lasted.count / 2], lasted[lasted.count - 1],
                 thought / Double(a.count), again, fought / Double(a.count) * 1000, Date().timeIntervalSince(start)))
    for (k, v) in ends.sorted(by: { $0.value > $1.value }) { print("  \(v)  \(k)") }
}
