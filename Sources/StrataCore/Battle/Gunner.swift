import Foundation
import simd

/// Where the thermal sight looks. It hangs over the fighting from near, goes to where that will be heaviest before it is, stays until it is decided, follows it as slowly as an operator
/// would, and then cuts to the next. It goes by the fight and the onlooker's seconds alone and is put away with the fight, so that a picture of a moment is always the same.
package struct Gunner: Codable {
    /// Where there is fighting: how much of it there is just now, and how much there will be within `ahead` of the onlooker's seconds.
    package struct Heat {
        package var at: SIMD2<Float>, now: Float, soon: Float
        init(_ at: SIMD2<Float>, now: Float = 0, soon: Float = 0) { (self.at, self.now, self.soon) = (at, now, soon) }
        /// What it is worth to be there: what comes counts for as much as what is.
        var worth: Float { now + soon }
    }
    package static let ahead: Float = 15
    /// How long it stays at the least, unless nothing is left to see; how often it asks itself; and how fast it may go, in its own widths a second.
    private static let stays: Float = 18, asks: Float = 0.5, pan: Float = 0.035

    /// How wide the picture is, in units, and the field; and half of the picture either way.
    package let across: Float, field: SIMD2<Float>
    private let half: SIMD2<Float>
    /// The middle of the picture as the last tick ends, and as the one before did; or, if it has cut in this tick, what it hung over until then.
    private var at: SIMD2<Float>, was: SIMD2<Float>, left: SIMD2<Float>?
    private var goes = SIMD2<Float>(), to: SIMD2<Float>, next: Float = -.infinity
    /// Since when it has been where it is; nil before it has been anywhere.
    package private(set) var came: Float?
    /// How often it has cut.
    package private(set) var cuts = 0
    /// What a fight remembers for it from one time it asks to the next (Command.heats).
    var marks: [SIMD2<Float>] = []

    package init(over field: SIMD2<Float>, across part: Float) {
        self.field = field
        across = field.x * 0.985 * part
        half = SIMD2(across, across * field.y / field.x) / 2
        (at, was, to) = (field / 2, field / 2, field / 2)
    }

    /// How much of a place is seen when the picture hangs over `middle`: none of what lies at its very edge.
    private func sees(_ p: SIMD2<Float>, from middle: SIMD2<Float>) -> Float {
        let o = simd_max(1 - simd_max(abs(p - middle) / half - 0.72, .zero) / 0.28, .zero)
        return o.x * o.y
    }
    private func within(_ p: SIMD2<Float>) -> SIMD2<Float> { simd_clamp(p, half, field - half) }
    private func worth(_ p: SIMD2<Float>, _ heats: [Heat]) -> Float { heats.reduce(0) { $0 + $1.worth * sees($1.at, from: p) } }
    /// The middle of what is seen from there.
    private func middle(_ p: SIMD2<Float>, _ heats: [Heat]) -> SIMD2<Float> {
        var sum = SIMD2<Float>(), all: Float = 0
        for h in heats { let w = h.worth * sees(h.at, from: p); sum += h.at * w; all += w }
        return all > 0 ? within(sum / all) : p
    }

    /// The picture is dark: from here it may go wherever it likes.
    package mutating func forget() { (came, marks) = (nil, []) }
    /// Whether it asks in the tick that ends at `seconds`.
    package func asks(at seconds: Float) -> Bool { seconds >= next }
    /// A tick that ends at `seconds` of the onlooker's and took `dt` of them; `heats` if it asks.
    package mutating func tick(_ heats: [Heat]?, at seconds: Float, dt: Float) {
        (was, left) = (at, nil)
        if let heats {
            next = seconds + Gunner.asks
            weigh(heats.filter { $0.worth > 0 }, seconds)
        }
        // It gathers way and loses it, and small shifts it lets go by.
        let o = to - at, far = simd_length(o), pace = far > across * 0.05 ? min((far - across * 0.05) / 4, across * Gunner.pan) : 0
        goes += ((far > 0 ? o / far * pace : .zero) - goes) * min(dt / 1.6, 1)
        at = within(at + goes * dt)
    }
    private mutating func weigh(_ heats: [Heat], _ seconds: Float) {
        guard !heats.isEmpty else { return }
        var best = at, most: Float = 0
        let top = heats.count > 48 ? Array(heats.sorted { ($0.worth, $0.at.x, $0.at.y) > ($1.worth, $1.at.x, $1.at.y) }.prefix(48)) : heats
        for h in top {
            var p = within(h.at)
            for _ in 0..<3 { p = middle(p, heats) }
            let w = worth(p, heats)
            if w > most { (best, most) = (p, w) }
        }
        let here = worth(at, heats), stood = came.map { seconds - $0 } ?? .infinity, off = abs(best - at) / half
        // Another place has to be so many times worth it; the longer it has been here, the less.
        let need: Float = stood < Gunner.stays ? 10 : max(2.2 - (stood - Gunner.stays) / 25, 1.25)
        if came == nil || most > here * need && stood > 3 && max(off.x, off.y) > 0.55 {
            left = came == nil ? nil : at
            if came != nil { cuts += 1 }
            (at, to, goes, came) = (best, best, .zero, seconds)
            if left == nil { was = at }
        } else { to = max(off.x, off.y) <= 0.55 ? best : middle(at, heats) }
    }

    /// Where the picture lies as the last tick ends: its middle and half of it either way, of the whole field.
    package var frame: (middle: SIMD2<Float>, half: SIMD2<Float>) { (at / field, half / field) }
    /// The middle and the width of the picture `part` of the way through the last tick, for a display of that shape. It cuts in the midst of a tick, never between two.
    package func view(_ part: Float, shape: Double) -> (SIMD2<Double>, Double) {
        let p = SIMD2<Double>(left.map { part < 0.5 ? $0 : at } ?? was + (at - was) * part), across = Double(across), half = SIMD2(across, across / shape) / 2, whole = SIMD2<Double>(field)
        return (simd_clamp(p, simd_min(half, whole / 2), simd_max(whole - half, whole / 2)), across)
    }
}
