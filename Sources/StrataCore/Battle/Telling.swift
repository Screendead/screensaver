import simd

/// What is told of a fight, in words, to somebody who glances at it: one thing at a time, large, beside the general it concerns, and long enough to be read twice. All that is
/// ever written on a fight goes through here: a general's turn by night (Eve+Turns.swift), and by day an exchange, which is what he hears and what he answers, or a piece of news.
/// Whatever does not serve the story of the moment has half its light or less meanwhile, in every fight. Times are the onlooker's seconds.
package struct Telling: Codable {
    /// A line in the place a house has for words (Strata's Teller). `row`: which of the lines there, counted from above.
    package struct Line: Codable {
        /// Who a house is and how many it has; what its general hears; what he answers, or weighs; how often that wins, and why he does not do it all the
        /// same; and news that asks for no answer.
        package enum Voice: Int, Codable { case name, men, hears, says, odds, but, news }
        package var side: Int, voice: Voice, words: String, row: Int, born: Float, gone: Float
        /// It is struck out before it goes: a plan that came to nothing.
        package var struck: Float?
    }
    /// A place on the map that a line is about.
    package struct Mark: Codable { package var side: Int, at: SIMD2<Float>, reach: Float, born: Float, gone: Float }
    /// A general has the onlooker's eye; whoever else there is lies in the dark meanwhile.
    package struct Turn: Codable { package var side: Int, from: Float, until: Float }
    /// A word on its way, to a general or from him: the one bright point on the map, with the way it has come behind it. `corps`: who is to act on it. `id`: of the message that it is.
    package struct Passage: Codable {
        package var side: Int, way: [SIMD2<Float>], sent: Float, comes: Float, gone: Float, corps: Int? = nil, id: Int? = nil
        /// When whoever carried it was taken.
        package var lost: Float?
    }
    package internal(set) var lines: [Line] = [], marks: [Mark] = [], turns: [Turn] = [], passages: [Passage] = []

    /// How long a general has heard what is the matter before he answers.
    static let ahead: Float = 2.6
    /// When all has been read that was written last, whether the lines have met, and the thought of each side whose cause has been told already.
    var over: Float = 0, met = false, awaits: [Float] = [-1, -1, -1, -1]
    /// An exchange of which the answer is still to come: whose, until when it is waited for, and the place it is about. `late`: what he hears, if something else had still to be read, and
    /// where that is: then it is told with the answer.
    struct Open: Codable { var side: Int, until: Float, place: Spot, late: String?, at: SIMD2<Float> }
    var open: Open?
    /// News that has to wait until there is room for it, and for how long it is worth telling. `says`: what the general answers, if he does, and how many seconds later. `ringed`: whether the place is marked.
    struct News: Codable { var side: Int, words: String, says: String? = nil, later: Float = 1.6, at: SIMD2<Float>, weight: Int, after: Float = 0, stale: Float, ringed = true }
    var news: [News] = []

    /// Whether something that matters so much may be told now. One thing at a time, and then silence for a while: only what ends a battle, or turns one, does not wait.
    func room(_ weight: Int, at now: Float) -> Bool { weight >= 9 || now >= over + (weight == 8 ? 0.5 : weight >= 6 ? 4 : 8) }
    /// Whatever stands is taken away.
    mutating func hush(_ now: Float) {
        lines.removeAll { $0.born > now }
        for i in lines.indices { lines[i].gone = min(lines[i].gone, now) }
        for i in marks.indices { marks[i].gone = min(marks[i].gone, now) }
        for i in passages.indices { passages[i].gone = min(passages[i].gone, now + 0.5) }
        open = nil
    }
    /// News comes to a general at `tent`: now, or once there is room for it, if it matters enough to wait.
    mutating func tell(_ n: News, to tent: (Int) -> SIMD2<Float>, now: Float) {
        if n.weight > 8 || open == nil && room(n.weight, at: now) && now >= n.after { announce(n, tent(n.side), now) } else if n.weight > 5 { news.append(n) }
    }
    private mutating func announce(_ n: News, _ tent: SIMD2<Float>, _ now: Float) {
        hush(now)
        let comes = now + (simd_distance(n.at, tent) < 30 || !n.ringed ? 0 : 1), until = comes + Telling.stands(n.words + (n.says ?? ""))
        if comes > now { passages.append(Passage(side: n.side, way: [n.at, tent], sent: now, comes: comes, gone: comes + 1.5)) }
        if n.ringed { mark(n.side, at: n.at, reach: 46, born: now, gone: comes + 3) }
        write(n.side, n.says == nil ? .news : .hears, n.words, row: 0, from: comes, until: until + (n.says == nil ? 0 : n.later - 1.6))
        if let says = n.says { write(n.side, .says, says, row: 1, from: comes + n.later, until: until + n.later - 1.6) }
        over = until + (n.says == nil ? 0 : n.later - 1.6)
    }
    /// Every tick: what has been read is forgotten, and news that had to wait is told once there is room.
    mutating func tend(to tent: (Int) -> SIMD2<Float>, now: Float) {
        forget(before: now)
        if let o = open, now > o.until { open = nil }
        if open == nil, let i = news.indices.filter({ now >= news[$0].after }).max(by: { news[$0].weight < news[$1].weight }), room(news[i].weight, at: now) { let n = news.remove(at: i); announce(n, tent(n.side), now) }
    }
    /// How long words stand that somebody is to read twice.
    static func stands(_ words: String) -> Float { 5.2 + 0.03 * Float(words.count) }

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
    mutating func mark(_ side: Int, at: SIMD2<Float>, reach: Float, born: Float, gone: Float) { marks.append(Mark(side: side, at: at, reach: reach, born: born, gone: gone)) }
    /// What has been read is forgotten.
    mutating func forget(before now: Float) {
        lines.removeAll { $0.gone < now - 2 }
        marks.removeAll { $0.gone < now - 2 }
        turns.removeAll { $0.until < now - 2 }
        passages.removeAll { $0.gone < now - 2 }
        news.removeAll { $0.stale < now }
    }
}
