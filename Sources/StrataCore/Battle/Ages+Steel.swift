/// The ages of bronze, iron and steel. What an army is worth is reckoned in the foot of the age of powder: an age that sent fewer men has each of them count for more.
extension Age {
    private static let ranks = shapes(.column, .line, .block, .wedge, .ring), bows = shapes(.line, .loose), riders = shapes(.line, .wedge, .block), open = shapes(.loose), row = shapes(.line)

    /// Spears stop chariots, chariots ride down slingers and bowmen, bowmen shoot down axes; the guard's bows outrange everybody.
    static let bronze = Age(.bronze, [
        Sort("Spearmen", Drill(pace: 19, rush: 29, reach: 3.2, blow: 0.018, beat: 20, gap: 2.2, men: 300, bars: (0.44, 0.52, 0, 0), round: 0.2, deep: 8, worth: 1.7, heads: 1.7,
                               armour: 0.9, pole: 6, arm: .foot, knows: ranks, dress: Dress.tower.rawValue), part: 0.72),
        Sort("Axemen", Drill(pace: 24, rush: 42, reach: 2.4, blow: 0.029, beat: 17, gap: 2.7, men: 200, bars: (0.5, 0.4, 0, 0), round: 0.4, deep: 7, worth: 2.4, heads: 2.2,
                             armour: 0.2, arm: .foot, knows: ranks, dress: Dress.axe.rawValue), part: 0.28),
        Sort("Archers", Drill(pace: 22, rush: 30, reach: 2.0, blow: 0.011, beat: 20, range: 270, shot: 0.27, load: 76, flight: 470, stray: 0.055, health: 0.8, gap: 2.6, men: 220,
                              sight: 300, limber: 100, bars: (0.62, 0.27, 0, 0), worth: 2.1, heads: 2, arm: .rifles, knows: bows, missile: Missile.arrow.rawValue, dress: Dress.bow.rawValue)),
        Sort("Chariots", Drill(pace: 62, rush: 96, reach: 4.5, blow: 0.42, beat: 13, range: 130, shot: 0.4, load: 58, flight: 470, stray: 0.05, health: 5, weight: 9, gap: 15, men: 24,
                               sight: 280, hides: 110, wide: 2.3, limber: 70, bars: (1.6, 0.7, 0, 0), deep: 6, worth: 21, heads: 8, long: 5.2, turn: 1.1, armour: 0.4,
                               arm: .horse, knows: riders, craft: Craft.chariot.rawValue, missile: Missile.arrow.rawValue)),
        Sort("Bows of the Guard", Drill(pace: 17, rush: 22, reach: 2.2, blow: 0.02, beat: 18, range: 520, shot: 0.42, load: 92, flight: 520, stray: 0.05, health: 1, gap: 3, men: 84,
                                        sight: 300, hides: 60, limber: 90, bars: (0.7, 0.3, 0, 0), deep: 3, worth: 5.2, heads: 3, armour: 0.3, pierce: 0.4,
                                        arm: .guns, knows: row, missile: Missile.arrow.rawValue, dress: Dress.bow.rawValue)),
        Sort("Slingers", Drill(pace: 32, rush: 42, reach: 2.0, blow: 0.012, beat: 20, range: 190, shot: 0.24, load: 48, flight: 560, stray: 0.04, health: 0.8, gap: 5, men: 80,
                               sight: 340, hides: 32, limber: 140, bars: (0.44, 0.44, 0, 0), worth: 2, heads: 2, arm: .rangers, knows: open, missile: Missile.stone.rawValue, dress: Dress.sling.rawValue)),
        Sort("Torch Men", Drill(pace: 30, rush: 40, reach: 2.4, blow: 0.144, beat: 11, health: 2.4, gap: 3.0, men: 24, sight: 200, hides: 16, limber: 140,
                                bars: (0.78, 0.24, 0.24, 0.78), worth: 3, heads: 1.5, arm: .raiders, knows: open, dress: Dress.sling.rawValue)),
    ], beats: [(0, 3, 4.5), (1, 3, 1.8), (1, 0, 1.15), (3, 1, 1.5), (3, 2, 1.8), (3, 4, 1.8), (3, 5, 2), (3, 3, 0.7), (0, 2, 1.3), (1, 2, 1.5), (0, 5, 1.2), (1, 5, 1.3), (6, 4, 3)],
       usual: [(.foot, 0.57, 1.3), (.rifles, 0.21, 1.54), (.horse, 0.1, 0.84), (.guns, 0.08, 1.07), (.rangers, 0.04, 2.13)], phantoms: 4, raiders: 4, sting: 0.42)

