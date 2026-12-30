// The powder's shaders, a library of their own (Powder.metallib): balls of dry pigment that burst where they meet, millions of grains
// of it, and the air they push about and are carried by.
#include <metal_stdlib>
using namespace metal;

#include "../Common/Color.metal"
#include "../Common/Pressed.metal"
#include "Common.metal"
#include "Air.metal"
#include "Light.metal"
#include "Grains.metal"
#include "Develop.metal"
#include "../Passes/Capture.metal"
