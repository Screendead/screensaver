extension Age {
    /// Stands in for the ages of the machine gun until their own armies are made.
    static let interim = Age(
        [
            Sort("Rifles", Drill(pace: 17, rush: 32, reach: 2.6, blow: 0.05, beat: 18, range: 300, shot: 0.6, load: 90, flight: 3000, stray: 0.05, gap: 3.2, men: 100, sight: 330, hides: 60, bars: (0.44, 0.44, 0, 0), round: 0.4, deep: 5, worth: 4, heads: 4, arm: .foot, knows: shapes(.column, .line, .loose))),
            Sort("Machine guns", Drill(pace: 15, rush: 24, reach: 2.2, blow: 0.03, beat: 20, range: 480, shot: 0.6, load: 9, flight: 3000, stray: 0.04, gap: 6, men: 10, sight: 380, hides: 40, bars: (0.9, 0.27, 0, 0), deep: 2, worth: 34, heads: 40, arm: .rifles, knows: shapes(.line, .loose))),
            Sort("Tanks", Drill(pace: 13, rush: 17, reach: 5, blow: 0.6, beat: 14, range: 260, shot: 0.5, load: 14, flight: 3000, stray: 0.05, health: 30, weight: 40, gap: 34, men: 3, sight: 260, hides: 160, wide: 5, limber: 20, bars: (4, 2, 0, 0), deep: 1, worth: 130, heads: 100, arm: .horse, knows: shapes(.line, .column))),
            Sort("Howitzers", Drill(pace: 8, rush: 8, reach: 2, blow: 0.02, beat: 12, range: 1500, shot: 1.6, load: 110, flight: 900, stray: 0.03, burst: 9, health: 1.5, weight: 8, gap: 25, men: 5, sight: 200, hides: 60, wide: 2.2, limber: 30, bars: (2.4, 0.5, 0.5, 1.4), deep: 1, worth: 75, heads: 80, arm: .guns, knows: shapes(.line))),
            Sort("Storm troops", Drill(pace: 24, rush: 42, reach: 3, blow: 0.12, beat: 15, range: 120, shot: 0.6, load: 40, flight: 3000, stray: 0.05, health: 1.3, gap: 4.5, men: 40, sight: 330, hides: 26, limber: 140, bars: (0.5, 0.5, 0, 0), worth: 6, heads: 8, arm: .rangers, knows: shapes(.loose))),
        ],
        versus: [], odds: [], usual: [(.foot, 0.55, 1), (.rifles, 0.17, 1), (.horse, 0.06, 1), (.guns, 0.12, 1.3), (.rangers, 0.06, 1.5)], phantoms: 0, raiders: 0)
}
