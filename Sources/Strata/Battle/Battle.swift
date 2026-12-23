import Metal
import simd
import StrataCore

/// One battle: the soldiers, who live on the GPU (Shaders/Battle, whose Rules and records this mirrors), and the command that posts them.
package final class Battle {
    struct Rules {
        var size: SIMD2<Float>, cells: SIMD2<Int32>
        var n: UInt32 = 0, seed: UInt32, shots: UInt32, bursts: UInt32, units: UInt32
        var fear: Float, calm: Float, dread: Float, shove: Float, blast: Float, wrath: Float
    }
    static let soldier = 48, sense = 32, shot = 32, burst = 32, grave = 16, tree = 16, roll = 32, burstTicks = 64
    /// A thirtieth of a second.
    package static let rate = 30
    /// Ticks before command hears what a tick did: long enough that it never waits for the GPU, and always the same, so that a battle is
    /// always the same battle.
    private static let late = 3

    let lab: Lab
    package let command: Command
    package private(set) var n = 0
    private(set) var rules: Rules
    let count: Int, relief: MTLTexture, land: MTLTexture, trees: MTLBuffer?, treeCount: Int
    /// The men as the last tick left them, and room to sort them in.
    let men: MTLBuffer
    private let sorted: MTLBuffer, tallies: MTLBuffer, rows: MTLBuffer, start: MTLBuffer, senses: MTLBuffer, wounds: MTLBuffer, rolls: MTLBuffer
    let shots: MTLBuffer, bursts: MTLBuffer, graves: MTLBuffer, heads: MTLBuffer
    private let drills: MTLBuffer, homes: MTLBuffer
    /// For each tick not yet reported: what command told the men, what they report, and the work that reports it.
    private var posts: [MTLBuffer], trails: [MTLBuffer], musters: [MTLBuffer], flying: [MTLCommandBuffer?]
    package private(set) var reports: [Report]

    package init(_ lab: Lab, _ command: Command) {
        self.lab = lab
        self.command = command
        let field = command.field, size = SIMD2<Float>(field.size), units = command.units.count
        count = command.soldiers
        rules = Rules(size: size, cells: SIMD2(Int32(field.size.x / 4), Int32(field.size.y / 4)), seed: lab.seed, shots: 65536, bursts: 64, units: UInt32(units),
                      fear: lab.number("fear", 0.10), calm: lab.number("calm", 0.08), dread: lab.number("dread", 0.5),
                      shove: lab.number("shove", 0.35), blast: lab.number("blast", 60), wrath: lab.number("wrath", 0.05))
        relief = lab.texture(.r32Float, field.grid, drawn: true)
        land = lab.texture(.rgba8Unorm, field.grid)
        let cells = Int(rules.cells.x * rules.cells.y)
        men = lab.buffer(count * Battle.soldier)
        sorted = lab.buffer(count * Battle.soldier)
        tallies = lab.buffer(cells * 4)
        rows = lab.buffer(Int(rules.cells.y + 1) * 4)
        start = lab.buffer((cells + 1) * 4)
        senses = lab.buffer(count * Battle.sense)
        wounds = lab.buffer(count * 4)
        rolls = lab.buffer(units * 2 * Battle.roll * 4)
        shots = lab.buffer(Int(rules.shots) * Battle.shot)
        bursts = lab.buffer(Int(rules.bursts) * Battle.burstTicks * Battle.burst)
        graves = lab.buffer(count * Battle.grave)
        heads = lab.buffer(32)
        for b in [tallies, wounds, rolls, shots, bursts, graves] { lab.clear(b) }
        // Shots fired, bursts this tick, and the graves, as the arguments of a draw.
        lab.write([0, 0, 0, 1, 0, 0] as [UInt32], to: heads)
        let device = lab.gpu.device
        func filled<T>(_ values: [T]) -> MTLBuffer { values.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: max($0.count, 16))! } }
        drills = filled(Drill.of)
        homes = filled(command.homes)
        treeCount = field.trees.count
        trees = field.trees.isEmpty ? nil : filled(field.trees)
        posts = (0...Battle.late).map { _ in lab.buffer(units * MemoryLayout<Post>.stride, shared: true) }
        trails = (0...Battle.late).map { _ in lab.buffer(units * Command.trail * 8, shared: true) }
        musters = (0...Battle.late).map { _ in lab.buffer(units * 32, shared: true) }
        flying = Array(repeating: nil, count: Battle.late + 1)
        reports = command.units.map(\.report)

        upload(field)
        let unitOf = filled(command.units.enumerated().flatMap { i, u in repeatElement(UInt32(i), count: u.men) })
        tell(0)
        lab.now { $0.run("enlist", SIMD2(count, 1), buffers: [men, unitOf, posts[0], drills], rules) }
    }

    private func upload(_ field: Field) {
        let g = field.grid, n = g.x * g.y, heights = lab.buffer(n * 4, shared: true), kinds = lab.buffer(n * 4, shared: true)
        heights.contents().bindMemory(to: Float.self, capacity: n).update(from: field.height, count: n)
        let k = kinds.contents().bindMemory(to: SIMD4<UInt8>.self, capacity: n)
        for i in 0..<n {
            k[i] = SIMD4<UInt8>(simd_clamp(SIMD4(field.going[i] / 1.25, field.cover[i], field.water[i] / 16, 0), .zero, .one) * 255, rounding: .up)
        }
        let cb = lab.queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!, all = MTLSize(width: g.x, height: g.y, depth: 1)
        for (from, to) in [(heights, relief), (kinds, land)] {
            e.copy(from: from, sourceOffset: 0, sourceBytesPerRow: g.x * 4, sourceBytesPerImage: n * 4, sourceSize: all, to: to, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        }
        e.endEncoding()
        cb.commit()
    }

    private func tell(_ slot: Int) {
        command.posts.withUnsafeBytes { posts[slot].contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        command.trails.withUnsafeBytes { trails[slot].contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
    }
    /// The posts of the last tick, for drawing.
    var latest: MTLBuffer { posts[max(n - 1, 0) % posts.count] }

    /// What the units reported `late` ticks ago.
    private func hear() {
        guard n >= Battle.late else { return }
        let slot = (n - Battle.late) % posts.count
        if let f = flying[slot], f.status != .completed { f.waitUntilCompleted() }
        let m = musters[slot].contents().bindMemory(to: SIMD8<Int32>.self, capacity: reports.count), p = posts[slot].contents().bindMemory(to: Post.self, capacity: reports.count)
        for i in reports.indices {
            let v = m[i], in_hand = Float(v[0])
            guard v[0] > 0 else { reports[i] = Report(men: 0, broken: Float(v[1]), at: reports[i].at, nerve: 0); continue }
            reports[i] = Report(men: in_hand, broken: Float(v[1]), at: p[i].at + SIMD2(Float(v[2]), Float(v[3])) / (8 * in_hand), spread: Float(v[4]) / (8 * in_hand),
                                nerve: Float(v[5]) / (256 * in_hand), engaged: Float(v[6]) / in_hand)
        }
    }

    struct Shot { var from: SIMD2<Float>, to: SIMD2<Float>, born: UInt32, lands: UInt32, side: UInt32, burst: UInt32 }
    /// Command's own strikes join the shots in flight. They wound as a gun's shell does, over a wider burst.
    private func launch(_ p: Pass) {
        let new = command.strikes.map { s in
            Shot(from: s.from, to: s.to, born: UInt32(n), lands: UInt32(n + max(2, Int(s.delay * Float(Battle.rate)))), side: UInt32(s.side) | Arm.guns.rawValue << 2, burst: UInt32(s.size) | s.kind.rawValue << 10)
        }
        guard !new.isEmpty, let b = new.withUnsafeBytes({ lab.gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
        p.run("launch", SIMD2(new.count, 1), buffers: [b, shots, heads], rules)
    }

    /// A tick of battle. Each needs a command buffer that is committed before the next `late` are asked for.
    package func tick(_ cb: MTLCommandBuffer) {
        hear()
        command.advance(by: 1 / Float(Battle.rate), reports)
        let slot = n % posts.count
        tell(slot)
        n += 1
        rules.n = UInt32(n)
        let p = Pass(cb, lab.gpu), all = SIMD2(count, 1), cells = Int(rules.cells.x * rules.cells.y), lines = SIMD2(Int(rules.cells.y), 1), one = SIMD2(1, 1)
        p.run("tally", all, buffers: [men, tallies], rules)
        p.run("rowSum", lines, buffers: [tallies, rows], rules)
        p.run("rowScan", one, buffers: [rows, start], rules)
        p.run("rowFill", lines, buffers: [tallies, rows, start], rules)
        p.run("place", all, buffers: [men, sorted, tallies, start, rolls], rules)
        p.run("wipe", SIMD2(cells, 1), buffers: [tallies])
        p.run("order", SIMD2(cells, 1), buffers: [sorted, start])
        p.run("wipe", all, buffers: [wounds])
        p.run("wipe", SIMD2(rolls.length / 4, 1), buffers: [rolls])
        p.run("wipe", SIMD2(musters[slot].length / 4, 1), buffers: [musters[slot]])
        p.run("newTick", SIMD2(Int(rules.bursts), 1), buffers: [heads, bursts], rules)
        launch(p)
        p.run("fight", all, textures: [relief], buffers: [sorted, start, posts[slot], drills, senses, wounds, shots, heads], rules)
        p.run("land", SIMD2(Int(rules.shots), 1), textures: [land], buffers: [shots, sorted, start, drills, wounds, bursts, heads], rules)
        p.run("move", all, textures: [land], buffers: [sorted, men, start, posts[slot], drills, senses, wounds, bursts, trails[slot], homes, musters[slot], rolls, graves, heads], rules)
        p.add(lab.gpu.points("dentVertex", "dentFragment", into: relief.pixelFormat), Int(rules.bursts), into: relief, clearing: false, buffers: [bursts], rules, SIMD2<Float>(relief.size))
        p.end()
        flying[slot] = cb
    }
}
