@testable import StrataCore
import XCTest

final class BeatTests: XCTestCase {
    /// The steps each display's frames get, frame by frame: `screens` as the first frame's time and the frames a second, each frame up to 1 ms early or late.
    private func steps(_ screens: [(from: Double, rate: Double)], rate: Double, seconds: Double = 600) -> [[Int]] {
        var dice = Dice(1, 1), beat = Beat(), out = screens.map { _ in [Int]() }
        let frames = screens.enumerated().flatMap { i, s in (0..<Int(seconds * s.rate)).map { (at: s.from + (Double($0) + Double(dice.uniform() - 0.5) * 0.12) / s.rate, screen: i) } }
        for f in frames.sorted(by: { $0.at < $1.at }) { out[f.screen].append(beat.due(f.at, rate: rate)) }
        return out
    }

    // A screen's clock is never quite the world's, and a frame shown twice before one that leaps is seen as a stumble.
    func testEveryFrameGetsItsStepOnAScreenThatRunsALittleFastOrSlow() {
        for rate in [59.94, 60, 60.06] { XCTAssertEqual(Set(steps([(0, rate)], rate: 60)[0].dropFirst()), [1], "\(rate) Hz") }
        XCTAssertEqual(Set(steps([(0, 29.97)], rate: 60)[0].dropFirst()), [2])
    }
    // Two displays that draw by turns share the world's steps: were each to take its own, it would cost twice the work.
    func testTwoDisplaysShareTheSteps() {
        for apart in [0.25, 0.4, 0.6, 0.75] {
            let n = steps([(0, 30), (apart / 30, 30)], rate: 30, seconds: 60)
            XCTAssertEqual(n.joined().reduce(0, +), 60 * 30, accuracy: 3, "\(apart) of a frame apart")
            XCTAssertLessThanOrEqual(n.joined().max()!, 1)
        }
    }
}
