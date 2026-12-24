import simd
import StrataCore

// Of wood, iron and muscle.
extension Pen {
    func draw(_ craft: Craft) {
        switch craft {
        case .chariot: chariot()
        case .elephant: elephant()
        case .wagon: wagon()
        case .ram: ram()
        case .siegeTower: siegeTower()
        case .ladder: ladder()
        case .ballista: ballista()
        case .onager: onager()
        case .trebuchet: trebuchet()
        case .bombard: bombard()
        case .fieldGun: fieldGun()
        case .mortar: mortar()
        case .rhomboid: rhomboid()
        case .lightTank: lightTank()
        case .mediumTank: mediumTank()
        case .heavyTank: heavyTank()
        case .halftrack: halftrack()
        case .truck: truck()
        case .howitzer: howitzer()
        case .flak: flak()
        case .battleTank: battleTank(caged: false)
        case .cagedTank: battleTank(caged: true)
        case .selfPropelledGun: selfPropelledGun()
        case .troopCarrier: troopCarrier()
        case .fightingVehicle: fightingVehicle()
        case .rocketTruck: rocketTruck()
        case .missileTruck: missileTruck()
        case .jeep: jeep()
        case .robot: robot()
        case .car: car()
        case .bus: bus()
        case .balloon: balloon()
        case .biplane: biplane()
        case .fighter: fighter()
        case .diveBomber: diveBomber()
        case .heavyBomber: heavyBomber()
        case .transport: transport()
        case .jet: jet()
        case .strikeJet: strikeJet()
        case .strategicBomber: strategicBomber()
        case .gunship: gunship()
        case .liftHelicopter: liftHelicopter()
        case .spyDrone: spyDrone()
        case .quadcopter: quadcopter()
        case .loiterer: loiterer()
        case .missile: missile()
        case .galley: galley()
        case .longship: longship()
        case .cog: cog()
        case .galleon: galleon()
        case .frigate: frigate()
        case .shipOfTheLine: shipOfTheLine()
        case .dreadnought: dreadnought()
        case .battleship: battleship()
        case .cruiser: cruiser()
        case .destroyer: destroyer()
        case .torpedoBoat: torpedoBoat()
        case .submarine: submarine()
        case .carrier: carrier()
        case .landingCraft: landingCraft()
        case .missileDestroyer: missileDestroyer()
        case .corvette: corvette()
        case .supercarrier: supercarrier()
        case .seaDrone: seaDrone()
        case .dinghy: dinghy()
        }
finish(flies: craft.flies, scars: ![.chariot, .elephant, .wagon].contains(craft), smokes: craft.rawValue >= Craft.rhomboid.rawValue, scorches: craft.rolls)
    }

    // Who drives, pulls and serves them.

