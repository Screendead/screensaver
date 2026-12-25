/// The ages of the machine gun, the tank and what came after. One man counts for a dozen here, and a tank for a company; they stand far apart and lie down, fight with fire
/// from hundreds of metres, and hardly ever hand to hand.
extension Age {
    private static let open = shapes(.loose), row = shapes(.line), tracks = shapes(.line, .wedge)
    private static let bullet = Missile.bullet.rawValue, gun = Missile.gun.rawValue, shell = Missile.shell.rawValue

    /// Machine guns stop whoever crosses open ground, howitzers dig them out, tanks roll over both, and a gun that sees a tank first kills it.
    static let greatWar = Age(.greatWar, [
        Sort("Rifle Company", Drill(pace: 19, rush: 32, reach: 2.6, blow: 0.09, beat: 20, range: 260, shot: 0.51, load: 24, flight: 2500, stray: 0.045, gap: 3.6, men: 90, sight: 320, hides: 60,
                                    bars: (0.6, 0.27, 0, 0), deep: 3, worth: 4.4, heads: 5, low: 0.3, arm: .foot, knows: shapes(.column, .line, .loose), missile: bullet, dress: Dress.rifle.rawValue)),
        Sort("Machine Guns", Drill(pace: 16, rush: 22, reach: 2.2, blow: 0.05, beat: 20, range: 520, shot: 0.51, load: 30, flight: 2500, stray: 0.022, gap: 15, men: 6, sight: 420, hides: 45,
                                   bars: (0.95, 0.3, 0.3, 0.6), deep: 1, worth: 58, heads: 10, armour: 0.4, low: 0.3, rounds: 12, arm: .rifles, knows: row, missile: bullet, dress: Dress.machineGun.rawValue)),
        Sort("Rhomboid Tanks", Drill(pace: 24, rush: 28, reach: 6, blow: 0.4, beat: 9, range: 260, shot: 1.4, load: 46, flight: 2500, stray: 0.03, burst: 3, health: 10, weight: 60, gap: 26, men: 3, sight: 260,
                                     hides: 130, wide: 5.2, limber: 14, bars: (2, 1, 0, 0), deep: 1, worth: 230, heads: 60, long: 10, turn: 1.2, swing: 1.4, armour: 2.2, pierce: 2,
                                     arm: .horse, knows: tracks, craft: Craft.rhomboid.rawValue, missile: gun)),
        Sort("Howitzers", Drill(pace: 12, rush: 12, reach: 2.2, blow: 0.05, beat: 12, range: 1500, shot: 1.3, load: 84, flight: 1000, stray: 0.028, burst: 9, health: 8, weight: 16, gap: 24, men: 4,
                                sight: 260, hides: 70, wide: 3.1, limber: 20, bars: (2, 1, 0, 0), deep: 1, worth: 125, heads: 12, long: 9.4, turn: 1.2, armour: 0.8, pierce: 1.6,
                                arm: .guns, knows: row, craft: Craft.howitzer.rawValue, missile: shell), part: 0.7),
        Sort("Trench Mortars", Drill(pace: 16, rush: 18, reach: 2.2, blow: 0.05, beat: 12, range: 480, shot: 1.2, load: 40, flight: 520, stray: 0.05, burst: 6, health: 5, weight: 4, gap: 14, men: 6,
                                     sight: 260, hides: 50, wide: 1.5, limber: 40, bars: (2, 1, 0, 0), deep: 1, worth: 62, heads: 8, long: 2, turn: 1.4, armour: 0.5, pierce: 1.4,
                                     arm: .guns, knows: row, craft: Craft.mortar.rawValue, missile: shell), part: 0.3),
        Sort("Storm Troops", Drill(pace: 27, rush: 44, reach: 3.2, blow: 0.2, beat: 14, range: 130, shot: 0.6, load: 16, flight: 2500, stray: 0.05, gap: 6, men: 26, sight: 380, hides: 30, limber: 140,
                                   bars: (0.6, 0.27, 0, 0), worth: 9, heads: 9, low: 0.32, arm: .rangers, knows: open, missile: bullet, dress: Dress.rifle.rawValue)),
        Sort("Wire Cutters", Drill(pace: 24, rush: 34, reach: 2.6, blow: 0.2, beat: 12, health: 2, gap: 4, men: 12, sight: 240, hides: 16, limber: 140,
                                   bars: (0.78, 0.24, 0.24, 0.78), worth: 9, heads: 6, low: 0.3, arm: .raiders, knows: open, dress: Dress.rifle.rawValue)),
    ], beats: [(0, 2, 1.2), (5, 2, 2.5), (5, 1, 2), (5, 3, 2), (6, 3, 3), (2, 1, 2)],
       usual: [(.foot, 0.5, 0.9), (.rifles, 0.15, 1), (.horse, 0.06, 1), (.guns, 0.22, 1.2), (.rangers, 0.07, 1.4)], phantoms: 0, raiders: 4)

