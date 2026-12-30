import simd
@testable import StrataCore
import XCTest

final class BarrageTests: XCTestCase {
    private let aspect = 3456.0 / 2234

    // A ball that appeared in the picture, or a lull, would come once in an hour: nobody would be looking.
    func testNothingAppearsInSightAndTheAirIsNeverEmptyForLong() {
        for seed in [1, 2026] as [UInt32] {
            var b = Barrage(seed: seed, aspect: aspect), last = 0.0, great = 0.0
            while b.next < 1.1 * Barrage.reel {
                let s = b.burst()
                XCTAssertLessThan(s.time - last, 2.3, "seed \(seed): nothing for \(s.time - last) s before \(s.time)")
                if s.great { XCTAssertLessThan(s.time - great, 18, "seed \(seed) at \(s.time)"); great = s.time }
                XCTAssertGreaterThanOrEqual(s.time, last)
                last = s.time
                for t in s.balls {
                    let back = t.strike - t.born
                    XCTAssertFalse(Gaze(at: t.born).sees(t.at - t.velocity * back + SIMD3(0, -0.45 * back * back, 0), t.radius * 1.6, aspect: aspect), "seed \(seed) at \(s.time)")
                }
            }
            XCTAssertGreaterThan(great, 0)
        }
    }

    // A ball with no room of its own would take an older one's, whose cloud would be gone between two frames.
    func testThereIsRoomForAllThatIsInTheAir() {
        for seed in 1...3 as ClosedRange<UInt32> {
            var b = Barrage(seed: seed, aspect: seed % 2 == 0 ? aspect : 3.56), berths = Berths(room: Barrage.room), all: [Throw] = [], out: [(Double, Int)] = []
            while b.next < Barrage.reel { all += b.burst().balls }
            for t in all.sorted(by: { $0.born < $1.born }) {
                for o in out where o.0 < t.born { berths.leave(o.1) }
                out.removeAll { $0.0 < t.born }
                guard let first = berths.take(t.count) else { return XCTFail("seed \(seed): no room at \(t.born)") }
                out.append((t.strike + Barrage.lingers, first))
            }
        }
    }

    // The saver puts away a seed and a tick, and a bug report names a moment by them: from anywhere in the hours what comes next must be what came next.
    func testAnyMomentCanBeComeBackTo() {
        for from in [0.0, 37.4, 599.5, 600.5, 1234.5] {
            var whole = Barrage(seed: 5, aspect: aspect), part = Barrage(seed: 5, aspect: aspect, from: from)
            while whole.next < from { _ = whole.burst() }
            // On a display of another shape a ball is let go sooner or later, but it is the same ball.
            var wide = Barrage(seed: 5, aspect: 3.56, from: from)
            for _ in 0..<30 {
                let a = whole.burst(), b = part.burst()
                XCTAssertEqual(a.balls.map(\.seed), wide.burst().balls.map(\.seed), "from \(from), at \(a.time), on a wide display")
                XCTAssertEqual(a.time, b.time)
                XCTAssertEqual(a.balls.map(\.seed), b.balls.map(\.seed), "from \(from), at \(a.time)")
                XCTAssertEqual(a.balls.map(\.hue), b.balls.map(\.hue))
            }
        }
    }

    // Specks are opaque, so a cloud of two colours that cancel out is grey from afar.
    func testColoursThatMeetLivenEachOther() {
        for seed in 1...2 as ClosedRange<UInt32> {
            var b = Barrage(seed: seed, aspect: aspect)
            while b.next < Barrage.reel {
                let s = b.burst(), h = s.balls.map(\.hue)
                for i in h.indices { XCTAssertTrue(h[..<i].allSatisfy { $0.away(from: h[i]) > 0.8 }, "seed \(seed) at \(s.time): two of \(h)") }
                for i in h.indices { XCTAssertTrue(h[i].livens(h[(i + 1) % h.count]), "seed \(seed) at \(s.time): \(h[i]) and \(h[(i + 1) % h.count])") }
            }
        }
    }
}
