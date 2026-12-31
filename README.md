# STRATA

[![CI](https://github.com/Screendead/screensaver/actions/workflows/ci.yml/badge.svg?branch=master)](https://github.com/Screendead/screensaver/actions/workflows/ci.yml)
![coverage](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/Screendead/screensaver/badges/coverage.json)

Coverage counts the Swift code in `Sources/` only. The Metal shader is covered by `tools/golden.sh`, not by this number.

A generative screensaver for macOS. An endless, slow flight over Perlin-noise terrain built from exact unit voxels. Each one-voxel step of the smooth noise field is a contour line, and the piece lights those contour lines through a full day. It runs through golden and blue hour, midday, and a moonlit night.

Everything is procedural, including terrain, mesas and arches, rock strata, water, stepped voxel clouds, sky, stars and the blocky moon. Nothing is loaded from disk except the compiled shader.

## The microscope

A second view, chosen from the menu bar item. It is a look down a microscope at life that nobody drew: each slide runs a compute shader of local rules, and cells, nuclei, colonies and division are what the rules turn out to do. No code holds a cell, a size or a rule to divide. Nearly the whole slide is in view, so a cell is a few pixels wide and there are thousands of them.

- **Wild Culture.** A fluid in which every speck carries the weights of a small recurrent neural network, inherited with errors. The network says where to go and when to fire; a firing patch contracts, feeds faster and burns. Food wells up in drifting pools of open water, so a body feeds through its surface, and strains that find food and hold together are the ones still there. Every forty seconds a stranger with a random network germinates in the emptiest water.
- **Dividing Cells.** Three chemicals that react and diffuse, their rates inherited with errors. Spots of the living one swell and pinch in two, and burn where they copy themselves fastest.
- **Primordial Soup.** A quarter of a million molecules with inherited attractions, which gather into colonies that swim, eat each other and split. A molecule burns for a moment when it comes to life or is taken by another strain. Colour decides who can eat whom, so when a mutation's colour leaps, part of a colony may turn on the rest.

What is seen is specks, hundreds of thousands of them, that ride the living matter over pure black. Each leaves a trail that cools from its own neon towards blue and goes out. On a screen with room above white (HDR), resting colours are about half as strong again as an ordinary screen can show and burning ones four times as strong, each in its own hue; on one without, what burns turns towards white instead. Nothing blooms: light never spreads past the speck that gives it off.

Over the slide lies water. What moves displaces it, and its swell bends the light of what lies beneath. It is loose only in a few wide pockets, about a quarter of the slide, which drift; everywhere else it is dead still.

Every display shows the same slide. A world is on show for twenty minutes in all, however many showings that takes; then a new one with its own palette takes its place, on another slide unless the menu pins one. Colour is inherited, drifts and now and then leaps, so a colour spreading is a family winning; in the soup it is also how molecules tell kin from prey.

## The battlefield

A third view: two armies (in the age of powder sometimes three or four, and in any age if you ask for them), seen from straight above as they fight over a field made for the occasion. There are about a hundred thousand soldiers, and each is his own: a compute shader gives him a place in his unit, a foe to strike or shoot at, wounds, and a nerve that goes when he is hit, outnumbered or among men who run. Units march in column, form line, block, wedge or hollow square, go round each other, and break; nothing plays back. Whoever falls is seen to fall and then no more, so that the living can be told apart; once a side has won all of them come up, and you see what it cost.

- **The field** is made from a seed, so that no battle is fought twice on the same ground. It is drawn as contour lines on black, with its woods and water. Slopes, trees and fords slow men down, hills stop shots and hide what is behind them, and shells dig craters that stay.
- **The arms** are foot, riflemen, horse, guns and light troops. Pikes stop horse, horse rides down whoever has none, a blow from above or behind tells more, and a gun's shell bursts over everyone near. No arm wins by itself: a house that leans on one gives up others for it, and more of them the more that arm does.
- **Strategy.** Before a battle each general holds a council of war. He lists the plans there are: break through one sector, hook round an end into the enemy's back, close on him round both ends, crush one wing and roll up the line, make a show and strike elsewhere, let him come and strike back, storm everything. Then he fights about a hundred battles on the staff's table, a reckoning of the battle unit by unit, against an enemy who is thinking just as hard, and settles on one of the best; which one, nobody can know. One corps holds each sector of the front; the others and the horse wait behind it, and are his to spend. During the battle he goes over it again and again, on what he has seen: he tries a dozen changes on the table (a corps to where it goes worst or best, the horse round an end, a spent corps out of the line, another plan for the whole army, and, for whoever is losing, a stand about his seat), tries the best few again, and makes one if it is clearly better. Once he has turned his whole army he gives it time to tell. A general who thinks beats the same army under one who does not at least three times in four.
- **The night before.** A battle begins in camp, a little under a minute before sunrise: each army lies round its fires, with its horse lines and its guns in park. First you are told who they are and how many men each has. Then each general has his turn, and everybody else lies in the dark meanwhile: what his scouts have found, with a ring where it is, and the plans he weighs, one after the other, each laid on the map as far as it got on the table, with the odds his council gave it. All but one are struck out, and one that would win more often than his choice only with his reason ("But they expect that of us."). Then the picture goes dark while every battalion marches from its fires to its place, and at dawn the two armies stand opposite each other. What a plan needs is made ready by night and counts by day: whoever means to hold digs in and plants stakes, guns are taken up to the heights, and whoever goes round lies up half way.
- **Messages.** Generals, marshals and captains tell each other things by the means of their age: a runner or a rider, a wire, a wireless. An order counts when it comes, not before, and it can be lost: a rider is ridden down, a wire is shot through. Whoever sent it believes for a while that it was heard. Of all that, one thing at a time is told, in large words beside the general it concerns: what he hears ("They are not watching the south."), what he answers ("The reserve, go round by the south."), and a bright point that runs to whoever is to act on it, who light up when it comes. Whatever is not part of it has less light meanwhile. All of it is so: where a cause cannot be named, nothing is written. Sieges, trenches and fleets are told in the same way.
- **Names.** Every place a general can speak of is written on the map (the west ford, the long ridge, the house by the middle bridge), and it lights up in his colour while he does. The compass in the corner shows him pointing: "in the north" lights its north.
- **What you see of it.** Every side's plan is drawn on the map, though none can see another's. Each has one great arrow, from the troops that are to carry it out to what they are after, and it goes with them; dotted, it is a march in secret; empty, it waits for its hour. When a general changes his mind it crumbles and another is drawn. What the other corps are about is marked small beside them: a short arrow, a toothed bar for one that holds, a ring for one in reserve. The ground takes the colour of whoever has the upper hand there, and a bright line runs where the two meet, so that a pocket shows as an island that shrinks.
- **Winning.** Each side has a seat, a small citadel far behind its front. Whoever loses his seat is beaten, and so is an army that has lost three men in four. Troops caught between enemies on two sides break within seconds, and those who can no longer get home but through the enemy lose heart, so going round is worth more than going through.
- **Officers.** A marshal for each corps and a captain for each unit carry the plan out, about a hundred and seventy officers a side in all, and each is a small neural network. A captain lists the places he could go, and his network scores each on what he knows of it: the ground, who is near, what he was told. The general's network draws the army up and judges the ground for the line. Orders pass down as a few numbers whose meaning nobody chose: they mean what the ranks below have come to make of them. General and marshals stand on the field under their standards, and one who is overrun or murdered leaves his men without new orders for a while.
- **Knowing and deceiving.** A side knows only what its units can see, over hills and through trees, and remembers for a while what it saw. So deceit works on the generals themselves: each army has a corps of phantoms, which to the enemy looks like five battalions and is gone at a touch (you see them hollow); saboteurs who go round the enemy's strength, put on its colours and blow up a battery or kill a marshal; mines under the places it has to pass; and troops who hold their fire in the woods.
- **Learning.** The networks were schooled by neuroevolution. A genome of about 3,900 weights plays itself on the staff's table, whose odds are fitted to duels between the real soldiers: a little more one way against a little more the other, on ground neither has seen, and then a step towards whatever won. Eight houses came out of it, each with its own neon, its own leaning among the arms and its own taste in plans. They go on learning. A house comes to trust the kinds of plan that have won for it, and its enemies know it. The winner of a battle stays for the next, and while that is fought the house it beat goes back to the table (on mains only) to find what would have beaten it: which arms to bring, not too far from those it is known for, and what its general should like in tricks and ground. It works on a draft, from one defeat to the next, and takes it up only when that does better in a hundred trial battles. The networks themselves change by descent: a house that loses four in a row dies out, and a child of the champion's takes its place, with the champion's minds, a little mistaken, and the old house's arms.

That is a battle of the age of powder. There are eight ages, and seven sorts of fight, each at the scale it had:

- **Battles in the field:** the Bronze Age with its chariots, antiquity with legions, elephants and engines, the Middle Ages with knights, longbowmen behind stakes and a few bombards, powder, the Second World War, the age of jets and that of drones. Every age has its own troops, wounds, armour and engines, and as many men as fought then: about ninety thousand in antiquity, two thousand and a few hundred vehicles today. Before gunpowder an army is drawn up in blocks with lanes between them, behind its bowmen and elephants. A tank is a real body that turns, aims, stops shots, and is shelter when it burns; tanks shoot from a crest or the edge of a wood, half of them driving while the others cover. These battles end as battles do: a corps that has lost a third gives way, the side that is worse off sounds the retreat and leaves behind a rearguard, and the other goes after it. Over the later ages there is a war in the air: fighters, dive bombers and streams of heavy bombers, jets and helicopters, swarms of small drones. A general sends them where his plan needs them or a marshal calls for help, and what shoots at them can bring them down.
- **Trenches** (the Great War, drones): two lines with a wide no-man's-land between them, and the guns out of sight behind. One attack at a time, the sides by turns: shells on one stretch of trench, then waves over the top, across the open under machine guns and the other side's shells, and the trench fought for by hand, until it is held or taken back.
- **City fighting** (from the Second World War on): one house at a time, worth having for what it looks down on: a bridge, a square, a crossroads, a station. It is cut off, a tank fires at its windows, smoke goes down, and the storm goes in through the wall from next door, down ropes onto the roof, or by a window where a small drone has seen nobody; then room by room. The garrison fights at its windows, lies in ambush or has slipped away. Every second storm fails, and a house that has thrown its attackers out before may be brought down instead.
- **Sieges** (bronze to powder): a mud-brick city, a towered town, a moated castle with a keep, or a star fort. Of two days and two nights of digging, battering and sallies you see the hours that matter, and the picture goes dark in between; then the storm, one division through one way: a breach, a mine, ladders or the gate. Within, every company has a post and keeps it until it is sent to where they come over, one at a time, and two in five never leave theirs. Often it is thrown back; then the general tries again with a fresh division, here or elsewhere, or gives it up, and says why. Once the wall is lost the garrison falls back to the keep, and either side wins about as often.
- **Naval battles** (every age): two fleets on a sea made for them, from galleys that ram and grapple to ships of the line, dreadnoughts, carriers, and a convoy beset by sea drones. Captains look ahead and steer clear of each other; where it is too late for that the hulls strike, by their weight and way, and it costs them what it would. Nobody moves before his admiral's order has been heard, and a fleet that cannot win saves its ships.
- **Black ops and hostage rescues** (from the Second World War, and from the jets on): twenty men against fifty guards, on a blueprint with the roofs off. The leader weighs each way in and what its odds are, his teams come up unseen, and then it goes to plan or it does not. Nobody helpless is killed.

Eight houses, each with its ink, fight in all of them; there are no nations. What comes up is drawn anew each time, or chosen from the menu.

When a side has won it has the field to itself for twelve seconds, the picture goes dark, and the next battle comes up on another field. An open battle lasts about nine to sixteen minutes, and one that nobody has won after eighteen goes to the side with most men in hand; a fight at sea takes three to twenty, a day in the trenches about a quarter of an hour, a raid three or four.

It all happens at the pace of life, and nothing is speeded up. A battle is reckoned in steps of a thirtieth of a second but shown at five steps to a second, at which men walk and run and horse trot and gallop, for the size they are drawn, and a ship takes as long for her own length as she does in life; whatever is not a man (shells, tracers, fire, flags) keeps your own time. What there is nothing to see in is left out instead: the march up by night, the quiet days of a siege, the hour in which two fleets only come on. The picture goes dark for a moment, says what it comes back to ("Dawn", "The third day", "An hour later"), and is there again before anything happens. The steps are drawn at the display's own rate, or at 30 frames a second on battery, where the battle itself is the same. Colours go above white on an HDR screen as the microscope's do. Every display shows the same battle.

It can be seen three ways, and V goes from one to the next while it shows:

- **Strategic**, the map described above, with its names and its compass.
- **Satellite**, what a camera under an aircraft sees: the same land by a low sun, with its fields, roads, woods and water, haze and the shadow of a cloud; men with their own shadows, in their side's cloth; smoke, dust, wrecks, trodden ground. It hangs still from first to last over all that is fought for. Over the footage, and no part of it, lie the generals' plans, what they say and the messages on their way, the names of places and a compass, as on the map.
- **Thermal**, a gunship's sight, near enough to tell one man from another: white-hot, on cold ground and water, with warm men, warmer horses, barrels and craters that cool, and fire that burns out the picture. It goes where the fighting will be heaviest a little before it is, stays until that is decided, and cuts to the next place: onto the knights who ride out of a castle by night, the breach, the house that is stormed, the ship the bombers are making for.

What each side has left stands in the lower left corner of all three, sort by sort: men, horse, guns, tanks, ships, aircraft, whatever that fight has. The numbers are counted afresh twice a second.

Under them runs the bill: what the fight has cost each side so far, in the money and at the prices of its age. Shekels of silver before Troy, denarii in Rome's day, pounds from Agincourt to the Somme, and dollars of 1944, 1991 and 2024. It is what it takes to put back whatever has been lost, a man with his arms, his mount and his training among it, and to replace every shot that was fired; a ship that is only hurt costs a part of her price. Prices of ships, aircraft, tanks and missiles since 1800 are mostly from official or published figures, and those of the first three ages are estimates (`Purse.swift`).

And it can be heard, if you start it yourself or have set Sound to Always. What you hear are recordings, firearms in front: single shots and volleys where the firing is, machine guns in whole bursts, and over them guns, shell bursts and bombs, each once, at the moment it is seen, as loud and as long as it is large, and gone with it; no voices, and by day hardly more than wind under them. Before gunpowder it is steel, hooves, wheels and arrows: a volley is its strings, then a rush through the air, which is made of noise since nobody has recorded one, and then its fall. A whistle sends a wave over the top, a horn calls a storm back, a klaxon says that a raid has been discovered. Every kind of fight is about as loud as the others. The keys for the volume leave the saver up. The recordings are not in this repository, because their licence does not let them be passed on as sounds: `tools/sound/gather.py` cuts them out of the Sonniss GDC Game Audio bundles, if you have those, by the table beside it, and `make` packs what it made into the app. Without them the battlefield is silent.

## Powder

A fourth view: balls of dry neon pigment are hurled into black air from beyond the edge of the screen and burst where they meet, into crowns, rays, sheets and rolling clouds that hang, curl and sink while the next strike tears through them. Some come past the lens on their way. Every ten to fifteen seconds an act ends in a great strike of three to five large balls at once, each of which bursts back into the wedge it came by, so that no colour hides another.

Nothing of it is drawn beforehand. Up to eighteen million grains, from fine dust to grit, each have a place, a speed and a weight of their own. They push the air, a grid of 2.75 million cells that no more flows into any part of than out of it, and are carried by it. A pixel shows the grain nearest to you, lit through the dust between it and the lamp, which goes slowly from one side to the other. Clumps throw soft shadows on one another, and a ball's crosses the clouds as it flies. Colours that would turn to mud among each other never meet, and as at the microscope nothing blooms: resting pigment is about half as strong again as an ordinary screen can show and what has just been struck up to four times, always in its own hue. On a screen with no room above white it is that hue at its fullest.

It has no end and does not repeat: every act has its own colours, sizes and pace. Every display shows the same air. It moves on for every refresh of the screen, up to 120 times a second, and 60 times a second on battery.

## Glass

A fifth view: a sheet of solid glass, seen flat on, that breaks and heals without end. It breaks as plate glass does. A blow crosses the sheet in a tenth of a second and leaves a crushed heart, a crowd of short cracks and a few that run to the border; between blows single cracks creep, stop, and then snap on, bend square to what they meet, or give out in the middle of a pane. So there is powder at one end and whole panes a third of the picture across at the other. Molten glass runs in along the oldest cracks, glowing, and where it sets the sheet is whole again.

The light comes from the edges and crosses the sheet at once, as light does. There are five lasers of one colour each, two of white light, two bare points of light and two long soft ones; what changes is where each stands, which way it points and how bright it is, and all of that glides. Every ray is followed to its end in every frame, and splits wherever it meets a crack: it is reflected at both faces of the thin gap, and the two reflections interfere, as in a soap film; past the critical angle all of it is turned back, but for what tunnels through; what goes on is bent by the wedge between the faces, violet more than red, and where the faces are ribbed, as broken glass is, it is diffracted into spectra. A ray carries how fast its beam widens, so a curved crack throws the bright lines that a real one does. The cracks are seen by the light round them: the edge, and the face that slants away through the plate, with Newton's fringes on it. 

Nothing blooms: a laser is a hard line of pixels, a point light throws hard shadows, and only a soft light is soft. Brightness above white is as at the microscope. It draws 120 frames a second where the screen does. Every display shows the same sheet.

## How it runs

`install.sh` builds the app, copies it to `~/Applications/VoxelReverie.app` and registers a login agent (`com.jacklusher.voxelreverie`). The agent watches HID idle time:

- After 30 s with no input, it fades in fullscreen on every display.
- It doesn't start while something holds a display-sleep assertion. Video players, calls and presentations all do that.
- It doesn't start while the screen is locked or the displays are asleep.
- Any mouse or keyboard input dismisses it within a frame or two.
- V, at the battlefield, changes how it is seen instead, and that is how it comes up from then on.
- B instead files a bug report: the last 6 to 8 s of the first screen as video, the camera, clock and GPU time for the last 10 s, and replay commands, in `~/Library/Application Support/STRATA/Bug Reports/<date>/`. A window then asks what you saw (Return saves `note.txt`, Esc skips). The menu bar item's "Bug Reports…" opens the folder. With `tools/bugfix/fixer` switched on, saving the note starts the fix: the menu says how the last report stands (being fixed; fixed, with the film of the clip above and the same moment now below; needs you), and a notification says when it is done.
- It never keeps the display awake. Your normal display-sleep and lock settings still apply, and it gets out of the way when the display sleeps or the system screensaver starts.
- On battery or in Low Power Mode it renders at a lower scale and 30 fps.
- On EDR-capable displays, highlights extend into HDR headroom: lit step lips, sun glitter on water, the sun, the moon and bright stars. Headroom is capped at 4x.

It comes back where it was. As it goes it puts away what it was showing, in `~/Library/Application Support/STRATA/Resume/`, and goes on from there the next time:

- the flight's world, its place in it for each display, its hour and its weather: one flight for each biome the menu can pin, and one for all of them;
- each slide's living world, which grows on exactly as if it had never been away (13 to 56 MB a slide). An update that changes the microscope's shaders starts new ones, as a world cannot go on under other rules;
- the battle, which goes on to the same end as if it had never been away (about 10 MB). Any update starts a new one, as does another choice of terrain or armies;
- the powder's seed and the moment it was at. As the saver comes up it throws the last twelve seconds again in the dark, which takes about two, and goes on;
- the sheet of glass, which breaks on exactly as if it had never been away (2 MB). It comes up dark, and then the lamps come on.

What the houses have learned is kept apart from these, in `~/Library/Application Support/STRATA/League.json`, and outlives updates, unless one changes what the networks are told: then the houses begin again as they left school. It is written whole after each battle and each lesson.

It replaces the system screensaver. If you like, set System Settings › Lock Screen › "Start Screen Saver when inactive" to Never, so the two don't compete.

```sh
./install.sh      # build + install + start the agent
./uninstall.sh    # stop the agent and move the app to the Bin
```

## The menu

The menu bar item says what comes up: Voxel Flight, Microscope, Battlefield, Powder, Glass, or all five by turns. Under that are the settings of that view alone, and none of the others':

- **Voxel Flight:** Biome, Time of Day and Dithering, and Begin a New Flight.
- **Microscope:** Slide (Any, or one of the three), and Begin a New World.
- **Battlefield:** Era and Fight (Any, or one; each offers only what goes with the other), Terrain (Any, or one kind of country) and Armies (Any, Two, Three or Four) for battles in the field, View (Strategic, Satellite or Thermal), Sound (Off, When I Start It, or Always), and Begin a New Battle.
- **Powder:** Begin a New Barrage.
- **Glass:** Begin a New Sheet.

Begin a New Flight, World, Battle, Barrage or Sheet starts the saver at once, in place of what that view had put away. Start Now goes on from it. The rest is when the saver starts, the folders of screenshots and bug reports, and quitting the item.

## Flags

| Flag | Meaning |
| --- | --- |
| `--preview` | Show immediately; exits on input |
| `--duration N` | Preview: exit after N seconds |
| `--idle N` | Idle threshold in seconds; overrides the menu's setting (default 30) |
| `--menu` | Run the menu bar item (the installed second agent) |
| `--nodither` | Flat quantised colour, no ordered-dither pattern |
| `--seed N` | A new world from this seed, which is not put away (default: go on from the last showing) |
| `--speed X` | Time multiplier (soak testing). Snapshots honour it too: `--times 60 --speed 20` simulates 1200 s |
| `--battery` | Force the battery-quality path |
| `--biome N` | Pin the biome, by number (1 to 9) or name; 0 or unset: the seed's own |
| `--scene S` | `flight`, `microscope`, `battle`, `powder`, `glass` or `both` (all of them by turns); overrides the menu's choice |
| `--slide S` | The microscope's slide: `wild`, `dividing` or `soup`; unset, each world draws one |
| `--view V` | What the battlefield is seen through: `strategic`, `satellite` or `thermal`; unset, what the menu says |
| `--sound S` | When the battlefield is heard: `off`, `started` (only when somebody started the saver, as a preview is) or `always`; unset, what the menu says |
| `--era E`, `--action A` | The age (`bronze`, `antiquity`, `medieval`, `powder`, `greatWar`, `worldWar`, `jets`, `drones`) and the sort of fight (`battle`, `trenches`, `streets`, `siege`, `raid`, `rescue`, `sea`); unset, what the menu says |
| `--terrain T`, `--armies N` | The battlefield's country, by name, and how many armies (2 to 4); unset, each battle draws them, though outside the age of powder there are always two |
| `--league file` | The houses that fight, from a bug report's `league.json`; unset, a snapshot's are as they left school |
| `--headroom X` | Snapshots: EDR headroom to render with (default 0, none) |
| `--serve path` | Serve `--screenshot` jobs on a Unix socket (what `tools/vrr` starts) |
| `--screenshot out.png --times 10,60 --size WxH --scale S` | Render offscreen PNGs after simulating to each time |
| `--phase P`, `--day N`, `--pitch R`, `--debug M` | Snapshot overrides: day phase (0 = sunrise), the day (it picks each night's lit beacons and rites), camera pitch, debug view |

Environment: `VR_TIMING=1` logs GPU frame times and world regeneration, and `VR_DEBUG=1` logs idle and activation decisions.
Snapshot test switches: `VR_MOTION=1` (with `VR_MOTION_FRAMES=n`, `VR_FRAMES=n`) advances the camera between frames and dumps them,
`VR_CHUNKED=1` updates the LOD rings a piece per frame as live, `VR_COARSE_FULL=1` rebuilds them whole every frame,
`VR_LODSHIFT=v` moves the rings' centre v voxels ahead of the camera, `VR_POWER_FLIP=i` switches power source at frame i,
and `VR_PIECES=1` regenerates a map one timed command buffer per piece.
`VR_AWAY=1` puts the flight away and takes it up again before each picture, as between two showings.
`VR_EXPOSURE=e` holds a bug report's recorded exposure, and `VR_BUGTEST=s` runs s seconds of any view recording as the saver does, then
writes a report into `<screenshot>_reports/`. `VR_PATH=file` renders a recorded camera path frame by frame, and
`./bugclip.sh "<bug report folder>" [app] [out.mp4]` uses it to prove a fix: the report's clip over the same camera path
through the build, in one video. For any other view it uses `--replay <folder> --film <mp4>`, which makes the same moments again.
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
  - `Camera/`: the valley- and ridge-following autopilot, its shot director, placement and terrain sampling, and `Voyage`, a flight put away.
  - `Wildlife/`: the flocks (species, spawning, flight, upload), `Sight` (what a frame can show of a bird) and `PopLog`.
  - `World/`: `Terrain` (the shown map's CPU copy and what stands on it), `FarHeights`, the map's table layouts and decoders, `Provinces`, sites, giants and towers.
  - `Islands/`: floating islands' records, bounds and shading table. `Sky/`: the day clock and the key light. `Render/`: scene tiles.
  - `Microscope/`: the slides.
  - `Battle/`: the `Engagement` (which age, what sort of fight), the `Field` and the ways over it, the arms and units, `Command`, which posts the units, the generals' `Council` and the `Scheme` it settles on, and the `League` of houses.
  - `Powder/`: the `Barrage`, all that is thrown and when, from a seed; the `Hue`s and which of them may meet; the `Berths` of each ball's grains; and the camera's `Gaze`.
  - `Glass/`: the `Cracks`, how the sheet breaks and heals, and how it is put away.
  - `Config/`: command-line `Settings`, the views (`Scene`), the `Knobs` (every VR_* switch), biomes. `Diagnostics/`: the event log. `Math/`: smoothstep.
- `Sources/Strata/`: the GPU and the app.
  - `GPU/`: the shader library and pipelines, and the uniform layouts the shader shares (`Frame`, `ShadowBake`, `VineBake`).
  - `World/`: the 1-voxel map (`World`: async double-buffered regeneration in pieces, landing a finished map), the LOD rings (`Clipmap`), towers and the giants' strands.
  - `Render/`: `Renderer` (simulation and frame setup) and its passes: bakes, scene, resolve and post, lamps, shadows, clouds, far heights, display.
  - `Microscope/`: the cultures (`Culture` and its three kinds, on a `Lab`), the `Dish` every display shares, what it is seen as (`Specks`, `Water`, and a `Plate` of trails for each display), `Kept`, a world put away, and `Microscope`, one display's look at it.
  - `Battle/`: `Theatre`, the fights one after another, which every display shares; `Fight`, what it asks of any of them; `Battle`, the soldiers on the GPU; `Board`, a display's map of them, and `Camera`, its photograph or thermal picture; `Pieces`, every vehicle and ship from above; and the `Ground` under it; `Truce`, a battle put away; and `Battlefield`, one display's view. `Craft+*.swift` draw every vehicle, siege engine, beast, aircraft and ship from straight above, in metres, with `CraftPen`, and `Pieces` puts them on the picture of any fight.
  - `Powder/`: the `Studio` every display shares, with the grains, the clock and a frame for each size of display; the `Air`; and `Powder`, one display's view.
  - `Glass/`: the `Pane` every display shares, with its lamps and the light in it; and `Glass`, one display's view.
  - `Sound/`: what a fight says of itself each tick (`Din`), made into what is to be heard and when (`Score`), and played (`Synth`, `Orchestra`) from the `Bank` of recordings.
  - `Snapshot/`: `--screenshot` runs and their test modes (poses, listings, the VR_FLIGHT soak, VR_PATH replay, PNG).
  - `App/`: the idle agent, power and lock probes, fullscreen windows, dismissal, what is put away between showings (`Resume`), prefs and the menu bar item. `BugReport/`: the B-key report. `Server/`: `--serve`.
- `Sources/voxelreverie/main.swift`: the executable's entry point.
- `Shaders/`: the flight's Metal library. `Saver.metal` is its only translation unit and includes the rest in declaration order:
  `Common` (Frame, constants, function constants), `Noise`, `World` (climate, relief, towers, islands, caves), `Life` (trees,
  jungle, giants, vines, birds), `Sites` (hamlets, lamps), `Maps` (coarse rings, mips), `Trace` (the quadtree voxel DDA),
  `Surface`, `Shade`, `Light`, `Sky`, `Atmos` (fog, mist, smoke, sea of cloud), `Water`, and `Passes` (the scene, vine,
  mote, TAA, post and capture entry points).
- `Shaders/Microscope/`: a second library, `Microscope.metallib`, for the cultures and the specks and water they are seen through, so no view's shaders weigh on another's.
- `Shaders/Battle/`: a third, `Battle.metallib`, for the soldiers and the board they are seen on, and the same once more as `BattleCamera.metallib`, with what only the satellite's camera sees. `Shaders/Common/Random.metal` and `Light.metal` are what it shares with the microscope.
- `Shaders/Powder/`: a fourth, `Powder.metallib`: the grains, the air and its pressure, the light in the dust, and the picture.
- `Shaders/Glass/`: a fifth, `Glass.metallib`: where the light goes and the optics of a crack, the strips of light that are drawn of it, what the cracks and the melt show, and the picture. `Shaders/Common/Pressed.metal`, how light above white is fitted to a screen, is what it shares with the powder.
- `tests/StrataTests/`: the shader's contracts with the CPU (`Shader/`: probe kernels built against `Shaders/` at test time) and the bug report's `state.json` against `bugclip.sh`.
- `tools/golden.sh`: output regression check; renders a fixed set and compares sha256s with `tests/golden/manifest.sha256` (`tests/fixtures/golden_path.txt` is its recorded-path replay).
- `tools/microscope/`: the workbench (`make culture`), which grows the saver's own cultures offline: stills, contact sheets over a number or a seed, clips, hour-long soaks with a census, division counts and frame times.
- `tools/sound/`: `gather.py` makes the bank of recordings from its table, `takes.json`, and `arrows.py` its volleys of arrows (or puts them into a bank that is already there); `look.py` draws spectrograms of what the workbench wrote and says how much of it comes again; `judge.py`, `sync.py` and `whole.py` measure what a fight sounds like, whether it comes with its picture, and what is left of a recording in it.
- `tools/battle/`: the battlefield's workbench (`make battle`), which fights the saver's own battles offline: stills, clips, battles and whole wars logged side by side, one put away and taken up again, and frame times.
- `tools/powder/`: the powder's workbench (`make powder`), which throws the saver's own powder offline: stills, contact sheets, clips in HDR, how full the screen is from moment to moment, hour-long soaks, frame times, and the programme of what is thrown.
- `tools/glass/`: the glass's workbench (`make glass`), which breaks and lights the saver's own sheet offline, likewise. `tools/darkroom/` is what the two make their pictures and films with. `tools/cracks/` draws the sheet's cracks alone, on the CPU, or writes them out.
- `tools/`: `vrgpu` (the shared GPU lock) and `vrr` (the warm render server), the render sets `render.sh` and `golden.sh`, `mutants.py` (shows each unit test bites), `lint.sh` (unused shader code, `make lint`); `perf/` GPU and battery timing (`bench.sh`, `soak.sh`, `powersoak`); `frames/` measures and stacks rendered frame sequences; `sky/` mirrors the sky clock (VR_PATH files, the meteor schedule).
