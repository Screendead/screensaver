import Metal
import simd
import StrataCore

// What a battle in the field says: its men count their own noises (Shaders/Battle/Din.metal), and this makes of the counts what is heard of an army from
// far above it. That is its arms: who fires, where, and every gun and burst at the moment it is seen; where blades meet; what rides and drives. Nobody up
// there hears a voice or a footfall, and none is said.
extension Battle {
    /// The parts of the field the noises are counted in, how many numbers each has, and how many single things a tick may tell of beside them; then how often each side's men have fired, by
    /// sort of troops, sixteen numbers to a side.
    static let heardAcross = 12, heardDown = 8, heardCounts = 74, heardEvents = 96, heardSpent = heardAcross * heardDown * heardCounts + 1 + heardEvents * 4, heardWords = heardSpent + 4 * 16
    /// Where in a part's numbers each kind begins: who fired, who moves and how fast, by sort of troops; then the men in hand, running, fallen and at grips; then the bursts,
    /// their sizes, their kinds, and the shells on their way down; then the ticks that the arrows loosed there will fly, and the arrows that come down. And the number that says a single thing is a gun: below it, a burst.
    static let heardFired = 16, heardMoving = 32, heardSpeed = 48, heardHand = 64, heardBursts = 68, heardFlight = 72, heardLanded = 73, heardGun = 16

    /// Whether a sort of troops has machine guns (quickOf in Din.metal).
    private static func quick(_ d: Drill) -> Bool { d.missile == Missile.bullet.rawValue && (d.rounds > 4 || d.load < 20) }
    /// What a shot of a sort of troops is, how loud, and whether it is one shot of many that make one noise.
    private static func report(_ drill: Drill) -> (Din.Sound, Float) {
        switch Missile(rawValue: drill.missile) ?? .ball {
        case .ball: return drill.burst > 0 ? (.cannon, 1) : (.musket, 1)
        case .arrow: return (.arrows, 1)
        case .stone: return (.stone, 1)
        case .bolt: return (.catapult, 0.35)
        case .boulder: return (.catapult, drill.burst > 6 ? 1 : 0.7)
        case .bullet: return quick(drill) ? (.automatic, 0.5) : (.rifle, 1)
        case .gun: return drill.rounds > 1 ? (.automatic, 0.9) : (.gun, 0.7)
        // A bombard is a cannon that throws high.
        case .shell: return drill.craft == Craft.bombard.rawValue ? (.cannon, 1) : drill.flight < 700 ? (.mortar, 0.8) : (.gun, 1)
        case .rocket, .steered: return (.launch, 0.8)
        case .copter: return (.drone, 0.5)
        }
    }

    /// Makes what the fight says of one tick's counts.
    func listen(to counts: MTLBuffer) {
        var d = Din()
        let w = counts.contents().bindMemory(to: UInt32.self, capacity: Battle.heardWords), age = engagement.era.number, drills = engagement.era.troops.map(\.drill), size = SIMD2<Float>(command.field.size)
        // While a night goes by in a minute, what moves is seen to hurry and is hardly heard to.
        let hurried = min(8 / pace, 1) * min(8 / pace, 1), dark = command.time < 0
        // Whoever fires a single shot, and whoever has a machine gun.
        var small = SIMD2<Float>()
        for cell in 0..<(Battle.heardAcross * Battle.heardDown) {
            let c = w + cell * Battle.heardCounts
            let at = SIMD2((Float(cell % Battle.heardAcross) + 0.5) / Float(Battle.heardAcross), (Float(cell / Battle.heardAcross) + 0.5) / Float(Battle.heardDown))
            var blows: Float = 0
            let bows = drills.indices.reduce(0) { $0 + (drills[$1].missile == Missile.arrow.rawValue ? c[Battle.heardFired + $1] : 0) }
            for (k, drill) in drills.enumerated() {
                let fired = Float(c[Battle.heardFired + k]), moving = Float(c[Battle.heardMoving + k]), speed = moving > 0 ? Float(c[Battle.heardSpeed + k]) / moving : 0
                blows += Float(c[k])
                // Guns and engines are told of one by one, below.
                if fired > 0, drill.burst == 0, drill.missile != Missile.bolt.rawValue, drill.missile != Missile.boulder.rawValue {
                    let (sound, power) = Battle.report(drill)
                    d.add(sound, at: at, power: power, many: fired, flight: sound == .arrows ? Float(c[Battle.heardFlight]) / Float(bows) : 0)
                    if Battle.quick(drill) { small.y += fired } else if drill.missile == Missile.ball.rawValue || drill.missile == Missile.bullet.rawValue { small.x += fired }
                }
                guard moving * hurried > 0.5 else { continue }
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
                    d.add(.march, at: at, power: works, many: moving * hurried)
                }
            }
            if blows > 0 { d.add(.clash, at: at, many: blows) }
            if c[Battle.heardLanded] > 0 { d.add(.arrowfall, at: at, many: Float(c[Battle.heardLanded])) }
            if c[Battle.heardBursts + 3] > 0, age > 3 { d.add(.incoming, at: at, many: Float(c[Battle.heardBursts + 3])) }
        }

