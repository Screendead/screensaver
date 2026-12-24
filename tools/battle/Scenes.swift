import Foundation
import Strata
import StrataCore
import simd

// Fights nobody fights yet, played from a script: what such a fight would say, tick by tick, so that it can be heard before it can be seen.

struct Script {
    let name: String, venue: Venue
    /// What is said in tick `k`, `t` seconds in: `t` begins two and a half seconds below 0, which nobody hears, so that what goes on is under way.
    let says: (inout Din, Float, Int, inout Dice) -> Void

    func play(on track: Track, seconds: Double) {
        var dice = Dice(a.seed, 77)
        let pace = Double(venue.pace), lead = Int(2.5 * pace)
        for k in -lead..<Int(seconds * pace) {
            var d = Din()
            says(&d, Float(Double(k) / pace), k, &dice)
            track.orchestra.hear(d, on: venue)
            track.play(pace, keep: k >= 0)
        }
    }
}

let scripts: [Script] = []
