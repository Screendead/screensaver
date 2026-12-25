import Foundation
import Metal
import simd
import StrataCore

/// A fight between two fleets (StrataCore's Armada), and what every picture of it is made from.
final class Fleet: Fight {
    let lab: Lab, engagement: Engagement, sea: Sea, houses: [House], navy: Navy
    private(set) var armada: Armada, gunner: Gunner, heats: [Gunner.Heat] = []
    var telling: Telling? { armada.telling }
    var tally: Tally { armada.tally }
    var labels: [Label] { sea.labels }
    let plans = FleetPlans(), teller: Teller
    /// How deep it is, once for all; and the waves of a wind at rest, from which any moment of them follows.
    let depth: MTLTexture, swells: [MTLTexture]
    static let waves = 256

    var n: Int { armada.n }
    /// In the dark, as many ticks as a picture has time for.
    var pace: Float { armada.dim.x >= 1 && armada.haste != navy.life ? 480 : 30 }
    var seconds: Float { Float(n - 1) / 30 }
    func dark(_ part: Float) -> Float { armada.dim.x + (armada.dim.y - armada.dim.x) * part }
    private(set) var ahead = ""
    var victor: Int? { armada.victor }
    private(set) var won: Int?
    var leader: Int { let s = (0..<2).map { armada.strength($0) / max(armada.admirals[$0].began, 0.01) }; return s[1] > s[0] ? 1 : 0 }
    var longest: Int { Int(lab.number("longest", 420) * 30 / navy.life) }
    var sun: Float { lab.number("sun", navy.sun.0 + (navy.sun.1 - navy.sun.0) * min(Float(n) / 9000, 1)) }
    var din: Din { armada.din }

    init?(_ lab: Lab, _ e: Engagement, _ houses: [House], from put: (n: Int, parts: [Data])? = nil) {
        guard houses.count > 1 else { return nil }
        (self.lab, engagement, self.houses) = (lab, e, houses)
        let navy = Navy[e.era], sea = Sea(seed: lab.seed, size: lab.grid, era: e.era)
        (self.navy, self.sea) = (navy, sea)
        gunner = put.flatMap { $0.parts.count > 1 ? try? PropertyListDecoder().decode(Gunner.self, from: $0.parts[1]) : nil } ?? Gunner(over: sea.size, across: 0.30)
        if let put {
            guard let data = put.parts.first, let a = try? PropertyListDecoder().decode(Armada.self, from: data), a.n == put.n else { return nil }
            armada = a
        } else { armada = Armada(sea, era: e.era, seed: lab.seed, houses: houses.map(\.name)) }
        teller = Teller(lab.gpu.device, e.era, inks: houses.map(\.ink), names: houses.map(\.name), size: sea.size, seats: sea.gates.map(\.at),
                        // Where the fleets lie when they are spoken of most.
                        busy: sea.gates.flatMap { g in (0..<5).flatMap { x in (-2...2).map { y in let p = g.at + g.face * Float(40 + 70 * x) + SIMD2(-g.face.y, g.face.x) * Float(y) * 60; return SIMD3(p.x, p.y, 4) } } }, labels: sea.labels) { [size = SIMD2<Double>(sea.size)] in [(size / 2, min(size.x, size.y * $0) * 0.985)] }
        func filled(_ format: MTLPixelFormat, _ size: SIMD2<Int>, _ bytes: Int, _ values: UnsafeRawBufferPointer) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: size.x, height: size.y, mipmapped: false)
            d.storageMode = .shared
            let t = lab.gpu.device.makeTexture(descriptor: d)!
            t.replace(region: MTLRegionMake2D(0, 0, size.x, size.y), mipmapLevel: 0, withBytes: values.baseAddress!, bytesPerRow: size.x * bytes)
            return t
        }
        depth = sea.depth.withUnsafeBytes { filled(.r32Float, sea.cells, 4, $0) }
        let wind = sea.wind, long = Fleet.longest(navy)
        swells = [(long * 9, UInt32(1)), (long * 2.9, 2)].map { tile, salt in
            Fleet.swell(tile: tile, peak: long, wind: wind, seed: lab.seed &+ salt).withUnsafeBytes { filled(.rgba32Float, SIMD2(Fleet.waves, Fleet.waves), 16, $0) }
        }
        plans.tick(armada, at: time)
    }
    /// The length of the waves that carry most, in units: about 90 metres, but never so long or so short that they could not be seen for what they are.
    static func longest(_ n: Navy) -> Float { min(max(n.metre * 90, 5.5), 42) }
    private var time: Float { Float(n) / 30 }

    /// The sea of a steady wind, wave by wave: for each length and direction how high and in what step, with its mirror image beside it.
    private static func swell(tile: Float, peak: Float, wind: SIMD2<Float>, seed: UInt32) -> [SIMD4<Float>] {
        var dice = StrataCore.Dice(seed, 81), one = [SIMD2<Float>](repeating: .zero, count: waves * waves), steep: Float = 0
        let blows = simd_normalize(wind), top = 2 * .pi / peak
        for y in 0..<waves { for x in 0..<waves {
            let k = SIMD2(Float(x < waves / 2 ? x : x - waves), Float(y < waves / 2 ? y : y - waves)) * (2 * .pi / tile), l = simd_length(k), a = dice.normal(), b = dice.normal()
            guard l > 0, abs(x < waves / 2 ? x : x - waves) < 100, abs(y < waves / 2 ? y : y - waves) < 100 else { continue }
            let c = simd_dot(k / l, blows), along = c > 0 ? 0.12 + 0.88 * c * c : 0.05 * c * c + 0.02
            let power = exp(-0.75 * pow(top / l, 4)) / pow(l, 3.7) * along * exp(-pow(l * tile / Float(waves) * 0.55, 2))
            one[y * waves + x] = SIMD2(a, b) * power.squareRoot()
            steep += l * l * power * 2
        } }
        // However long its waves, the sea is as steep as this wind makes it.
        let scale = 0.17 / max(steep, 1e-12).squareRoot()
        return (0..<waves * waves).map { i in
            let x = i % waves, y = i / waves, m = one[(waves - y) % waves * waves + (waves - x) % waves]
            return SIMD4(one[i].x, one[i].y, m.x, -m.y) * scale
        }
    }

    func tick(_ cb: MTLCommandBuffer) {
        armada.step(sea)
        if won == nil, victor != nil { won = n }
        plans.tick(armada, at: time)
        if armada.dim.x == 0, armada.dim.y > 0 { ahead = ahead.isEmpty ? "An hour later" : "Later" }
        // As the light comes back he is where it is wanted, and nobody has seen him go there.
        let unseen = armada.dim.x >= 1 && armada.haste == navy.life, asks = unseen || gunner.asks(at: time)
        if unseen { gunner.forget() }
        if asks { heats = armada.heats(ahead: Gunner.ahead) }
        gunner.tick(asks ? heats : nil, at: time, dt: 1 / 30)
    }
    func award(to side: Int) { armada.award(to: side, sea) }
    func easel() -> any Easel { FleetChart(self) }
    var kept: [Data]? {
        armada.hush()
        let e = PropertyListEncoder()
        e.outputFormat = .binary
        guard let armada = try? e.encode(armada), let gunner = try? e.encode(gunner) else { return nil }
        return [armada, gunner]
    }
    var likeness: UInt64 { armada.likeness }
    var story: String {
        (0..<2).map { s in
            let all = armada.ships.filter { Int($0.first) == s }, a = armada.admirals[s]
            func count(_ f: (Armada.Ship) -> Bool) -> Int { all.filter(f).count }
            return "\(houses[s].name) \(count { $0.state == .fights }) of \(all.count) fight, \(count { $0.state == .sinks || $0.state == .gone }) gone, \(count { $0.state == .struck }) struck, "
                + String(format: "%.2f", armada.strength(s) / max(a.began, 0.01)) + " \(a.plan)" + (a.weighed.isEmpty ? "" : " (\(a.weighed.joined(separator: ", ")))")
        }.joined(separator: "  |  ") + "  \(sea.lie) gap \(Int(armada.gap))"
    }
    var account: [String: Any] { ["sea": "\(sea.lie)", "ships": armada.ships.count, "houses": houses.map(\.name), "plans": armada.admirals.map(\.plan)] }
}

