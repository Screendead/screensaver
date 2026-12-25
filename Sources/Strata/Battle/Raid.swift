import Foundation
import Metal
import simd
import StrataCore

extension Mission: PutAway {}

/// A fight between a few and a few more, in a place of rooms and corners: a team that has come for somebody or something, and the garrison that holds it. All of
/// it is on the CPU (Sources/StrataCore/Raid), thirty ticks to a second and shown at that; side 0 is the team.
final class Raid: Fight {
    let lab: Lab, engagement: Engagement, site: Site, inks: [SIMD4<Float>], names: [String], sun: Float
    private(set) var mission: Mission, gunner: Gunner, heats: [Gunner.Heat] = []
    var telling: Telling? { mission.telling }
    var tally: Tally { mission.tally(site) }
    /// The place as the shaders read it: what each cell is made of, whose room it is, what stands in it; and the light of its lamps, four samples to the metre.
    let cells: MTLTexture, glow: MTLTexture, shore: MTLTexture
    /// Each plan's ways, as the leader would draw them: every element's from where it comes to the room it is after.
    let routes: [[[SIMD2<Float>]]], labels: [Label]

    var n: Int { mission.n }
    var pace: Float { 30 }
    var victor: Int? { mission.victor }
    private(set) var won: Int?
    var leader: Int { mission.secured != nil ? 0 : 1 }
    var longest: Int { 12_600 }