    /// A man from above, who faces along +x: shoulders, arms, a head or a helmet.
    func man(_ x: Float, _ y: Float, turn: Float = 0, _ coat: Made = .tunic, helmet: Made? = nil, tall: Float = 0.5, wreck: (Float, Float, Float)? = nil) {
        on(.fixed, x, y, wreck: wreck.map { (turn: $0.0, x: $0.1, y: $0.2) }, gone: wreck == nil) { place(x, y, turn: turn) {
            fill(oval(0, 0, 0.17, 0.29, 14), coat, ink: 0.55, dome: 1.6, tall: tall, fine: 0.5)
            both { bar([0.04, 0.23], [0.30, 0.13], 0.10, 0.08, .crew, ink: 0, fine: 0.10) }
            disc(0.03, 0, 0.125, helmet ?? .crew, ink: 0, glow: 1.6, dome: 2, tall: 0.2, fine: 0.55)
        } }
    }
    /// A horse, or an ox, nose at x + 1.25; `step`: where in its stride it is.
    func horse(_ x: Float, _ y: Float, step: Float = 0, broad: Float = 1, _ made: Made = .coat, stands: Bool = true) {
        place(x, y) {
            for (lx, ly, late) in [(0.38, 0.15, 0.0), (0.38, -0.15, 0.18), (-0.78, 0.17, 0.55), (-0.78, -0.17, 0.73)] as [(Float, Float, Float)] {
                on(.stride, a: 0.34, phase: step + late) { bar([lx - 0.13, ly * broad], [lx + 0.20, ly * broad], 0.13, 0.09, made, ink: 0.35, fine: 0.16) }
            }
            on(.sway, -1.12, 0, a: 0.16, phase: step) { bar([-1.02, 0], [-1.62, 0], 0.09, 0.15, .mane, ink: 0.3, fine: 0.2) }
            let body = whole([1.25, 0.05, 1.20, 0.09, 1.02, 0.115, 0.86, 0.10, 0.70, 0.12, 0.48, 0.21 * broad, 0.22, 0.275 * broad, -0.25, 0.26 * broad, -0.68, 0.30 * broad, -0.98, 0.24 * broad, -1.13, 0.09], smooth: 3)
            fill(body, made, ink: 0.85, dome: 2.4, stands: stands ? 1.5 : nil, fine: 1.0)
            both { fill([[0.90, 0.05], [0.94, 0.12], [0.83, 0.10]], made, ink: 0, fine: 0.10) }
            line([[0.92, 0], [0.62, 0.012], [0.28, 0]], .mane, ink: 0, wide: 0.075, fine: 0.12)
        }
    }
    /// A wheel seen from above, on its axle: a rim that goes round.
    func wheel(_ x: Float, _ y: Float, across r: Float, wide w: Float, _ made: Made = .oak, spokes: Int = 4, ink: Float = 0.7) {
        fill([[x - r, y - w / 2], [x + r, y - w / 2], [x + r, y + w / 2], [x - r, y + w / 2]], made, ink: 0, fine: 9, slopes: [[-1.6, 0], [1.6, 0], [1.6, 0], [-1.6, 0]])
        if w < 0.3 { line([[x - r, y], [x + r, y]], ink: ink, fine: r * 4, for: .map) } else { line([[x - r, y - w / 2], [x + r, y - w / 2], [x + r, y + w / 2], [x - r, y + w / 2]], ink: ink, fine: r, for: .map, closed: true) }
        for i in 0..<spokes { on(.crawl, x - r, y, a: 2 * r, b: 1) { line([[x - r + 2 * r * (Float(i) + 0.5) / Float(spokes), y - w / 2], [x - r + 2 * r * (Float(i) + 0.5) / Float(spokes), y + w / 2]], .iron, ink: 0.4, wide: 0.05, fine: max(w, 0.14), for: w < 0.2 ? .map : .all) } }
    }
    func wheels(_ spots: [(Float, Float)], across r: Float, wide w: Float, _ made: Made = .oak) { for (x, y) in spots { wheel(x, y, across: r, wide: w, made) } }
    /// A frame of beams, each from here to there.
    func beams(_ all: [(Spot, Spot)], _ w: Float, _ made: Made = .oak, ink: Float = 0.6, stands: Float? = nil) {
        for (a, b) in all {
            if let stands { shadow(a, b, w, from: stands, to: stands) }
            bar(a, b, w, nil, made, ink: ink)
        }
    }

    // They themselves.

    private func chariot() {
        both { horse(0.85, 0.42, step: 0.1) }
        // Yoke and pole, reins, the car with its curved breastwork, and the two in it.
        bar([1.32, -0.62], [1.32, 0.62], 0.08, nil, .oak, ink: 0.5, fine: 0.5)
        bar([-1.15, 0], [1.36, 0], 0.09, 0.06, .oak, ink: 0.6, aloft: (0.5, 0.9))
        both { line([[-0.95, 0.10], [0.5, 0.30], [1.75, 0.40]], .leather, ink: 0.25, wide: 0.02, fine: 0.4) }
        bar([-1.62, -0.92], [-1.62, 0.92], 0.09, nil, .oak, ink: 0.4)
        on(.fixed, -1.62, 0.85, wreck: (0.9, 0.2, 0.7)) { wheel(-1.62, 0.85, across: 0.48, wide: 0.10, ink: 1.3) }
        on(.fixed, -1.62, -0.85) { wheel(-1.62, -0.85, across: 0.48, wide: 0.10, ink: 1.3) }
        shadow([[-2.08, -0.62], [-0.98, -0.62], [-0.98, 0.62], [-2.08, 0.62]], to: 1.1)
        let car = whole([-0.90, 0, -0.93, 0.26, -1.08, 0.50, -1.36, 0.62, -2.06, 0.62, -2.06, 0.62])
        fill(car, .plank, ink: 0.95, bevel: 0.05, fine: 9)
        hatch(5, from: ([-2.04, -0.5], [-1.0, -0.4]), to: ([-2.04, 0.5], [-1.0, 0.4]), fine: 0.22)
        line([[-2.06, 0.62], [-1.36, 0.62], [-1.08, 0.50], [-0.93, 0.26], [-0.90, 0], [-0.93, -0.26], [-1.08, -0.50], [-1.36, -0.62], [-2.06, -0.62]], .badge, ink: 0, wide: 0.09, fine: 0.3)
        both { fill([[-1.9, 0.60], [-1.25, 0.60], [-1.25, 0.70], [-1.9, 0.70]], .badge, ink: 0, fine: 0.15) }
        man(-1.16, -0.12, .crew, helmet: .leather, wreck: (0.8, -0.9, -0.7))
        on(.aim, -1.76, 0.26, gone: true) { place(-1.76, 0.26) {
            bar([-0.75, 0.24], [1.15, 0.24], 0.045, nil, .oak, ink: 0.6, aloft: (0.9, 0.9), fine: 0.8)
            fill([[1.12, 0.17], [1.42, 0.24], [1.12, 0.31]], .bronze, ink: 0, glow: 2.2, fine: 0.5)
            man(0, 0, helmet: .bronze)
        } }
    }

