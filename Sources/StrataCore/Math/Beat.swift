/// The steps of a simulated world as its frames are drawn, by whichever display.
package struct Beat {
    private var debt = 0.0, last: Double?

    package init() {}

    /// How many steps are due at `now`, in seconds, at `rate` a second. The world's clock leans on the screen's a little at each frame. Left to run past
    /// each other, as 60 and 59.94 a second do, the two would come to where a frame that is slightly early gets no step and the next one two.
    package mutating func due(_ now: Double, rate: Double) -> Int {
        debt = min(debt + (now - (last ?? now)) * rate, 4)
        last = now
        let n = Int((debt + 0.5).rounded(.down))
        debt = (debt - Double(n)) * 0.98
        return n
    }
}
