// The battle's shaders, a library of their own (Battle.metallib): every soldier's life, and the board he is seen on.
#include <metal_stdlib>
using namespace metal;

// This file is compiled twice (Makefile): BattleCamera.metallib with CAMERA defined, for the satellite's picture, and Battle.metallib for all else. What only a camera sees hangs on FED,
// never on v.optic alone: a compiler that finds one more term beside a sum takes the sum in another order, and the map and the thermal picture are to stay what they are to the last bit.
#ifdef CAMERA
constant bool FED = true;
#else
constant bool FED = false;
#endif

#include "../Common/Color.metal"
#include "../Common/Light.metal"
#include "../Common/Random.metal"
#include "Common.metal"
#include "EveCamp.metal"
#include "Ranks.metal"
#include "Works.metal"
#include "Look.metal"
#include "Optic.metal"
#include "Lettering.metal"
#include "Ground.metal"
#include "Cinders.metal"
#include "Fronts.metal"
#include "Rigs.metal"
#include "Fight.metal"
#include "Move.metal"
#include "Din.metal"
#include "Blaze.metal"
#include "Blast.metal"
#include "Environs.metal"
#include "Scape.metal"
#include "Feed.metal"
#include "Dress.metal"
#include "Guise.metal"
#include "Troop.metal"
#include "Entry.metal"
#include "Reek.metal"
#include "Banner.metal"
#include "Plan.metal"
#include "Veil.metal"
#include "Craft.metal"
#include "Skies.metal"
#include "Works.metal"
#include "Board.metal"
#include "Legend.metal"
#include "Overlay.metal"
#include "FleetSea.metal"
#include "Fleet.metal"
#include "Eve.metal"
#include "Raid.metal"
#include "../Passes/Capture.metal"
