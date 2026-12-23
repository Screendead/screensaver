import Foundation
import simd

extension Ways {
    /// How far every square is from each of `goals`, in eighths of a unit, row by row: the distance maps to all of them, made at once. A goal is
    /// a set of squares, any of which will do. 65535: no way there.
    package func roads(to goals: [[Int]]) -> [UInt16] {
        let n = stand.count, near = (0..<8).map { Ways.steps[$0].y * squares.x + Ways.steps[$0].x }
        var out = [UInt16](repeating: .max, count: n * goals.count)
        out.withUnsafeMutableBufferPointer { out in cost.withUnsafeBufferPointer { cost in
            nonisolated(unsafe) let out = out, cost = cost
            // On four threads at most: this runs while someone may be at work on the Mac.
            DispatchQueue.concurrentPerform(iterations: 4) { part in for g in stride(from: part, to: goals.count, by: 4) {
                // Squares wait in rings four units wide, taken from the innermost out.
                let rings = 512, wide: Float = 4
                var far = [Float](repeating: .infinity, count: n), waiting = [[Int32]](repeating: [], count: rings), left = 0, k = 0
                for s in goals[g] where stand[s].x >= 0 { far[s] = 0; waiting[0].append(Int32(s)); left += 1 }
                while left > 0 {
                    while let s32 = waiting[k % rings].popLast() {
                        left -= 1
                        let s = Int(s32), d = far[s]
                        if d >= Float(k + 1) * wide || d < Float(k) * wide { continue }
                        for i in 0..<8 {
                            let e = d + min(cost[s * 8 + i], 1000)
                            guard cost[s * 8 + i] < .infinity, case let q = s + near[i], e < far[q] else { continue }
                            far[q] = e
                            waiting[Int(e / wide) % rings].append(Int32(q))
                            left += 1
                        }
                    }
                    k += 1
                }
                for s in 0..<n where far[s] < .infinity { out[g * n + s] = UInt16(min(far[s] * 8, 65534)) }
            } }
        } }
        return out
    }
}

extension Field {
    /// Finds its ways again, after its ground was changed by hand.
    package mutating func survey() { ways = Ways(size: size, grid: grid, going: going) }
}
