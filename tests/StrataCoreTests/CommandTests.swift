@testable import StrataCore
import simd
import XCTest

final class CommandTests: XCTestCase {
    private func battle(_ field: Field, seed: UInt32 = 5) -> Command {
        Command(field: field, houses: League().contenders(seed, sides: 2).map { League().houses[$0] }, men: 3000, seed: seed, wit: .quick)
    }
    private func fight(_ r: Reckoning, _ seconds: Float) { while r.command.time < seconds { r.tick() } }

    // A bug report names a battle by its seed, its houses and its tick, and a battle put away must go on as if it had stayed: command may depend
    // on nothing that is not in what it keeps. In steps as small as the saver's, for its officers do not all think in every one.
    func testABattlePutAwayGoesOnAsIfItHadStayed() throws {
        let field = Field(seed: 5, size: SIMD2(864, 560)), stayed = Reckoning(battle(field)), again = Reckoning(battle(field))
        // By then both generals are thinking something over, and are heard before the end.
        fight(stayed, 20)
        fight(again, 20)
        XCTAssertEqual(stayed.command.units.map(\.at), again.command.units.map(\.at))
        XCTAssertLessThan(stayed.command.will.min()!, 1, "nothing happened")
        for _ in 0..<7 { stayed.command.advance(by: 1 / 30, stayed.reports) }
        let back = try XCTUnwrap(Command(field: field, kept: XCTUnwrap(stayed.command.kept)))
        for tick in 0..<90 {
            for c in [stayed.command, back] { c.advance(by: 1 / 30, stayed.reports) }
            guard stayed.command.units.map(\.at) == back.units.map(\.at), stayed.command.units.map(\.shape) == back.units.map(\.shape), stayed.command.will == back.will else { return XCTFail("parted at tick \(tick)") }
        }
    }

    // Nobody would see this go wrong until weeks later, when all eight houses brought one army.
    func testAHouseKeepsItsArmsWhenItsLineDiesOut() {
        var league = League()
        let was = league.houses[0], champion = league.houses[4]
        for seed in 1...4 { league.settle([0, 4], victor: 1, seed: UInt32(seed)) }
        let heir = league.houses[0]
        XCTAssertEqual(heir.line, 2)
        XCTAssertEqual(heir.genome[Minds.arms], was.genome[Minds.arms])
        func apart(_ a: House) -> Float { zip(heir.genome, a.genome).map { abs($0 - $1) }.reduce(0, +) }
        XCTAssertLessThan(apart(champion), apart(was), "not the champion's child")
    }

    // The router's buckets against the plain search over the same ways.
    func testTheRouterFindsTheShortestWays() {
        let field = Field(seed: 3, size: SIMD2(864, 560)), router = Router(field.ways), n = field.ways.stand.count
        var far = [Float](repeating: 0, count: n)
        for p in [SIMD2<Float>(100, 90), SIMD2(700, 300), SIMD2(430, 520)] {
            router.distances(to: p, into: &far)
            for (a, b) in zip(far, field.ways.distances(to: [p])) { if b < .infinity { XCTAssertEqual(a, b, accuracy: 0.01) } else { XCTAssertEqual(a, .infinity) } }
        }
    }
}
