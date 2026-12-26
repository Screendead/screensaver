import Foundation
import Strata
import StrataCore
import simd

// Whether a fight is heard as it is seen. The picture of a fight at sea and of a raid is drawn from records of what flashes, strikes and splashes, each with the moment it is first
// seen at; this plays the fight through the saver's own mixer and holds what was given a sound against those records, one to one.

/// One thing that is seen or heard: when, in the onlooker's seconds; where, in units; whether it is a gun that fires or what a shot does when it comes down.
private struct Mark { var at: Float, place: SIMD2<Float>, gun: Bool }

private struct Lines {
    var seen: [Mark] = [], heard: [Mark] = []
    /// How far from where it is seen a thing may be said to be, in units.
    let near: Float

    /// Each thing seen with the sound that is nearest to it in time of those from about its place, no sound twice: how late the sound is, or nil if there is none within ten seconds.
    func pairs(gun: Bool) -> (late: [Float?], spare: Int) {
        let s = seen.filter { $0.gun == gun }, h = heard.filter { $0.gun == gun }
        var all: [(off: Float, s: Int, h: Int)] = []
        for (i, a) in s.enumerated() { for (j, b) in h.enumerated() where abs(b.at - a.at) < 10 && simd_distance(a.place, b.place) < near { all.append((abs(b.at - a.at), i, j)) } }
        var late = [Float?](repeating: nil, count: s.count), used = [Bool](repeating: false, count: h.count)
        for p in all.sorted(by: { ($0.off, $0.s, $0.h) < ($1.off, $1.s, $1.h) }) where late[p.s] == nil && !used[p.h] { late[p.s] = h[p.h].at - s[p.s].at; used[p.h] = true }
        return (late, used.filter { !$0 }.count)
    }
    func line(_ what: String, gun: Bool) -> String {
        let (late, spare) = pairs(gun: gun), found = late.compactMap { $0 }.sorted { abs($0) < abs($1) }, all = max(late.count, 1)
        guard !late.isEmpty else { return "\(what): none seen, \(spare) heard" }
        func within(_ s: Float) -> Int { found.filter { abs($0) <= s }.count * 100 / all }
        return "\(what): \(late.count) seen, \(within(0.04))% heard within 40 ms, \(within(0.1))% within 100 ms, \((late.count - found.count) * 100 / all)% not at all; "
            + (found.isEmpty ? "" : String(format: "half are off by %.0f ms or more, a tenth by %.0f; ", 1000 * abs(found[found.count / 2]), 1000 * abs(found[found.count * 9 / 10]))) + "\(spare) heard that nobody sees"
    }
}

/// `sync`: every sea fight and raid there is, or `--era` and `--action`; `--count` seeds of each; from `--from` seconds or from its first shot, for `--secs` of light.
func sync() {
    let many = a.count == 200 ? 1 : a.count, picked = CommandLine.arguments.contains("--from")
    for action in [Action.sea, .raid, .rescue] where (a.action ?? action) == action { for era in action.ready where (a.era ?? era) == era { for k in 0..<many {
        let seed = a.seed &+ UInt32(k), track = Track(seed: seed), venue = Venue(era: era, action: action, pace: 30)
        track.orchestra.fade(to: 1)
        var marks: Lines, left = a.secs, began: Float?, starts: [(sample: Int, at: Float)] = [], shown: [Mark] = []
        /// A tick that is seen: what it says is heard, and what the picture first shows in it is noted.
        func listen(_ din: Din, _ from: Float, _ new: [Mark]) {
            starts.append((track.orchestra.clock + Orchestra.latency, from))
            // What goes up at once in one place is one thing.
            for m in new where !shown.suffix(40).contains(where: { $0.gun == m.gun && $0.at == m.at && simd_distance($0.place, m.place) < 2 }) { shown.append(m) }
            track.orchestra.hear(din, on: venue)
            track.play(30)
        }
        if action == .sea {
            let sea = Sea(seed: seed, size: SIMD2(1728, 1120), era: era)
            var f = Armada(sea, era: era, seed: seed, houses: ["A", "B"])
            var last: [Int16: Int] = [:]
            marks = Lines(near: 60)
            while f.victor == nil, left > 0, f.time < 420 {
                let from = f.time
                f.step(sea)
                // The streaks of one gun that come within a third of a second are one burst.
                let streaks = f.shots.filter { $0.kind == .flak && $0.born > f.clocked && $0.born <= f.clock && f.n >= last[$0.by] ?? 0 }.map { s -> Mark in
                    last[s.by] = f.n + 10
                    return Mark(at: from + (s.born - f.clocked) / (f.clock - f.clocked) / 30, place: s.from, gun: true)
                }
                let fresh = streaks + f.bangs.filter { $0.born > from && $0.born <= f.time }.compactMap { b -> Mark? in
                    switch Armada.Bang.Kind(rawValue: b.kind)! {
                    case .muzzle, .launch: return Mark(at: b.born, place: b.at, gun: true)
                    case .hit, .splash, .burst, .magazine, .flak, .ram, .plume: return Mark(at: b.born, place: b.at, gun: false)
                    default: return nil
                    }
                }
                if began == nil, picked ? f.time >= Float(a.from) : !fresh.isEmpty { began = f.time }
                guard began != nil, f.dim.y == 0 else { continue }
                left -= 1 / 30
                listen(f.din, from, fresh)
            }
            marks.seen = shown
            marks.heard = heard(track, starts, sea.size)
        } else {
            let (site, first) = Mission.begin(seed: seed, grid: SIMD2(1728, 1120), Engagement(Wish(era: era, action: action), seed: seed), plays: 2)
            var m = first
            marks = Lines(near: 3)
            while m.victor == nil, left > 0, m.n < 12600 {
                let from = Float(m.n) / 30
                m.tick(site)
                // Drawn from the tick after on.
                let shown = Float(m.n) / 30, fresh = m.shots.filter { $0.born == m.n }.map { Mark(at: shown, place: $0.from, gun: true) } + m.bangs.filter { $0.born == m.n }.map { Mark(at: shown, place: $0.at, gun: false) }
                if began == nil, picked ? from >= Float(a.from) : !fresh.isEmpty { began = from }
                guard began != nil else { continue }
                left -= 1 / 30
                listen(m.din, from, fresh)
            }
            marks.seen = shown
            marks.heard = heard(track, starts, site.size)
        }
        print(String(format: "\(action.rawValue) \(era.rawValue), seed \(seed), %.0f s from %.0f s on", a.secs - max(left, 0), began ?? 0))
        print("   " + marks.line("guns", gun: true))
        print("   " + marks.line("what they do", gun: false))
    } } }
}
/// The single sounds that were played, each at the onlooker's second that was on the screen as it began.
private func heard(_ track: Track, _ starts: [(sample: Int, at: Float)], _ size: SIMD2<Float>) -> [Mark] {
    let guns: Set<String> = ["cannon", "gun", "mortar", "launch", "musket", "rifle", "round", "suppressed", "rattle"], falls: Set<String> = ["crash", "plates", "blast", "bomb", "magazine", "splash", "breach", "flashbang"]
    return (track.orchestra.journal ?? []).compactMap { j in
        guard guns.contains(j.voice) || falls.contains(j.voice), let s = starts.last(where: { $0.sample <= j.when }) ?? starts.first else { return nil }
        return Mark(at: s.at + Float(j.when - s.sample) / 48000, place: j.at * size, gun: guns.contains(j.voice))
    }
}
