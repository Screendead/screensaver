import simd

/// Works out how far every square is from a place, over a field's ways, again and again without taking new memory.
final class Router {
    private static let buckets = 1024, wide: Float = 8
    /// They change where something is built or falls (Work+Command.swift): their squares stay as they are.
    var ways: Ways
    private let count: Int, steps: [Int]
    private let heads: UnsafeMutablePointer<Int32>, entries: UnsafeMutablePointer<SIMD2<Int32>>, room: Int

    init(_ ways: Ways) {
        self.ways = ways
        count = ways.stand.count
        steps = Ways.steps.map { $0.y * ways.squares.x + $0.x }
        heads = .allocate(capacity: Router.buckets)
        room = count * 9
        entries = .allocate(capacity: room)
    }
    deinit { heads.deallocate(); entries.deallocate() }

    /// Distances the way men must go to `place`, infinite where they cannot come from. `dread` is added for each unit of the way in a square.
    func distances(to place: SIMD2<Float>, into far: UnsafeMutablePointer<Float>, dread: UnsafePointer<Float>? = nil) {
        for i in 0..<count { far[i] = .infinity }
        for i in 0..<Router.buckets { heads[i] = -1 }
        let from = ways.footing(place)
        far[from] = 0
        entries[0] = SIMD2(Int32(from), -1)
        heads[0] = 0
        var used = 1, bucket = 0, idle = 0
        // A way is never shorter than a bucket is wide, so what is taken from a bucket is final but for stale entries.
        ways.cost.withUnsafeBufferPointer { cost in
            while idle < Router.buckets {
                let head = heads[bucket]
                guard head >= 0 else { bucket = (bucket + 1) % Router.buckets; idle += 1; continue }
                idle = 0
                heads[bucket] = entries[Int(head)].y
                let s = Int(entries[Int(head)].x), d = far[s]
                guard Int(d / Router.wide) % Router.buckets == bucket else { continue }
                for k in 0..<8 {
                    var c = cost[s * 8 + k]
                    guard c < .infinity else { continue }
                    let q = s + steps[k]
                    if let dread { c *= 1 + dread[q] }
                    let e = d + min(c, 4000)
                    guard e < far[q], used < room else { continue }
                    far[q] = e
                    let b = Int(e / Router.wide) % Router.buckets
                    entries[used] = SIMD2(Int32(q), heads[b])
                    heads[b] = Int32(used)
                    used += 1
                }
            }
        }
    }
    /// The next few places on the way down a map of distances, and where it stands after `reach` units of it.
    func way(from p: SIMD2<Float>, down far: UnsafePointer<Float>, reach: Float) -> Route {
        var s = ways.footing(p), route = Route(), gone: Float = 0, at = p
        ways.cost.withUnsafeBufferPointer { cost in
            for _ in 0..<Route.most where gone < reach && far[s] > 0 {
                var best = far[s], next = -1
                for k in 0..<8 where cost[s * 8 + k] < .infinity { let q = s + steps[k]; if far[q] < best { best = far[q]; next = q } }
                guard next >= 0 else { return }
                s = next
                gone += simd_distance(at, ways.stand[s])
                at = ways.stand[s]
                route.append(at)
            }
        }
        return route
    }
}
