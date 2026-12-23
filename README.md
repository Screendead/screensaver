# STRATA

[![CI](https://github.com/Screendead/screensaver/actions/workflows/ci.yml/badge.svg?branch=master)](https://github.com/Screendead/screensaver/actions/workflows/ci.yml)
![coverage](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/Screendead/screensaver/badges/coverage.json)

Coverage counts the Swift code in `Sources/` only. The Metal shader is covered by `tools/golden.sh`, not by this number.

A generative screensaver for macOS. An endless, slow flight over Perlin-noise terrain built from exact unit voxels. Each one-voxel step of the smooth noise field is a contour line, and the piece lights those contour lines through a full day. It runs through golden and blue hour, midday, and a moonlit night.

Everything is procedural, including terrain, mesas and arches, rock strata, water, stepped voxel clouds, sky, stars and the blocky moon. Nothing is loaded from disk except the compiled shader.

## The microscope

A second scene, chosen from the menu bar item (Scene: Flight, Microscope or Take Turns; Slide pins one culture). It is a look down a microscope at life that nobody drew: each slide runs a compute shader of local rules, and cells, nuclei, membranes and division are what the rules turn out to do. No code holds a cell, a size or a rule to divide. Everything is flat line art on black: a line is a contour, the places where matter crosses one fixed density, as a line on the voxel terrain is one of its heights. Every line closes on itself: where two families press together each keeps an outline of its own, with a hairline of black between them.

- **Wild Culture.** A fluid in which every speck carries the weights of a small recurrent neural network, inherited with errors. The network says where to go and when to fire; a firing patch contracts, feeds faster and shows as a brighter fill. Food wells up in drifting pools of open water, so a body feeds through its surface, and strains that find food and hold together are the ones still there. Every forty seconds a stranger with a random network germinates in the emptiest water.
- **Dividing Cells.** Three chemicals that react and diffuse, their rates inherited with errors. Spots of the living one swell, split their nuclei and pinch in two.
- **Primordial Soup.** Tens of thousands of molecules with inherited attractions, which gather into bodies with a skin and a core. Each is drawn as a speck, so a body is a stipple that streams.

An operator moves the view: it surveys the whole world twice a second, moves in on something worth watching, follows it, and now and then pulls back. Every display looks at the same dish through an operator of its own. Each start is a new world with its own palette, and the slide changes every twenty minutes. Colour is inherited, drifts and now and then leaps; a body has one, that of its core, so a colour spreading is a family winning; in the soup it is also how molecules tell kin from prey.

## How it runs

`install.sh` builds the app, copies it to `~/Applications/VoxelReverie.app` and registers a login agent (`com.jacklusher.voxelreverie`). The agent watches HID idle time:

- After 30 s with no input, it fades in fullscreen on every display.
- It doesn't start while something holds a display-sleep assertion. Video players, calls and presentations all do that.
- It doesn't start while the screen is locked or the displays are asleep.
- Any mouse or keyboard input dismisses it within a frame or two.
- B instead files a bug report: the last 6 to 8 s of the first screen as video, the camera, clock and GPU time for the last 10 s, and replay commands, in `~/Library/Application Support/STRATA/Bug Reports/<date>/`. A window then asks what you saw (Return saves `note.txt`, Esc skips). The menu bar item's "Bug Reports…" opens the folder.
- It never keeps the display awake. Your normal display-sleep and lock settings still apply, and it gets out of the way when the display sleeps or the system screensaver starts.
- On battery or in Low Power Mode it renders at a lower scale and 30 fps.
- On EDR-capable displays, highlights extend into HDR headroom: lit step lips, sun glitter on water, the sun, the moon and bright stars. Headroom is capped at 4x.

It replaces the system screensaver. If you like, set System Settings › Lock Screen › "Start Screen Saver when inactive" to Never, so the two don't compete.

```sh
./install.sh      # build + install + start the agent
./uninstall.sh    # stop the agent and move the app to the Bin
```

## Flags

| Flag | Meaning |
| --- | --- |
| `--preview` | Show immediately; exits on input |
| `--duration N` | Preview: exit after N seconds |
| `--idle N` | Idle threshold in seconds; overrides the menu's setting (default 30) |
| `--menu` | Run the menu bar item (the installed second agent) |
| `--nodither` | Flat quantised colour, no ordered-dither pattern |
| `--seed N` | Fixed world seed (default: random per activation) |
| `--speed X` | Time multiplier (soak testing). Snapshots honour it too: `--times 60 --speed 20` simulates 1200 s |
| `--battery` | Force the battery-quality path |
| `--biome N` | Pin the biome, by number (1 to 9) or name; 0 or unset: the seed's own |
| `--scene S` | `flight`, `microscope` or `both` (take turns); overrides the menu's choice |
| `--slide S` | The microscope's slide: `wild`, `dividing` or `soup`; unset, each world draws one |
| `--headroom X` | Snapshots: EDR headroom to render with (default 0, none) |
| `--serve path` | Serve `--screenshot` jobs on a Unix socket (what `tools/vrr` starts) |
| `--screenshot out.png --times 10,60 --size WxH --scale S` | Render offscreen PNGs after simulating to each time |
| `--phase P`, `--pitch R`, `--debug M` | Snapshot overrides: day phase (0 = sunrise), camera pitch, debug view |

Environment: `VR_TIMING=1` logs GPU frame times and world regeneration, and `VR_DEBUG=1` logs idle and activation decisions.
Snapshot test switches: `VR_MOTION=1` (with `VR_MOTION_FRAMES=n`, `VR_FRAMES=n`) advances the camera between frames and dumps them,
`VR_CHUNKED=1` updates the LOD rings a piece per frame as live, `VR_COARSE_FULL=1` rebuilds them whole every frame,
`VR_LODSHIFT=v` moves the rings' centre v voxels ahead of the camera, `VR_POWER_FLIP=i` switches power source at frame i,
and `VR_PIECES=1` regenerates a map one timed command buffer per piece.
`VR_EXPOSURE=e` holds a bug report's recorded exposure, and `VR_BUGTEST=s` flies s seconds recording as the saver does, then
writes a report into `<screenshot>_reports/`. `VR_PATH=file` renders a recorded camera path frame by frame, and
`./bugclip.sh "<bug report folder>" [app] [out.mp4]` uses it to prove a fix: the report's clip over the same camera path
through the build, in one video.
Poses: `VR_START=x,z,yawDeg` starts the flight there, `VR_CAM=x,z,height,yawDeg,pitchDeg[,abs[,rollDeg]]` holds the camera at a
point (`abs`: 1 for an absolute height), `VR_SHOW=kind,distance,height,bearing[,rank]` holds it on the rank-th nearest site of a kind.
Caves: `VR_CAVES=r` lists the caves within r of each new map's centre (and counts the lowland ones), `VR_CAVE=distance,height,bearing[,rank[,which]]` holds the
camera on the rank-th nearest cave (which: 1 lived-in, 2 big and seen clear, 3 grottoes), `VR_DOLLY=v` moves a held camera v voxels
a frame along its heading (approaches across the rings), and `VR_NOCAVES=1` leaves the cave table empty (renders as before caves).
Listings and soaks: `VR_SITES=1` logs each new map's giants and sites (`3`: and each site's parts), `VR_TOWERS=n` and `VR_ISLES=n` list the
towers and the islands near the start, `VR_ISLE_FIELD=1` swaps island country for the test field (`2`: no islands), `VR_FLIGHT=min` flies the
autopilot that long logging it (`VR_FTRACE=1`: every 0.25 s), `VR_POPLOG=1` logs birds that appear or vanish in view, `VR_BIRDTRACE=1` logs
the flocks each second, `VR_BIRDTEST=d` and `VR_MURMUR=d` replace the flocks with a test pattern or a murmuration d ahead,
`VR_BENCH=n` times n still frames, and `VR_PROFILE=<name>` turns off a render stage for bisecting (names in `Knobs.swift`).
Live frame times are measured at `--size 3456x2234 --scale 1`: the scene renders on the 864-cell dither grid, so scale 1 is the AC live size.

## Layout

- `Package.swift`: three SwiftPM targets and two test targets, built by `make` (`swift build -c release`); `make test` runs `swift test` and `tools/golden.sh`.
- `Sources/StrataCore/`: everything without Metal or AppKit, unit-tested in `tests/StrataCoreTests/` (`Support/` flies the camera and the birds over a synthetic world).
  - `Camera/`: the valley- and ridge-following autopilot, its shot director, placement and terrain sampling.
  - `Wildlife/`: the flocks (species, spawning, flight, upload), `Sight` (what a frame can show of a bird) and `PopLog`.
  - `World/`: `Terrain` (the shown map's CPU copy and what stands on it), `FarHeights`, the map's table layouts and decoders, `Provinces`, sites, giants and towers.
  - `Islands/`: floating islands' records, bounds and shading table. `Sky/`: the day clock and the key light. `Render/`: scene tiles.
  - `Microscope/`: the slides, and the operator who decides where to look (`Survey`, what a look at the whole world tells it).
  - `Config/`: command-line `Settings`, the `Knobs` (every VR_* switch), biomes. `Diagnostics/`: the event log. `Math/`: smoothstep.
- `Sources/Strata/`: the GPU and the app.
  - `GPU/`: the shader library and pipelines, and the uniform layouts the shader shares (`Frame`, `ShadowBake`, `VineBake`).
  - `World/`: the 1-voxel map (`World`: async double-buffered regeneration in pieces, landing a finished map), the LOD rings (`Clipmap`), towers and the giants' strands.
  - `Render/`: `Renderer` (simulation and frame setup) and its passes: bakes, scene, resolve and post, lamps, shadows, clouds, far heights, display.
  - `Microscope/`: the cultures (`Culture` and its three kinds, on a `Lab`), the `Dish` every display shares, and `Microscope`, one display's look at it.
  - `Snapshot/`: `--screenshot` runs and their test modes (poses, listings, the VR_FLIGHT soak, VR_PATH replay, PNG).
  - `App/`: the idle agent, power and lock probes, fullscreen windows, dismissal, prefs and the menu bar item. `BugReport/`: the B-key report. `Server/`: `--serve`.
- `Sources/voxelreverie/main.swift`: the executable's entry point.
- `Shaders/`: one Metal library. `Saver.metal` is its only translation unit and includes the rest in declaration order:
  `Common` (Frame, constants, function constants), `Noise`, `World` (climate, relief, towers, islands, caves), `Life` (trees,
  jungle, giants, vines, birds), `Sites` (hamlets, lamps), `Maps` (coarse rings, mips), `Trace` (the quadtree voxel DDA),
  `Surface`, `Shade`, `Light`, `Sky`, `Atmos` (fog, mist, smoke, sea of cloud), `Water`, and `Passes` (the scene, vine,
  mote, TAA, post and capture entry points).
- `Shaders/Microscope/`: a second library, `Microscope.metallib`, for the cultures and their line drawing, so neither scene's shaders weigh on the other's.
- `tests/StrataTests/`: the shader's contracts with the CPU (`Shader/`: probe kernels built against `Shaders/` at test time) and the bug report's `state.json` against `bugclip.sh`.
- `tools/golden.sh`: output regression check; renders a fixed set and compares sha256s with `tests/golden/manifest.sha256` (`tests/fixtures/golden_path.txt` is its recorded-path replay).
- `tools/microscope/`: the workbench (`make culture`), which grows the saver's own cultures offline: stills, contact sheets over a number or a seed, clips, hour-long soaks with a census, division counts and frame times.
- `tools/`: `vrgpu` (the shared GPU lock) and `vrr` (the warm render server), the render sets `render.sh` and `golden.sh`, `mutants.py` (shows each unit test bites), `lint.sh` (unused shader code, `make lint`); `perf/` GPU and battery timing (`bench.sh`, `soak.sh`, `powersoak`); `frames/` measures and stacks rendered frame sequences; `sky/` mirrors the sky clock (VR_PATH files, the meteor schedule).
