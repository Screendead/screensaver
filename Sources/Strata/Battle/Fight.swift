import Foundation
import Metal
import simd
import StrataCore

/// A fight of any kind and size, as the theatre keeps it: a hundred thousand men in the field, twenty in a stairwell, two fleets. It goes on tick by tick, the
/// same way every time from the same seed, can be put away between any two ticks, and is drawn by an easel of its own for each display.
package protocol Fight: AnyObject {
    var lab: Lab { get }
    var engagement: Engagement { get }
    /// Ticks since it began.
    var n: Int { get }
    /// Ticks in a second of whoever looks on, just now: many while a night goes by, few in the thick of it. What it shows of its own accord goes by the seconds these add up to.
    var pace: Float { get }
    /// How dark the picture is kept `part` of the way through a tick, 0 to 1, while the fight goes on: what there is nothing to see in is left out.
    func dark(_ part: Float) -> Float
    /// What the light comes back to.
    var ahead: String { get }
    /// Those seconds, at the last tick but one.
    var seconds: Float { get }
    /// How high the sun stands over it: 1 at noon, 0 on the horizon, below that it is night.
    var sun: Float { get }
    /// Whether no clock runs beside it: then what is reckoned on other threads is waited for as soon as it is due, and a picture of a moment is always the same.
    var patient: Bool { get set }
    /// A tick, in a command buffer of its own, which is committed before the next is asked for.
    func tick(_ cb: MTLCommandBuffer)
    /// Goes on, before anybody looks, to where it is worth looking at. `gently`: while another fight is on the screen.
    func begin(gently: Bool)
    /// Who has won, once somebody has, and since which tick; who would have, if it were stopped now; and the tick at which it is.
    var victor: Int? { get }
    var won: Int? { get }
    var leader: Int { get }
    var longest: Int { get }
    func award(to side: Int)
    /// The kind of plan each side began with, for the league to remember; nil if this is no business of the league's.
    var plans: [Int?]? { get }
    /// What there was to hear in the last tick.
    var din: Din { get }
    func easel() -> any Easel
    /// All that its next tick starts from, but for what its seed makes again.
    var kept: [Data]? { get }
    /// Where the thermal sight looks, and what it goes by.
    var gunner: Gunner { get }
    var heats: [Gunner.Heat] { get }
    /// A digest of all of it: two fights that agree in it are the same fight.
    var likeness: UInt64 { get }
    /// What whoever looks on is told.
    var telling: Telling? { get }
    /// What each side has left, for whoever looks on.
    var tally: Tally { get }
    /// The places on its map that what is told names.
    var labels: [Label] { get }
    /// How it goes, in a line; and what a bug report should say of it.
    var story: String { get }
    var account: [String: Any] { get }
}
extension Fight {
    package var seconds: Float { Float(n - 1) / pace }
    package func dark(_ part: Float) -> Float { 0 }
    package var ahead: String { "" }
    /// How much there is to be seen of those who fell. Each is seen to fall, and then no more until somebody has won: nobody could tell the living among so many. Then all of them come up.
    func toll(_ part: Float) -> Float { won.map { min((Float(n - $0) + part) / pace / 4, 1) } ?? 0 }
    package var sun: Float { 1 }
    package var patient: Bool { get { false } set {} }
    package func begin(gently: Bool) {}
    package var plans: [Int?]? { nil }
    package var telling: Telling? { nil }
    package var labels: [Label] { [] }
    package var din: Din { Din() }
    package var account: [String: Any] { [:] }
}

/// One display's picture of a fight.
package protocol Easel: AnyObject {
    /// The fight `part` of the way from its last tick but one to its last, over the whole of `out`. `dawn` and `dusk`, 0 to 1: how far it has come up out of the
    /// dark, which takes about 3 s, and gone back into it, which takes about 4. `fixed`: a middle and a width to look at, in units, in place of the whole field.
    func draw(_ cb: MTLCommandBuffer, part: Float, into out: MTLTexture, headroom: Float, optic: Optic, dawn: Float, dusk: Float, fixed: (SIMD2<Double>, Double)?)
}

extension Theatre {
    /// A fight as it begins, or as it was put away after tick `n`; nil if `parts` are not its own.
    static func fight(_ lab: Lab, _ e: Engagement, _ houses: [House], from put: (n: Int, parts: [Data])? = nil) -> (any Fight)? {
        Pieces.ready()
        switch e.action {
        case .raid, .rescue: return Raid(lab, e, houses, from: put)
        case .sea: return Fleet(lab, e, houses, from: put)
        default: return Battle(lab, e, houses, from: put)
        }
    }
}

/// Black, for a fight that has no picture yet.
final class Blank: Easel {
    init(_ lab: Lab) {}
    func draw(_ cb: MTLCommandBuffer, part: Float, into out: MTLTexture, headroom: Float, optic: Optic, dawn: Float, dusk: Float, fixed: (SIMD2<Double>, Double)?) {
        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = out
        d.colorAttachments[0].loadAction = .clear
        d.colorAttachments[0].storeAction = .store
        cb.makeRenderCommandEncoder(descriptor: d)!.endEncoding()
    }
}