    /// Tanks beat rifles in the open, guns beat tanks, foot takes guns; and foot that is close enough gets the better of a tank.
    static let worldWar = Age(.worldWar, [
        Sort("Platoon", Drill(pace: 21, rush: 36, reach: 6, blow: 0.3, beat: 24, range: 330, shot: 0.46, load: 16, flight: 2600, stray: 0.04, health: 0.9, gap: 7.5, men: 30, sight: 430, hides: 70,
                              bars: (1.4, 0.6, 0, 0), deep: 2, worth: 13, heads: 15, pierce: 0.2, low: 0.24, arm: .foot, knows: open, missile: bullet, dress: Dress.rifle.rawValue)),
        Sort("Machine Guns", Drill(pace: 18, rush: 26, reach: 3, blow: 0.1, beat: 20, range: 560, shot: 0.51, load: 30, flight: 2600, stray: 0.015, gap: 18, men: 6, sight: 470, hides: 50,
                                   bars: (1.5, 0.42, 0.5, 1.0), deep: 1, worth: 58, heads: 12, armour: 0.3, pierce: 0.4, low: 0.3, rounds: 12, arm: .rifles, knows: shapes(.line, .loose), missile: bullet, dress: Dress.machineGun.rawValue), part: 0.55),
        Sort("Anti-Tank Guns", Drill(pace: 14, rush: 14, reach: 3, blow: 0.1, beat: 20, range: 700, shot: 2.8, load: 62, flight: 4200, stray: 0.011, burst: 2, health: 9, weight: 10, gap: 26, men: 3, sight: 520,
                                     hides: 55, wide: 2.5, limber: 26, bars: (2, 1, 0, 0), deep: 1, worth: 140, heads: 16, long: 5.6, turn: 1.6, armour: 1.2, pierce: 3.3, low: 0.5,
                                     arm: .rifles, knows: row, craft: Craft.fieldGun.rawValue, missile: gun), part: 0.45),
        Sort("Medium Tanks", Drill(pace: 58, rush: 76, reach: 9, blow: 0.35, beat: 9, range: 540, shot: 2.2, load: 66, flight: 4200, stray: 0.014, burst: 4, health: 8, weight: 60, gap: 24, men: 5, sight: 400,
                                   hides: 140, wide: 3.6, limber: 34, bars: (2, 1, 0, 0), deep: 1, worth: 260, heads: 50, long: 7.9, turn: 1.7, swing: 1.6, armour: 2.6, pierce: 2.6,
                                   arm: .horse, knows: tracks, craft: Craft.mediumTank.rawValue, missile: gun), part: 0.55),
        Sort("Heavy Tanks", Drill(pace: 40, rush: 50, reach: 9, blow: 0.4, beat: 9, range: 640, shot: 3, load: 92, flight: 4200, stray: 0.011, burst: 5, health: 12, weight: 90, gap: 28, men: 3, sight: 420,
                                  hides: 150, wide: 4.5, limber: 24, bars: (2, 1, 0, 0), deep: 1, worth: 500, heads: 80, long: 9.2, turn: 1.4, swing: 1.0, armour: 3.4, pierce: 3.4,
                                  arm: .horse, knows: tracks, craft: Craft.heavyTank.rawValue, missile: gun), part: 0.2),
        Sort("Halftracks", Drill(pace: 60, rush: 74, reach: 7, blow: 0.2, beat: 9, range: 380, shot: 0.5, load: 30, flight: 2600, stray: 0.035, health: 6.5, weight: 40, gap: 20, men: 4, sight: 420,
                                 hides: 130, wide: 2.75, limber: 40, bars: (2, 1, 0, 0), deep: 1, worth: 160, heads: 36, long: 7.7, turn: 1.3, swing: 2.2, armour: 1.7, pierce: 0.5, rounds: 8,
                                 arm: .horse, knows: tracks, craft: Craft.halftrack.rawValue, missile: bullet), part: 0.25),
        Sort("Howitzers", Drill(pace: 14, rush: 14, reach: 3, blow: 0.1, beat: 12, range: 1500, shot: 1.4, load: 96, flight: 1100, stray: 0.022, burst: 10, health: 8, weight: 16, gap: 26, men: 4, sight: 260,
                                hides: 70, wide: 3.1, limber: 20, bars: (2, 1, 0, 0), deep: 1, worth: 150, heads: 16, long: 9.4, turn: 1.2, armour: 0.9, pierce: 1.6,
                                arm: .guns, knows: row, craft: Craft.howitzer.rawValue, missile: shell), part: 0.7),
        Sort("Rocket Trucks", Drill(pace: 40, rush: 40, reach: 3, blow: 0.1, beat: 12, range: 1300, shot: 0.42, load: 700, flight: 900, stray: 0.055, burst: 9, health: 5, weight: 30, gap: 26, men: 3, sight: 260,
                                    hides: 90, wide: 3.2, limber: 40, bars: (2, 1, 0, 0), deep: 1, worth: 180, heads: 20, long: 10, turn: 1.0, armour: 0.9, pierce: 1.4, rounds: 16,
                                    arm: .guns, knows: row, craft: Craft.rocketTruck.rawValue, missile: Missile.rocket.rawValue), part: 0.3),
        Sort("Scouts", Drill(pace: 30, rush: 42, reach: 5, blow: 0.25, beat: 20, range: 300, shot: 0.51, load: 22, flight: 2600, stray: 0.025, gap: 11, men: 10, sight: 620, hides: 34, limber: 140,
                             bars: (1.4, 0.6, 0, 0), worth: 19, heads: 16, low: 0.28, arm: .rangers, knows: open, missile: bullet, dress: Dress.rifle.rawValue)),
        Sort("Paratroops", Drill(pace: 30, rush: 42, reach: 5, blow: 0.5, beat: 14, health: 2.4, gap: 6, men: 12, sight: 300, hides: 18, limber: 140,
                                 bars: (0.78, 0.24, 0.24, 0.78), worth: 20, heads: 10, pierce: 1, low: 0.3, arm: .raiders, knows: open, dress: Dress.rifle.rawValue)),
    ], beats: [(0, 3, 1.2), (0, 4, 0.9), (0, 5, 1.2), (8, 3, 1), (9, 3, 1.5), (9, 4, 1.5), (9, 6, 3), (9, 7, 3)],
       usual: [(.foot, 0.38, 0.85), (.rifles, 0.17, 0.62), (.horse, 0.27, 0.47), (.guns, 0.13, 0.66), (.rangers, 0.05, 2.84)], phantoms: 3, raiders: 4, sting: 0.16, wild: 1.8)

