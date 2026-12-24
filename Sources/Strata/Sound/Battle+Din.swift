import Metal
import simd
import StrataCore

// What a battle in the field says: its men count their own noises (Shaders/Battle/Din.metal), and this makes of the counts what the age's arms sound like.
extension Battle {
    /// The parts of the field the noises are counted in, and how many numbers each has.
    static let heardAcross = 12, heardDown = 8, heardCounts = 40, heardWords = heardAcross * heardDown * heardCounts
    /// Where in a part's numbers each kind begins: who fired, who moves and how fast, by arm; then the men in hand, running, fallen and at grips; then the bursts,
    /// their sizes, their kinds, and the shells on their way down.
    static let heardFired = 8, heardMoving = 16, heardSpeed = 24, heardHand = 32, heardBursts = 36
    private static let houses = ["Rosalind", "Vesper", "Indigo", "Cobalt", "Cyane", "Viridian", "Citrine", "Ember"]

    /// What a shot from an arm is, in an age counted from the bronze one: by what its drill says of it, so that it holds for arms yet to come. Whatever bursts is
    /// an engine's stone, then a cannon, then a gun; whatever is loaded in under two thirds of a second is a machine gun.
    private static func report(_ drill: Drill, arm: Int, age: Int) -> (Din.Sound, Float) {
        if drill.burst > 0 { return age < 3 ? (.catapult, 0.7) : age == 3 ? (.cannon, 1) : (.gun, 0.6) }
        if age < 3 { return arm == Int(Arm.rangers.rawValue) && age < 2 ? (.stone, 1) : (.arrows, 1) }
        return age == 3 ? (.musket, 1) : drill.load < 20 ? (.automatic, 0.5) : (.rifle, 1)
    }

