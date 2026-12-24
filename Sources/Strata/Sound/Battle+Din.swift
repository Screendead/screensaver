import Metal
import simd
import StrataCore

// What a battle in the field says: its men count their own noises (Shaders/Battle/Din.metal), and this makes of the counts what the age's arms sound like.
extension Battle {
    /// The parts of the field the noises are counted in, and how many numbers each has.
    static let heardAcross = 12, heardDown = 8, heardCounts = 72, heardWords = heardAcross * heardDown * heardCounts
    /// Where in a part's numbers each kind begins: who fired, who moves and how fast, by sort of troops; then the men in hand, running, fallen and at grips; then the bursts,
    /// their sizes, their kinds, and the shells on their way down.
    static let heardFired = 16, heardMoving = 32, heardSpeed = 48, heardHand = 64, heardBursts = 68
    private static let houses = ["Rosalind", "Vesper", "Indigo", "Cobalt", "Cyane", "Viridian", "Citrine", "Ember"]

    /// What a shot of a sort of troops is, how loud, and whether it is one shot of many that make one noise.
    private static func report(_ drill: Drill) -> (Din.Sound, Float) {
        switch Missile(rawValue: drill.missile) ?? .ball {
        case .ball: return drill.burst > 0 ? (.cannon, 1) : (.musket, 1)
        case .arrow: return (.arrows, 1)
        case .stone: return (.stone, 1)
        case .bolt: return (.catapult, 0.35)
        case .boulder: return (.catapult, drill.burst > 6 ? 1 : 0.7)
        case .bullet: return drill.rounds > 4 || drill.load < 20 ? (.automatic, 0.5) : (.rifle, 1)
        case .gun: return drill.rounds > 1 ? (.automatic, 0.9) : (.gun, 0.7)
        // A bombard is a cannon that throws high.
        case .shell: return drill.craft == Craft.bombard.rawValue ? (.cannon, 1) : drill.flight < 700 ? (.mortar, 0.8) : (.gun, 0.6)
        case .rocket, .steered: return (.launch, 0.8)
        case .copter: return (.drone, 0.5)
        }
    }

