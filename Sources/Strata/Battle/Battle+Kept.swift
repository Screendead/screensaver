import CryptoKit
import Foundation
import Metal
import simd
import StrataCore

/// A battle put away: all that its next tick starts from but the field, which its seed makes again. Taken up by the same build it goes
/// on exactly as if it had never been away.
package struct Truce: PutAway {
    var build: String, seed: UInt32, grid: SIMD2<Int>, terrain: Landform?
    /// Places in the league, and who has won, if the field was already the victor's.
    var contenders: [Int], won: Theatre.Won?
    var tick: Int, command: Data, parts: [Data]
}

extension Battle {
    /// What the next tick reads, with the last few ticks' posts and reports, which command has yet to hear.
    var living: [MTLResource] { [men, shots, bursts, graves, heads, numbers, ground.relief] + posts + trails + musters }

    /// Every man to the last bit, in a few letters: two battles with the same are the same battle.
    package var likeness: String {
        let all = lab.buffer(men.length, shared: true), cb = lab.queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!
        e.copy(from: men, sourceOffset: 0, to: all, destinationOffset: 0, size: men.length)
        e.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        return SHA256.hash(data: Data(bytesNoCopy: all.contents(), count: all.length, deallocator: .none)).prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    /// A battle put away after tick `n`; nil if `parts` are not its own.
    convenience init?(_ lab: Lab, _ command: Command, n: Int, _ parts: [Data]) {
        self.init(lab, command)
        guard lab.unpack(parts, into: living) else { return nil }
        self.n = n
    }
}
