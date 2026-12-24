import simd

/// A message between two who command, on its way from the one to the other. An order goes down and a report comes up; whoever looks on sees who carries it, and may read it.
package struct Dispatch: Codable {
    package enum Manner: UInt32, Codable {
        /// A man on a horse, a man on foot; flags, drums and horns, which carry as far as they are seen or heard; a wire; a wireless.
        case rider, runner, signal, wire, radio
    }
    package var from: SIMD2<Float>, to: SIMD2<Float>, side: Int
    /// Who gives an order or gets a report: 0 the general, 1 a marshal, 2 a captain. And whether it goes up.
    package var rank: Int, up = false
    /// The ticks at which it sets out and comes.
    package var sent: Int, comes: Int
    package var manner: Manner
    /// What it says, in few words, as its age would put it; empty if there is nothing to read.
    package var words = ""

    package init(from: SIMD2<Float>, to: SIMD2<Float>, side: Int, rank: Int, up: Bool = false, sent: Int, comes: Int, manner: Manner, words: String = "") {
        (self.from, self.to, self.side, self.rank, self.up, self.sent, self.comes, self.manner, self.words) = (from, to, side, rank, up, sent, comes, manner, words)
    }
}