    /// Missile teams that see first beat tanks, tanks and carriers beat foot in the open, guns and rockets beat whoever stays where he is.
    static let jets = Age(.jets, [
        Sort("Rifle Squad", Drill(pace: 22, rush: 38, reach: 6, blow: 0.3, beat: 24, range: 380, shot: 0.51, load: 16, flight: 2800, stray: 0.036, health: 1, gap: 8.5, men: 12, sight: 480, hides: 60,
                                  bars: (1.4, 0.6, 0, 0), deep: 2, worth: 27, heads: 30, armour: 0.4, pierce: 0.4, low: 0.2, rounds: 2, arm: .foot, knows: open, missile: bullet, dress: Dress.squad.rawValue)),
        Sort("Missile Teams", Drill(pace: 20, rush: 30, reach: 3, blow: 0.1, beat: 20, range: 980, shot: 4.2, load: 290, flight: 620, stray: 0.004, burst: 3, health: 1, gap: 20, men: 5, sight: 700, hides: 45,
                                    bars: (1.5, 0.42, 0.5, 1.0), deep: 1, worth: 66, heads: 16, armour: 0.4, pierce: 4.4, low: 0.28, arm: .rifles, knows: open, missile: Missile.steered.rawValue, dress: Dress.tube.rawValue)),
        Sort("Battle Tanks", Drill(pace: 74, rush: 98, reach: 9, blow: 0.4, beat: 8, range: 820, shot: 3.2, load: 96, flight: 4800, stray: 0.007, burst: 4, health: 14, weight: 90, gap: 30, men: 4, sight: 560,
                                   hides: 160, wide: 4.6, limber: 44, bars: (2, 1, 0, 0), deep: 1, worth: 540, heads: 90, long: 10, turn: 1.8, swing: 2.4, armour: 4, pierce: 4,
                                   arm: .horse, knows: tracks, craft: Craft.battleTank.rawValue, missile: gun), part: 0.55),
        Sort("Fighting Vehicles", Drill(pace: 72, rush: 90, reach: 8, blow: 0.3, beat: 8, range: 560, shot: 1.0, load: 60, flight: 3400, stray: 0.018, burst: 2, health: 10, weight: 60, gap: 26, men: 4, sight: 520,
                                        hides: 150, wide: 4.1, limber: 44, bars: (2, 1, 0, 0), deep: 1, worth: 290, heads: 60, long: 8.2, turn: 1.7, swing: 2.6, armour: 2.3, pierce: 2.1, rounds: 4,
                                        arm: .horse, knows: tracks, craft: Craft.fightingVehicle.rawValue, missile: gun), part: 0.25),
        Sort("Troop Carriers", Drill(pace: 70, rush: 86, reach: 8, blow: 0.25, beat: 8, range: 440, shot: 0.6, load: 28, flight: 2800, stray: 0.028, health: 7, weight: 40, gap: 22, men: 4, sight: 480,
                                     hides: 140, wide: 3.5, limber: 44, bars: (2, 1, 0, 0), deep: 1, worth: 190, heads: 50, long: 6.6, turn: 1.6, swing: 2.6, armour: 1.8, pierce: 0.9, rounds: 9,
                                     arm: .horse, knows: tracks, craft: Craft.troopCarrier.rawValue, missile: bullet), part: 0.2),
        Sort("Self-Propelled Guns", Drill(pace: 40, rush: 40, reach: 3, blow: 0.1, beat: 12, range: 1700, shot: 1.6, load: 112, flight: 1200, stray: 0.014, burst: 11, health: 11, weight: 40, gap: 28, men: 4, sight: 260,
                                hides: 80, wide: 4.1, limber: 30, bars: (2, 1, 0, 0), deep: 1, worth: 280, heads: 24, long: 8.5, turn: 1.5, swing: 1.2, armour: 1.6, pierce: 2.4,
                                arm: .guns, knows: row, craft: Craft.selfPropelledGun.rawValue, missile: shell), part: 0.65),
        Sort("Rocket Trucks", Drill(pace: 50, rush: 50, reach: 3, blow: 0.1, beat: 12, range: 1700, shot: 0.6, load: 760, flight: 1100, stray: 0.04, burst: 10, health: 7, weight: 40, gap: 28, men: 3, sight: 260,
                                    hides: 90, wide: 3.2, limber: 40, bars: (2, 1, 0, 0), deep: 1, worth: 330, heads: 24, long: 10, turn: 1.0, armour: 0.9, pierce: 2.2, rounds: 18,
                                    arm: .guns, knows: row, craft: Craft.rocketTruck.rawValue, missile: Missile.rocket.rawValue), part: 0.35),
        Sort("Scouts", Drill(pace: 32, rush: 44, reach: 5, blow: 0.25, beat: 20, range: 420, shot: 0.6, load: 26, flight: 2800, stray: 0.016, gap: 13, men: 6, sight: 780, hides: 30, limber: 140,
                             bars: (1.4, 0.6, 0, 0), worth: 44, heads: 28, armour: 0.3, pierce: 0.4, low: 0.24, arm: .rangers, knows: open, missile: bullet, dress: Dress.squad.rawValue)),
        Sort("Commandos", Drill(pace: 32, rush: 46, reach: 5, blow: 0.6, beat: 12, health: 2.6, gap: 6, men: 8, sight: 340, hides: 16, limber: 140,
                                bars: (0.78, 0.24, 0.24, 0.78), worth: 34, heads: 16, pierce: 1.5, low: 0.28, arm: .raiders, knows: open, dress: Dress.squad.rawValue)),
    ], beats: [(0, 2, 1), (0, 3, 1.2), (0, 4, 1.3), (8, 2, 2), (8, 5, 3), (8, 6, 3)],
       usual: [(.foot, 0.32, 0.99), (.rifles, 0.14, 1.48), (.horse, 0.36, 0.69), (.guns, 0.13, 0.67), (.rangers, 0.05, 1.58)], phantoms: 3, raiders: 4, sting: 0.2, wild: 1.8)

