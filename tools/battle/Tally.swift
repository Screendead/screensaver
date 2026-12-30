import Foundation
import Strata
import StrataCore
import simd

/// Whether what the legend says of a fight agrees with the fight, from its first tick to its last: its sorts add up to its first row, the first row to the men there are, and no number goes
/// up but for a reason: aircraft that came, a ship that was taken, help for a garrison. And that what it costs only ever grows.
func tallies() {
    var wrong = 0
    for action in Action.allCases where (a.action ?? action) == action { for era in action.ready where (a.era ?? era) == era {
        let t = theatre(nil, Wish(era: era, action: action, armies: action == .battle ? a.armies : nil))
        let first = t.fight.tally, rows = first.rows
        var was = first, ups = rows.map { _ in 0 }, late: [String] = [], flew = Set<Int>(), spent = 0.0, counts = 0
        func odd(_ what: String) { if late.count < 5 { late.append(String(format: "%.1f s: ", Double(t.fight.n) / Double(Battle.rate)) + what) }; wrong += 1 }
        if rows.count > Tally.most { odd("\(rows.count) rows") }
        while t.fight.victor == nil, t.fight.n < t.fight.longest, Double(t.fight.n) < a.secs * Double(Battle.rate) { autoreleasepool {
            t.run(to: Double(t.fight.n + 1) / Double(Battle.rate))
            let began = DispatchTime.now().uptimeNanoseconds, now = t.fight.tally
            (spent, counts) = (spent + Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6, counts + 1)
            if now.rows.map(\.name) != rows.map(\.name) { odd("other rows: \(now.rows.map(\.name))") }
            let c = (t.fight as? Battle)?.command, sides = now.rows[0].many.count
            for s in 0..<sides {
                let sum = now.rows.dropFirst().filter(\.counted).reduce(0) { $0 + ($1.many[s] ?? 0) }
                if now.rows.contains(where: \.counted), sum != now.rows[0].many[s] { odd("the sorts of side \(s) come to \(sum), not \(now.rows[0].many[s] ?? -1)") }
                guard let c else { continue }
                let men = c.beaten[s] && !(s == 0 && c.besieging?.leaving != nil) ? 0 : c.units.reduce(0) { $0 + ($1.side == s && !$1.phantom && $1.drill.long == 0 && !($1.arm == .guns && era == .powder) ? Int($1.report.men + $1.report.broken) : 0) }
                if men != now.rows[0].many[s] { odd("side \(s) has \(men) men, not \(now.rows[0].many[s] ?? -1)") }
            }
            let new = Set(c?.skies?.flyers.map(\.id) ?? []).subtracting(flew).count + (c?.above(after: 0) == nil ? 0 : 1)
            flew.formUnion(c?.skies?.flyers.map(\.id) ?? [])
            for (k, r) in now.rows.enumerated() where r.many.count == was.rows[k].many.count { for s in 0..<sides {
                let up = (r.many[s] ?? 0) - (was.rows[k].many[s] ?? 0)
                guard up > 0 else { continue }
                ups[k] += up
                if c != nil, up > (["Aircraft", "Helicopters", "Drones"].contains(r.name) ? new : 0) { odd("side \(s) has \(up) more \(r.name)") }
                if action == .raid || action == .rescue { late.append(String(format: "%.0f s: side %d has %d more ", Double(t.fight.n) / Double(Battle.rate), s, up) + r.name) }
            } }
            for s in 0..<sides where now.cost[s] < was.cost[s] - 0.01 { odd("side \(s) has its money back: \(was.bill[s]), then \(now.bill[s])") }
            // What one fleet has more, the other has less.
            if action == .sea { for (r, before) in zip(now.rows, was.rows) where r.many.reduce(0, { $0 + ($1 ?? 0) }) > before.many.reduce(0, { $0 + ($1 ?? 0) }) { odd("more \(r.name) than there were") } }
            was = now
        } }
        func said(_ t: Tally) -> String { t.rows.map { r in r.name + " " + r.many.map { $0.map(String.init) ?? "-" }.joined(separator: ":") }.joined(separator: ", ") + "; \(t.coin) " + t.bill.joined(separator: " : ") }
        print("\(action.rawValue) \(era.rawValue), seed \(a.seed), \(Int(t.fight.n / Battle.rate)) s\(t.fight.victor.map { ", won by side \($0)" } ?? ""); counted in \(String(format: "%.3f", spent / Double(max(counts, 1)))) ms")
        print("   first  " + said(first))
        print("   last   " + said(was))
        print("   in all more by  " + zip(rows, ups).filter { $0.1 > 0 }.map { "\($0.0.name) \($0.1)" }.joined(separator: ", "))
        if let b = t.fight as? Battle {
            // The men themselves, as the soldiers have them, whom command hears of three ticks later.
            let there = b.people.filter { !b.command.units[$0.unit].phantom }
            print("   on the ground  " + (0..<b.command.sides).map { s in "\(there.filter { b.command.units[$0.unit].side == s }.count)" }.joined(separator: ":") + "; and it says  " + b.story)
        } else { print("   it says  " + t.fight.story) }
        for l in late { print("   * " + l) }
    } }
    print(wrong == 0 ? "every number agrees" : "\(wrong) that do not agree")
}
