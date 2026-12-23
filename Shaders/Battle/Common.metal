// The numbers of Arm, Shape and Post's flags, and the records Drill and Post, as Sources/StrataCore/Battle/Arms.swift has them.
constant uint FOOT = 0, RIFLES = 1, HORSE = 2, GUNS = 3, RANGERS = 4;
constant uint COLUMN = 0, WEDGE = 3, RING = 4, LOOSE = 5;
constant uint CHARGE = 1, HOLD_FIRE = 2, HIDDEN = 4, PHANTOM = 8, BEATEN = 16, VICTOR = 32;
struct Drill { float pace, rush, reach, blow, beat, range, shot, load, flight, stray, burst, health, weight, gap, men, sight, hides; };
struct Post { float2 at, face, aim; float around, files, gap, pace; uint side, arm, shape, flags, men, first, colours, spare; };

// What every kernel of a battle is told (Battle.Rules).
struct Rules {
    float2 size;                    // the field, in units
    int2 cells;                     // the grid men are sorted on, CELL units each
    uint n, seed;                   // ticks since the battle began
    uint shots, bursts;             // room for shots in flight, and for bursts in a tick
    uint units;
    float fear, calm, dread;        // how fast nerve goes as foes crowd in, how fast it comes back, how catching a rout is
    float shove, blast, wrath;      // how hard men push apart, how far a burst throws them, how much a charge adds to a blow
};
constant float CELL = 4, DT = 1.0 / 30;
constant uint TRAIL = 32;
constant float STRIDE = 6;
constant uint BURST_TICKS = 64;     // for how long a burst is kept to be drawn

// A man. 48 bytes.
struct Soldier {
    float2 at, step;                // where he stands, and how far he came in the last tick
    float2 speed;                   // units a second
    float health, nerve;            // each 1 when whole
    uint unit, rank;                // his place in his unit, counted from its front
    uint wait;                      // ticks until he can strike again
    uint mood;                      // LIVING, BROKEN, his side and arm, and the ticks left of a flash and of a wound
};
constant uint LIVING = 1, BROKEN = 2;
static inline uint sideOf(uint mood) { return (mood >> 2) & 7; }
static inline uint armOf(uint mood) { return (mood >> 5) & 7; }
static inline uint flashOf(uint mood) { return (mood >> 8) & 255; }
static inline uint hurtOf(uint mood) { return (mood >> 16) & 255; }

// What he sees about him.
struct Sense { float2 push, foe; float near; ushort friends, foes, fleeing, did; };   // near: how far the foe is; did: 1 struck, 2 fired

// A shot or a shell on its way.
struct Shot { float2 from, to; uint born, lands, side, burst; };    // burst: 0, or the units it bursts over, with 1024 for each kind
// A burst. 32 bytes.
struct Burst { float2 at; float size, hurt; uint born, side, seed, kind; };
struct Grave { float2 at; uint born, side; };

static inline uint cellOf(float2 at, constant Rules& r) {
    const int2 c = clamp(int2(at / CELL), int2(0), r.cells - 1);
    return uint(c.y * r.cells.x + c.x);
}
constexpr sampler ground(filter::linear, address::clamp_to_edge);
