@testable import StrataCore
import simd
import XCTest

final class LabelTests: XCTestCase {
    private func named(_ words: String, _ side: Int, _ labels: [Label]) -> [String] {
        let n = Label.named(in: words, by: side, among: labels)
        return n.labels.map { "\(labels[$0].written) \(labels[$0].at.x)" } + n.points.map { Label.compass[$0] }
    }

    func testWordsFindTheirPlace() {
        let all = [Label("the ridge", at: SIMD2(1, 0)), Label("the west ridge", at: SIMD2(2, 0)), Label("the camp", at: SIMD2(3, 0), side: 0), Label("the camp", at: SIMD2(4, 0), side: 1), Label("the south-east wall", at: SIMD2(5, 0), also: ["the breach"])]
        XCTAssertEqual(named("Men of the west ridge, stand.", 0, all), ["WEST RIDGE 2.0"])
        XCTAssertEqual(named("A show in the west. Strike on the ridge.", 0, all), ["RIDGE 1.0", "the west"])
        XCTAssertEqual(named("Their camp is not guarded.", 0, all), ["CAMP 4.0"])
        XCTAssertEqual(named("They are in our camp!", 1, all), ["CAMP 4.0"])
        XCTAssertEqual(named("Batter down the south-east wall.", 0, all), ["SOUTH-EAST WALL 5.0", "the south-east"])
        XCTAssertEqual(named("They threw us back out of the breach.", 0, all), ["SOUTH-EAST WALL 5.0"])
        XCTAssertNil(Label.missing(from: "Go round them by the north.", by: 0, among: all))
        XCTAssertEqual(Label.missing(from: "The ford is falling.", by: 0, among: all), "the ford")
    }

    // Wherever something may happen: what would be said of it there names nothing that is not written on the map, and no name stands in two places.
    func testWhateverIsNamedIsOnTheMap() {
        let size = SIMD2(1728, 1120), fights: [(Era, Action)] = [(.bronze, .battle), (.powder, .battle), (.jets, .battle), (.medieval, .siege), (.powder, .siege), (.greatWar, .trenches), (.worldWar, .streets), (.jets, .streets)]
        for (era, action) in fights { for seed in 1...3 as ClosedRange<UInt32> {
            let field = Field(seed: seed, size: size, for: Engagement(Wish(era: era, action: action), seed: seed))
            let c = Command(field: field, houses: League().contenders(seed, sides: 2).map { League().houses[$0] }, men: 3000, seed: seed, wit: .rash), labels = c.labels
            func check(_ w: Word) { let s = w.said(era); if let x = Label.missing(from: s, by: 0, among: labels) { XCTFail("\(era) \(action) \(seed): \(s) (\(x))") } }
            for y in stride(from: Float(20), to: 1120, by: 60) { for x in stride(from: Float(20), to: 1728, by: 60) {
                let p = c.whereabouts(SIMD2(x, y))
                for w in [.losing(p), .costly(p), .go(.men(p), c.part(SIMD2(x, y))), .marshal(p), .after(.reserve, p), .silence(p), .home(p)] as [Word] { check(w) }
            } }
            for w in [.bare, .camp, .stand, .advance] as [Word] { check(w) }
            if let hold = field.stronghold { for k in hold.stretches.indices where simd_dot(hold.stretches[k].out, hold.out) > 0.3 && hold.stretches[k].long > 40 { check(.assault(.breach, c.compass(k))) } }
            if c.streets { for k in field.setting!.keeps.indices { check(.house(c.house(k), c.commanded(k).name)) } }
            let names = labels.filter { $0.side == nil }.map(\.name)
            XCTAssertEqual(Set(names).count, names.count, "\(era) \(action) \(seed): \(names.sorted())")
        } }
        for era in Era.allCases { for seed in 1...4 as ClosedRange<UInt32> {
            let sea = Sea(seed: seed, size: size, era: era)
            for y in stride(from: Float(20), to: 1120, by: 60) { for x in stride(from: Float(20), to: 1728, by: 60) {
                if let s = sea.near(SIMD2(x, y)) { XCTAssertNil(Label.missing(from: "There they are, \(s.at).", by: 0, among: sea.labels)) }
            } }
        } }
    }
}
