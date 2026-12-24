import Foundation
import Metal
import simd
import StrataCore

/// A battle put away: all that its next tick starts from but the field, which its seed makes again. Taken up by the same build it goes
/// on exactly as if it had never been away.
package struct Truce: PutAway {
    var build: String, seed: UInt32, grid: SIMD2<Int>, terrain: Landform?
    /// Places in the league, of those who fight and of those who are studying; and who has won, if the field was already the victor's.
    var contenders: [Int], pupils: [Int], won: Theatre.Won?
    /// When the light came up on it, and how far it has gone.
    var lit: Int, tick: Int, command: Data, parts: [Data]

    /// These shaders and this very program: the field is made again by its code, and must come out the same.
    static func build(_ gpu: GPU) -> String { gpu.build + program }
    private static let program = Bundle.main.executableURL.map(GPU.build(of:)) ?? ""
}

extension Battle {
    /// What the next tick reads, with the last few ticks' posts and reports, which command has yet to hear.
    var living: [MTLResource] { [men, shots, bursts, graves, heads, numbers, ground.relief, havoc.blaze] + posts + trails + musters }

    /// A battle put away after tick `n`; nil if `parts` are not its own.
    convenience init?(_ lab: Lab, _ command: Command, n: Int, _ parts: [Data]) {
        self.init(lab, command)
        guard lab.unpack(parts, into: living) else { return nil }
        self.n = n
    }
}