    init?(_ lab: Lab, _ e: Engagement, _ houses: [House], from put: (n: Int, parts: [Data])? = nil) {
        (self.lab, engagement, inks, names) = (lab, e, houses.map(\.ink), houses.map(\.name))
        let place = lab.number("place", -1)
        let site: Site
        var dice = StrataCore.Dice(lab.seed, 77)
        // Most raids go in at dead of night, some in the grey before dawn.
        sun = dice.uniform() < 0.3 ? 0.07 : -0.3
        if let put {
            guard let data = put.parts.first, var m = Mission(data) else { return nil }
            site = Site.make(seed: lab.seed, grid: lab.grid, e, place: place >= 0 ? Int(place) : nil, attempt: m.attempt)
            guard m.doors.count == site.doors.count else { return nil }
            m.wake(site)
            mission = m
        } else {
            (site, mission) = Mission.begin(seed: lab.seed, grid: lab.grid, e, place: place >= 0 ? Int(place) : nil, plays: Int(lab.number("plays", 8)))
        }
        self.site = site
        gunner = put.flatMap { $0.parts.count > 1 ? try? PropertyListDecoder().decode(Gunner.self, from: $0.parts[1]) : nil } ?? Gunner(over: site.size, across: 0.42)
        let device = lab.gpu.device, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: site.w, height: site.h, mipmapped: false)
        cells = device.makeTexture(descriptor: d)!
        let bytes = (0..<site.w * site.h).flatMap { [site.ground[$0].rawValue, UInt8(truncatingIfNeeded: Int(site.room[$0]) + 1), site.block[$0], site.room[$0] >= 0 ? site.rooms[Int(site.room[$0])].use.rawValue : 255] }
        cells.replace(region: MTLRegionMake2D(0, 0, site.w, site.h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: site.w * 4)
        // Where there is water, to be read between the cells, so that a shore does not run in steps.
        shore = device.makeTexture(descriptor: MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: site.w, height: site.h, mipmapped: false))!
        shore.replace(region: MTLRegionMake2D(0, 0, site.w, site.h), mipmapLevel: 0, withBytes: site.ground.map { $0 == .water ? UInt8(255) : 0 }, bytesPerRow: site.w)
        let per = 4, g = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: site.w * per, height: site.h * per, mipmapped: false)
        glow = device.makeTexture(descriptor: g)!
        glow.replace(region: MTLRegionMake2D(0, 0, site.w * per, site.h * per), mipmapLevel: 0, withBytes: site.glow(per: per).map { Float16($0) }, bytesPerRow: site.w * per * 2)
        let m = mission
        labels = m.labels(site)
        routes = m.schemes.map { s in s.entries.map { entry in
            var way = [site.ways[entry.from]] + site.way(from: site.ways[entry.from], to: entry.stack, site.north, site.west, dear: m.dear, door: 9, over: 8)
            if entry.room >= 0, site.goal >= 0, entry.job == .strike {
                let rooms = site.route(from: entry.room, to: site.goal)
                way.append(site.rooms[entry.room].box.mid)
                for (a, b) in zip(rooms, rooms.dropFirst()) { if let d = site.door(between: a, and: b) { way.append(site.doors[d].at) } }
                way.append(site.rooms[site.goal].box.mid)
            } else if entry.room < 0, entry.job == .strike { way.append(site.prize) }
            return way
        } }
    }

    /// The leader's second thoughts, which are thought on another thread but heard at a set moment, three seconds after he began on them.
    private var thought: DispatchGroup?, settled = 0
    private func hear() {
        guard mission.wonders != nil, mission.answer == nil else { return }
        if let thought { thought.wait(); mission.answer = settled } else { mission.answer = mission.pondered(site) }
        thought = nil
    }
    func tick(_ cb: MTLCommandBuffer) {
        if let w = mission.wonders, mission.n >= w + 89 { hear() }
        mission.tick(site)
        if won == nil, victor != nil { won = n }
        let seconds = Float(n) / pace, asks = gunner.asks(at: seconds)
        if asks { heats = mission.heats(site) }
        gunner.tick(asks ? heats : nil, at: seconds, dt: 1 / pace)
        guard mission.wonders == mission.n else { return }
        let (m, site, group) = (mission, site, DispatchGroup())
        thought = group
        DispatchQueue.global(qos: .userInitiated).async(group: group) { self.settled = m.pondered(site) }
    }
    /// The theatre's verdict, when time has run out on it.
    func award(to side: Int) { mission.timeout(to: side) }
    var din: Din {
        var d = mission.din
        for s in mission.says where s.sent == mission.n { d.add(.radio, at: s.from / site.size, power: 0.35) }
        if mission.phase < .assault, !mission.alarmed { d.add(.crickets, at: SIMD2(0.5, 0.5), power: 0.4) }
        if mission.alarmed, mission.phase < .over { d.add(.siren, at: site.radio / site.size, power: 0.5) }
        return d
    }
    func easel() -> any Easel { RaidEasel(self) }
    var kept: [Data]? { hear(); return mission.data.flatMap { m in (try? PropertyListEncoder().encode(gunner)).map { [m, $0] } } }
    var likeness: UInt64 { mission.likeness }

    var story: String {
        let m = mission, team = m.people.filter { $0.side == 0 }, guards = m.people.filter { $0.side == 1 }
        let what = "\(names[0])'s \(team.count) at \(names.count > 1 ? names[1] : "the garrison")'s \(site.theme) of \(guards.count), for \(site.aim == .hostages ? "\(site.held) hostages" : site.aim == .capture ? "a man" : site.aim == .papers ? "papers" : "what can be blown up")"
        let how: String
        switch m.phase {
        case .survey: how = "the place is surveyed"
        case .council: how = "the leader weighs " + m.schemes.map { String(format: "%@ (%.0f in 10)", $0.name.lowercased(), $0.odds * 10) }.joined(separator: ", ")
        case .approach: how = "by \(m.schemes.isEmpty ? "the only way" : m.schemes[m.chosen].name.lowercased()): " + m.elements.map { "\($0.name.lowercased()) \($0.task)" }.joined(separator: ", ")
        case .assault, .out: how = m.elements.map { "\($0.name.lowercased()) \($0.task)" }.joined(separator: ", ") + "; \(team.filter { $0.mode == .down }.count) of the team down, \(guards.filter { $0.mode == .down }.count) guards down, \(guards.filter { $0.mode == .yields }.count) taken" + (m.alarmed ? ", the alarm is up" : "")
        case .over: how = m.ended
        }
        return what + ": " + how
    }
    var account: [String: Any] {
        ["place": "\(site.theme)", "aim": "\(site.aim)", "phase": "\(mission.phase)", "plan": mission.schemes.isEmpty ? "" : mission.schemes[mission.chosen].name, "alarm": mission.alarmed, "ended": mission.ended]
    }
}
