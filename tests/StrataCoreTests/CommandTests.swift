@testable import StrataCore
import simd
import XCTest

final class CommandTests: XCTestCase {
    private func battle(_ field: Field, seed: UInt32 = 5) -> Command {
        Command(field: field, houses: League().contenders(seed, sides: 2).map { League().houses[$0] }, men: 6000, seed: seed)
    }
    private func fight(_ r: Reckoning, _ seconds: Float) { while r.command.time < seconds { r.tick() } }

    // A bug report names a battle by its seed, its houses and its tick, and a battle put away must go on as if it had stayed: command may depend
    // on nothing that is not in what it keeps.
    func testABattlePutAwayGoesOnAsIfItHadStayed() throws {
        let field = Field(seed: 5, size: SIMD2(864, 560)), stayed = Reckoning(battle(field)), again = Reckoning(battle(field))
        fight(stayed, 40)
        fight(again, 40)
        XCTAssertEqual(stayed.command.units.map(\.at), again.command.units.map(\.at))
        let back = Reckoning(try XCTUnwrap(Command(field: field, kept: XCTUnwrap(stayed.command.kept))), like: stayed)
        fight(stayed, 70)
        fight(back, 70)
        XCTAssertEqual(stayed.command.units.map(\.at), back.command.units.map(\.at))
        XCTAssertEqual(stayed.command.units.map(\.report.men), back.command.units.map(\.report.men))
        XCTAssertEqual(stayed.command.will, back.command.will)
        XCTAssertLessThan(stayed.command.will.min()!, 1, "nothing happened")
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