    private func elephant() {
        for (x, y, late) in [(0.95, 0.52, 0.0), (0.95, -0.52, 0.5), (-1.35, 0.55, 0.25), (-1.35, -0.55, 0.75)] as [(Float, Float, Float)] {
            on(.stride, a: 0.30, phase: late) { fill(oval(x, y, 0.36, 0.30, 14), .hide, ink: 0.5, dome: 1.2, fine: 0.4) }
        }
        on(.sway, -2.05, 0, a: 0.22) { bar([-2.0, 0], [-2.65, 0], 0.10, 0.05, .hide, ink: 0.35, fine: 0.3); bar([-2.62, 0], [-2.78, 0], 0.09, 0.05, .mane, ink: 0, fine: 0.15) }
        on(.sway, 2.05, 0, a: 0.20, phase: 0.3) {
            bar([2.0, 0], [2.50, 0], 0.40, 0.30, .hide, ink: 1.0, fine: 2.4)
            on(.sway, 2.48, 0, a: 0.40, phase: 0.45) { bar([2.46, 0], [3.25, 0], 0.30, 0.13, .hide, ink: 1.0, fine: 2.4) }
        }
        both { fill(smoothed([[2.02, 0.20], [2.30, 0.27], [2.62, 0.24], [2.60, 0.30], [2.28, 0.36], [2.00, 0.32]], 3), .ivory, ink: 0, glow: 2.0, dome: 1.5, fine: 0.8) }
        fill(whole([1.42, 0, 1.40, 0.42, 1.10, 0.74, 0.40, 0.84, -0.50, 0.92, -1.35, 0.86, -1.90, 0.52, -2.08, 0], smooth: 4), .hide, ink: 0.95, dome: 2.0, stands: 2.6, fine: 9)
        // The ears, and the brow between them.
        both { on(.sway, 1.45, 0.38, a: 0.10, phase: 0.2) { fill(smoothed([[1.70, 0.32], [1.74, 0.62], [1.52, 1.02], [1.16, 1.14], [0.98, 0.92], [1.12, 0.55], [1.36, 0.34]], 4), .hide, ink: 0.8, bevel: 0.08, tilt: [-0.35, 0.3], tall: 0.25, fine: 2.4) } }
        fill(whole([2.22, 0, 2.16, 0.20, 1.92, 0.40, 1.55, 0.44, 1.28, 0.30, 1.18, 0], smooth: 4), .hide, ink: 0.9, dome: 1.8, fine: 1.2)
        fill(whole([2.02, 0, 1.92, 0.20, 1.62, 0.16, 1.50, 0], smooth: 2), .badge, ink: 0.4, bevel: 0.03, fine: 0.35)
        man(1.12, 0, tall: 0.5)
        // The cloth, and the tower on its back with its fighters.
        fill(whole([0.42, 0.90, 0.42, 0.90, -1.12, 0.97, -1.12, 0.97]), .cloth, ink: 0.35, bevel: 0.12, fine: 1.0)
        line([[0.34, 0.80], [-1.02, 0.86]], .bronze, ink: 0, wide: 0.05, fine: 0.2)
        line([[0.34, -0.80], [-1.02, -0.86]], .bronze, ink: 0, wide: 0.05, fine: 0.2)
        both { line([[0.1, 0.55], [0.2, 0.92]], .rope, ink: 0.3, wide: 0.05, fine: 0.4); line([[-0.80, 0.55], [-0.90, 0.98]], .rope, ink: 0.3, wide: 0.05, fine: 0.4) }
        on(.fixed, -0.36, 0, wreck: (0.5, -0.4, 1.7)) {
            box(-0.98, 0.26, -0.56, 0.56, .oak, ink: 0.8, tall: 0.9, fine: 2)
            box(-0.89, 0.17, -0.47, 0.47, .plank, ink: 0.4, fine: 0.5)
            hatch(5, from: ([-0.89, -0.47], [0.17, -0.47]), to: ([-0.89, 0.47], [0.17, 0.47]), fine: 0.25)
            for x: Float in [-0.93, 0.21] { for y: Float in [-0.51, 0.51] { disc(x, y, 0.09, .badge, ink: 0.4, glow: 1, dome: 1.5, fine: 0.25) } }
            man(-0.06, -0.22, helmet: .bronze)
            man(-0.62, 0.14, turn: 2.4, helmet: .bronze)
            on(.aim, -0.10, 0.24) { place(-0.10, 0.24) {
                bar([-0.7, 0.2], [1.5, 0.2], 0.05, nil, .oak, ink: 0.8, aloft: (1, 1), fine: 1.0)
                fill([[1.46, 0.12], [1.80, 0.2], [1.46, 0.28]], .bronze, ink: 0, glow: 2.2, fine: 0.5)
                man(0, 0, helmet: .bronze)
            } }
        }
    }

