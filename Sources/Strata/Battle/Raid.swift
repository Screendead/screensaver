import Foundation
import Metal
import simd
import StrataCore

/// A fight between a few men against a few more, in a place of rooms and corners. Nobody fights it yet.
final class Raid: Fight {
    let lab: Lab, engagement: Engagement
    private(set) var n = 0, victor: Int?
    var pace: Float { 30 }
    var leader: Int { 0 }
    var longest: Int { 300 }

    init?(_ lab: Lab, _ e: Engagement, _ houses: [House], from put: (n: Int, parts: [Data])? = nil) {
        (self.lab, engagement) = (lab, e)
        if let put { n = put.n }
    }
    func tick(_ cb: MTLCommandBuffer) { n += 1 }
    func award(to side: Int) { victor = side }
    func easel() -> any Easel { Blank(lab) }
    var kept: [Data]? { [] }
    var likeness: UInt64 { UInt64(n) }
    var story: String { "nothing happens" }
}
