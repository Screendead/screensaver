import Foundation
import simd

/// A recorded take played once, at a pitch of its own.
struct Clip {
    /// Samples it takes to come up: a take that is entered in the midst of a creak would begin with a click.
    static let rise = 96
    var on = false, up = 0
    /// Where it has come to among the bank's samples, and where it ends; how far it goes on a sample; what its samples are multiplied by.
    var at = 0, part: Float = 0, end = 0, step: Float = 1, scale: Float = 0
    /// A sound is as long as what is seen is large: after `hold` samples it falls away, by `fall` a sample; with no fall it is played to its end.
    /// `whole`: it is a volley or a burst of many shots, and no newer sound shortens it.
    var loud: Float = 1, hold = 0, fall: Float = 0, whole = false
    /// How loud its loudest sample is; how many sounds no softer have begun since it did; and how far it is ducked under a louder one, from which it
    /// comes back.
    var level: Float = 0, newer = 0, dip: Float = 1, toDip: Float = 1
    var place: Place

    mutating func render(_ out: UnsafeMutablePointer<Float>, _ n: Int, _ samples: UnsafePointer<Int16>) {
        for i in 0..<n {
            // The last two hundred samples fade, in case whoever cut it did not.
            let left = end - at
            if left < 2 { out[i] = 0; on = false; continue }
            let a = Float(samples[at]), s = (a + (Float(samples[at + 1]) - a) * part) * scale
            out[i] = (left < 200 ? s * Float(left) / 200 : s) * loud * dip
            if up < Clip.rise { out[i] *= Float(up) / Float(Clip.rise); up += 1 }
            toDip += (1 - toDip) * 0.00012
            dip += (toDip - dip) * 0.002
            if hold > 0 { hold -= 1 } else if fall > 0 { loud -= fall; if loud <= 0 { on = false } }
            part += step
            let whole = Int(part)
            at += whole
            part -= Float(whole)
        }
    }
}

/// A recorded loop that goes on for as long as it is kept up: a crowd, hooves, an engine. Its level and pitch follow what is said of it as the synthesizer's
/// own would.
struct Reel {
    var bed: Bed
    /// Where the loop lies among the bank's samples and how long it is; where in it this one has come to.
    var first = 0, frames = 1, at = 0, part: Float = 0
    /// What its samples are multiplied by; its own pitch, a little off any other's; and the level and pitch it has now, which glide.
    var scale: Float = 0, pitch: Float = 1, bend: Float = 1, toBend: Float = 1, loud: Float = 0, step: Float = 1
    /// How its level and pitch go with how many there are and how hard they work: 0 not at all, 1 as small sounds by the thousand do, 2 as engines do.
    var law = 0, reference: Float = 1

    /// How many there are of a voice when its level is measured, and the law it follows.
    static func reference(_ v: Voice) -> Float {
        switch v {
        case .melee: return 600
        case .cannonade: return 8
        case .hooves: return 1500
        case .march: return 5000
        default: return v.rawValue >= Voice.melee.rawValue && v.rawValue < Voice.engine.rawValue ? 300 : 1
        }
    }
    static func law(_ v: Voice) -> Int { v.rawValue >= Voice.melee.rawValue && v.rawValue < Voice.engine.rawValue ? 1 : v.rawValue >= Voice.engine.rawValue && v.rawValue < Voice.crickets.rawValue ? 2 : 0 }

    mutating func render(_ out: UnsafeMutablePointer<Float>, _ n: Int, _ samples: UnsafePointer<Int16>) {
        bend += (toBend - bend) * 0.02
        // Small sounds by the thousand grow as the root of their number; an engine is louder and higher the harder it works; a crowd a little higher in its fury.
        let power = min(bed.power, 1.5)
        let much: Float = law == 1 ? (max(bed.many, 0) / reference).squareRoot() : law == 2 ? (0.5 + 0.5 * power) / 0.85 : 1
        let to = bed.level * scale * min(much, 8), rate = pitch * bend * (law == 2 ? 0.72 + 0.4 * power : law == 0 ? 0.97 + 0.06 * power : 1)
        let rise = (to - loud) / Float(n), turn = (rate - step) / Float(n), from = samples + first
        for i in 0..<n {
            loud += rise
            step += turn
            let a = Float(from[at]), next = at + 1 < frames ? at + 1 : 0
            out[i] = (a + (Float(from[next]) - a) * part) * loud
            part += step
            let whole = Int(part)
            at += whole
            part -= Float(whole)
            if at >= frames { at -= frames }
        }
    }
}
