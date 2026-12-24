import Metal
import simd
import StrataCore

// What a battle in the field says: its men count their own noises (Shaders/Battle/Din.metal), and this makes of the counts what is heard of an army from
// far above it. Nobody up there hears a man: men are a mass, whose roar swells where the lines have met; small arms are a texture; and only what is big enough
// to be seen is heard by itself, a gun or a burst, at the moment it is seen.
extension Battle {
    /// The parts of the field the noises are counted in, how many numbers each has, and how many single things a tick may tell of beside them.
    static let heardAcross = 12, heardDown = 8, heardCounts = 40, heardEvents = 96, heardWords = heardAcross * heardDown * heardCounts + 1 + heardEvents * 4
    /// Where in a part's numbers each kind begins: who fired, who moves and how fast, by arm; then the men in hand, running, fallen and at grips; then the bursts,
    /// their sizes, their kinds, and the shells on their way down. And the number that says a single thing is a gun: below it, a burst.
    static let heardFired = 8, heardMoving = 16, heardSpeed = 24, heardHand = 32, heardBursts = 36, heardGun = 16

    /// What a shot from an arm is, in an age counted from the bronze one: by what its drill says of it, so that it holds for arms yet to come. Whatever bursts is
    /// an engine's stone, then a cannon, then a gun; whatever is loaded in under two thirds of a second is a machine gun.
    private static func report(_ drill: Drill, arm: Int, age: Int) -> (Din.Sound, Float) {
        if drill.burst > 0 { return age < 3 ? (.catapult, 0.7) : age == 3 ? (.cannon, 1) : (.gun, 0.6) }
        if age < 3 { return arm == Int(Arm.rangers.rawValue) && age < 2 ? (.stone, 1) : (.arrows, 1) }
        return age == 3 ? (.musket, 1) : drill.load < 20 ? (.automatic, 0.5) : (.rifle, 1)
    }

    /// Makes what the fight says of one tick's counts.
    func listen(to counts: MTLBuffer) {
        var d = Din()
        let w = counts.contents().bindMemory(to: UInt32.self, capacity: Battle.heardWords), age = Era.allCases.firstIndex(of: engagement.era)!, size = SIMD2<Float>(command.field.size)
        // While a night goes by in a minute, what moves is seen to hurry and is hardly heard to; and nobody charges in the dark.
        let hurried = min(8 / pace, 1) * min(8 / pace, 1), dark = command.time < 0
        for cell in 0..<(Battle.heardAcross * Battle.heardDown) {
            let c = w + cell * Battle.heardCounts
            let at = SIMD2((Float(cell % Battle.heardAcross) + 0.5) / Float(Battle.heardAcross), (Float(cell / Battle.heardAcross) + 0.5) / Float(Battle.heardDown))
            let h = Battle.heardHand, hand = Float(c[h]), broken = Float(c[h + 1]), grips = Float(c[h + 3])
            var blows: Float = 0, charging: Float = 0
            for arm in 0..<min(Drill.of.count, 8) {
                let drill = Drill.of[arm], fired = Float(c[Battle.heardFired + arm]), moving = Float(c[Battle.heardMoving + arm]), speed = moving > 0 ? Float(c[Battle.heardSpeed + arm]) / moving : 0
                blows += Float(c[arm])
                // Guns are told of one by one, below.
                if fired > 0, drill.burst == 0 { let (sound, power) = Battle.report(drill, arm: arm, age: age); d.add(sound, at: at, power: power, many: fired) }
                guard moving * hurried > 0.5 else { continue }
                let haste = simd_clamp((speed - drill.pace) / max(drill.rush - drill.pace, 1), 0, 1)
                if arm == Int(Arm.horse.rawValue) {
                    // What rides in the ages of the horse drives in those of the engine.
                    if age <= 4 { d.add(.hooves, at: at, power: simd_clamp(speed / drill.rush, 0.25, 1), many: moving * hurried) } else {
                        d.add(.engine, at: at, power: simd_clamp(speed / drill.rush, 0.2, 1), many: moving * hurried)
                        d.add(.tracks, at: at, power: simd_clamp(speed / drill.rush, 0.2, 1), many: moving * hurried)
                    }
                } else if drill.burst > 0 {
                    d.add(age <= 4 ? .wheels : .engine, at: at, power: 0.5, many: moving * hurried)
                } else {
                    // Men at grips shuffle; men who march are a tread.
                    if grips < 0.3 * hand { d.add(.march, at: at, power: 1 - haste, many: moving * hurried) }
                    if !dark { charging += moving * haste }
                }
            }
            if blows > 0 { d.add(.clash, at: at, many: blows) }
            // Those who fight roar, and the more of them are at grips the more; by night those who only lie in camp are a murmur.
            let hot = min(grips + charging, hand)
            if hot > 0 { d.add(.crowd, at: at, power: min(0.6 + 0.4 * simd_clamp(grips / max(hand, 1) * 3, 0, 1) + 0.3 * charging / hot, 1), many: hot) }
            if dark, hand - hot > 40 { d.add(.crowd, at: at, power: 0.12, many: hand - hot) }
            if broken > 0 { d.add(.rout, at: at, many: broken) }
            if c[Battle.heardBursts + 3] > 0, age > 3 { d.add(.incoming, at: at, many: Float(c[Battle.heardBursts + 3])) }
        }

        // What is big enough to be heard by itself, at the moment it is seen: in the order of where and when, since the GPU's threads came in none.
        let e = w + Battle.heardAcross * Battle.heardDown * Battle.heardCounts, events = (0..<min(Int(e[0]), Battle.heardEvents)).map { k -> (SIMD2<Float>, UInt32, Float) in
            (SIMD2(Float(bitPattern: e[1 + k * 4]), Float(bitPattern: e[2 + k * 4])), e[3 + k * 4], Float(bitPattern: e[4 + k * 4]))
        }.sorted { ($0.2, $0.0.x, $0.0.y, $0.1) < ($1.2, $1.0.x, $1.0.y, $1.1) }
        for (at, what, moment) in events {
            if what & 255 >= UInt32(Battle.heardGun) {
                let arm = Int(what & 255) - Battle.heardGun
                guard arm < Drill.of.count else { continue }
                let (sound, power) = Battle.report(Drill.of[arm], arm: arm, age: age)
                d.add(sound, at: at, power: power, moment: moment)
            } else {
                let power = simd_clamp(Float(what >> 8) / 10, 0.3, 1)
                switch what & 255 {
                case 2: d.add(.bomb, at: at, moment: moment)
                case 3: d.add(.magazine, at: at, moment: moment)
                case 4: d.add(.blast, at: at, power: 0.8, moment: moment)
                default: d.add(age < 3 ? .crash : .blast, at: at, power: power, moment: moment)
                }
            }
        }

        // The night before: the fires where the units lie. The victors, when the field is theirs.
        if let eve = command.eve, dark {
            for (i, b) in eve.bivouacs.enumerated() where i < eve.left.count && command.time < eve.left[i] && b.fires > 0 { d.add(.fire, at: b.at / size, power: 0.6, many: Float(b.fires) * 0.03) }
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
        self.init(era: e.era, action: e.action, pace: fight.pace, sun: fight.sun, span: battle.map { SIMD2<Float>($0.command.field.size) * 0.4 })
        guard let battle, ground == .open else { return }
        switch battle.command.field.landform {
        case .ranges, .mesas, .volcano, .fjords, .basalt: ground = .rolling
        case .city, .fortress: ground = .walled
        case .islands, .lakes: ground = .water
        default: break
        }
    }
}