    /// Whoever is seen is hit: few men, far apart, and little four-winged things that look for whatever moves.
    static let drones = Age(.drones, [
        Sort("Squad", Drill(pace: 23, rush: 38, reach: 6, blow: 0.3, beat: 24, range: 400, shot: 0.56, load: 18, flight: 2800, stray: 0.034, health: 1.1, gap: 11, men: 6, sight: 520, hides: 50,
                            bars: (1.4, 0.6, 0, 0), deep: 1, worth: 56, heads: 60, armour: 0.5, pierce: 0.5, low: 0.17, rounds: 3, arm: .foot, knows: open, missile: bullet, dress: Dress.squad.rawValue)),
        Sort("Drone Team", Drill(pace: 20, rush: 30, reach: 3, blow: 0.1, beat: 20, range: 1300, shot: 3.2, load: 310, flight: 215, stray: 0.002, burst: 3, health: 1, gap: 14, men: 4, sight: 900, hides: 34,
                                 bars: (1.2, 0.42, 0.5, 1.0), deep: 1, worth: 88, heads: 24, armour: 0.4, pierce: 4.0, low: 0.24, arm: .rifles, knows: open, missile: Missile.copter.rawValue, dress: Dress.tube.rawValue)),
        Sort("Tanks", Drill(pace: 66, rush: 84, reach: 9, blow: 0.4, beat: 8, range: 860, shot: 3, load: 100, flight: 4800, stray: 0.007, burst: 4, health: 13, weight: 90, gap: 40, men: 2, sight: 560,
                            hides: 150, wide: 4.6, limber: 42, bars: (2, 1, 0, 0), deep: 1, worth: 800, heads: 250, long: 10, turn: 1.8, swing: 2.4, armour: 4.3, pierce: 4,
                            arm: .horse, knows: tracks, craft: Craft.cagedTank.rawValue, missile: gun), part: 0.4),
        Sort("Fighting Vehicles", Drill(pace: 70, rush: 88, reach: 8, blow: 0.3, beat: 8, range: 580, shot: 1.0, load: 58, flight: 3400, stray: 0.016, burst: 2, health: 13, weight: 60, gap: 34, men: 3, sight: 540,
                                        hides: 140, wide: 4.1, limber: 44, bars: (2, 1, 0, 0), deep: 1, worth: 420, heads: 160, long: 8.2, turn: 1.7, swing: 2.6, armour: 2.4, pierce: 2.1, rounds: 4,
                                        arm: .horse, knows: tracks, craft: Craft.fightingVehicle.rawValue, missile: gun), part: 0.6),
        Sort("Self-Propelled Guns", Drill(pace: 40, rush: 40, reach: 3, blow: 0.1, beat: 12, range: 1700, shot: 1.7, load: 150, flight: 1200, stray: 0.006, burst: 11, health: 12, weight: 40, gap: 34, men: 2, sight: 260,
                                hides: 70, wide: 4.1, limber: 30, bars: (2, 1, 0, 0), deep: 1, worth: 520, heads: 120, long: 8.5, turn: 1.5, swing: 1.2, armour: 1.6, pierce: 2.6,
                                arm: .guns, knows: row, craft: Craft.selfPropelledGun.rawValue, missile: shell)),
        Sort("Scouts", Drill(pace: 32, rush: 44, reach: 5, blow: 0.25, beat: 20, range: 440, shot: 0.6, load: 28, flight: 2800, stray: 0.012, gap: 16, men: 4, sight: 950, hides: 24, limber: 140,
                             bars: (1.4, 0.6, 0, 0), worth: 72, heads: 45, armour: 0.4, pierce: 0.5, low: 0.2, arm: .rangers, knows: open, missile: bullet, dress: Dress.squad.rawValue)),
        Sort("Ground Robots", Drill(pace: 36, rush: 52, reach: 6, blow: 1.2, beat: 14, health: 1.6, weight: 5, gap: 8, men: 5, sight: 300, hides: 14, wide: 1.5, limber: 60,
                                    bars: (1, 0.5, 0, 0), worth: 50, heads: 20, long: 2.25, turn: 2, armour: 0.9, pierce: 3, arm: .raiders, knows: open, craft: Craft.robot.rawValue)),
    ], beats: [(0, 2, 1), (0, 3, 1.2), (6, 2, 3), (6, 3, 3), (6, 4, 3)],
       usual: [(.foot, 0.37, 0.95), (.rifles, 0.2, 2.17), (.horse, 0.27, 0.87), (.guns, 0.11, 0.51), (.rangers, 0.05, 1.36)], phantoms: 0, raiders: 4, sting: 0.17, wild: 1.8)
}
