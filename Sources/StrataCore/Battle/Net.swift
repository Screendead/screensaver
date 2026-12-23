import Foundation
import simd

/// A small network: sixteen tanh units, and a straight way past them. Its weights lie in a genome from `first` on: for each input its
/// weights to the hidden units and to the outputs, then the biases of both, then each hidden unit's weights to the outputs.
struct Net {
    static let hidden = 16
    let inputs: Int, outputs: Int, first: Int
    private var stride: Int { Net.hidden + outputs }
    var end: Int { first + (inputs + 1) * stride + Net.hidden * outputs }

    /// What has come in so far: for the hidden units, and past them.
    struct Sum { var hidden = SIMD16<Float>(), past = SIMD8<Float>() }

    @inline(__always) func begin(_ w: UnsafePointer<Float>) -> Sum {
        var s = Sum()
        add(w, 1, inputs, &s)
        return s
    }
    /// Input `i` of value `x`.
    @inline(__always) func add(_ w: UnsafePointer<Float>, _ x: Float, _ i: Int, _ s: inout Sum) {
        let p = w + first + i * stride
        s.hidden += UnsafeRawPointer(p).loadUnaligned(as: SIMD16<Float>.self) * x
        for o in 0..<outputs { s.past[o] += p[Net.hidden + o] * x }
    }
    @inline(__always) func finish(_ w: UnsafePointer<Float>, _ s: Sum) -> SIMD8<Float> {
        let x = s.hidden.clamped(lowerBound: SIMD16(repeating: -3), upperBound: SIMD16(repeating: 3)), q = x * x, h = x * (27 + q) / (27 + 9 * q)
        var y = s.past
        let v = w + first + (inputs + 1) * stride
        for o in 0..<outputs { y[o] += (UnsafeRawPointer(v + o * Net.hidden).loadUnaligned(as: SIMD16<Float>.self) * h).sum() }
        return y
    }
}

/// The minds of a house. Every commander, from the general to a captain, weighs the places he could go one by one, on what he knows of
/// each, and takes the one that scores highest. A general and a marshal also give orders: numbers that mean only what the ranks below
/// have come to make of them.
package final class Minds {
    static let plan = 6, orders = 4
    static let unitInputs = 20, placeInputs = 18, stanceInputs = 26, corpsInputs = 18, goalInputs = 18, generalInputs = 22, siteInputs = 22, groundInputs = 16, stances = 7, traits = 16

    static let step = Net(inputs: unitInputs + placeInputs, outputs: 1, first: 0)
    static let stance = Net(inputs: stanceInputs, outputs: stances, first: step.end)
    static let goal = Net(inputs: corpsInputs + goalInputs, outputs: 1, first: stance.end)
    static let order = Net(inputs: corpsInputs, outputs: orders, first: goal.end)
    static let general = Net(inputs: generalInputs, outputs: plan, first: order.end)
    /// Where a general puts each corps before the battle, and what he holds to be good ground for a line.
    static let site = Net(inputs: siteInputs, outputs: 2, first: general.end)
    static let ground = Net(inputs: groundInputs, outputs: 1, first: site.end)
    /// Plain numbers after the networks: the arms an army is made of, and habits.
    static let trait = ground.end
    package static let count = trait + traits

    let w: UnsafeMutablePointer<Float>
    package init(_ genome: [Float]) {
        w = .allocate(capacity: Minds.count + 16)
        w.initialize(repeating: 0, count: Minds.count + 16)
        for (i, g) in genome.prefix(Minds.count).enumerated() { w[i] = g }
    }
    deinit { w.deallocate() }
    func trait(_ i: Int) -> Float { tanh(w[Minds.trait + i]) }

    /// Minds that know nothing: small random weights.
    package static func infant(_ seed: UInt32) -> [Float] {
        var d = Dice(seed, 31)
        return (0..<count).map { _ in d.normal() * 0.15 }
    }
}
