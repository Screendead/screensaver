import Metal
@testable import Strata
@testable import StrataCore
import XCTest

final class BattleTests: XCTestCase {
    // Each size or field offset (in probeLayouts' order) beside the CPU's.
    private var layouts: [(String, Int)] {
        let p = MemoryLayout<Post>.self, d = MemoryLayout<Drill>.self, r = MemoryLayout<Battle.Rules>.self, l = MemoryLayout<Look>.self, s = MemoryLayout<Battle.Shot>.self
        let t = MemoryLayout<Field.Tree>.self, c = MemoryLayout<Piece>.self, q = MemoryLayout<CraftPart>.self, j = MemoryLayout<Joint>.self
        let w = MemoryLayout<FleetChart.Water>.self, n = MemoryLayout<FleetChart.Stern>.self
        let k = MemoryLayout<Ground.Country>.self, h = MemoryLayout<Ground.Roof>.self, m = MemoryLayout<Ground.Mark>.self
        let fs = MemoryLayout<Fronts.Span>.self, fh = MemoryLayout<Fronts.House>.self, fp = MemoryLayout<Fronts.Spot>.self, fc = MemoryLayout<Fronts.Coat>.self, ff = MemoryLayout<Flares.Flare>.self, fw = MemoryLayout<Flares.Gas>.self
        let rv = MemoryLayout<RaidEasel.View>.self, rl = MemoryLayout<RaidEasel.Line>.self, rm = MemoryLayout<RaidEasel.Man>.self, rp = MemoryLayout<RaidEasel.Point>.self, rt = MemoryLayout<RaidEasel.Trace>.self, rb = MemoryLayout<RaidEasel.Burst>.self
        let sw = MemoryLayout<SkiesLayer.Wisp>.self, st = MemoryLayout<SkiesLayer.Tuft>.self, sf = MemoryLayout<SkiesLayer.Fall>.self
        return [
            ("Post", p.stride), ("Post.face", p.offset(of: \.face)!), ("Post.aim", p.offset(of: \.aim)!), ("Post.around", p.offset(of: \.around)!), ("Post.files", p.offset(of: \.files)!),
            ("Post.gap", p.offset(of: \.gap)!), ("Post.pace", p.offset(of: \.pace)!), ("Post.side", p.offset(of: \.side)!), ("Post.kind", p.offset(of: \.kind)!),
            ("Post.shape", p.offset(of: \.shape)!), ("Post.flags", p.offset(of: \.flags)!), ("Post.men", p.offset(of: \.men)!), ("Post.first", p.offset(of: \.first)!),
            ("Post.colours", p.offset(of: \.colours)!), ("Post.orders", p.offset(of: \.orders)!),
            ("Drill", d.stride), ("Drill.reach", d.offset(of: \.reach)!), ("Drill.range", d.offset(of: \.range)!), ("Drill.flight", d.offset(of: \.flight)!),
            ("Drill.burst", d.offset(of: \.burst)!), ("Drill.weight", d.offset(of: \.weight)!), ("Drill.gap", d.offset(of: \.gap)!), ("Drill.hides", d.offset(of: \.hides)!),
            ("Drill.wide", d.offset(of: \.wide)!), ("Drill.bars", d.offset(of: \.bars)!), ("Drill.round", d.offset(of: \.round)!), ("Drill.long", d.offset(of: \.long)!), ("Drill.pole", d.offset(of: \.pole)!), ("Drill.arm", d.offset(of: \.arm)!), ("Drill.missile", d.offset(of: \.missile)!),
            ("Rules", r.stride), ("Rules.cells", r.offset(of: \.cells)!), ("Rules.n", r.offset(of: \.n)!), ("Rules.seed", r.offset(of: \.seed)!), ("Rules.shots", r.offset(of: \.shots)!),
            ("Rules.bursts", r.offset(of: \.bursts)!), ("Rules.units", r.offset(of: \.units)!), ("Rules.fear", r.offset(of: \.fear)!), ("Rules.shove", r.offset(of: \.shove)!),
            ("Rules.wrath", r.offset(of: \.wrath)!), ("Rules.shock", r.offset(of: \.shock)!), ("Rules.squares", r.offset(of: \.squares)!), ("Rules.goals", r.offset(of: \.goals)!),
            ("Rules.open", r.offset(of: \.open)!), ("Rules.kinds", r.offset(of: \.kinds)!), ("Rules.rigs", r.offset(of: \.rigs)!), ("Rules.works", r.offset(of: \.works)!), ("Rules.tinder", r.offset(of: \.tinder)!),
            ("Look", l.stride), ("Look.span", l.offset(of: \.span)!), ("Look.out", l.offset(of: \.out)!), ("Look.line", l.offset(of: \.line)!), ("Look.part", l.offset(of: \.part)!),
            ("Look.time", l.offset(of: \.time)!), ("Look.dawn", l.offset(of: \.dawn)!), ("Look.dusk", l.offset(of: \.dusk)!), ("Look.headroom", l.offset(of: \.headroom)!), ("Look.encoded", l.offset(of: \.encoded)!), ("Look.n", l.offset(of: \.n)!),
            ("Look.optic", l.offset(of: \.optic)!), ("Look.sun", l.offset(of: \.sun)!), ("Look.metre", l.offset(of: \.metre)!), ("Look.sunward", l.offset(of: \.sunward)!), ("Look.warm", l.offset(of: \.warm)!), ("Look.dark", l.offset(of: \.dark)!),
            ("Shot", s.stride), ("Shot.to", s.offset(of: \.to)!), ("Shot.born", s.offset(of: \.born)!), ("Shot.lands", s.offset(of: \.lands)!), ("Shot.side", s.offset(of: \.side)!),
            ("Shot.burst", s.offset(of: \.burst)!),
            ("Tree", t.stride), ("Tree.size", t.offset(of: \.size)!), ("Tree.shade", t.offset(of: \.shade)!),
            ("Letter", MemoryLayout<Lettering.Letter>.stride), ("Letter.from", MemoryLayout<Lettering.Letter>.offset(of: \.from)!), ("Letter.ink", MemoryLayout<Lettering.Letter>.offset(of: \.ink)!),
            ("Piece", c.stride), ("Piece.head", c.offset(of: \.head)!), ("Piece.aim", c.offset(of: \.aim)!), ("Piece.lift", c.offset(of: \.lift)!), ("Piece.harm", c.offset(of: \.harm)!), ("Piece.craft", c.offset(of: \.craft)!), ("Piece.flags", c.offset(of: \.flags)!),
            ("Wisp", sw.stride), ("Wisp.lift", sw.offset(of: \.lift)!), ("Wisp.born", sw.offset(of: \.born)!), ("Wisp.kind", sw.offset(of: \.kind)!), ("Wisp.seed", sw.offset(of: \.seed)!),
            ("Tuft", st.stride), ("Tuft.lift", st.offset(of: \.lift)!), ("Tuft.size", st.offset(of: \.size)!), ("Tuft.side", st.offset(of: \.side)!),
            ("Fall", sf.stride), ("Fall.head", sf.offset(of: \.head)!), ("Fall.lift", sf.offset(of: \.lift)!), ("Fall.size", sf.offset(of: \.size)!), ("Fall.kind", sf.offset(of: \.kind)!),
            ("Water", w.stride), ("Water.clock", w.offset(of: \.clock)!), ("Water.cells", w.offset(of: \.cells)!), ("Water.metre", w.offset(of: \.metre)!), ("Stern", n.stride), ("Stern.born", n.offset(of: \.born)!),
            ("Stern.mark", n.offset(of: \.mark)!), ("Stern.seen", n.offset(of: \.seen)!), ("Wash", MemoryLayout<Armada.Wash>.stride), ("Wash.force", MemoryLayout<Armada.Wash>.offset(of: \.force)!),
            ("Dart", MemoryLayout<FleetChart.Dart>.stride), ("Dart.born", MemoryLayout<FleetChart.Dart>.offset(of: \.born)!), ("Dart.kind", MemoryLayout<FleetChart.Dart>.offset(of: \.kind)!),
           
            ("Puff", MemoryLayout<Armada.Puff>.stride), ("Puff.born", MemoryLayout<Armada.Puff>.offset(of: \.born)!), ("Puff.kind", MemoryLayout<Armada.Puff>.offset(of: \.kind)!),
            ("Bang", MemoryLayout<Armada.Bang>.stride), ("Bang.born", MemoryLayout<Armada.Bang>.offset(of: \.born)!), ("Bang.kind", MemoryLayout<Armada.Bang>.offset(of: \.kind)!),
            ("Wreck", MemoryLayout<Armada.Wreck>.stride), ("Wreck.born", MemoryLayout<Armada.Wreck>.offset(of: \.born)!), ("Wreck.long", MemoryLayout<Armada.Wreck>.offset(of: \.long)!), ("marks", Armada.marks),
            ("CraftPoint", MemoryLayout<CraftPoint>.stride), ("CraftPoint.across", MemoryLayout<CraftPoint>.offset(of: \.across)!), ("CraftPart", q.stride), ("CraftPart.ink", q.offset(of: \.ink)!), ("CraftPart.low", q.offset(of: \.low)!),
            ("CraftPart.anchor", q.offset(of: \.anchor)!), ("CraftPart.seed", q.offset(of: \.seed)!), ("CraftNode", j.stride), ("CraftNode.pivot", j.offset(of: \.pivot)!), ("CraftNode.shift", j.offset(of: \.shift)!), ("CraftNode.hangs", j.offset(of: \.hangs)!), ("CraftStuff", 32),
            ("Country", k.stride), ("Country.roof", k.offset(of: \.roof)!), ("Country.farms", k.offset(of: \.farms)!), ("Country.fir", k.offset(of: \.fir)!), ("Country.scrub", k.offset(of: \.scrub)!), ("Country.bottom", k.offset(of: \.bottom)!),
            ("Country.paved", k.offset(of: \.paved)!), ("Country.under", k.offset(of: \.under)!), ("Country.aloft", k.offset(of: \.aloft)!), ("Roof", h.stride), ("Roof.half", h.offset(of: \.half)!), ("Roof.high", h.offset(of: \.high)!), ("Mark", m.stride), ("Mark.width", m.offset(of: \.width)!), ("Mark.kind", m.offset(of: \.kind)!),
            ("FrontSpan", fs.stride), ("FrontSpan.width", fs.offset(of: \.width)!), ("FrontSpan.stands", fs.offset(of: \.stands)!), ("FrontSpan.since", fs.offset(of: \.since)!), ("FrontSpan.kind", fs.offset(of: \.kind)!), ("FrontSpan.side", fs.offset(of: \.side)!),
            ("FrontHouse", fh.stride), ("FrontHouse.half", fh.offset(of: \.half)!), ("FrontHouse.height", fh.offset(of: \.height)!), ("FrontHouse.since", fh.offset(of: \.since)!), ("FrontHouse.roof", fh.offset(of: \.roof)!), ("FrontHouse.side", fh.offset(of: \.side)!), ("FrontHouse.light", fh.offset(of: \.light)!),
            ("FrontPlot", fp.stride), ("FrontPlot.kind", fp.offset(of: \.kind)!), ("FrontPlot.tone", fp.offset(of: \.tone)!), ("FrontCoat", fc.stride), ("FrontCoat.layer", fc.offset(of: \.layer)!), ("FrontFlare", ff.stride), ("FrontFlare.lit", ff.offset(of: \.lit)!), ("FrontFlare.side", ff.offset(of: \.side)!),
            ("FrontCloud", fw.stride), ("FrontCloud.wide", fw.offset(of: \.wide)!), ("FrontCloud.thick", fw.offset(of: \.thick)!),
            ("EveHour", MemoryLayout<Night.Hour>.stride), ("EveHour.now", MemoryLayout<Night.Hour>.offset(of: \.now)!), ("EveFate", MemoryLayout<Night.Fate>.stride), ("EveFate.torch", MemoryLayout<Night.Fate>.offset(of: \.torch)!),
            ("EveStroke", MemoryLayout<Teller.Stroke>.stride), ("EveStroke.ink", MemoryLayout<Teller.Stroke>.offset(of: \.ink)!), ("CAMPFIRE", Eve.hearth), ("CAMPED", Int(Post.camped)),
            ("RaidView", rv.stride), ("RaidView.survey", rv.offset(of: \.survey)!), ("RaidView.goal", rv.offset(of: \.goal)!), ("RaidView.prize", rv.offset(of: \.prize)!),
            ("RaidLine", rl.stride), ("RaidLine.found", rl.offset(of: \.found)!), ("RaidLine.kind", rl.offset(of: \.kind)!), ("RaidLine.ink", rl.offset(of: \.ink)!),
            ("RaidMan", rm.stride), ("RaidMan.stride", rm.offset(of: \.stride)!), ("RaidMan.notice", rm.offset(of: \.notice)!), ("RaidMan.side", rm.offset(of: \.side)!), ("RaidMan.flags", rm.offset(of: \.flags)!),
            ("RaidPoint", rp.stride), ("RaidPoint.ink", rp.offset(of: \.ink)!), ("RaidTrace", rt.stride), ("RaidTrace.kind", rt.offset(of: \.kind)!), ("RaidTrace.spare", rt.offset(of: \.spare)!),
            ("Burst", rb.stride), ("Burst.size", rb.offset(of: \.size)!), ("Burst.born", rb.offset(of: \.born)!), ("Burst.kind", rb.offset(of: \.kind)!),
            // Buffers only the shader writes, and what both sides count by.
            ("Rig", c.stride), ("Crew", Rigs.crew), ("Soldier", Battle.soldier), ("Figure", Battle.figure), ("Sense", Battle.sense), ("Burst", Battle.burst), ("Grave", Battle.grave), ("Guise", Guises.guise), ("Colours", Guises.colours), ("Bearer", Guises.colours), ("TRAIL", Command.trail), ("BURST_TICKS", Battle.burstTicks),
            ("DIN_ACROSS", Battle.heardAcross), ("DIN_DOWN", Battle.heardDown), ("DIN_COUNTS", Battle.heardCounts), ("DIN_FIRED", Battle.heardFired), ("DIN_MOVING", Battle.heardMoving),
            ("DIN_SPEED", Battle.heardSpeed), ("DIN_HAND", Battle.heardHand), ("DIN_BURSTS", Battle.heardBursts), ("DIN_FLIGHT", Battle.heardFlight), ("DIN_LANDED", Battle.heardLanded),
        ]
    }