    /// Makes what the fight says of one tick's counts, and of what command did meanwhile.
    func listen(to counts: MTLBuffer) {
        var d = Din()
        let w = counts.contents().bindMemory(to: UInt32.self, capacity: Battle.heardWords), age = engagement.era.number, drills = engagement.era.troops.map(\.drill), size = SIMD2<Float>(command.field.size)
        // While a night goes by in a minute, what moves is seen to hurry and is hardly heard to: a camp is quiet, and nobody charges in the dark.
        let hurried = min(8 / pace, 1) * min(8 / pace, 1), dark = command.time < 0
        for cell in 0..<(Battle.heardAcross * Battle.heardDown) {
            let c = w + cell * Battle.heardCounts
            let at = SIMD2((Float(cell % Battle.heardAcross) + 0.5) / Float(Battle.heardAcross), (Float(cell / Battle.heardAcross) + 0.5) / Float(Battle.heardDown))
            let h = Battle.heardHand, b = Battle.heardBursts, hand = Float(c[h]), broken = Float(c[h + 1]), fell = Float(c[h + 2]), grips = Float(c[h + 3])
            var blows: Float = 0, charging: Float = 0
            for (k, drill) in drills.enumerated() {
                let fired = Float(c[Battle.heardFired + k]), moving = Float(c[Battle.heardMoving + k]), speed = moving > 0 ? Float(c[Battle.heardSpeed + k]) / moving : 0
                blows += Float(c[k])
                if fired > 0 { let (sound, power) = Battle.report(drill); d.add(sound, at: at, power: power, many: fired) }
                guard moving * hurried > 0.5 else { continue }
                let haste = simd_clamp((speed - drill.pace) / max(drill.rush - drill.pace, 1), 0, 1)
                let works = simd_clamp(speed / drill.rush, 0.2, 1)
                if drill.long > 0, drill.armour >= 1.5 || age > Era.worldWar.number && drill.pace > 30 {
                    d.add(.engine, at: at, power: works, many: moving * hurried)
                    if drill.turn >= 1.2 { d.add(.tracks, at: at, power: works, many: moving * hurried) }
                } else if drill.long > 0 || drill.arm == .guns && drill.dress == 0 {
                    // Drawn by beasts, or by the men who serve it.
                    if drill.arm == .horse { d.add(.hooves, at: at, power: works, many: 2 * moving * hurried) }
                    if drill.craft != Craft.elephant.rawValue { d.add(.wheels, at: at, power: 0.5, many: moving * hurried) }
                } else if drill.arm == .horse || drill.dress == Dress.rider.rawValue {
                    d.add(.hooves, at: at, power: max(works, 0.25), many: moving * hurried)
                } else {
                    // Men at grips shuffle; men who march keep step until they run.
                    if grips < 0.3 * hand { d.add(.march, at: at, power: 1 - haste, many: moving * hurried) }
                    if !dark { charging += moving * haste }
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

        // Word given, as it sets out: what is sounded is each house's own call, on what its age sounded it with; a wire rings where it is answered; a wireless
        // is heard where it speaks, once a side however many it speaks to; and a rider is heard as far as he rides.
        let now = command.ticks
        var spoken: UInt32 = 0
        for m in command.dispatches where m.lost == nil {
            let whose = Battle.houses.firstIndex(of: command.houses[m.side].name) ?? m.side
            if m.manner == .rider, m.rank == 0 || m.up, now >= m.sent, now < m.comes { d.add(.hooves, at: m.place(m.gone(Float(now))) / size, many: 1) }
            guard m.sent == now else { continue }
            switch m.manner {
            case .signal: d.add(age == 0 || age == 2 ? .horn : age == 1 ? .trumpet : age == 3 ? (m.side % 2 == 0 ? .drum : .trumpet) : .whistle, at: m.from / size, whose: whose)
            case .wire: d.add(.telephone, at: m.to / size, whose: whose)
            case .radio where spoken & 1 << UInt32(m.side) == 0:
                spoken |= 1 << UInt32(m.side)
                d.add(.radio, at: m.from / size, power: 0.6, whose: whose)
            default: break
            }
        }
        // The night before: fires where the units lie, a spade wherever a work is going up, scouts riding out; and now and then, about once in six seconds of
        // whoever listens, a horse, a cough, a dog a long way off, wherever the tick's own dice put them.
        if let eve = command.eve, command.time < 0 {
            let t = command.time
            for (i, b) in eve.bivouacs.enumerated() where i < eve.left.count && t < eve.left[i] && b.fires > 0 { d.add(.fire, at: b.at / size, power: 0.6, many: Float(b.fires) * 0.03) }
            for w in command.works where w.stands > 0.02 && w.stands < 0.98 { d.add(.digging, at: (w.a + w.b) / 2 / size, power: 0.6, many: 4) }
            for s in eve.scouts where t >= s.sets && t < s.there && s.way.count > 1 { d.add(.hooves, at: s.way[min(Int((t - s.sets) * Eve.gallop / Eve.joint), s.way.count - 1)] / size, power: 0.9, many: 3) }
            var dice = StrataCore.Dice(lab.seed, UInt32(truncatingIfNeeded: n))
            let often = 1 / (6 * pace)
            if !eve.bivouacs.isEmpty {
                if dice.uniform() < often * 0.6 { d.add(.neigh, at: eve.bivouacs[dice.below(eve.bivouacs.count)].at / size, power: 0.35) }
                if dice.uniform() < often { d.add(.cough, at: eve.bivouacs[dice.below(eve.bivouacs.count)].at / size) }
            }
            if dice.uniform() < often * 0.7 { d.add(.dog, at: [dice.uniform(), dice.uniform() < 0.5 ? 0.03 : 0.97], power: 0.6) }
        }
        for s in command.strikes where s.kind == .rocket && s.from != s.to { d.add(.launch, at: s.from / size, many: 1) }
        if let victor = command.victor {
            for u in command.units where u.side == victor && !u.phantom && u.report.men > 0 { d.add(.cheer, at: u.report.at / size, many: u.report.men) }
        }
        command.skies?.sound(&d, command)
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
