// The microscope's shaders, a library of their own (Microscope.metallib): cultures that grow by local rules alone, and the specks
// and the water they are seen through. Nothing here knows what a cell is.
#include <metal_stdlib>
using namespace metal;

#include "../Common/Color.metal"
#include "../Common/Light.metal"
#include "../Common/Random.metal"
#include "Common.metal"
#include "Specks.metal"
#include "Water.metal"
#include "Neural.metal"
#include "Dividing.metal"
#include "Soup.metal"
#include "../Passes/Capture.metal"
