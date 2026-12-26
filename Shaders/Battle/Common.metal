// The numbers of Arm, Shape and Post's flags, and the records Drill and Post, as Sources/StrataCore/Battle/Arms.swift has them.
constant uint FOOT = 0, RIFLES = 1, HORSE = 2, GUNS = 3, RANGERS = 4;
constant uint COLUMN = 0, WEDGE = 3, RING = 4, LOOSE = 5;
constant uint CHARGE = 1, HOLD_FIRE = 2, HIDDEN = 4, PHANTOM = 8, BEATEN = 16, VICTOR = 32, CUT = 64, BESET = 128, ABOARD = 512, LEVEL = 1024, SCREENED = 2048, HEMMED = 4096;
// A sort of troops: one row to each its age has. Which of the six arms it is, a soldier finds here; what he, his figure and his shots carry is its number, his kind.
struct Drill {
    float pace, rush, reach, blow, beat, range, shot, load, flight, stray, burst, health, weight, gap, men, sight, hides, wide, limber;
    packed_float4 bars;
    float round_, deep, worth, heads;
    float long_, turn, swing, armour, pierce, low, rounds, pole;
    uint arm, knows, craft, missile, dress;
};
// Whether what they shoot is loosed or thrown, without fire or smoke.
static inline bool quiet(constant Drill& d) { return (d.missile >= 1 && d.missile <= 4) || d.missile == 10; }
// orders is for the soldiers alone (Battle.orders): 1 if the unit dresses its ranks in this tick; how much of it is lost, and how much of it
// runs, each of 127; the unit its men shoot at, counted from 1; and how much of it has a foe within reach, of 127.
struct Post { float2 at, face, aim; float around, files, gap, pace; uint side, kind, shape, flags, men, first, colours, orders; };
// kind: which sort of troops, from bit 8 which arm that is, and whether in camp it stands in lines, as horses and whatever has wheels do.
constant uint PARKS = 4096;
static inline uint armAt(const Post p) { return (p.kind >> 8) & 7; }
static inline float lostOf(uint orders) { return ((orders >> 1) & 127) / 127.0; }
static inline float runningOf(uint orders) { return ((orders >> 8) & 127) / 127.0; }
static inline uint targetOf(uint orders) { return (orders >> 15) & 1023; }
static inline float engagedOf(uint orders) { return (orders >> 25) / 127.0; }

// What every kernel of a battle is told (Battle.Rules).
struct Rules {
    float2 size;                    // the field, in units
    int2 cells;                     // the grid men are sorted on, CELL units each
    uint n, seed;                   // ticks since the battle began
    uint shots, bursts;             // room for shots in flight, and for bursts in a tick
    uint units;
    float fear, calm, dread;        // how fast nerve goes as foes crowd in, how fast it comes back, how catching a rout is
    float shove, blast, wrath;      // how hard men push apart, how far a burst throws them, how much a charge adds to a blow
    float shock, cut;               // what a burst close by does to nerve, and a second cut off from home
    int2 squares, goals;            // the staff's squares, and the goals the roads lead to (Paths.swift)
    uint open;                      // nothing on the field stops a man, and there are no roads
    float pace;                     // ticks in a second of whoever looks on
    uint kinds;                     // sorts of troops there are, sixteen at most
    uint rigs;                      // bodies there are, wrecks and all (Rigs.metal)
    uint works;                     // something is built on the field (Works.metal)
    uint tinder;                    // whoever is on the field minds a fire, and so whatever falls and goes up burns where it lies
};
constant float CELL = 4, DT = 1.0 / 30;
// Fire (Blaze.metal) is kept by cells of so many units, and one that burns hotter than this nobody walks into.
constant float HEARTH = 8, AFIRE = 0.04;
constant uint TRAIL = 32;
constant float STRIDE = 6;
constant uint BURST_TICKS = 64;     // for how long a burst is kept to be drawn

// A man. 48 bytes.
struct Soldier {
    float2 at, step;                // where he stands, and how far he came in the last tick
    float2 speed;                   // units a second
    float health, nerve;            // each 1 when whole
    uint unit, rank;                // his place in his unit, counted from its front
    uint wait;                      // ticks until he can strike again, and from bit 8 the way he is going (Move.metal)
    uint mood;                      // LIVING, BROKEN, his side and kind, the ticks left of a flash and of a wound, and from bit 24 who he is
};
constant uint LIVING = 1, BROKEN = 2;
static inline uint sideOf(uint mood) { return (mood >> 2) & 7; }
// The fourth bit of a kind lies apart, here and wherever else it is packed.
static inline uint kindOf(uint mood) { return ((mood >> 5) & 7) | ((mood >> 12) & 8); }
static inline uint kindBits(uint kind) { return (kind & 7) << 5 | (kind & 8) << 12; }
static inline uint flashOf(uint mood) { return (mood >> 8) & 127; }
static inline uint hurtOf(uint mood) { return (mood >> 16) & 255; }
static inline uint selfOf(uint mood) { return mood >> 24; }
// The moment within a tick, 0 to 1, that is a man's own (his unit, and from bit 0 to 9 his rank): he is seen to strike and to fire then, and what
// he fired comes down then. Or all that is done in a tick would be seen at once.
static inline float momentOf(uint who) { return rand3(uint3((who >> 10) & 1023, who & 1023, 3)).z; }

// A man as those near him see him. 16 bytes.
struct Figure { float2 at; half2 speed; uint tag; };                // tag: his unit, kind, side, whose man he seems, and what follows
constant uint RUNS = 1 << 19, UNREAL = 1 << 20, UNSEEN = 1 << 21, BRACED = 1 << 22, COVERT = 1 << 23;
static inline uint unitIn(uint tag) { return tag & 1023; }
static inline uint kindIn(uint tag) { return ((tag >> 10) & 7) | ((tag >> 12) & 8); }
static inline uint sideIn(uint tag) { return (tag >> 13) & 3; }
// Whether one man takes another for an enemy. A man in false colours is no enemy of theirs until he charges.
static inline bool against(uint a, uint b) { return sideIn(a) != sideIn(b) && sideIn(a) != ((b >> 16) & 7) && !(a & COVERT); }

// What he sees about him. near: how far the foe he minds is, one who runs only if no other is at hand; did: 1 struck, 2 fired, and from bit 2 the weight of foes he runs into.
struct Sense { float2 push, foe; half2 thrown; float near; ushort friends, foes, fleeing, did; };

// A shot or a shell on its way.
// side: also his kind, from bit 2, from bit 5 who fired, and from bit 26 what it is (Rigs.metal); burst: 0, or the units it bursts over, with 1024 for each kind;
// from bit 13 how often it has still to bound, and from bit 16 the body it is meant for, counted from 1.
struct Shot { float2 from, to; uint born, lands, side, burst; };
static inline uint kindBy(uint side) { return ((side >> 2) & 7) | ((side >> 22) & 8); }
static inline uint blastOf(uint burst) { return (burst >> 10) & 7; }
// A burst. 32 bytes. kind: from bit 8 whose troops fired it, counted from 1.
struct Burst { float2 at; float size, hurt; uint born, side, seed, kind; };
struct Grave { float2 at; uint born, side; };        // side: 256 with it for a gun
constant uint GUN_LOST = 256;

static inline uint cellOf(float2 at, constant Rules& r) {
    const int2 c = clamp(int2(at / CELL), int2(0), r.cells - 1);
    return uint(c.y * r.cells.x + c.x);
}
constexpr sampler ground(filter::linear, address::clamp_to_edge);