    /// The legion's short swords get in among pikes once their front is broken; pikes stop whatever comes at them head on; elephants break into both, and slingers
    /// and bolts bring them down.
    static let antiquity = Age(.antiquity, [
        Sort("Legionaries", Drill(pace: 22, rush: 34, reach: 2.5, blow: 0.021, beat: 17, gap: 2.4, men: 480, bars: (0.44, 0.5, 0, 0), round: 0.1, deep: 6, worth: 1.1,
                                  armour: 1.1, arm: .foot, knows: ranks, dress: Dress.legion.rawValue), whose: 0),
        Sort("Phalanx", Drill(pace: 18, rush: 24, reach: 4.6, blow: 0.018, beat: 20, gap: 2.05, men: 512, bars: (0.42, 0.42, 0, 0), round: 0.4, deep: 16, worth: 1.02,
                              armour: 0.8, pole: 14, arm: .foot, knows: shapes(.column, .line, .block, .ring), dress: Dress.phalanx.rawValue), whose: 1),
        Sort("Archers", Drill(pace: 22, rush: 30, reach: 2.0, blow: 0.011, beat: 20, range: 280, shot: 0.26, load: 76, flight: 470, stray: 0.055, health: 0.8, gap: 2.4, men: 340,
                              sight: 300, limber: 100, bars: (0.62, 0.27, 0, 0), worth: 1.4, arm: .rifles, knows: bows, missile: Missile.arrow.rawValue, dress: Dress.bow.rawValue)),
        Sort("Horse", Drill(pace: 48, rush: 80, reach: 3.0, blow: 0.041, beat: 16, health: 1.7, weight: 3, gap: 3.6, men: 160, sight: 260, hides: 90, wide: 1.45, limber: 85,
                            bars: (1.02, 0.38, 0, 0), round: 0.36, worth: 2.8, armour: 0.3, pole: 6, arm: .horse, knows: riders, dress: Dress.rider.rawValue), part: 0.72),
        Sort("Elephants", Drill(pace: 33, rush: 54, reach: 5.5, blow: 0.8, beat: 18, range: 110, shot: 0.3, load: 46, flight: 470, stray: 0.05, health: 14, weight: 26, gap: 18, men: 9, sight: 260, hides: 130,
                                wide: 3, limber: 34, bars: (2, 1, 0, 0), deep: 1, worth: 52, heads: 20, long: 6.9, turn: 0.8, armour: 0.6, rounds: 3, arm: .horse, knows: shapes(.line, .wedge),
                                craft: Craft.elephant.rawValue, missile: Missile.arrow.rawValue), part: 0.28),
        Sort("Ballistae", Drill(pace: 15, rush: 15, reach: 2.4, blow: 0.03, beat: 12, range: 560, shot: 1.5, load: 104, flight: 900, stray: 0.022, health: 14, weight: 14, gap: 14, men: 10,
                                sight: 260, hides: 60, wide: 4, limber: 30, bars: (2, 1, 0, 0), deep: 1, worth: 44, heads: 5, long: 5, turn: 1.3, armour: 0.6, pierce: 2,
                                arm: .guns, knows: row, craft: Craft.ballista.rawValue, missile: Missile.bolt.rawValue), part: 0.6),
        Sort("Onagers", Drill(pace: 12, rush: 12, reach: 2.4, blow: 0.03, beat: 12, range: 660, shot: 1.5, load: 230, flight: 380, stray: 0.045, burst: 5, health: 20, weight: 20, gap: 20, men: 6,
                              sight: 260, hides: 60, wide: 3.75, limber: 26, bars: (2, 1, 0, 0), deep: 1, worth: 72, heads: 6, long: 7.5, turn: 1.2, armour: 0.6, pierce: 2,
                              arm: .guns, knows: row, craft: Craft.onager.rawValue, missile: Missile.boulder.rawValue), part: 0.4),
        Sort("Slingers", Drill(pace: 32, rush: 42, reach: 2.0, blow: 0.013, beat: 20, range: 190, shot: 0.26, load: 48, flight: 560, stray: 0.04, health: 0.8, gap: 5, men: 90,
                               sight: 340, hides: 32, limber: 140, bars: (0.44, 0.44, 0, 0), worth: 1.6, arm: .rangers, knows: open, missile: Missile.stone.rawValue, dress: Dress.sling.rawValue)),
        Sort("Infiltrators", Drill(pace: 30, rush: 40, reach: 2.4, blow: 0.144, beat: 11, health: 2.4, gap: 3.0, men: 24, sight: 200, hides: 16, limber: 140,
                                   bars: (0.78, 0.24, 0.24, 0.78), worth: 3, arm: .raiders, knows: open, dress: Dress.axe.rawValue)),
    ], beats: [(1, 3, 2.6), (0, 3, 1.4), (3, 0, 0.8), (3, 1, 0.7), (3, 2, 1.7), (3, 7, 1.7), (3, 5, 2), (3, 6, 2), (3, 3, 1.3), (0, 1, 1.05), (0, 2, 1.4), (1, 2, 1.2), (0, 7, 1.2), (1, 4, 6), (0, 4, 3),
               (8, 5, 3), (8, 6, 3), (4, 3, 1.5)],
       usual: [(.foot, 0.52, 0.72), (.rifles, 0.15, 0.8), (.horse, 0.2, 0.46), (.guns, 0.08, 1.27), (.rangers, 0.05, 2.66)], sting: 0.46)

