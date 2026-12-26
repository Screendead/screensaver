@testable import Strata
import StrataCore
import simd
import XCTest

final class ScoreTests: XCTestCase {
    /// What is heard of `din` in the first tick of a fight: for each single sound the samples after the tick began, and how loud it is. The recordings are not in the repository: the synthesizer plays.
    private func heard(_ din: Din, on venue: Venue) -> [(when: Int, at: SIMD2<Float>, level: Float)] {
        let score = Score(Synth())
        score.reset(seed: 5)
        score.trims = ["synth": 1]
        score.journal = []
        score.hear(din, on: venue, from: 480_000)
        return score.journal!.map { ($0.when - 480_000, $0.at, $0.level) }
    }

    func testWhatIsSeenIsHeardAtItsMoment() {
        // At five ticks a second, a tenth of a tick is 20 ms; and something may be told of in the tick before its own.
        for (action, pace) in [(Action.battle, Float(5)), (.sea, 30), (.raid, 30)] {
            var din = Din()
            let moments: [Float] = [0.1, 0.35, 0.8, 1, 4.5]
            for (k, m) in moments.enumerated() { din.add(.gun, at: SIMD2(0.1 + 0.2 * Float(k), 0.5), moment: m) }
            let all = heard(din, on: Venue(era: .worldWar, action: action, pace: pace))
            XCTAssertEqual(all.count, moments.count)
            for (k, m) in moments.enumerated() {
                let one = all.first { abs($0.at.x - 0.1 - 0.2 * Float(k)) < 0.01 }
                XCTAssertEqual(Float(one?.when ?? .max), m * Synth.rate / pace, accuracy: 48, "\(action.rawValue), moment \(m)")
            }
        }
    }

    // A cannonball is the smallest thing that is seen to strike at sea. As loud as it was large, it was 18 dB under the gun that sent it, and nobody heard it.
    func testABallIsHeardToStrikeThoughItIsSmall() {
        for sound in [Din.Sound.crash, .splash] {
            var din = Din()
            for (k, size) in [Float(5), 17].enumerated() { din.add(sound, at: SIMD2(0.4 + 0.2 * Float(k), 0.5), moment: 0.5, size: size) }
            let all = heard(din, on: Venue(era: .powder, action: .sea, pace: 30)).sorted { $0.at.x < $1.at.x }
            XCTAssertEqual(all.count, 2)
            XCTAssertGreaterThan(20 * log10(all[0].level / all[1].level), -6)
        }
    }

    // The thermal sight shows a part of the field. A clap without a flash, as loud as those that have one, sets sound and picture against each other.
    func testWhatThePictureDoesNotShowIsHeardBehindWhatItDoes() {
        var din = Din(), venue = Venue(era: .powder, action: .sea, pace: 30)
        for x: Float in [0.5, 0.95] { din.add(.cannon, at: SIMD2(x, 0.5), moment: 0.5, size: 11) }
        let whole = heard(din, on: venue)
        XCTAssertEqual(20 * log10(whole[1].level / whole[0].level), 0, accuracy: 2)
        venue.frame = (SIMD2(0.5, 0.5), SIMD2(0.15, 0.15))
        let part = heard(din, on: venue)
        XCTAssertLessThan(20 * log10(part[1].level / part[0].level), -15)
        XCTAssertEqual(20 * log10(part[0].level / whole[0].level), 0, accuracy: 2)
    }
}