        // Some twenty single shots a second are as many as an ear keeps apart; and of the machine guns a few in every tick are enough to begin the bursts by.
        odds = simd_min(SIMD2(20 / pace, 10) / simd_max(small, SIMD2(repeating: 1e-3)), SIMD2(1, 1))
        d.singles = true
        // Whatever is heard by itself, at the moment it is seen: in the order of where and when, since the GPU's threads came in none.
        let e = w + Battle.heardAcross * Battle.heardDown * Battle.heardCounts, events = (0..<min(Int(e[0]), Battle.heardEvents)).map { k -> (SIMD2<Float>, UInt32, Float) in
            (SIMD2(Float(bitPattern: e[1 + k * 4]), Float(bitPattern: e[2 + k * 4])), e[3 + k * 4], Float(bitPattern: e[4 + k * 4]))
        }.sorted { ($0.2, $0.0.x, $0.0.y, $0.1) < ($1.2, $1.0.x, $1.0.y, $1.1) }
        for (at, what, moment) in events {
            if what & 255 >= UInt32(Battle.heardGun) {
                let sort = Int(what & 255) - Battle.heardGun
                guard sort < drills.count else { continue }
                let (sound, power) = Battle.report(drills[sort])
                // Of thousands of men no two shots are one man's; but the guns of a battery are all alike.
                d.add(sound, at: at, power: power, whose: drills[sort].burst > 0 ? Int(what >> 8) + 1 : 0, moment: moment)
            } else {
                let size = Float(what >> 8)
                switch what & 255 {
                case 2: d.add(.bomb, at: at, moment: moment, size: size)
                case 3: d.add(.magazine, at: at, moment: moment, size: size)
                // Before shells, what a gun or an engine throws does not burst: a ball ploughs into the field, a stone into a wall.
                default: d.add(age < 3 || age == 3 && size < 8 ? .crash : .blast, at: at, moment: moment, size: size)
                }
            }
        }

        // The night before: the fires where the units lie.
        if let eve = command.eve, dark {
            for (i, b) in eve.bivouacs.enumerated() where i < eve.left.count && command.time < eve.left[i] && b.fires > 0 { d.add(.fire, at: b.at / size, power: 0.6, many: Float(b.fires) * 0.03) }
        }
        for s in command.strikes where s.kind == .rocket && s.from != s.to { d.add(.launch, at: s.from / size, many: 1) }
        command.skies?.sound(&d, command)
        command.besieged(&d)
        command.whistled(&d)
        din = d
    }
}

extension Venue {
    /// Where a fight in the theatre is heard.
    init(_ fight: any Fight, through optic: Optic) {
        let e = fight.engagement, battle = fight as? Battle
        self.init(era: e.era, action: e.action, pace: fight.pace, sun: fight.sun, span: battle.map { SIMD2<Float>($0.command.field.size) * 0.4 })
        if optic == .thermal { frame = fight.gunner.frame }
        guard let battle, ground == .open else { return }
        switch battle.command.field.landform {
        case .ranges, .mesas, .volcano, .fjords, .basalt: ground = .rolling
        case .city, .fortress: ground = .walled
        case .islands, .lakes: ground = .water
        default: break
        }
    }
}
