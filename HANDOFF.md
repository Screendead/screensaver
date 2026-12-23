# STRATA handoff

## What STRATA is

STRATA is a generative macOS screensaver: an endless, slow flight over procedural terrain built from exact unit voxels, lit through a full day from golden hour to a moonlit night. It runs as a login agent that fades in on every display after an idle delay and gets out of the way on any input, a display-sleep assertion, a lock or a sleeping display. Everything in it (terrain, biomes, water, clouds, sky, wildlife, caves) is generated in a Metal shader and a few Swift sources, and nothing is loaded from disk except the compiled shader.

## Where things stand

Statuses come from the commit history as of 2026-11-20 (master after PR #34; rows before PR #25 as of 2026-10-25; earlier rows as of 2026-10-24, master at 440f08b). "Merged" means the work is on master; it does not mean it has been soak-tested on real hardware unless the row says so.

| Area | Status | Commits that prove it |
| --- | --- | --- |
| Terrain and day cycle | On master since 2026-10-10; mega terrain merged 2026-10-11; lighting fixes as late as 2026-10-12 | 91ee219, a7aa2c9, b87858c, 5eab04a, 25f8acf, fd986b7, c48780b |
| Biomes | Merged 2026-10-10 to 2026-10-12: autumn and painted hills, lagoons, salt flats, hamlets and towers; a menu can pin one biome and pinned biomes keep only their own landforms | 3ba1881, 52f7851, 80c0bc5, 5c09a40, 81e7019, 87247f1, f19c791 |
| Wildlife | Boid flocks (songbirds, raptors, gulls, geese, starlings, bats) on master 2026-10-10; birds never pop in or out of view (2026-10-10, kept under mega terrain 2026-10-11); coral reefs and fish wakes merged 2026-10-12 | 7404e6c, b5c0805, fd986b7, 3a8bb97 |
| Night glow | Sea glow, forest glow and glowing bugs merged 2026-10-12; distant glow brighter with distance and less lost to fog merged 2026-10-12 | 1842545, 3a8252c, 988778a, b7f16a4 |
| Night glow on rock | PR #55, merged 2026-11-21 (Jack's call D): glowing ground lights the rock above it; the night island's flank 7.3 to 13.1 and keel 12.9 to 16.6 beside ground at 23.9, no step, days byte-identical, no new flicker, slowest scene 8.09 ms | 5844b3d, e2e6e37 |
| Caves | Merged 2026-10-12. Off-screen soak 2026-10-24 (below): two cave approaches at live size, median 6.3 and 4.8 ms, no slow frames after the first | 3e19413, ed9a4ee, 8e68647 |
| Performance | Three rounds merged 2026-10-11 to 2026-10-12: cell-grid drawable (-176 MB), off-main far readback, CPU per frame -43%, adaptive idle poll, shared pipelines across screens, shading skips | 319d1e7, c41e403, 685c113 |
| Menu | Menu bar item merged 2026-10-12: start now, pause, idle delay, dithering; later Time of Day presets, biome pinning, S for a screenshot | 871f5e1, ac00d66, 1a2dfd3, 87247f1, 7c27069 |
| Bug reports | B while the saver shows files a report (clip, per-frame state, replay commands, note); merged 2026-10-12 | 55bfef4, 4478756 |
| Render server | `--serve` answers `--screenshot` requests without a fresh process; prewarm race fixed; merged 2026-10-12 | 4abe916, aae1492, e394297 |
| bugclip | `bugclip.sh` added 2026-10-23 and used to prove PR #1 (giants' skirts across the morph band), merged 2026-10-23 | d661c58, 74d61e1, 2b71c8e |
| Overnight picks | PR #17, merged 2026-10-25: Jack's picks in one bundle: floating islands, aurora (1.8x brighter), moon phases (darker crescent nights), shooting stars, evening star, wet sand, the dawn sea of cloud (compiled into the scene and vine passes only while it is out: the cloud-sea gate), the sun's full turn a day, moon glints C, sunrise clock kept at 12 minutes | 46ca68e, 35b6244, 9d99059 |
| Cloud shadows at the horizon | PR #18, merged 2026-10-25: cloud shadows fade in with the sun's height (none at the horizon, full by L.y 0.5) instead of cutting off at 0.02, so the land no longer flashes as the sun crosses the horizon | 934e770, 950ac83 |
| Sunrise face jump | PR #19, merged 2026-10-25: the key light holds the afterglow's height (0.05) until the sun clears it, and terrain shadows fade in from the handover (sun -0.02 to 0.03); sunlit faces no longer darken by up to 24/255 in one frame | c091e27, a5ce882 |
| Output oracle | PR #20, merged 2026-10-25: `tools/golden.sh` renders 15 scenes and checks 51 sha256s against `tests/golden/manifest.sha256`; every refactor below passed it unchanged. Also the picks-perf tidy-up (no measurable speed difference) | 3bf3c3e |
| Shader layout | PR #21, merged 2026-10-25: `Shaders/Saver.metal` is an include list over 84 topic files under `Shaders/<topic>/`; duplicates and dead code removed, output byte-identical | 79c796d |
| Tools layout | PR #22, merged 2026-10-25: `tools/perf/` (bench, soak, powersoak), `tools/frames/`, `tools/sky/`; one-off scripts on local `archive/one-off-tools`; `bugclip.sh` under the GPU lock | f9fece0 |
| Swift layout and unit tests | PR #23, merged 2026-10-25: three SwiftPM targets (`StrataCore` without Metal or AppKit, `Strata`, `voxelreverie`), one job per file, every VR_* switch in `Knobs`; `make test` runs 42 XCTest tests (`StrataTests` checks the CPU's ports, constants and record layouts against the shader's own; `StrataCoreTests` flies the camera and birds over a synthetic world) then `tools/golden.sh`; `tools/mutants.py` shows each test bites | 80f26c8 |
| Cross-references | PR #24, merged 2026-10-25: comments name the new Swift and shader files, `Sight.sea` replaces the Swift copies of 19.85, `make lint` (`tools/lint.sh`) finds unused shader code (only `F_FLAT`, `M_ROOF`, kept) | 5bd0598 |
| Moon handover | PR #28, merged 2026-10-25: moon shadows fade in over the second half of the handover instead of switching on in one frame (largest block step 10.5/255 to 0.2) | 8e5b99f |
| Vine pass terrain bound | PR #27, merged 2026-10-25: the vine pass reads the coarse rings' top mips through `abs()`, as the scene pass does | ef9dd8c |
| CI | PR #26, merged 2026-10-25: build and test on macOS (Xcode 26, Metal toolchain), coverage badge on the `badges` branch | 46e2228, e1a05b1 |
| Canopy light | PRs #31 and #32, merged 2026-11-04 and 2026-11-05: 25% of the sun through leaves; leaves keep their own face normals at every distance (bug reports 11-03 18.32, 11-05 12.49) | 29180fa, f111a01 |
| Constitution and audit a1 | PR #34, merged 2026-11-20: CONSTITUTION.md (Jack's rules: one owner per piece, finished impeccably, no review rounds; the eye is the test, tests only for what it cannot see) and `.claude/workflows/constitution-audit.js` (eight owners, one area each). Audit a1, PRs #36 to #43, 2026-11-21: unit tests 43 to 24 (44 s to 8 s), golden 15 scenes / 51 hashes to 11 / 24 (42 s to 27 s), comment and dead-code pass over Swift and shaders, output byte-identical | 2ba5b06 |
| Microscope | PR #61, 2026-12-23, draft until its first run in the app on the Mac: a second scene, chosen from the menu (Scene, Slide). Jack asked for a natural-selection / neural-net simulation that looks like cells under a microscope, with the cells emergent, then for pure black, neon, thin flat lines and no bloom, then gave complete creative freedom for the night. Three slides (wild culture, dividing cells, primordial soup), an operator who moves the view, one dish for every display. GPU ms a frame at 3456x2234, median: wild 2.5 at its fullest, soup 2.6, dividing 0.9; on battery (two ticks at 30 fps) 3.6, 3.5 and 1.2. Wild strains evolved for ten minutes take 90 and 97% of a dish shared half and half with their ancestors; with no mutation and no newcomers, 42 and 47% (`--set duel=600`, seeds 1 and 2). All three slides stay alive and varied for a world's twenty minutes on three seeds each | the PR |

Branches with commits that master lacks (from `git branch --no-merged master`): `strata/islands2` (31 commits, floating islands), `strata/islands-fix`, `strata/islands-b`, `strata/islands`, `strata/giant-C3` and `strata/giant-C2-roots` (morph-band work from 2026-10-13, before PR #1), `strata/vines3`, `strata/waves`, `strata/tundra`, `strata/merge4`, and single-commit prototypes. None of them is described in a merge message, so whether any is still wanted is unknown.

## Goal (Jack, 2026-10-24)

STRATA has no finish line: it evolves for as long as it is used. The goal is a screensaver Jack enjoys and finds beautiful, that stays fast and efficient on battery as well as on mains. The test is that Jack actually uses it on his MacBook; if he doesn't, something is missing, and finding what is the work. It stays a personal install (`install.sh`) for now; no signing or release.

Auto-start was off until 2026-10-24, so the saver never came on by itself. It is now on with a 15 s idle delay; the saver still holds off while a video or other app keeps the display awake. Watch whether that changes how often Jack sees it.

The flight runs at twice its old speed (11-30 voxels/s by height, Jack's call 2026-10-25). 15-minute flights on seeds 1, 303 and 808 kept their clearance and never dropped low; frame times held (no frame over 16.7 ms on mains or battery).

## Next step

Run the microscope in the app on the Mac (PR #61); it has run only on the offline workbench (`make culture`), which grows the app's own cultures but has no windows, menu, keys or power switching.

1. The golden renders, the GPU tests' mutants and a still of each slide from the app: queued for the Mac render box as issue #62. CI ran all 31 unit tests, the GPU ones included, and they pass.
2. The saver itself, on every display, by Jack: start, dismiss, the Scene and Slide menus, B, S, and unplugging the power.
3. Merge the PR if both hold.

These need the GPU, which agents' sandboxed commands reach only through `tools/vrgpu -- build/microscope/*` (Jack's `sandbox.excludedCommands`), given for the workbench alone.

Otherwise no handover item is open. Work comes from Jack's bug reports and notes; run `constitution-audit` again (tag a2) after the next few waves merge, or once the suite or code has grown.

## Open questions for Jack

0. **The microscope: does it earn a turn?** It ships off (Scene stays Flight) until he picks it from the menu. After a few days of use: is the pace calm enough, are the close-ups close enough, and does any slide bore him?
1. **What is missing when you don't use it?** Answered 2026-11-21. Jack's answer, verbatim: "A · It's good, keep it as it is". No change; new work comes from bug reports he files (B while the saver shows) and his notes.
2. **Battery soak.** Answered 2026-11-21. Jack's answer, verbatim: "C · Skip it". The overnight unplugged run is not done; frame times (above) stand in for power on battery.
3. **Dark cliffs and island flanks at night: which lever, if any? (measured 2026-10-26, no fix; branch `fix/night-fill-review`, not merged.)** At night, rock faces turned away from the moon (escarpments, tepuis, karst, the flanks of floating islands) read near black, 8-10/255 on screen, beside glowing ground at about 42/255. It is not a lighting fault: split by light term, those faces get the same sky fill as the ground and nothing wrongly occludes them; the ground is only 1.3-2.6x brighter before glow, gentler than a real moonlit cliff (1:4 to 1:10). Two things make them read black: the ground's glow (73% of its light at the island hero shot) and the island rock's dark albedo (0.11-0.12, a third of the mesa's 0.30; by day an island flank is 23/255 against a mesa's 57/255 under the same light). Choose one or none: A leave it (dark cliffs are true to moonlight); B lift the night grade (`deep` in `shade`), which brightens every shadowed face at night; C lighten the island rock, which changes islands by day as well; D let ground glow light the rock faces above it. The branch holds the measuring tool (`tools/frames/lightsplit`, compiled only with -DLIGHTSPLIT) and can be merged with whichever lever you pick. Rendered on the Mac 2026-11-21 (#47, master 5113124, seed 303, live size): the island flank and underside at night read about 10/255 against ground about 38 and a lighter sky, a cut-out hole; the mesa at the frame's edge the same; by day the flank is about 45 against ground about 74, shadowed rock with texture; the escarpment walls at night are **not** black (dim blue rock about 31, brighter than the ground in front at about 22). So the problem is the island flanks and mesa silhouettes only. Asked as issue #51 with A to D as above, recommending D (it lights rock beside and above glowing ground, leaves days and other night shadows unchanged). The render could not go to the Launchpad (it took no uploads), so the call carries the numbers, no picture. Answered 2026-11-21. Jack's answer, verbatim: "D · Glowing ground lights the rock above it". Built as: rock that looks down on glowing ground takes that ground's glow as the light it casts (the halo a glowing face already gets), the pulse travelling across it as across the ground. Days are unchanged (the glow is night only). First round (Mac, 2026-11-21, seed 303 island hero at night, its own boxes with ground about 23): flank 7.2 to 9.8 and keel 12.7 to 15.1 against a bar of about half to three quarters of the ground; the mesa unchanged, so switched off rather than weak; escarpment, day, motion and timing unchanged. Two causes: the light fell to half 160 voxels above the ground, and island rock hangs 150-500 voxels up; and a cliff took its foot's share in its own climate and walls, so a mesa tall enough to count as a great wall cut its own light. Second round: an island's rock sees the whole glowing country under it at any height (to half only at 600 voxels, for the haze), flanks 2.2x and keel 4.5x (a keel sees all of it, a flank half); a cliff face takes the glow of the ground before it in that ground's own climate and walls, at its foot from 32 voxels out and higher up from 160 voxels out (0.6x), past a great wall's bare skirt. A second implementation of the same call (`cloud/night-rock-uplight`) measured weaker (flank 7.9, mesa unchanged) and was closed. Second round on the Mac (2026-11-21): compiles, unit tests pass, days byte-identical, escarpment 32.7 to 32.8, no new flicker, slowest scene 8.29 ms; keel 12.9 to 23.2 (ground 23.9), but the flank overshot (7.3 to 21.4 against 12-17) and its lit face ended in a hard vertical step, a near-black band beside it: each column took the share of its own ground under it, so a grove's edge, a step in the ground or a cover edge below ran straight up the rock. The mesa stayed at 9.6, and the ground at its foot reads 10.7: it stands in country that does not glow, so under D there is no glow for it to take, and it is left dark (a dark rock over dark ground, not a hole in glowing ground). Third round: an island's rock takes one smooth share of the country under it (bilinear over a fixed 256-voxel world lattice, the groves at their mean), so nothing below can draw a line up a flank; flank gain 2.2 to 0.8 and keel 4.5 to 2.5 from the measured boxes (to land the flank near 14.5 and the keel between it and the ground); the Mac recalibrates both from its own measurements if either lands outside its bar. Third round on the Mac (2026-11-21): every bar passes with no calibration (flank 0.8x, keel 2.5x stand). Compiles, unit tests pass, golden changed only the night scenes `aurora_night`, `moon_night` and `stilt_dusk` (manifest updated); flank 7.3 to 13.1 (bar 12-17), keel 12.9 to 16.6 (between flank + 2 and ground - 2), ground 23.6 to 23.9; mesa 9.6 unchanged over dark ground (pass); escarpment 32.7 to 32.8; day byte-identical; dusk nothing pops and the island face is not teal. By eye the flank is one dim teal-lit rock face: #57's step is gone (the remaining vertical edge is the island's own corner, on master too), no black band, no stripes, no soil/rock seam. Motion: no new flicker or crawl. Slowest scene 8.09 ms. Merged as PR #55; this question is closed.
4. **Overnight pitches (2026-10-25), merged as PR #17.** Each has its own branch, pushed, with media in `build/overnight/` and a report page for Jack. Recommended picks in brackets:
   - **All picks in one merge: `strata/overnight-picks`** holds every branch below at its bracketed pick (cloud sea included), conflicts resolved, one PR away from master.
   - **Jack's picks: `strata/overnight-picks2`** is that bundle (with the cloud-sea gate) at Jack's answers where they differ from the brackets, marked "Jack:" below.
   - Floating islands, `strata/islands3` (master merged in, conflicts reviewed): merge now [yes]; follow-ups: birds no longer circle islands at the doubled flight speed, island tops dark at night. Both were fixed on the branch before the merge (ff1774d circling raptors; 0a15650 and f94e8a0 the land glow on island tops). Rechecked on master 2026-10-25 (seed 303, phases 0.56 to 0.95): with the glow off an island top is as bright as open ground under the same moon, and with it on it glows like the lowland beneath it. The night hero still in the pitch media predates the fix.
   - Moon glints, `archive/strata-pitch-moon-glints`: A keep / B soft roll-off [B] / C finer. Jack: C.
   - Near-camera night glow, `archive/strata-pitch-near-glow`: A keep / B 40% lower near [B] / C plus slower pulse.
   - Sunrise clock, `archive/strata-pitch-slow-dawn`: A keep / B slow dawn in 12 min / C slow dawn, ~15-min day [C]. Jack: A, the 12-minute clock stays (slow dawn removed).
   - Archive waves, tundra, drama, mesa, noonart, texel, far2 (rename to `archive/`) [yes].
   - Sun jumps half a turn at every dawn wrap (a bug on master since the clock was written), `strata/fix-sun-wrap`: A full turn a day / B catch up at night / C out by day, back by night [C]. Jack: A, a full turn a day (sun sets opposite where it rose).
   - Prototypes, each reviewed and passed: `archive/strata-idea-aurora-nights`, `archive/strata-idea-moon-phases`, `archive/strata-idea-shooting-stars`, `archive/strata-idea-evening-star`, `archive/strata-idea-wet-sand` [merge each]. Jack: merge each, the aurora brighter and moon phases with darker crescent nights. `archive/strata-idea-crepuscular-rays` was dropped (beams never form). `archive/strata-idea-cloud-sea` (dawn sea of cloud in basins) is still being tuned: it must not change with the camera's height.
   - Fixed overnight without asking (defects): far giants shedding slabs in the morph band (PR #10), dark-foliage dither flicker (PR #13, Jack's pick), and birds starved by the doubled flight speed (PR #15: raptors and bats never spawned).

## Bug reports (triaged 2026-10-24)

Every report under `~/Library/Application Support/STRATA/Bug Reports/` replayed through master 67ef343 with `bugclip.sh`, judged from frames and region measurements, and each verdict checked by a second agent trying to refute it (none disputed). Videos and evidence frames are in each report folder (`triage_before_after.mp4`, `triage/`, `verify/`, `fixcheck*`).

| Report | What Jack saw | Status | Evidence |
| --- | --- | --- | --- |
| 10-12 09.42 | Hometree vines falling and receding | Fixed (54532f4, then PR #1) | Vines run unbroken at constant length |
| 10-12 11.38 | Flickery water highlights | Fixed (e3a7050) | Single-frame blinks about 4x lower, at the noise floor of edges |
| 10-12 12.39 | Specular water highlights wrong | Fixed | Mean frame difference on the water 9.3 to 1.7 |
| 10-12 12.54 | Moon reflection too large | Fixed (a1a3357) | Path about 0.7x as wide |
| 10-12 13.13 | Near-camera glow sporadic, tacky | Fixed (stable) | No confetti or brightness jumps; whether it reads as Avatar is Jack's call |
| 10-12 16.12 | Vines still messed up | Fixed | Needed the phase fix in bugclip: at night the vines reach the ground in every frame, no floating pieces |
| 10-12 17.46 | Foliage disappears near the bottom | Fixed | Bare ground in the lower third stays 5-7% (was climbing to 31%) |
| 10-12 17.57 | Black bars on mountainsides | Fixed | Bands 2-3x brighter, level with the rock |
| 10-12 21.56 | Karst in a grassland-only world | Fixed (f19c791), judged from code | The fix raised the terrain, so the replay camera sits inside it |
| 10-12 22.00 | Light lines in the forest at night | Fixed (c48780b) | Crest lines gone |
| 10-23 16.05 | Tree vines weird again | Fixed (PR #1) | Dark streaks per frame 78 to 2 |
| 10-24 22.21 | Bars travelling down a tower with the camera | Physics, not a bug (kept) | Dawn cloud shadows at a 3-degree sun swing fast as the 12-minute day lifts the sun; camera held still, they still slide. A clamp (PR #7) was reverted at Jack's call. If it grates, the lever is a slower clock around sunrise, not the shadows |
| 10-25 00.21 | Tree vines still scuffed (far giant) | Fixed (fix/giant-band-scuff) | Not the vines: the same pieces show with the strand pass off. Columns under the crown's rim slid as slabs through the air across level 1's morph band (1376-1720 voxels). In a dolly through the band, pixels jumping around the tree 11.1 to 0.3 a frame; level-2 frames byte-identical. Needs a live look |
| 10-25 00.25 | Flicker on dark foliage before dawn | Fixed by Jack's option B (strata/shadow-dither) | The screen-fixed 8-level Bayer dither crawled under motion; near black each step was a whole level. Four times finer steps below 2/7: dark-area flips per frame on the replay 3.31% to 0.52% (dither off was 0.77%), blinks 0.28% to 0.01%; mid-tones and highlights keep the 8 levels. Needs a live look |
| 11-03 18.32 | Black blocks around and under trees, zero lighting | Fixed by Jack's choice B, 25% through-leaf light (fix/canopy-through-light) | Leaf faces lit only by occluded sky fill shaded to about 0.004 linear, the bottom dither step. Leaves now pass 25% of the sun (8% didn't show, 60% flattened the canopy), off at night. Cells with max RGB under 12 in the gap crop (x420-780, y220-440 at 864x558): 5.8% to 0.1% at the report pose, 15.1% to 0.3% at noon, 14.5% to 0.3% at sunset (phase 0.49). Needs a live look |
| 11-05 12.49 | Far trees still have dark blocks; near ones lighten as they come close | Fixed (fix/canopy-own-normals) | From 0.025 to 0.2 px-fraction a leaf face's normal blended to its column's, built from the ground under the trees: on a slope at a low sun that turned whole far crowns from the sun (ndl 0, L 0.003) while their own faces read ndl 0.8. Leaves now keep their own face normals at every distance. Held camera: no new shimmer (bright flips 0.27% to 0.38%); moving, far band bright flips 1.9% to 3.0%. Needs a live look for shimmer |

Taste questions for Jack, not faults: should moon glints roll off softly rather than clip to flat white, and is the dense blue glow near the camera the Avatar look he wants?

`bugclip.sh` itself was the open fault: it replayed every report at the free-running clock, so night reports filed with Time of Day pinned replayed at dusk; it ignored dither off; and ffmpeg kept only about 25 of each 60 replayed frames. Fixed on `fix/bugclip-phase`.

## Soak results (2026-10-24)

`tools/soak.sh`, seed 1, 3456x2234, exclusive GPU lock, on mains power (`--battery` selects the battery path's 0.7 scale; the machine was plugged in). 30 s of frame-by-frame flight at t = 60, 600, 1200 and 1800 s, then two cave approaches from 300 voxels.

| Run | Frames | Median | p95 | p99 | Worst |
| --- | --- | --- | --- | --- | --- |
| Flight, mains path | 7200 | 6.39 ms | 8.43 | 9.29 | 33.16 |
| Flight, battery path | 7200 | 3.74 ms | 5.98 | 6.50 | 14.81 |
| Approach, big cave in clear view | 280 | 6.31 ms | 7.94 | 10.11 | 10.32 |
| Approach, lived-in cave | 280 | 4.83 ms | 6.05 | 10.32 | 22.19 |

- Every frame over 16.7 ms is the first after a simulated time jump (cold temporal history and freshly built maps); steady flight peaks at 12.3 ms. The live saver never jumps, so these do not show live.
- GPU memory in snapshot runs climbed with simulated time (433 MB at 60 s, 2.9 GB at 7200 s). It was an undrained autorelease pool in the snapshot path, fixed in 43ac04a (411 MB throughout). The live saver drains its pool every frame, so it should not have had this; the power soak measures the live process's memory to confirm.
- Not measured: watts, battery drain and heat. Frame times suggest the cost but do not prove it; Jack chose to skip the battery soak (2026-11-21).

## The plan

**Next step:** Jack's call D on the dark island flanks at night is done (PR #55). The battery soak is dropped at Jack's call; work now comes from his bug reports and notes, and `constitution-audit` (tag a2) runs after the next few waves merge.