    /// Makes what the fight says of one tick's counts, and of what command did meanwhile.
    func listen(to counts: MTLBuffer) {
        var d = Din()
        let w = counts.contents().bindMemory(to: UInt32.self, capacity: Battle.heardWords), age = Era.allCases.firstIndex(of: engagement.era)!, size = SIMD2<Float>(command.field.size)
        for cell in 0..<(Battle.heardAcross * Battle.heardDown) {
            let c = w + cell * Battle.heardCounts
            let at = SIMD2((Float(cell % Battle.heardAcross) + 0.5) / Float(Battle.heardAcross), (Float(cell / Battle.heardAcross) + 0.5) / Float(Battle.heardDown))
            let h = Battle.heardHand, b = Battle.heardBursts, hand = Float(c[h]), broken = Float(c[h + 1]), fell = Float(c[h + 2]), grips = Float(c[h + 3])
            var blows: Float = 0, charging: Float = 0
            for arm in 0..<min(Drill.of.count, 8) {
                let drill = Drill.of[arm], fired = Float(c[Battle.heardFired + arm]), moving = Float(c[Battle.heardMoving + arm]), speed = moving > 0 ? Float(c[Battle.heardSpeed + arm]) / moving : 0
                blows += Float(c[arm])
                if fired > 0 { let (sound, power) = Battle.report(drill, arm: arm, age: age); d.add(sound, at: at, power: power, many: fired) }
                guard moving > 0 else { continue }
                let haste = simd_clamp((speed - drill.pace) / max(drill.rush - drill.pace, 1), 0, 1)
                if arm == Int(Arm.horse.rawValue) {
                    // What rides in the ages of the horse drives in those of the engine.
                    if age <= 4 { d.add(.hooves, at: at, power: simd_clamp(speed / drill.rush, 0.25, 1), many: moving) } else {
                        d.add(.engine, at: at, power: simd_clamp(speed / drill.rush, 0.2, 1), many: moving)
                        d.add(.tracks, at: at, power: simd_clamp(speed / drill.rush, 0.2, 1), many: moving)
                    }
                } else if drill.burst > 0 {
                    d.add(age <= 4 ? .wheels : .engine, at: at, power: 0.5, many: moving)
                } else {
                    // Men at grips shuffle; men who march keep step until they run.
                    if grips < 0.3 * hand { d.add(.march, at: at, power: 1 - haste, many: moving) }
                    charging += moving * haste
                }
            }
            if blows > 0 { d.add(.clash, at: at, many: blows) }
            // Those who fight roar, those who run at the enemy more than any; those who only stand are a murmur.
            let hot = min(grips + charging, hand)
            if hot > 0 { d.add(.crowd, at: at, power: min(0.6 + 0.4 * simd_clamp(grips / max(hand, 1) * 3, 0, 1) + 0.3 * charging / hot, 1), many: hot) }
            if hand - hot > 40 { d.add(.crowd, at: at, power: 0.12, many: hand - hot) }
            if broken > 0 { d.add(.rout, at: at, many: broken) }
            // Not every man who falls cries out.
            if fell > 0 { d.add(.scream, at: at, many: fell * 0.15) }
            let bursts = Float(c[b]), kinds = c[b + 2], mines = Float(kinds & 255), magazines = Float(kinds >> 8 & 255), rockets = Float(kinds >> 16 & 255), shells = bursts - mines - magazines - rockets
            if shells > 0 { d.add(age < 3 ? .crash : .blast, at: at, power: simd_clamp(Float(c[b + 1]) / bursts / 10, 0.3, 1), many: shells) }
            if mines > 0 { d.add(.bomb, at: at, many: mines) }
            if magazines > 0 { d.add(.magazine, at: at, many: magazines) }
            if rockets > 0 { d.add(.blast, at: at, power: 0.8, many: rockets) }
            // Round shot gives no warning worth the name; a howitzer's shell does.
            if c[b + 3] > 0, age > 3 { d.add(.incoming, at: at, many: Float(c[b + 3])) }
        }

        // Word given: each house in its own call, by what its age gave word with.
        var called: UInt32 = 0
        for s in command.signals where s.rank <= 1 && called & 1 << UInt32(s.side * 2 + s.rank) == 0 {
            called |= 1 << UInt32(s.side * 2 + s.rank)
            let whose = Battle.houses.firstIndex(of: command.houses[s.side].name) ?? s.side, from = s.from / size, to = s.to / size, general = s.rank == 0
            switch age {
            case 0: d.add(.horn, at: from, whose: whose)
            case 1: d.add(.trumpet, at: from, whose: whose)
            case 2: d.add(general ? .horn : .trumpet, at: from, whose: whose)
            case 3: d.add(general ? .trumpet : .drum, at: from, whose: whose)
            case 4: d.add(general ? .telephone : .whistle, at: general ? to : from, whose: whose)
            default: d.add(.radio, at: to, whose: whose)
            }
        }
        // Riders with messages are heard as far as they go, rockets as they leave, and the victors when the field is theirs.
        let now = command.ticks
        for m in command.dispatches where m.manner == .rider && now >= m.sent && now < m.comes {
            d.add(.hooves, at: simd_mix(m.from, m.to, SIMD2(repeating: Float(now - m.sent) / Float(max(m.comes - m.sent, 1)))) / size, many: 1)
        }
        for s in command.strikes where s.kind == .rocket { d.add(.launch, at: s.from / size, many: 1) }
        if let victor = command.victor {
            for u in command.units where u.side == victor && !u.phantom && u.report.men > 0 { d.add(.cheer, at: u.report.at / size, many: u.report.men) }
        }
        din = d
    }
}

extension Venue {
    /// Where a fight in the theatre is heard.
    init(_ fight: any Fight) {
        let e = fight.engagement, battle = fight as? Battle
        // What a battle's men count is told three ticks late, as command hears it.
        self.init(era: e.era, action: e.action, pace: fight.pace, sun: fight.sun, span: battle.map { SIMD2<Float>($0.command.field.size) * 0.4 }, late: battle == nil ? 0 : Float(Battle.late) / fight.pace)
        guard let battle, ground == .open else { return }
        switch battle.command.field.landform {
        case .ranges, .mesas, .volcano, .fjords, .basalt: ground = .rolling
        case .city, .fortress: ground = .walled
        case .islands, .lakes: ground = .water
        default: break
        }
    }
}