    func testLayoutsMatchTheShader() throws {
        let cpu = layouts
        let gpu = try ShaderProbes.get("BattleProbes").run("probeLayouts", [Int32]?.none, count: cpu.count, as: Int32.self)
        for ((name, c), g) in zip(cpu, gpu) { XCTAssertEqual(c, Int(g), name) }
    }

    // Two small armies on a quarter of a field, near enough to be fighting within seconds: both go by the drill book, which no schooling changes.
    private func theatre(_ numbers: [String: Float] = [:], era: Era = .powder, truce: Truce? = nil, shaders: String = "BattleProbes") throws -> Theatre {
        let probes = try ShaderProbes.get(shaders), small: [String: Float] = ["across": 432, "men": 2400, "wit": 2, "eve": 0]
        var league = League()
        for h in league.houses.indices { league.houses[h].genome = Minds.drilled(7) }
        return try XCTUnwrap(Theatre(gpu: GPU(device: probes.device, library: probes.library), seed: 7, aspect: 1.5, wish: Wish(era: era, action: .battle, armies: 2), league: league, overrides: small.merging(numbers) { $1 }, truce: truce))
    }

    // The saver puts a battle away as it goes and takes it up as it next comes up, and a bug report names one by its seed and tick: it
    // must be the same battle to the last man, put away in the thick of it or never.
    func testABattlePutAwayGoesOnAsIfItHadStayed() throws {
        // Chariots live in buffers of their own, as tanks do, which have to go along.
        for era in [Era.powder, .bronze] {
            let stayed = try theatre(era: era)
            stayed.run(to: 8)
            let back = try theatre(era: era, truce: Truce(XCTUnwrap(stayed.keep()?.data)))
            XCTAssertEqual(back.battle.n, 240)
            XCTAssertEqual(back.battle.likeness, stayed.battle.likeness)
            for t in [stayed, back] { t.run(to: 14) }
            XCTAssertLessThan(stayed.battle.reports.reduce(0) { $0 + $1.men }, 0.98 * Float(stayed.battle.count), "nobody fought")
            XCTAssertEqual(back.battle.likeness, stayed.battle.likeness)
        }
    }

