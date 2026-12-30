// The battle's record layouts for BattleTests, built against Shaders/ at test time. Never part of the app's library.
#include "Battle/Battle.metal"

#define SIZE(T) int(sizeof(T))
#define AT(T, f) int(__builtin_offsetof(T, f))

// In BattleTests.layouts' order.
kernel void probeLayouts(device int* out [[buffer(0)]]) {
    const int v[] = {
        SIZE(Post), AT(Post, face), AT(Post, aim), AT(Post, around), AT(Post, files), AT(Post, gap), AT(Post, pace), AT(Post, side), AT(Post, kind), AT(Post, shape), AT(Post, flags),
        AT(Post, men), AT(Post, first), AT(Post, colours), AT(Post, orders),
        SIZE(Drill), AT(Drill, reach), AT(Drill, range), AT(Drill, flight), AT(Drill, burst), AT(Drill, weight), AT(Drill, gap), AT(Drill, hides),
        AT(Drill, wide), AT(Drill, bars), AT(Drill, round_), AT(Drill, long_), AT(Drill, pole), AT(Drill, arm), AT(Drill, missile),
        SIZE(Rules), AT(Rules, cells), AT(Rules, n), AT(Rules, seed), AT(Rules, shots), AT(Rules, bursts), AT(Rules, units), AT(Rules, fear), AT(Rules, shove), AT(Rules, wrath), AT(Rules, shock), AT(Rules, squares), AT(Rules, goals), AT(Rules, open), AT(Rules, kinds), AT(Rules, rigs), AT(Rules, works), AT(Rules, tinder),
        SIZE(Look), AT(Look, span), AT(Look, out), AT(Look, line), AT(Look, part), AT(Look, time), AT(Look, dawn), AT(Look, dusk), AT(Look, headroom), AT(Look, encoded), AT(Look, n), AT(Look, optic), AT(Look, sun), AT(Look, metre), AT(Look, sunward), AT(Look, warm), AT(Look, dark),
        SIZE(Shot), AT(Shot, to), AT(Shot, born), AT(Shot, lands), AT(Shot, side), AT(Shot, burst),
        SIZE(Tree), AT(Tree, size), AT(Tree, shade),
        SIZE(Letter), AT(Letter, from), AT(Letter, ink),
        SIZE(Piece), AT(Piece, head), AT(Piece, aim), AT(Piece, lift), AT(Piece, harm), AT(Piece, craft), AT(Piece, flags),
        SIZE(Wisp), AT(Wisp, lift), AT(Wisp, born), AT(Wisp, kind), AT(Wisp, seed), SIZE(Tuft), AT(Tuft, lift), AT(Tuft, size), AT(Tuft, side),
        SIZE(Falling), AT(Falling, head), AT(Falling, lift), AT(Falling, size), AT(Falling, kind),
        SIZE(FleetWater), AT(FleetWater, clock), AT(FleetWater, cells), AT(FleetWater, metre), SIZE(FleetStern), AT(FleetStern, born), AT(FleetStern, mark), AT(FleetStern, seen), SIZE(FleetWash), AT(FleetWash, force),
        SIZE(FleetDart), AT(FleetDart, born), AT(FleetDart, kind), SIZE(FleetPuff), AT(FleetPuff, born), AT(FleetPuff, kind),
        SIZE(FleetBang), AT(FleetBang, born), AT(FleetBang, kind), SIZE(FleetWreck), AT(FleetWreck, born), AT(FleetWreck, long_), int(FLEET_MARKS),
        SIZE(CraftPoint), AT(CraftPoint, across), SIZE(CraftPart), AT(CraftPart, ink), AT(CraftPart, low), AT(CraftPart, anchor), AT(CraftPart, seed), SIZE(CraftNode), AT(CraftNode, pivot), AT(CraftNode, shift), AT(CraftNode, hangs), SIZE(CraftStuff),
        SIZE(Country), AT(Country, roof), AT(Country, farms), AT(Country, fir), AT(Country, scrub), AT(Country, bottom), AT(Country, paved), AT(Country, under), AT(Country, aloft), SIZE(Roof), AT(Roof, half_), AT(Roof, high), SIZE(Mark), AT(Mark, width), AT(Mark, kind),
        SIZE(FrontSpan), AT(FrontSpan, width), AT(FrontSpan, stands), AT(FrontSpan, since), AT(FrontSpan, kind), AT(FrontSpan, side), SIZE(FrontHouse), AT(FrontHouse, half_), AT(FrontHouse, height), AT(FrontHouse, since), AT(FrontHouse, roof), AT(FrontHouse, side), AT(FrontHouse, light),
        SIZE(FrontPlot), AT(FrontPlot, kind), AT(FrontPlot, tone), SIZE(FrontCoat), AT(FrontCoat, layer), SIZE(FrontFlare), AT(FrontFlare, lit), AT(FrontFlare, side), SIZE(FrontCloud), AT(FrontCloud, wide), AT(FrontCloud, thick),
        SIZE(EveHour), AT(EveHour, now), SIZE(EveFate), AT(EveFate, torch), SIZE(EveStroke), AT(EveStroke, ink), int(CAMPFIRE), int(CAMPED),
        SIZE(RaidView), AT(RaidView, survey), AT(RaidView, goal), AT(RaidView, prize),
        SIZE(RaidLine), AT(RaidLine, found), AT(RaidLine, kind), AT(RaidLine, ink),
        SIZE(RaidMan), AT(RaidMan, stride), AT(RaidMan, notice), AT(RaidMan, side), AT(RaidMan, flags),
        SIZE(RaidPoint), AT(RaidPoint, ink), SIZE(RaidTrace), AT(RaidTrace, kind), AT(RaidTrace, spare),
        SIZE(Burst), AT(Burst, size), AT(Burst, born), AT(Burst, kind),
        SIZE(Rig), SIZE(Crew), SIZE(Soldier), SIZE(Figure), SIZE(Sense), SIZE(Burst), SIZE(Grave), SIZE(Guise), SIZE(Colours), SIZE(Bearer), int(TRAIL), int(BURST_TICKS),
        int(DIN_ACROSS), int(DIN_DOWN), int(DIN_COUNTS), int(DIN_FIRED), int(DIN_MOVING), int(DIN_SPEED), int(DIN_HAND), int(DIN_BURSTS), int(DIN_FLIGHT), int(DIN_LANDED),
    };
    for (uint i = 0; i < sizeof(v) / sizeof(int); i++) out[i] = v[i];
}