    private func wagon() {
        both { horse(1.72, 0.45, step: 0.1, broad: 1.1) }
        bar([-0.1, 0], [2.3, 0], 0.09, nil, .oak, ink: 0.4)
        wheels([(-0.15, 0.92), (-0.15, -0.92), (-2.25, 0.94), (-2.25, -0.94)], across: 0.46, wide: 0.12)
        box(-2.95, 0.42, -0.80, 0.80, .oak, ink: 0.8, stands: 1.9, fine: 9)
        box(0.42, 0.72, -0.62, 0.62, .plank, ink: 0.4, fine: 0.4)
        man(0.34, 0.24, .leather)
        // The tilt over its hoops.
        let hoops: [Float] = [-2.82, -2.02, -1.22, -0.42, 0.24]
        for (a, b) in zip(hoops, hoops.dropFirst()) {
            fill([[a, -0.78], [b, -0.78], [b, 0], [a, 0]], .canvas, ink: 0, fine: 9, slopes: [[0, -1.5], [0, -1.5], [0, 0], [0, 0]])
            fill([[a, 0], [b, 0], [b, 0.78], [a, 0.78]], .canvas, ink: 0, fine: 9, slopes: [[0, 0], [0, 0], [0, 1.5], [0, 1.5]])
        }
        for h in hoops { line([[h, -0.78], [h, 0.78]], .rope, ink: 0.55, wide: 0.05, fine: 0.7) }
    }

    private func ram() {
        // The beam goes to and fro under its roof.
        wheels([(2.2, 1.62), (2.2, -1.62), (-0.6, 1.62), (-0.6, -1.62), (-3.3, 1.62), (-3.3, -1.62)], across: 0.55, wide: 0.24)
        on(.stride, a: 0.75) {
            bar([-3, 0], [3.95, 0], 0.52, nil, .oak, ink: 0.9, aloft: (1.2, 1.2))
            fill(whole([4.42, 0, 4.42, 0.26, 4.20, 0.36, 3.55, 0.33, 3.55, 0.33]), .iron, ink: 0.8, glow: 1.2, bevel: 0.12, fine: 0.9)
            for x: Float in [3.15, 3.35] { line([[x, -0.27], [x, 0.27]], .iron, ink: 0.4, wide: 0.07, fine: 0.4) }
        }
        shadow([[-4.3, -1.45], [2.95, -1.45], [2.95, 1.45], [-4.3, 1.45]], to: 2.8)
        for s: Float in [-1, 1] {
            fill([[-4.3, 0], [2.95, 0], [2.95, 1.48 * s], [-4.3, 1.48 * s]], .hide, ink: 0, tilt: [0, 0.95 * s], fine: 9, for: .day)
            fill([[-4.3, 0], [2.95, 0], [2.95, 1.48 * s], [-4.3, 1.48 * s]], .oak, ink: 0, fine: 9, for: [.map, .heat])
        }
        // Hides, sewn over planks, scarred and wetted against fire.
        var dice = StrataCore.Dice(5, 1)
        for i in 0..<9 { for s: Float in [-1, 1] {
            let x = -4.24 + 0.80 * Float(i), made: Made = dice.uniform() < 0.5 ? .leather : dice.uniform() < 0.5 ? .dun : .oak
            fill([[x, 0.04 * s], [x + 0.78, 0.05 * s], [x + 0.74, (1.40 + 0.12 * dice.uniform()) * s], [x + 0.03, (1.40 + 0.12 * dice.uniform()) * s]], made, ink: 0.3, tilt: [0, 0.95 * s], fine: 0.5, for: .day)
        } }
        line([[-4.3, 1.48], [2.95, 1.48], [2.95, -1.48], [-4.3, -1.48]], ink: 1.0, fine: 9, for: .map, closed: true)
        line([[-4.3, 0], [2.95, 0]], ink: 0.8, fine: 9, for: .map)
        hatch(8, from: ([-4.3, -1.48], [2.95, -1.48]), to: ([-4.3, 1.48], [2.95, 1.48]), ink: 0.28, fine: 0.8, for: .map, alpha: 1)
        bar([-4.4, 0], [3.05, 0], 0.20, nil, .oak, ink: 0, fine: 0.3, for: .day)
    }