/// The admirals' plans as arrows on the chart (Shaders/Battle/Plan.metal): each lies where it was laid, an empty shape that fills as those go it stands for.
final class FleetPlans {
    struct Arrow { let key: Float; var sweep: Atlas.Sweep, filled: Float; let line: [SIMD2<Float>] }
    private(set) var arrows: [Arrow] = []
    private static let joints = 96

    func tick(_ a: Armada, at now: Float) {
        arrows.removeAll { x in !a.sketches.contains { $0.made == x.key && $0.side == Int(x.sweep.side) } }
        for s in a.sketches {
            if let i = arrows.firstIndex(where: { $0.key == s.made && Int($0.sweep.side) == s.side }) { (arrows[i].sweep.ends, arrows[i].filled) = (s.ends, s.filled) }
            else if let line = FleetPlans.line(s) { arrows.append(Arrow(key: s.made, sweep: Atlas.Sweep(kind: s.kind.rawValue, side: UInt32(s.side), great: s.great ? 1 : 0, seed: UInt32(s.side * 64 + arrows.count), long: Atlas.long(line), was: Atlas.long(line), wide: s.wide, made: max(s.made, 0.05), sets: 1e9, ends: s.ends), filled: s.filled, line: line)) }
        }
        arrows.sort { ($0.sweep.great, $0.key) < ($1.sweep.great, $1.key) }
    }
    private static func line(_ s: Sketch) -> [SIMD2<Float>]? {
        guard var road = Atlas.smooth(s.way) else { return nil }
        // It starts ahead of the ships it stands for and ends short of those they go for.
        road.removeFirst(min(4, road.count / 5))
        if road.count > 16 { road.removeLast(min(6, road.count / 6)) }
        // It keeps to the right, so that the arrow that comes the other way passes beside it.
        let long = Float(road.count - 1) * 6
        road = road.indices.map { i in
            let d = road[min(i + 2, road.count - 1)] - road[max(i - 2, 0)], x = min(Float(i) * 6 / min(140, long * 0.6 + 1), 1)
            return simd_length(d) > 1e-3 ? road[i] + simd_normalize(SIMD2(-d.y, d.x)) * (s.wide * 1.2 + 4) * x * x * (3 - 2 * x) : road[i]
        }
        for _ in 0..<12 { Atlas.relax(&road, 40); road = Atlas.even(road, max(Int(Atlas.long(road) / 6), 8)) }
        return Atlas.even(road, joints)
    }
}
