@testable import StrataCore
import XCTest
import simd

/// The microscope's operator over a small wrapping world of discs.
final class OperatorTests: XCTestCase {
    private typealias Disc = (at: Point, r: Double)
    private static let w = 48, h = 32, grid = Point(192, 128), aspect = 2.0 / 3

    private static func survey(_ discs: [Disc], _ t: Double, before: Survey?) -> Survey {
        var blocks = [Survey.Block](repeating: .init(matter: 0, dense: 0, firing: 0, food: 80, hx: 127, hy: 127, spare: 0), count: w * h)
        for (k, disc) in discs.enumerated() {
            let hue = SIMD2(cos(Double(k)), sin(Double(k))) * 127 + 127
            let side = Double(Survey.block), k0 = Int((disc.r / side).rounded(.up)), cx = Int((disc.at.x / side).rounded(.down)), cy = Int((disc.at.y / side).rounded(.down))
            for y in (cy - k0)...(cy + k0) { for x in (cx - k0)...(cx + k0) {
                let d = (Point(Double(x), Double(y)) + 0.5) * side - disc.at
                guard simd_length(d) < disc.r else { continue }
                blocks[((y % h) + h) % h * w + ((x % w) + w) % w] = .init(matter: 140, dense: simd_length(d) < disc.r * 0.5 ? 120 : 0, firing: (Int(t * 2) + k) % 2 == 0 ? 255 : 0, food: 0,
                                          hx: UInt8(hue.x), hy: UInt8(hue.y), spare: 0)
            } }
        }
        return Survey(blocks, w, h, before: before)
    }
    /// Two minutes of surveys, one every half second.
    private static func film(_ discs: (Double) -> [Disc]) -> [Survey] {
        (0..<240).reduce(into: []) { $0.append(survey(discs(Double($1) / 2), Double($1) / 2, before: $0.last)) }
    }
    // Discs that swell, shrink, vanish and drift round the slide.
    private static let busy = film { t in
        (0..<9).map { k in
            let u = Double(k)
            return (Point(u * 70 + 1.4 * t, u * 45 - 0.9 * t + 9 * sin(t * 0.05 + u)), (9 + 3 * Double(k % 4)) * max(0, 0.75 + 0.5 * sin(t * 0.11 + u)))
        }
    }

    // Two bodies on either side of the edge, both drifting across it.
    private static func between(_ t: Double) -> Double { 180 + 0.4 * t }
    private static let pair = film { t in [-32, 32].map { (Point(between(t) + $0, 64), 18) } }

    // The surveys reach the operator as the dish hands them over, a third of a second late.
    private func fly(_ surveys: [Survey], seed: UInt32) -> (path: [SIMD3<Double>], shots: [Operator.Shot]) {
        let hand = Operator(seed: seed, grid: Self.grid, aspect: Self.aspect, usual: 240, sight: surveys[0], at: 0)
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

    // Limits on the fastest corner of the picture, in its widths a second, and on how fast its velocity changes.
    func testNoFrameMovesTooFast() {
        for (name, film) in [("busy", Self.busy), ("pair", Self.pair)] {
            let path = fly(film, seed: 1).path
            let v = zip(path, path.dropFirst()).map { a, b in SIMD3((b.x - a.x) / a.z, (b.y - a.y) / a.z, log(b.z / a.z)) * 60 }
            func corner(_ m: SIMD3<Double>) -> Double { simd_length(SIMD2(abs(m.x) + abs(m.z) / 2, abs(m.y) + abs(m.z) / 2 * Self.aspect)) }
            XCTAssertLessThan(v.map(corner).max()!, 0.16, name)
            XCTAssertLessThan(zip(v, v.dropFirst()).map { corner(($1 - $0) * 60) }.max()!, 0.07, name)
        }
    }

    // The view follows the pair over the edge, and goes from one to the other the short way, never through the middle.
    func testTheEdgeIsNoObstacle() {
        let (path, shots) = fly(Self.pair, seed: 1)
        func aside(_ x: Double, _ n: Int) -> Double { let d = x - Self.between(Double(n) / 60); return d - Self.grid.x * (d / Self.grid.x).rounded() }
        XCTAssertEqual(Set(shots.filter { $0.area > 0 }.map { aside($0.at.x, $0.born) > 0 }).count, 2)
        let strayed = path.enumerated().map { abs(aside($1.x, $0)) }.max()!
        XCTAssertLessThan(strayed, 55)
    }
}