    private func siegeTower() {
        // Its bridge, let down in front.
        box(2.7, 4.45, -1.25, 1.25, .plank, ink: 0.9, fine: 9)
        hatch(8, from: ([2.7, -1.25], [2.7, 1.25]), to: ([4.45, -1.25], [4.45, 1.25]), ink: 0, fine: 0.3)
        hatch(4, from: ([2.7, -1.25], [2.7, 1.25]), to: ([4.45, -1.25], [4.45, 1.25]), ink: 0.3, fine: 0.8, for: .map, alpha: 1)
        both { line([[2.7, 1.6], [4.4, 1.2]], .rope, ink: 0.5, wide: 0.06, fine: 0.8); wheel(1.9, 3.28, across: 0.7, wide: 0.34); wheel(-3.1, 3.28, across: 0.7, wide: 0.34) }
        // Broader at the foot than at the top: hides on all four sides, the parapet, the deck.
        let foot: [Spot] = [[-4.4, -3.1], [2.95, -3.1], [2.95, 3.1], [-4.4, 3.1]], top: [Spot] = [[-3.75, -2.45], [2.6, -2.45], [2.6, 2.45], [-3.75, 2.45]], lean: [Spot] = [[0, -5], [5, 0], [0, 5], [-5, 0]]
        shadow(top, to: 11)
        for i in 0..<4 {
            let j = (i + 1) % 4
            fill([foot[i], foot[j], top[j], top[i]], .leather, ink: 0, tilt: lean[i] * 0.3, fine: 9, for: .all)
            hatch(9, from: (foot[i], foot[j]), to: (top[i], top[j]), ink: 0, fine: 0.35)
        }
        line(foot, ink: 1.0, fine: 9, for: .map, closed: true)
        fill(top, .oak, ink: 0.9, fine: 9)
        box(-3.45, 2.30, -2.15, 2.15, .plank, ink: 0.35, fine: 0.6)
        hatch(14, from: ([-3.45, -2.15], [2.30, -2.15]), to: ([-3.45, 2.15], [2.30, 2.15]), fine: 0.3)
        // Shaded by its own parapet from the upper left, whichever way it stands: a rim all round.
        for i in 0..<6 { let x = -3.45 + 1.07 * Float(i); both { box(x, x + 0.62, 2.15, 2.47, .oak, ink: 0.55, glow: 0.35, tall: 0.9, fine: 0.7) } }
        for i in 0..<4 { let y = -1.95 + 1.12 * Float(i); box(-3.77, -3.45, y, y + 0.6, .oak, ink: 0.55, glow: 0.35, tall: 0.9, fine: 0.7) }
        box(-3.0, -1.9, -0.55, 0.55, .hole, ink: 0.6, fine: 0.9)
        hatch(4, from: ([-3.0, -0.4], [-1.9, -0.4]), to: ([-3.0, 0.4], [-1.9, 0.4]), .plank, wide: 0.07, fine: 0.3, alpha: 1)
        for (i, y) in ([-1.6, -0.75, 0.1, 0.95, 1.7] as [Float]).enumerated() { man(1.75 - 0.35 * Float(i % 2), y, helmet: .iron) }
        man(0.3, -1.2, helmet: .iron); man(-0.6, 1.3, turn: 0.6, helmet: .iron); man(-1.0, -1.5, helmet: .iron)
        on(.sway, -3.6, -2.3, a: 0.14) { fill([[-3.6, -2.35], [-5.2, -2.12], [-3.6, -1.85]], .badge, ink: 0, glow: 1.8, tall: 2, fine: 0.9) }
    }

    private func ladder() {
        both { shadow([-4, 0.28], [4, 0.28], 0.08, from: 0.1, to: 0.6) }
        both { bar([-4, 0.30], [4, 0.25], 0.09, nil, .oak, ink: 0.8, fine: 9) }
        for i in 0..<18 { let x = -3.75 + 0.44 * Float(i); bar([x, -0.28], [x, 0.28], 0.06, nil, .plank, ink: 0.5, fine: 0.44) }
    }

