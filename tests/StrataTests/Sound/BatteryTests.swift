@testable import Strata
import StrataCore
import XCTest

final class BatteryTests: XCTestCase {
    /// A bank of cannons of three makes, eight shots of each, and one lone shot of a fourth.
    private func bank() throws -> Bank {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let long = 480, makes = (0..<25).map { ["great", "sharp", "light", "lone"][$0 / 8] }
        let takes = makes.enumerated().map { "{\"voice\": \"cannon\", \"first\": \($0 * long), \"frames\": \(long), \"near\": \(10 * ($0 % 8 + 1)), \"make\": \"\($1)\"}" }
        try Data("{\"rate\": 48000, \"takes\": [\(takes.joined(separator: ","))]}".utf8).write(to: folder.appendingPathComponent("bank.json"))
        try [Int16](repeating: 8000, count: 25 * long).withUnsafeBytes { Data($0) }.write(to: folder.appendingPathComponent("bank.pcm"))
        let bank = try XCTUnwrap(Bank(folder))
        bank.prepare(.powder, wait: true)
        return bank
    }

    // Guns of one ship are one kind of gun. Two broadsides at once, shot by shot in turn, as two ships that lie beside each other fire them.
    func testABatterysShotsAreAllOfOneGun() throws {
        let score = Score(Synth(bank: try bank()))
        score.reset(seed: 5)
        score.journal = []
        for tick in 0..<40 {
            var din = Din()
            for ship in 1...6 { din.add(.cannon, at: SIMD2(0.5, 0.5), power: ship > 3 ? 0.5 : 1, whose: ship, moment: 0.5, size: 11) }
            score.hear(din, on: Venue(era: .powder, action: .sea, pace: 30), from: 480_000 + tick * 1600)
        }
        var makes: [Int: Set<Int>] = [:], shots: [Int: [Int]] = [:]
        for j in try XCTUnwrap(score.journal) { makes[j.battery, default: []].insert(j.take / 8); shots[j.battery, default: []].append(j.take) }
        XCTAssertEqual(makes.count, 6)
        for (ship, all) in makes {
            XCTAssertEqual(all.count, 1, "ship \(ship) has guns of \(all.count) makes")
            XCTAssertTrue((ship > 3 ? 1...2 : 0...1).contains(all.first!), "a great ship has great guns, a light one light ones")
            XCTAssertGreaterThan(Set(shots[ship]!).count, 5, "one shot again and again")
        }
        XCTAssertGreaterThan(Set(makes.values).count, 1, "and all ships the same")
    }
}
