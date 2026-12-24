import simd

/// What is told of a fight, in words, to somebody who glances at it: one thing at a time, large, beside the general it concerns, and long enough to be read twice. All that is
/// ever written on a fight goes through here. Times are the onlooker's seconds.
package struct Telling: Codable {
    /// A line in the place a house has for words (Strata's Teller). `row`: which of the lines there, counted from above.
    package struct Line: Codable {
        /// Who a house is and how many it has; what its general hears; what he answers, or weighs; and how often that wins.
        package enum Voice: Int, Codable { case name, men, hears, says, odds }
        package var side: Int, voice: Voice, words: String, row: Int, born: Float, gone: Float
        /// It is struck out before it goes: a plan that came to nothing.
        package var struck: Float?
    }
    /// A place on the map that a line is about.
    package struct Mark: Codable { package var side: Int, at: SIMD2<Float>, reach: Float, born: Float, gone: Float }
    /// A general has the onlooker's eye; whoever else there is lies in the dark meanwhile.
    package struct Turn: Codable { package var side: Int, from: Float, until: Float }
    package internal(set) var lines: [Line] = [], marks: [Mark] = [], turns: [Turn] = []

    package init() {}
    /// How much of its light a side has at a moment: a third while another is at it.
    package func light(_ side: Int, at now: Float) -> Float {
        turns.reduce(Float(1)) { least, t in
            t.side == side ? least : min(least, 1 - 0.7 * simd_smoothstep(t.from - 0.6, t.from + 0.4, now) * (1 - simd_smoothstep(t.until - 0.2, t.until + 0.8, now)))
        }
    }
    mutating func write(_ side: Int, _ voice: Line.Voice, _ words: String, row: Int, from: Float, until: Float, struck: Float? = nil) {
        lines.append(Line(side: side, voice: voice, words: words, row: row, born: from, gone: until, struck: struck))
    }
    /// What has been read is forgotten.
    mutating func forget(before now: Float) {
        lines.removeAll { $0.gone < now - 2 }
        marks.removeAll { $0.gone < now - 2 }
        turns.removeAll { $0.until < now - 2 }
    }
}