    private func ballista() {
        on(.aim, 0, 0, a: 0.6) {
            beams([([-0.2, 0], [-1.35, 0.85]), ([-0.2, 0], [-1.35, -0.85]), ([-0.3, 0], [1.05, 0])], 0.15, ink: 0.3, stands: 0.2)
            shadow([-1.8, 0], [1.6, 0], 0.26, from: 1, to: 1)
            bar([-1.9, 0], [1.55, 0], 0.26, 0.20, .oak, ink: 1.3, aloft: (0.7, 0.7))
            line([[-1.7, 0], [1.5, 0]], .dark, ink: 0, wide: 0.06, fine: 0.15)
            both { on(.draw, 0.95, 0.46, a: 0.785, wreck: (0.7, 0.1, 0)) {
                bar([0.95, 0.46], [1.15, 1.42], 0.15, 0.09, .oak, ink: 1.5, aloft: (0.8, 0.8))
                on(.draw, 1.15, 1.42, a: -1.19, gone: true) { line([[1.15, 1.42], [1.15, 0]], .rope, ink: 0.9, wide: 0.035, fine: 9) }
            } }
            // The springs in their frames, bound with bronze; the bolt; the winch.
            box(0.78, 1.12, -0.66, 0.66, .oak, ink: 0.8, bevel: 0.04, tall: 0.5, fine: 0.8)
            both { disc(0.95, 0.46, 0.17, .bronze, ink: 0.6, glow: 0.9, dome: 1.2, tall: 0.15, fine: 0.4) }
            bar([-0.4, 0], [1.75, 0], 0.05, nil, .plank, ink: 0, fine: 0.1)
            fill([[1.70, -0.09], [2.0, 0], [1.70, 0.09]], .iron, ink: 0, glow: 2.4, fine: 1.4)
            bar([-1.62, -0.42], [-1.62, 0.42], 0.10, nil, .oak, ink: 0.5, fine: 0.4)
            both { bar([-1.80, 0.40], [-1.44, 0.40], 0.05, nil, .iron, ink: 0.3, fine: 0.25) }
            man(-1.55, -0.85, turn: 0.9, helmet: .bronze); man(-0.35, 0.95, turn: -0.8, helmet: .bronze)
        }
    }

    private func onager() {
        wheels([(1.7, 1.22), (1.7, -1.22), (-1.7, 1.22), (-1.7, -1.22)], across: 0.42, wide: 0.20)
        shadow([[-2.6, -1.05], [2.5, -1.05], [2.5, 1.05], [-2.6, 1.05]], to: 0.6)
        both { bar([-2.7, 0.88], [2.6, 0.88], 0.34, nil, .oak, ink: 0.7) }
        beams([([-2.35, -0.9], [-2.35, 0.9]), ([-0.6, -0.9], [-0.6, 0.9]), ([2.3, -0.9], [2.3, 0.9])], 0.26, ink: 0.35)
        both { bar([0.55, 0.88], [1.75, 0.55], 0.16, nil, .oak, ink: 0.45, aloft: (0.3, 1.4)) }
        // The buffer it strikes, and the skein it turns in.
        bar([1.75, -0.85], [1.75, 0.85], 0.42, nil, .leather, ink: 0.8, aloft: (1.5, 1.5))
        bar([0.55, -0.95], [0.55, 0.95], 0.30, nil, .rope, ink: 0.7, aloft: (0.3, 0.3))
        both { disc(0.55, 1.0, 0.24, .iron, ink: 0.6, dome: 1.2, tall: 0.1, fine: 0.5) }
        for y: Float in [-0.6, -0.4, 0.4, 0.6] { line([[0.41, y], [0.69, y]], .dark, ink: 0, wide: 0.03, fine: 0.12) }
        bar([-2.35, -1.25], [-2.35, 1.25], 0.14, nil, .oak, ink: 0.6, aloft: (0.3, 0.3))
        for y: Float in [-1.2, 1.2] { bar([-2.65, y], [-2.05, y], 0.07, nil, .oak, ink: 0.35, fine: 0.4) }
        on(.hurl, 0.55, 0, b: 0.62, phase: 0.12, wreck: (0.7, 0, 0.3)) {
            bar([0.7, 0], [-2.3, 0], 0.26, 0.16, .oak, ink: 1.8, aloft: (0.3, 0.6))
            disc(-2.42, 0, 0.30, .leather, ink: 0.8, dome: -0.9, fine: 0.8)
            disc(-2.42, 0, 0.19, .steel, ink: 0, glow: 1.4, dome: 2, tall: 0.1, fine: 0.4)
        }
        man(-2.9, -0.75, turn: 0.3, helmet: .bronze); man(-2.9, 0.75, turn: -0.3, helmet: .bronze); man(-0.9, 1.6, turn: -1.2, helmet: .bronze)
    }