    // A battle goes a few ticks a second, and what is seen as one ends has to be what is seen as the next begins, or every man jumps: so he did (bug report of 2026-12-25), and no still shows it.
    // Every unit dresses its ranks once in 32 ticks, some in each.
    func testNobodyJumpsAsATickEnds() throws {
        for (view, shaders) in [(Optic.satellite, "BattleCameraProbes"), (.thermal, "BattleProbes")] {
            let t = try theatre(["grain": 0], shaders: shaders), d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 432, height: 288, mipmapped: false)
            (d.usage, d.storageMode) = ([.shaderRead, .shaderWrite], .shared)
            let out = try XCTUnwrap(t.queue.device.makeTexture(descriptor: d))
            t.optic = view
            func seen(at ticks: Double) -> [UInt8] {
                t.run(to: ticks / Double(Battle.rate))
                let cb = t.queue.makeCommandBuffer()!
                t.draw(cb, display: 0, into: out)
                cb.commit()
                cb.waitUntilCompleted()
                var px = [UInt8](repeating: 0, count: 432 * 288 * 4)
                out.getBytes(&px, bytesPerRow: 432 * 4, from: MTLRegionMake2D(0, 0, 432, 288), mipmapLevel: 0)
                return px
            }
            // Of the green alone, as this runs unoptimised, and not where the numbers stand, which are counted anew from tick to tick.
            func apart(_ a: [UInt8], _ b: [UInt8]) -> Int {
                a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in stride(from: 1, to: a.count, by: 4).reduce(0) { $1 / 4 % 432 < 90 && $1 / 4 / 432 > 230 ? $0 : $0 + abs(Int(a[$1]) - Int(b[$1])) } } }
            }
            t.run(to: 6)
            // Two pictures of one moment differ too: a strip of the ground is drawn anew for each.
            var still = 0, jumps = 0, goes = 0
            for n in t.battle.n..<t.battle.n + 12 {
                let ends = seen(at: Double(n)), again = seen(at: Double(n)), begins = seen(at: Double(n) + 1e-3)
                still += apart(ends, again)
                jumps += apart(again, begins)
                goes += apart(begins, seen(at: Double(n) + Double(t.battle.pace) / 60))
            }
            XCTAssertGreaterThan(goes, still)
            // Beside what a frame of sixty a second changes.
            XCTAssertLessThan(Double(jumps - still) / Double(goes - still), 0.35, "\(view.rawValue): still \(still), jumps \(jumps), goes \(goes)")
        }
    }

    // A battle that has gone on too long is given to somebody, the league takes the result, and the next has the victor in it.
    func testANewBattleFollowsAWonOne() throws {
        let t = try theatre(["longest": 1, "pace": 30])
        var told: [League] = []
        t.settled = { told.append($0) }
        t.pass(to: 17)
        XCTAssertEqual(t.seed, 7)
        t.pass(to: 18)
        XCTAssertNotEqual(t.seed, 7)
        XCTAssertEqual(t.battle.n, 30)
        XCTAssertEqual(told, [t.league])
        XCTAssertEqual(t.league.battles, 1)
        let champion = try XCTUnwrap(t.league.champion)
        XCTAssertTrue(t.battle.command.houses.contains(t.league.houses[champion]))
    }
}
