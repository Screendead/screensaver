import Metal
import simd
import StrataCore

/// What the fighting does beside killing: burning woods, everything small that flies, and the news of a fall.
/// The battle's own, whichever displays look on (Shaders/Battle/Cinders.metal, Blaze.metal and Banner.metal, whose records this mirrors).
final class Havoc {
    struct Officer { var at: SIMD2<Float>, side: UInt32, rank: UInt32 }
    struct Fall { var at = SIMD2<Float>(), born: Float = 0, side: UInt32 = 0, rank: UInt32 = 0, spare: (UInt32, UInt32, UInt32) = (0, 0, 0) }
    struct Tale { var heart = SIMD2<Float>(), wind = SIMD2<Float>(), falls = (Fall(), Fall(), Fall(), Fall()) }
    static let cinder = 32, cinders = 65536, hearth = 8, bursting = 700

    /// Of each cell of 8 units: how hot it burns, 0 to 1, in red; what is left to burn; ash.
    var blaze: MTLTexture { fires[0] }
    /// The same at the tick before.
    var blazed: MTLTexture { fires[1] }
    private var fires: [MTLTexture]
    let cinders: MTLBuffer
    /// The cells that burn, and the draw of their flames.
    let hearths: MTLBuffer, lit: MTLBuffer
    /// How much of each square of the staff's map burnt in each tick not yet reported; nothing where nobody minds a fire.
    let alight: [MTLBuffer]
    /// Units a second.
    let wind: SIMD2<Float>
    let head: MTLBuffer
    private(set) var atlas: Atlas!
    private(set) var tale = Tale()
    /// The officers at the last tick and the one before it.
    private var officers: [StrataCore.Officer] = [], before: [StrataCore.Officer] = [], fallen = 0

    /// `minded`: the ticks for which command waits to hear of a fire, and one more; 0 if it never does.
    init(_ lab: Lab, _ field: Field, minded: Int) {
        alight = (0..<minded).map { _ in lab.buffer(field.ways.stand.count * 4, shared: true) }
        for b in alight { memset(b.contents(), 0, b.length) }
        let g = field.size / Havoc.hearth, cells = Havoc.hearth / Field.cell
        var dice = StrataCore.Dice(lab.seed, 41)
        wind = field.wind * dice.uniform(5, 13)
        tale.wind = wind
        fires = (0..<2).map { _ in lab.texture(.rgba16Float, g) }
        cinders = lab.buffer(Havoc.cinders * Havoc.cinder)
        head = lab.buffer(16)
        lab.clear(cinders)
        lab.clear(head)
        hearths = lab.buffer(g.x * g.y * 8)
        lit = lab.buffer(16)
        lab.clear(lit)
        // Woods burn as they are thick, and unevenly. Houses do not: whoever fights for one wants it, and goes in.
        let least: Float = field.setting?.keeps.isEmpty == false ? .infinity : 0.12
        let fuel = lab.buffer(g.x * g.y * 8, shared: true), f = fuel.contents().bindMemory(to: SIMD4<Float16>.self, capacity: g.x * g.y)
        for i in 0..<(g.x * g.y) {
            var sum: Float = 0
            for y in 0..<cells { for x in 0..<cells { sum += field.cover[(i / g.x * cells + y) * field.grid.x + i % g.x * cells + x] } }
            let thick = sum / Float(cells * cells)
            f[i] = SIMD4(0, thick < least ? 0 : Float16(min(thick * dice.uniform(0.55, 1.2), 1)), 0, 0)
        }
        let cb = lab.queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!
        for t in fires {
            e.copy(from: fuel, sourceOffset: 0, sourceBytesPerRow: g.x * 8, sourceBytesPerImage: fuel.length, sourceSize: MTLSize(width: g.x, height: g.y, depth: 1),
                   to: t, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        }
        e.endEncoding()
        cb.commit()
    }

    /// The end of a tick, once the men have moved.
    /// What burnt in the tick that command now hears of.
    func hear(_ slot: Int, _ command: Command) {
        guard !alight.isEmpty else { return }
        command.smell(UnsafeBufferPointer(start: alight[slot].contents().bindMemory(to: UInt32.self, capacity: alight[slot].length / 4), count: alight[slot].length / 4))
    }
    func clear(_ slot: Int) { if !alight.isEmpty { memset(alight[slot].contents(), 0, alight[slot].length) } }
    func tick(_ p: Pass, _ battle: Battle, _ slot: Int) {
        let r = battle.rules
        if atlas == nil { atlas = Atlas(battle.lab.gpu.device, battle.command) }
        if let b = atlas.tick(battle.command, r.n, now: battle.seconds, pace: battle.pace, seen: battle.seen) { p.run("ruin", SIMD2(Havoc.bursting, 1), buffers: [cinders, head], b, wind) }
        p.run("mourn", SIMD2(battle.count, 1), buffers: [battle.men, battle.latest, cinders, head], r)
        p.run("trail", SIMD2(Int(r.shots), 1), buffers: [battle.shots, cinders, head], r)
        p.run("shatter", SIMD2(Int(r.bursts), Havoc.bursting), buffers: [battle.bursts, cinders, head], r, wind)
        p.run("rake", SIMD2(1, 1), buffers: [lit])
        p.run("burn", fires[0].size, textures: fires, buffers: [battle.bursts, cinders, head, hearths, lit], r, wind)
        fires.swapAt(0, 1)
        if !alight.isEmpty { p.run("alight", fires[0].size, textures: [blaze], buffers: [alight[slot]], r) }

        let c = battle.command, now = battle.seconds
        before = officers.count == c.officers.count ? officers : c.officers
        // With a side fall all its standards, and the general's is heard.
        officers = c.officers.map { var o = $0; o.alive = o.alive && !c.beaten[o.side]; return o }
        for (was, o) in zip(before, officers) where was.alive && !o.alive && (o.rank == 0 || !c.beaten[o.side]) {
            withUnsafeMutableBytes(of: &tale.falls) { $0.bindMemory(to: Fall.self)[fallen % 4] = Fall(at: o.at, born: now, side: UInt32(o.side), rank: UInt32(o.rank)) }
            fallen += 1
        }
        if let v = c.victor { tale.heart = officers.first { $0.side == v && $0.rank == 0 && $0.alive }?.at ?? c.homes[v] }
    }

    /// Those still standing, `part` of the way from the last tick but one to the last.
    func officers(_ part: Float) -> [Officer] {
        zip(before, officers).filter { $1.alive }.map { was, o in Officer(at: simd_mix(was.alive ? was.at : o.at, o.at, SIMD2(repeating: part)), side: UInt32(o.side), rank: UInt32(o.rank)) }
    }
}