    private func trebuchet() {
        // Sills and ties on the ground, the outriggers, the trough the sling is drawn along.
        both { shadow([-6.2, 1.7], [5.2, 1.7], 0.4, from: 0.4, to: 0.4) }
        beams([([-5.6, -2.3], [-5.6, 2.3]), ([-2.0, -3.4], [-2.0, 3.4]), ([2.6, -3.4], [2.6, 3.4]), ([4.9, -2.2], [4.9, 2.2])], 0.34, ink: 0.28, stands: 0.35)
        both { bar([-6.3, 1.7], [5.3, 1.7], 0.40, nil, .oak, ink: 0.6) }
        bar([-6.6, 0], [3.4, 0], 0.62, nil, .plank, ink: 0.18, flat: true)
        both { line([[-6.6, 0.26], [3.4, 0.26]], .dark, ink: 0, wide: 0.05, fine: 0.2) }
        // Two trestles, and the axle high between them.
        both {
            for (foot, up): (Spot, Float) in [([-4.3, 1.7], 1), ([4.1, 1.7], 1), ([0.0, 3.3], 1), ([0.0, 1.7], 1)] {
                shadow(foot, [0, 1.2], 0.3, from: 0.2, to: 7 * up)
                bar(foot, [0, 1.2], 0.32, 0.30, .oak, ink: 0.35, aloft: (0.1, 3))
            }
            line([[-2.1, 1.46], [2.0, 1.46]], .oak, ink: 0.35, wide: 0.18, fine: 0.9)
        }
        shadow([0, -1.5], [0, 1.5], 0.3, from: 7, to: 7)
        // The great wheel that hauls it down.
        both { on(.fixed, -5.0, 1.15, wreck: (0.4, -0.4, 1.2)) { wheel(-5.0, 1.15, across: 0.95, wide: 0.30, spokes: 8) } }
        bar([-5.0, -1.5], [-5.0, 1.5], 0.24, nil, .oak, ink: 0.5)
        on(.hurl, 0, 0, b: 1.22, phase: -0.62, wreck: (0.55, 0.8, 1.6)) {
            line([[-9.6, 0], [-4.2, 0.10]], .rope, ink: 0.5, wide: 0.06, fine: 0.9)
            line([[-9.6, 0], [-4.2, -0.10]], .rope, ink: 0.5, wide: 0.06, fine: 0.9)
            fill(oval(-4.0, 0, 0.55, 0.30, 14), .leather, ink: 0.5, fine: 0.8)
            disc(-4.0, 0, 0.27, .steel, ink: 0, glow: 2.2, dome: 2, fine: 1.2)
            bar([1.7, 0], [-9.8, 0], 0.55, 0.22, .oak, ink: 1.9, aloft: (6, 1), fine: 9)
            for x: Float in [-1.4, -2.8, -4.2, -5.6] { line([[x, -0.24], [x, 0.24]], .rope, ink: 0.4, wide: 0.16, fine: 0.5) }
        }
        // Its counterweight, a box of earth and stone, hangs level from the short end.
        on(.hurl, 0, 0, b: 1.22, phase: -0.62, hangs: 2.35, wreck: (0.55, 0.8, 1.6)) {
            box(1.15, 3.55, -0.98, 0.98, .oak, ink: 1.7, tall: 1.5, fine: 9)
            box(1.33, 3.37, -0.80, 0.80, .dun, ink: 0.4, bevel: 0.15, fine: 0.8)
            for x: Float in [1.7, 2.35, 3.0] { line([[x, -0.98], [x, 0.98]], .iron, ink: 0.35, wide: 0.10, fine: 0.6) }
        }
        bar([0, -1.6], [0, 1.6], 0.34, nil, .iron, ink: 0.9, aloft: (1, 1))
        man(-6.6, -1.3, helmet: .iron); man(-5.7, 2.5, turn: -0.4, helmet: .iron); man(-3.6, 0.95, turn: 2.8, .leather); man(3.2, -2.6, turn: 2.2, .leather); man(-7.4, 0.5, helmet: .iron)
    }

    private func bombard() {
        shadow([[-2.1, -0.62], [1.7, -0.62], [1.7, 0.62], [-2.1, 0.62]], to: 0.9)
        both { bar([-2.35, 0.52], [1.75, 0.52], 0.24, nil, .oak, ink: 0.7) }
        beams([([-2.0, -0.75], [-2.0, 0.75]), ([-0.5, -0.72], [-0.5, 0.72]), ([1.3, -0.72], [1.3, 0.72])], 0.24, ink: 0.45)
        both { fill([[-2.2, 0.72], [-1.85, 0.72], [-1.85, 0.92], [-2.35, 0.92]], .oak, ink: 0.4, fine: 0.4) }
        on(.recoil, a: 0.35, wreck: (0.25, 0, 0.2)) {
            bar([-2.15, 0], [-0.95, 0], 0.50, 0.56, .barrel, ink: 0.9, aloft: (0.4, 0.4))
            bar([-0.95, 0], [2.25, 0], 0.80, 0.86, .barrel, ink: 1.1, aloft: (0.4, 0.4), fine: 9)
            for i in 0..<9 { let x = -0.85 + 0.37 * Float(i); bar([x, 0], [x + 0.13, 0], 0.93, nil, .iron, ink: 0.45, fine: 0.45) }
            bar([2.12, 0], [2.36, 0], 1.0, nil, .barrel, ink: 0.9, fine: 0.8)
            line([[2.36, -0.32], [2.36, 0.32]], .hole, ink: 1.9, wide: 0.05, fine: 0.8)
        }
        for (x, y): (Float, Float) in [(0.6, 1.25), (0.98, 1.3), (0.8, 1.55)] { disc(x, y, 0.20, .steel, ink: 0.35, glow: 0.5, dome: 2, tall: 0.15, fine: 0.4) }
        man(-2.35, 1.15, turn: -0.7, helmet: .iron); man(-1.5, -1.15, turn: 0.8, .leather)
    }

