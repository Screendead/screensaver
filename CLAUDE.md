# STRATA

A generative macOS screensaver (Swift + one Metal shader). README.md describes behaviour, flags and layout; HANDOFF.md says where things stand and what comes next.

## How work is done

CONSTITUTION.md (Jack, 2026-11-20): one owner per piece, finished impeccably with no oversight layers (machine-checkable finish lines and one fresh-context look are the owner's tools); the eye is the test, and tests guard only what it cannot see. `.claude/workflows/constitution-audit.js` brings the code back into line.

## Build

```sh
make            # builds build/VoxelReverie.app
./install.sh    # build, install to ~/Applications and (re)start the login agents
make test       # build, then the unit tests (swift test, under the GPU lock) and the golden renders (tools/golden.sh)
make battle     # the battlefield's workbench: build/battle/battle
make powder     # the powder's workbench: build/powder/powder
make glass      # the glass's workbench: build/glass/glass
make lint       # unused shader code (tools/lint.sh); F_FLAT and M_ROOF are known and kept
```

The unit tests are two targets in `tests/`: `StrataCoreTests` (the clock, autopilot, birds, settings and table decoders, flown over a synthetic world) and `StrataTests`, which builds `tests/StrataTests/Shader/ShaderProbes.metal` against `Shaders/` and checks the CPU's ports of shader functions, its constants and record layouts against the shader's own, and that `state.json` holds what `bugclip.sh` reads. A CPU mirror of the shader belongs in those tests; whether the picture is right is judged by eye, and golden only proves a refactor left it unchanged (CONSTITUTION.md: tests guard only what the eye cannot see).

Five views share the app: the flight (`Renderer`, `Shaders/Saver.metal`), the microscope (`Sources/Strata/Microscope`, `Shaders/Microscope/`, a metallib of its own), the battlefield (`Sources/Strata/Battle`, `Sources/StrataCore/Battle`, `Shaders/Battle/`, likewise), the powder (`Sources/Strata/Powder`, `Sources/StrataCore/Powder`, `Shaders/Powder/`, likewise) and the glass (`Sources/Strata/Glass`, `Sources/StrataCore/Glass`, `Shaders/Glass/`, likewise). Each comes back where it was (`Resume`): state that a view's next moment depends on belongs in what it puts away (`Voyage`, `Culture.living`, `Battle.living`, `Studio.Place`), and a setting belongs to one view, in its own part of the menu. In the microscope no code may know what a cell is: cells, colonies and division must come out of the local rules, and the drawing is a function of the fields. Its look is Jack's: pure black, vivid neon in real HDR, thousands of tiny sharp specks with trails, fast and messy, and water that stirs only in pockets; no bloom, blur, shading or whole-screen shimmer.

In the powder everything thrown follows from the seed and the time (`Barrage`, drawn afresh every ten minutes from the reel's number), and nothing outlives its strike by more than `Barrage.lingers`: so a seed and a tick are all that is put away or reported, and `Studio` begins `memory` seconds early and catches up in the dark. Keep it so: a grain that lived longer, or a number carried from act to act beyond a reel, would break both. A ball is let go only where the camera cannot see it (`Barrage.begins`), hues meet only if they liven each other (`Hue.livens`: specks are opaque, so the eye adds them up), and at a great strike each ball has its own wedge (`Ball.plane`), or the nearest colour hides the rest. Its look: tiny sharp specks, rays with black between them, and black that stays above half of the screen but for a moment. It has to make 120 pictures a second (Jack: "it should run at a smooth 120fps for something like that"), 60 on battery, and four things keep it there: every grain moves at every step, but by turns only half of them feel the air, push it and look up their light; the air takes one step to the grains' two, half the work with each (`Air.blow`, `Air.settle`); a grain that lies behind others at both its ends is not drawn; and the few of 32 that are seen are drawn by all 32 together (`draw` in `Grains.metal`), or each group waits for its longest tail. Shadows (`Light.metal`) are the picture's alone and change nothing that moves, so the same strike can be drawn with and without them. Only what lies beyond clear air casts one, and only clumps do: a cloud that shaded itself as hard would lose its neon, and rays that shade each other their flash. What depends on how long a step is goes by `Moment.dt` or `Moment.span`, never by the frame, so that it looks the same at 60 and 120.

In the glass `Cracks` breaks and heals the sheet on the CPU, and all that comes of it follows from its state: `kept` is that state byte for byte, so a change to its records needs another `version`. The light holds nothing older than `Pane.memory`; a bug report keeps a sheet from before that (`Pane.origin`) and is replayed from it. What a photon does at a crack is `meet` in `Shaders/Glass/Flight.metal`, and `GlassTests` holds it to the formulas: keep it physics, and tune the picture elsewhere (the lamps, `Cracks`, `gain`, `toned`). The look was worked out in WebGPU on the local branch `archive/new-scenes` (`mockups/new-scenes/scenes/shards.js`).

In the battlefield a battle is the same battle every time it is fought from its seed: bug reports and resuming rest on it, so nothing a soldier does may depend on the order the GPU's threads came in, and command hears of a tick always three ticks later. Two clocks: soldiers, command and the staff's table reckon thirty ticks to a second of battle, but the saver shows five a second (`Command.life`; four in trenches, `Campaign.pace`; raids and fleets go by thirty, a fleet's own seconds at `Navy.life`), so that men move at the pace of men and a ship takes as long for her own length as in life, and all that is drawn beside them goes by the onlooker's seconds (`Look.time`, `since`); nothing is ever speeded up on the screen. What there is nothing to see in is cut out: `Command.idle` (at sea `Armada.lull`) says so, the picture goes dark (`Fight.dark`), the fight goes on behind it as fast as it can (`Battle.rush`), nothing is heard, and `Fight.ahead` says what the light comes back to. In the light, what happens in a tick must be seen during it, each man at his own `momentOf` it, or the picture pulses; and what is drawn as a tick ends must be what is drawn as the next begins, or everybody jumps. So nothing drawn may hang on where the tick ends, on a man's rank (his ranks are dressed every 32 ticks) or on his record's place: what the cameras need of him from tick to tick he carries in his `Guise`, and `seams` on the workbench measures it. The league (`League.json`) is what the houses have learned: it outlives shader changes, and a change to what `League` holds must still read the old file. Nobody moves for a reason that cannot be seen: no formed unit walks through another of its own side, and all gather way and lose it (`Command+Order.swift`; `play --marks 1` counts the one, `twitch` the other), ships steer clear or strike each other by weight and way and are never pushed apart (`Seamanship.swift`; `fleets` counts what was "moved by nobody"), what is destroyed stays where it is, and burns, and is gone round (a ship that is badly hurt is `lame`, and a hulk is `solid` until she is nearly under; a tank or an engine is a wreck in `Rigs`; an aircraft that came down burns as a wood does, by `tinder`), and in a siege everybody within has a post (`Siege+Garrison.swift`) and is sent from it at most once in half a minute. No code may say which plan is wise: the generals' `Council` lists what could be done and has it fought out on the staff's table (`Command.outcome`), by the same officers, before a man moves; what can be imagined there is all it knows, so whatever is to matter in a battle must matter on the table too. A general's second thoughts run on another thread but are heard at a set moment. Captains list the places they could go, and their networks (`Minds`) score them; a change to what the networks are told makes every genome worthless, so it means schooling all the houses again.

The theatre runs any kind of fight (`Fight`, drawn by an `Easel`): `Battle` is the one of armies in the field. An `Engagement` is an age and a sort of fight; only what `Action.ready` lists is drawn or offered. A fight is seen through an `Optic`, and whatever is drawn must be right in all three: it says its neon, its real colour and its warmth to `seen()`, its shadow goes into the shadow pass, and what is only a mark on the map goes through `marked()` (the rules are at the top of `Shaders/Battle/Optic.metal`). The strategic map is the strongest of them, and a change to the others must leave it alone. A place in words must be a `Label` (`Command.chart`, `Sea.chart`, `Mission.labels`), whose name agrees with the compass: the map writes it there and lights it while it is spoken of (`Names`), and `mail` prints NOT ON THE MAP otherwise. The satellite hangs still over all that is fought for (`Battle.overhead`). The thermal sight is near and has a director, the `Gunner`, who goes by the fight and the onlooker's seconds alone (`heats` lists what there is to look at; `gaze` measures how well he chooses). Every `Fight` gives a `tally`, whose rows are fixed for the whole fight; `Legend` draws it last over every optic, and it is the one thing on the cameras' views that is not in the field. Whoever falls is seen to fall and is not drawn again until somebody has won (`Fight.toll`, `lies` in `Troop.metal`).

`Battle` also fights trenches and cities (`Campaign`: one attack at a time, by turns) and sieges (`Siege`); black ops and rescues are a `Raid` (`Mission`), sea fights a `Fleet` (`Armada`). The open battle of the age of powder is as Jack passed it but for its pace, its marching order and its dead (`Era.passed`); what armies do beyond it they do in the other ages (`Command.mortal`). Jack judges the sense of what he sees: every step on the screen needs a reason that a sharp layman accepts, and what is said (`Telling`, one thing at a time) is true when it is said and gives that reason. The shaders are built twice: `Battle.metallib` for the map and the thermal sight, and `BattleCamera.metallib` for the satellite view, which alone has what stands under `FED`. That view has to pass for footage from an aircraft: no marks, no words, nothing larger than life when it is near.

A fight says what there is to hear (`Din`) and `Score` mixes it. Only recordings are played (`build/sounds`, which `tools/sound/gather.py` cuts from bundles that are not in the repository and must never be committed), never a synthesizer: what is seen bursting is heard at its moment, as loud and as long as it is large, and so sound must come out of the records the picture is drawn from (`Armada+Din.swift`, the events of `Din.metal`), never out of whoever fires, or a change of pace sets the two apart; what the thermal sight does not show is dull thunder behind what it does; what a ball does as it strikes, or falls into the water, is heard behind its gun however small it is drawn; firearms are in front; whatever is fired says which battery it is of (`Noise.whose`: a ship's guns, a unit's, a man's rifle), and all of a battery's shots are shots of one gun (`make` in `takes.json`, six or so of each, cut at one speed), for guns of one ship that sound unlike make no sense; there are no voices; every kind of fight comes to about -18 LUFS (`tools/sound/loud.py`); and a sound without a take for its age is left out, so a new one needs its ages in `takes.json`.

The Swift sources are three SwiftPM targets: `StrataCore` (no Metal or AppKit), `Strata` (GPU and app) and the `voxelreverie` executable. What `Strata` reads from `StrataCore` is marked `package`.

## Snapshot check

Render an offscreen PNG at the live size (the scene renders on the 864-cell dither grid, so scale 1 is the AC live size):

```sh
build/VoxelReverie.app/Contents/MacOS/voxelreverie --screenshot out.png --size 3456x2234 --scale 1 --seed 1 --times 10,60
```

Run every launch of the binary through the GPU lock, `tools/vrgpu -- <binary> ...`, and any run whose ms you will report through `tools/vrgpu --time -- <cmd>`; `tools/vrgpu --status` shows who holds it.

`--phase P`, `--pitch R` and `--debug M` override the day phase, camera pitch and debug view. Look at every PNG you render.

## Tools

| Tool | Use |
| --- | --- |
| `tools/vrgpu -- <cmd>` / `--time -- <cmd>` / `--status` | GPU lock: renders share it, timing runs hold it alone |
| `tools/vrr <app> --screenshot ...` | The same render through a warm per-build server (byte-identical; skips the shader compile) |
| `make culture`, then `tools/vrgpu -- build/microscope/culture <verb>` | The microscope's workbench: the saver's own cultures, offline (`still`, `sheet`, `clip`, `soak`, `life`, `bench`; no arguments lists them). `--set name=value` overrides any number a culture reads; `--set duel=600` sets a wild culture's descendants against their ancestors; `--change 20` changes the slide every 20 s; `--center x,y --span s` holds a close view; `--away s` puts the world away after s seconds and takes it up again; `--headroom 4` draws for a screen that shows 4 times white and saves it 4 times darker, so nothing clips. Its log says how much of the slide the water stirs and how far it bends the light |
| `make battle`, then `tools/vrgpu -- build/battle/battle <verb>` | The battlefield's workbench: the saver's own battles, offline (no arguments lists its verbs). To look: `still`, `clip`, `sheet` `land` (the ground alone) and `craft` (every vehicle, engine, beast, aircraft and ship; `--zoom chariot,jet` shows those alone, large, `bench` times them), and `tour <folder>`, every fight of every age at eight moments as map, camera and thermal, with all that is said in it: ten minutes, and the thing to look at before a release; `seams [<worst.png>] --whole 1`, how far the picture jumps between the last moment of a tick and the first of the next, in every fight through every optic, beside how far a frame of honest motion goes: a still shows none of it, so run it after any change to what is drawn. To hear: `din <out.wav>`, which says what was heard and how loud. To check: `play` ends each line with a digest of every man, so two runs that print the same are the same battle, and `--away s` puts it away after s seconds and takes it up again; run it twice on two or three seeds (and `duel --scene ford`) after any change to the soldiers; `war` runs on through the battles that follow, `live` keeps the saver's clock in real time and says which frames were late, `survey` makes 200 fields and says which fall short, `sieges` fights that many sieges at the table, or with `--marks 1` by the soldiers, and counts who won and how each storm went (the numbers in `Siege.odds` are fitted by it); `--corps 1` adds how often companies within are sent elsewhere and the thickest crowd; `fleets` and `raids` do the same for the sea and for black ops, `mail` prints what is told of any fight (`--set eve=1`: and of the night before), `tally` holds the legend against the fight tick by tick, `sync` holds every flash, hit and splash at sea and in raids against what is heard of it (run it after any change to a pace, a gun or the sound; for armies `tools/sound/sync.py` on a `clip` made with `--span 1728 --center 864,558`), and `gaze` says how much of the fighting the thermal sight has in its picture. To teach: `duel` measures what real units do to each other and `reckon` fights the same duels on the staff's table, whose odds (`Reckoning.swift`) must be fitted again when the soldiers change, as must the arms' prices, which `market` checks; `school` evolves a genome on that table, `trial` sets two against each other, `lesson` is what a beaten house learns, `council` prints what each side made of its options, `wits` says what thinking is worth (a thinking general should beat a rash one seven times in ten), `tricks` counts what phantoms, saboteurs and mines do, and `graduate` writes the houses' genomes into `House+Schooled.swift`. Times are seconds of battle; `clip` plays at the saver's pace, and `--curtain 1` begins as the saver does, with the march up already over. What says (no GPU) in the list needs no lock. `--set name=value` overrides a number (`men=2400,across=432` is a small battle, `longest=6` ends one after six seconds) |
| `make powder`, then `tools/vrgpu -- build/powder/powder <verb>` | The powder's workbench: the saver's own powder, offline, from any moment of any seed (no arguments lists its verbs). `sheet out.png --at 9:12:0.25` for a strike moment by moment, `still` with `--crop` for pixels, `clip` (HDR), `watch` for how black the screen is every fifth of a second, `soak`, `bench` (under `--time`), and `plan`, what is thrown and when, which needs no GPU and no lock |
| `make glass`, then `tools/vrgpu -- build/glass/glass <verb>` | The glass's workbench: the saver's own sheet, offline (no arguments lists its verbs): `still`, `sheet`, `clip` (HDR), `soak`, `bench` (under `--time`), `plan` (how much is cracked and healing, and what it costs the CPU; no GPU), and `--kept` to go on from a bug report's `glass.cracks` |
| `tools/golden.sh [app]` / `--update [app]` | Output regression check: 11 scenes (nine stills, a 12-frame motion run, a 3-frame recorded-path replay) at 864x558 through `tools/vrr`, 24 PNG and stdout sha256s against `tests/golden/manifest.sha256`; run it on every refactor, `--update` only for an intended output change |
| `tools/render.sh <out dir> [app]` | The standard 32 frames (8 seeds x dawn, noon, sunset, night) and four contact sheets; milestones only |
| `tools/vrgpu --time -- tools/perf/bench.sh ROUNDS "a=<app> b=<app>" [regex]` | A/B GPU ms over twelve fixed scenes |
| `tools/frames/flicker.py <dir or glob> [--skip n] [--crop WxH]` | Frame-to-frame flicker of a PNG sequence (a report's decoded clip, VR_PATH or VR_FRAMES renders): flip and one-frame blink rates in dark and bright regions |
| `tools/mutants.py [regex]` | One deliberate change per unit test to the code it guards, run against that test and reverted: shows each test bites. Add a mutant with each new test |
| `tools/lint.sh` (`make lint`) | Unused shader functions and constants: inlines `Saver.metal`'s includes into `build/lint.metal` and runs `xcrun metal -fsyntax-only -Wunused`, since clang warns only in the main file |
| `tools/perf/pace.py trace.txt [unit,…]` | How much of its pace each arm makes good in a battle and how far each corps comes, from `play --every 1 --corps 2`: tells an army that marches from one that dithers |
| `tools/perf/soak.sh` | Off-screen soak: frame-by-frame flight on mains and battery plus two cave approaches, with frame-time percentiles |
| `tools/perf/powersoak [app]` | On the laptop, unplugged: baseline then the live saver until 3% battery, logging watts, battery, heat and memory |
| `tools/frames/abstack.py <top dir> "<label>" <bottom dir> "<label>" <out dir> [box]` | Two VR_FRAMES sequences stacked and labelled for a before/after clip, with each one's mean frame-to-frame change in a box |
| `tools/sky/skypath.py PHASE FRAMES FPS "x,z,y,yaw,pitch" EXPOSURE` | A VR_PATH file for a held camera with the sky clock running at its live rate |
| `tools/sky/meteors.py <seed> <from s> <to s>` / `--nights N` | The shooting stars the shader draws for a seed, on the live sky clock |

## VR_* switches (from README)

| Switch | Effect |
| --- | --- |
| `VR_TIMING=1` | Log GPU frame times and world regeneration |
| `VR_DEBUG=1` | Log idle and activation decisions |
| `VR_MOTION=1` (`VR_MOTION_FRAMES=n`, `VR_FRAMES=n`) | Advance the camera between snapshot frames and dump them |
| `VR_CHUNKED=1` | Update the LOD rings a piece per frame, as live |
| `VR_COARSE_FULL=1` | Rebuild the LOD rings whole every frame |
| `VR_LODSHIFT=v` | Move the rings' centre v voxels ahead of the camera |
| `VR_POWER_FLIP=i` | Switch power source at frame i |
| `VR_AWAY=1` | Put the flight away and take it up again before each picture, as between two showings |
| `VR_EXPOSURE=e` | Hold a bug report's recorded exposure |
| `VR_BUGTEST=s` | Run s seconds of any view (`--scene`; the others from `--times` on) recording as the saver does, then write a report into `<screenshot>_reports/` |
| `VR_PATH=file` | Render a recorded camera path frame by frame |
| `VR_CAVES=r` | List the caves within r of each new map's centre (and count the lowland ones) |
| `VR_CAVE=distance,height,bearing[,rank[,which]]` | Hold the camera on the rank-th nearest cave (which: 1 lived-in, 2 big and seen clear, 3 grottoes) |
| `VR_DOLLY=v` | Move a held camera v voxels a frame along its heading |
| `VR_NOCAVES=1` | Leave the cave table empty (renders as before caves) |
| `VR_START=x,z,yawDeg` | The flight starts there |
| `VR_CAM=x,z,height,yawDeg,pitchDeg[,abs[,rollDeg]]` | Hold the camera at a point (`abs`: 1 for an absolute height) |
| `VR_SHOW=kind,distance,height,bearing[,rank]` | Hold the camera on the rank-th nearest site of a kind |
| `VR_SITES=1` / `3` | Log each new map's giants and sites (3: and each site's parts) |
| `VR_TOWERS=n` / `VR_ISLES=n` | List the towers / the islands near the start |
| `VR_ISLE_FIELD=1` / `2` | The test field in place of island country / no islands |
| `VR_FLIGHT=min` (`VR_FTRACE=1`) | Fly the autopilot that long, logging it (every 0.25 s) |
| `VR_POPLOG=1` / `VR_BIRDTRACE=1` | Log birds that appear or vanish in view / the flocks each second |
| `VR_BIRDTEST=d` / `VR_MURMUR=d` | Replace the flocks with a test pattern / a murmuration d ahead |
| `VR_BENCH=n` | Time n still frames (gpu= is their minimum) |
| `VR_PIECES=1` | Regenerate a map one timed command buffer per piece |
| `VR_PROFILE=name` | Turn off a render stage to bisect (names in `Knobs.swift`) |

## Proving a bug fix

Every fix is proved against the bug report that found it. Reports live in `~/Library/Application Support/STRATA/Bug Reports/<date>/` (press B while the saver shows). After `make`:

```sh
./bugclip.sh "<bug report folder>" [app] [out.mp4]
```

It shows the report's moments through the build and stacks the report's clip (top) over them (bottom) in `<folder>/before_after.mp4`. Watch it, and cite it in the PR.

A flight is replayed along its recorded camera path. Any other view is made again from its seed by `voxelreverie --replay <folder> --film <mp4>` (`Replay.swift`): `state.json` has for each frame of the clip the seed, the tick, how far through it, the view and the screen's headroom. What the film is worth depends on the view, and its label says so:

| View | Seen again by the code that was running | After a change |
| --- | --- | --- |
| Battle, siege, sea, raid | The same to the last man: `likeness`, a digest taken as B is pressed, is compared | A change to how it is fought, or to a shader of it, sends it another way: same field, houses and moment, other men in other places. One to the drawing alone leaves it the same |
| Microscope | The same to the last cell (`likeness`) | As a battle |
| Glass | The same crack for crack, from `glass.cracks` | Goes on from the sheet as it was |
| Powder | The same balls and strikes (`likeness`); clouds curl a little otherwise, for the air before is not kept | As before; other balls after a change to `Barrage`, and the label says so |

`state.json` names the commit that was running (`build`). To see again exactly what he saw after master has moved on, build that commit. `bugclip.sh` refuses this checkout's app if it is older than the code: `make` first. Reports of December 2026 have neither `build` nor frames: only their last moment is known, and the seconds before it are reckoned back at the fight's pace, which the label says.

The app does not start inside the Bash sandbox: it hangs without a word. Run it outside.

## Fixes that start by themselves

`tools/bugfix/fixer`, once switched on, starts a Claude Code run for each report whose note is saved, one at a time, in a worktree of its own; what the run is told is `tools/bugfix/BRIEF.md`. The app ships the script, so the installed one is `~/Applications/VoxelReverie.app/Contents/Resources/fixer`: `on --repo <checkout>`, `off`, `status`. `fixer --help` has the rules. State, logs and the account of each run are in `~/Library/Application Support/STRATA/Fixes/`; the menu reads `last.json` there. `STRATA_FIXES=<folder>` with `"publish": false` in its `config.json` is a trial that pushes nothing.

The saver holds a lock while it shows (`Showing.swift`). With `VRGPU_POLITE` set, as in those runs, `tools/vrgpu` waits for it and the app refuses to use the GPU any other way.

## Branches

Work on a topic branch (`strata/<topic>` or `fix/<topic>`) and merge it to master through a GitHub PR, as PR #1 (`fix/giant-skirt-morph`) did. Don't commit straight to master.

## End of session

Update HANDOFF.md before the session ends: the status table, the open questions, and one next step.

## Never

Put personal details or paths containing user names in tracked files.