    /// Pikes stop knights, longbows shoot down pikes, knights ride down whoever has neither pike nor ditch; men in plate walk through arrows, and crossbows go
    /// through plate. Trebuchets are for walls: no army brings one to a field (Siege.swift has them).
    static let medieval = Age(.medieval, [
        Sort("Men-at-Arms", Drill(pace: 19, rush: 30, reach: 2.7, blow: 0.031, beat: 19, gap: 2.6, men: 240, bars: (0.48, 0.48, 0, 0), round: 0.4, deep: 6, worth: 2.2, heads: 2.1,
                                  armour: 1.4, arm: .foot, knows: ranks, dress: Dress.plate.rawValue), part: 0.5),
        Sort("Pikes", Drill(pace: 18, rush: 26, reach: 4.6, blow: 0.021, beat: 20, gap: 2.1, men: 300, bars: (0.44, 0.44, 0, 0), round: 0.4, deep: 10, worth: 1.6, heads: 1.7,
                            armour: 0.4, pole: 13, arm: .foot, knows: ranks, dress: Dress.pike.rawValue), part: 0.5),
        Sort("Longbows", Drill(pace: 22, rush: 30, reach: 2.2, blow: 0.017, beat: 20, range: 360, shot: 0.28, load: 48, flight: 500, stray: 0.05, health: 0.9, gap: 2.8, men: 190,
                               sight: 380, limber: 100, bars: (0.62, 0.27, 0, 0), worth: 2.7, heads: 2.1, pierce: 0.5, arm: .rifles, knows: bows, missile: Missile.arrow.rawValue, dress: Dress.bow.rawValue), part: 0.62),
        Sort("Crossbows", Drill(pace: 19, rush: 26, reach: 2.2, blow: 0.016, beat: 20, range: 250, shot: 0.75, load: 130, flight: 800, stray: 0.04, health: 1.1, gap: 3.0, men: 160,
                                sight: 300, limber: 90, bars: (0.5, 0.62, 0, 0), worth: 2.8, heads: 2.1, armour: 0.6, pierce: 1.2, low: 0.6, arm: .rifles, knows: bows, missile: Missile.stone.rawValue, dress: Dress.crossbow.rawValue), part: 0.38),
        Sort("Knights", Drill(pace: 47, rush: 86, reach: 3.4, blow: 0.075, beat: 16, health: 2.2, weight: 4.5, gap: 4, men: 96, sight: 260, hides: 100, wide: 1.5, limber: 78,
                              bars: (1.15, 0.44, 0, 0), round: 0.3, worth: 5.4, heads: 4, armour: 1.5, pole: 9, arm: .horse, knows: riders, dress: Dress.knight.rawValue)),
        Sort("Trebuchets", Drill(pace: 8, rush: 8, reach: 2.4, blow: 0.03, beat: 12, range: 820, shot: 2.4, load: 300, flight: 300, stray: 0.035, burst: 8, health: 60, weight: 60, gap: 34, men: 3,
                                 sight: 300, hides: 90, wide: 8.4, limber: 12, bars: (3, 2, 0, 0), deep: 1, worth: 165, heads: 14, long: 18, turn: 1.2, armour: 0.8, pierce: 2,
                                 arm: .guns, knows: row, craft: Craft.trebuchet.rawValue, missile: Missile.boulder.rawValue), part: 0),
        Sort("Bombards", Drill(pace: 12, rush: 12, reach: 2.4, blow: 0.03, beat: 12, range: 560, shot: 1.8, load: 240, flight: 1300, stray: 0.05, burst: 5, health: 25, weight: 30, gap: 17, men: 5,
                               sight: 260, hides: 60, wide: 2.2, limber: 22, bars: (2, 1, 0, 0), deep: 1, worth: 88, heads: 8, long: 6.2, turn: 1.2, armour: 0.6, pierce: 2,
                               arm: .guns, knows: row, craft: Craft.bombard.rawValue, missile: Missile.shell.rawValue), part: 1),
        Sort("Light Horse", Drill(pace: 54, rush: 78, reach: 2.6, blow: 0.03, beat: 18, range: 95, shot: 0.3, load: 60, flight: 470, stray: 0.04, health: 1.4, weight: 2.4, gap: 6, men: 56,
                                  sight: 380, hides: 70, wide: 1.4, limber: 95, bars: (0.92, 0.34, 0, 0), round: 0.3, worth: 2.8, heads: 3, arm: .rangers, knows: open, missile: Missile.arrow.rawValue, dress: Dress.rider.rawValue)),
    ], beats: [(1, 4, 2.8), (0, 4, 1.2), (4, 0, 1.0), (4, 1, 0.6), (4, 2, 2), (4, 3, 1.8), (4, 7, 1.5), (4, 5, 2), (4, 6, 2), (0, 1, 1.3), (0, 2, 1.6), (0, 3, 1.4), (1, 2, 1.3), (1, 3, 1.2), (0, 7, 1.2), (1, 7, 1.6), (7, 2, 1.3), (7, 5, 1.6), (7, 6, 1.6)],
       usual: [(.foot, 0.47, 0.85), (.rifles, 0.26, 1.2), (.horse, 0.2, 0.47), (.guns, 0.03, 1.93), (.rangers, 0.04, 1.36)], phantoms: 4, sting: 0.43)
}