    private func fieldGun() {
        // Two cheeks that close to a trail, with the sponge along one of them.
        on(.recoil, a: 0.30) {
            shadow([-2.2, 0], [0.4, 0], 0.4, from: 0.15, to: 0.7)
            fill(whole([0.62, 0.24, 0.62, 0.24, -0.25, 0.26, -1.95, 0.13, -2.22, 0.11, -2.22, 0.11]), .oak, ink: 0.85, bevel: 0.04, fine: 0.9)
            fill(whole([-0.55, 0.13, -0.55, 0.13, -1.75, 0.05, -1.75, 0.05]), .hole, ink: 0, fine: 0.2)
            bar([-1.95, -0.30], [-1.95, 0.30], 0.07, nil, .iron, ink: 0.3, fine: 0.3)
            shadow([0, -0.92], [0, 0.92], 0.1, from: 0.7, to: 0.7)
            bar([0.02, -0.92], [0.02, 0.92], 0.14, nil, .oak, ink: 0.6)
            both { shadow([[-0.66, 0.72], [0.70, 0.72], [0.70, 0.84], [-0.66, 0.84]], to: 1.4); wheel(0.02, 0.78, across: 0.70, wide: 0.12, spokes: 7, ink: 1.0) }
            // The piece: breech, reinforces, muzzle.
            shadow([-0.75, 0], [1.75, 0], 0.26, from: 1, to: 1.1)
            bar([-0.72, 0], [0.35, 0], 0.36, 0.32, .barrel, ink: 1.0, aloft: (0.4, 0.4), fine: 0.9)
            bar([0.35, 0], [1.70, 0], 0.30, 0.23, .barrel, ink: 1.2, aloft: (0.4, 0.9), fine: 9)
            bar([1.62, 0], [1.80, 0], 0.30, 0.32, .barrel, ink: 1.8, glow: 1, fine: 0.4)
            disc(-0.82, 0, 0.10, .barrel, ink: 0, dome: 2, fine: 0.2)
            for x: Float in [-0.35, 0.34, 0.95] { line([[x, -0.17], [x, 0.17]], .iron, ink: 0.4, wide: 0.06, fine: 0.25) }
        }
        man(-0.95, -0.95, turn: 0.3); man(-1.75, 0.85, turn: -0.5); man(0.75, 1.2, turn: 2.8)
    }

    private func mortar() {
        shadow(oval(-0.25, 0, 0.36, 0.36, 16), to: 0.1)
        fill(oval(-0.30, 0, 0.36, 0.36, 18), .iron, ink: 0.8, bevel: 0.08, fine: 0.9)
        on(.aim, -0.30, 0, wreck: (0.8, 0, 0.1)) {
            both { shadow([0.28, 0.02], [0.62, 0.36], 0.05, from: 0.8, to: 0); bar([0.26, 0.02], [0.62, 0.36], 0.055, nil, .iron, ink: 0.5, fine: 0.6) }
            shadow([-0.3, 0], [0.5, 0], 0.15, from: 0.1, to: 1.0)
            bar([-0.36, 0], [0.52, 0], 0.17, 0.15, .barrel, ink: 2.0, aloft: (0, 0.7), fine: 9)
            both { line([[-0.36, 0.085], [0.52, 0.075]], ink: 2.0, fine: 1.4, for: .map) }
            line([[0.52, -0.07], [0.52, 0.07]], .hole, ink: 2.4, wide: 0.03, fine: 0.6)
        }
        for i in 0..<3 { place(0.42 + 0.17 * Float(i), 0.62, turn: .pi / 2) { fill(whole([0.17, 0, 0.08, 0.05, -0.08, 0.045, -0.17, 0.02], smooth: 2), .olive, ink: 0.9, dome: 1.4, fine: 0.5) } }
        man(-0.62, 0.50, turn: -0.5); man(0.02, -0.56, turn: 1.0)
    }
}
