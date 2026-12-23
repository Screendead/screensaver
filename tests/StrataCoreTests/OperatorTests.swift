@testable import StrataCore
import XCTest
import simd

/// The microscope's operator over a small wrapping world of discs.
final class OperatorTests: XCTestCase {
    private typealias Disc = (at: Point, r: Double)
    private static let w = 72, h = 46, grid = Point(288, 184), aspect = 0.65

    private static func survey(_ discs: [Disc], _ t: Double, before: Survey?) -> Survey {
        var blocks = [Survey.Block](repeating: .init(matter: 0, dense: 0, firing: 0, food: 80, hx: 127, hy: 127, spare: 0), count: w * h)
        for (k, disc) in discs.enumerated() {
            let hue = SIMD2(cos(Double(k)), sin(Double(k))) * 127 + 127
            for y in 0..<h { for x in 0..<w {
                var d = (Point(Double(x), Double(y)) + 0.5) * Double(Survey.block) - disc.at
                d -= grid * (d / grid).rounded(.toNearestOrAwayFromZero)
                guard simd_length(d) < disc.r else { continue }
                blocks[y * w + x] = .init(matter: 140, dense: simd_length(d) < disc.r * 0.5 ? 120 : 0, firing: sin(t + Double(k)) > 0 ? 255 : 0, food: 0,
                                          hx: UInt8(hue.x), hy: UInt8(hue.y), spare: 0)
            } }
        }
        return Survey(blocks, w, h, before: before)
    }
    /// Five minutes of surveys, one every half second.
    private static func film(_ discs: (Double) -> [Disc]) -> [Survey] {
        (0..<600).reduce(into: []) { $0.append(survey(discs(Double($1) / 2), Double($1) / 2, before: $0.last)) }
    }
    // Discs that swell, shrink, vanish and drift round the slide.
    private static let busy = film { t in
        (0..<14).map { k in
            let u = Double(k)
            return (Point(u * 61.8 + 1.1 * t, u * 38.2 - 0.7 * t + 9 * sin(t * 0.05 + u)), (6 + 2.2 * Double(k % 5)) * max(0, 0.75 + 0.5 * sin(t * 0.11 + u)))
        }
    }

    // The surveys reach the operator as the dish hands them over, a third of a second late.
    private func fly(_ surveys: [Survey], seed: UInt32) -> (path: [SIMD3<Double>], shots: [Operator.Shot]) {
        let hand = Operator(seed: seed, grid: Self.grid, aspect: Self.aspect, usual: 288, sight: surveys[0], at: 0)
        var path: [SIMD3<Double>] = [], shots = [hand.shot]
        hand.onShot = { _, s, _ in shots.append(s) }
        for n in 0..<(surveys.count * 30) {
            if n % 30 == 20 { hand.see(surveys[n / 30]) }
            hand.step(n)
            path.append(SIMD3(hand.center.x, hand.center.y, hand.span))
        }
        return (path, shots)
    }

    func testTheSameSeedFliesTheSamePath() {
        let a = fly(Self.busy, seed: 1).path
        XCTAssertEqual(a, fly(Self.busy, seed: 1).path)
        XCTAssertNotEqual(a, fly(Self.busy, seed: 2).path)
    }

    // The limit is on the fastest corner of the picture, in its widths a second; the subjects carry the view over the edge.
    func testNoFrameMovesTooFast() {
        for seed: UInt32 in 1...3 {
            let (path, shots) = fly(Self.busy, seed: seed)
            var fastest = 0.0, crossings = 0
            for (a, b) in zip(path, path.dropFirst()) {
                let p = Point(a.x, a.y), q = Point(b.x, b.y)
                fastest = max(fastest, Operator.motion((p, a.z), (q, b.z), Self.aspect) * 60)
                if (p / Self.grid).rounded(.down) != (q / Self.grid).rounded(.down) { crossings += 1 }
            }
            XCTAssertLessThan(fastest, 0.16, "seed \(seed)")
            XCTAssertGreaterThan(crossings, 0, "seed \(seed)")
            XCTAssertGreaterThan(shots.count, 5, "seed \(seed)")
            XCTAssertTrue(shots.contains { $0.kind == .world }, "seed \(seed)")
        }
    }

    // Two bodies face each other over the edge: the view goes between them that way, never through the middle of the slide.
    func testMovesTakeTheShortWayRound() {
        let (path, shots) = fly(Self.film { _ in [(Point(262, 92), 13), (Point(26, 92), 13)] }, seed: 1)
        let sides = Set(shots.filter { $0.area > 0 }.map { $0.at.x - 288 * ($0.at.x / 288).rounded(.down) > 144 })
        XCTAssertEqual(sides.count, 2)
        for p in path { XCTAssertLessThan(abs(p.x - 288 * (p.x / 288).rounded()), 80) }
    }
}
