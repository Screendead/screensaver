import simd
@testable import StrataCore
import XCTest

final class CracksTests: XCTestCase {
    private func sheet(_ seed: UInt32, _ seconds: Int) -> Cracks {
        var c = Cracks(seed: seed, aspect: 1.55)
        for _ in 0..<seconds * Cracks.rate { c.tick() }
        return c
    }

    // The saver puts the sheet away as it goes and takes it up as it next comes up.
    func testASheetPutAwayBreaksOnAsIfItHadStayed() throws {
        var stayed = sheet(3, 14)
        var back = try XCTUnwrap(Cracks(stayed.kept))
        for _ in 0..<14 * Cracks.rate { stayed.tick(); back.tick() }
        XCTAssertEqual(stayed.blows, back.blows)
        let other = zip(stayed.pieces, back.pieces).filter { a, b in
            (a.live || b.live) && !(a.live == b.live && a.a == b.a && a.b == b.b && a.born == b.born && a.full == b.full && a.gap == b.gap && a.heading == b.heading && a.lean == b.lean && a.open == b.open)
        }
        XCTAssertEqual(other.count, 0, "pieces that went another way")
        XCTAssertNil(Cracks(stayed.kept.dropLast(9)))
        XCTAssertNil(Cracks(Data("not a sheet".utf8)))
    }

    // It must neither fill up nor heal over, and what has healed must leave nothing behind in the way: none of that would show for an hour.
    func testItGoesOnBreakingAndHealing() {
        var c = sheet(11, 32)
        let before = Set(c.pieces.filter(\.live).map(\.arm))
        for _ in 0..<40 * Cracks.rate {
            c.tick()
            guard c.n % (10 * Cracks.rate) == 0 else { continue }
            let open = c.pieces.lazy.filter { $0.live && !$0.melting }.reduce(0) { $0 + $1.length }
            XCTAssertTrue((6000...32000).contains(open), "\(open) units of crack at \(c.time) s")
        }
        let live = c.pieces.filter(\.live), old = live.filter { before.contains($0.arm) }
        XCTAssertLessThan(old.count, live.count / 3, "it hardly changes")
        XCTAssertEqual(c.stale, 0, "cracks that are gone still stand in the way, or others do not")
    }

    // Stress does not cross a gap. One that ran through another would look it only here and there.
    func testNoCrackCrossesAnother() {
        let all = sheet(7, 40).pieces.filter(\.stands).sorted { min($0.a.x, $0.b.x) < min($1.a.x, $1.b.x) }
        XCTAssertGreaterThan(all.count, 1000)
        var crossed: [SIMD2<Double>] = []
        for (i, p) in all.enumerated() {
            let a = SIMD2<Double>(p.a), d = SIMD2<Double>(p.b) - a, right = max(p.a.x, p.b.x), low = min(p.a.y, p.b.y), high = max(p.a.y, p.b.y)
            for q in all[(i + 1)...] {
                if min(q.a.x, q.b.x) > right { break }
                if min(q.a.y, q.b.y) > high || max(q.a.y, q.b.y) < low { continue }
                let e = SIMD2<Double>(q.b) - SIMD2<Double>(q.a), f = SIMD2<Double>(q.a) - a, x = d.x * e.y - d.y * e.x
                if abs(x) < 1e-9 { continue }
                let t = (f.x * e.y - f.y * e.x) / x, v = (f.x * d.y - f.y * d.x) / x
                // Where one ends on another, or leaves it, they only touch.
                let far = min(min(t, 1 - t) * p.length, min(v, 1 - v) * q.length)
                if far > 0.05 { crossed.append(a + d * t) }
            }
        }
        XCTAssertEqual(crossed, [])
    }

    // Light meets the smooth curve, not the short straight pieces: a step from one to the next would throw it another way.
    func testACrackIsOneSmoothCurve() {
        let c = sheet(5, 40)
        var joints = 0, most: [Float] = [0, 0, 0, 0]
        for p in c.pieces where p.live && p.back != 0 {
            let q = c.pieces[Int(p.back)]
            guard q.live, q.arm == p.arm else { continue }
            joints += 1
            XCTAssertLessThan(simd_distance(p.a, q.b), 1e-3)
            for (i, step) in [q.heading.y - p.heading.x, q.lean.y - p.lean.x, q.open.y - p.open.x].enumerated() { most[i] = max(most[i], abs(step)) }
            let way = atan2(p.b.y - p.a.y, p.b.x - p.a.x)
            if p.length > 1 { most[3] = max(most[3], abs(remainder(way - (p.heading.x + p.heading.y) / 2, 2 * .pi))) }
        }
        for (step, what) in zip(most, ["heading", "lean", "open", "heading against the piece itself"]) { XCTAssertLessThan(step, 0.02, what) }
        XCTAssertGreaterThan(joints, 1000)
    }

    // What made the first ones look drawn by a program was one length for all.
    func testAFewRunFarAndMostHardlyAtAll() {
        var long: [Int32: Double] = [:]
        for p in sheet(1, 40).pieces where p.live { long[p.arm, default: 0] += p.length }
        let l = long.values.sorted()
        XCTAssertGreaterThan(l[l.count * 95 / 100], 20 * l[l.count / 2])
        XCTAssertGreaterThan(l.last!, 500)
    }
}
