// The battle's workbench: fights the saver's own battles offline. `make battle` builds it to build/battle/battle; run it under
// tools/vrgpu. With no arguments it lists its verbs.
import Foundation
import Metal
import QuartzCore
import Strata
import StrataCore
import simd

let usage = """
  still <out.png> --at 10,60       pictures after that many seconds of the fight, the night before a battle among them (one file per time)
  contrast <still.png> --at 60     how far each man who stands alone is told from the ground about him in a still of that moment (--view, and --span and --center, as it was made)
  clip  <out.mp4> --from 30 --secs 10 [--fps 60] [--speed 1]   from that many seconds of the fight, for so many of the onlooker's, with its sound
  din   <out.wav> --from 30 --secs 20   what the fight sounds like; --marks 1: through the engine the saver plays through (it plays nowhere)
        --sound cannon [--count 6] [--power 1] [--center x,y]   one sound alone, or --sound all: how loud each is
        --bank <folder>             recorded takes (bank.pcm, bank.json) to play wherever there is one of a voice; build/sounds is looked in too, then where
                                    the saver looks; --set bank=0: the synthesizer alone
        --scene name                a scene played from a script, for fights nobody fights yet (tools/battle/Scenes.swift); no name lists them; fleet: a naval battle of --era, fought out (no GPU)
  map   <out.png> [--marks 1]      where men can go: red nobody, blue too deep, light blue to wade, green woods; marks as for sheet (no GPU)
  play  --secs 300                 fights it out and logs the armies and a digest of every man, every ten seconds or --every 1;
                                   --marks 1: and how many men are astray, or tremble, stand where it burns, or sit in vehicles hull against hull,
                                   and at the end for how many seconds formed units of one side lay across each other, why, and where it was worst
        --corps 1                  and what each corps has been told and how far it has come; in trenches and in a city, how the attack goes (2: and every unit, for tools/perf/pace.py)
        --away 40                  and puts the battle away after that many seconds, to take it up again
  war   --secs 900                 battles one after another as the saver shows them, --away s as well; logs each one's end
  live  --secs 60 [--fps 60]       the saver's own clock and frames in real time; logs late frames, and the CPU ms of each kind of frame
        --turn 3                   and goes on to the next view every so many seconds, as the V key does
  school <out.genome> --secs 600   schools a genome against itself on the staff's table, from --against or from noise (no GPU)
        --house Rosalind           within that house's leaning among the arms
  graduate <House+Schooled.swift> --against <folder>   writes the houses' genomes into the source that ships them (no GPU)
  duel  [<out.mp4|out.png>] [--scene name]
                                   trials of units on made-up ground: with no scene, the table of who beats whom (tools/battle/Duel.swift)
  lesson <a.genome> --against <b.genome> --house Rosalind --secs 230 --threads 2   what a beaten house learns while the next battle is on,
                                   and whether it holds (no GPU)
  council --seed 3                 what each side's council of war makes of its options, tried on the staff's table (no GPU)
  wits full --against rash --set battles=60,whole=1   what it is worth to have a general who thinks: full, quick, rash or none (no GPU)
        --marks 1                  and for how long formed units lay across each other
  sky --era jets --count 12         what the war in the air is worth to who alone has it, beside what a corps is worth (no GPU)
  market <a.genome>                what more of each arm is worth to an army; about half the battles each, if the prices are right (no GPU)
  tricks [--minds a.genome] --count 6   how often phantoms, saboteurs, mines and rockets tell, over whole battles on the table (no GPU)
  reckon                           the same duels on the staff's table, beside what the soldiers did (no GPU)
        --scene parapet            a scene of works on the staff's table: parapet, stakes, breach (tools/battle/Works.swift)
  fit <age.json> --era x           every sort of troops of an age against every other, soldiers against soldiers
  fitted [<Ages+Odds.swift>] --against <folder>   the odds under which the staff's table comes to the same, from a file for each age: bronze.json and so on;
                                   --marks 1: how near it comes, for each (no GPU)
  trial  <a.genome> --against <b.genome> --set battles=200   how often the first beats the second, on fresh fields (no GPU)
  bench --at 20,60                 GPU ms of a tick and of a picture at each time (run it under tools/vrgpu --time)
  survey --count 200 [--threads 4] makes that many fields and says which fall short, and how long they take (no GPU)
  sieges --era medieval --count 6   that many sieges on the staff's table (no GPU), or --marks 1: by the soldiers; who won, how each storm went and what it cost
  fleets --era powder --count 8    that many naval battles fought out without a picture: when they met, who won and what it cost (no GPU)
        --away 62                  or whether each age's is the same battle twice, and when put away after so many seconds and taken up again (no GPU)
  sheet <out.png> [--marks 1]      every landform's ground, drawn small on one sheet; marks: its camps and places too
  land  <out.png> [--marks 1]      one field's ground
  ground                           GPU ms of the ground alone (run it under tools/vrgpu --time)
  place <out.png> --era jets --action rescue [--set place=0..8]   a raid's place as its seed makes it, drawn plainly (no GPU)
  raids --count 100 [--threads 4]  that many raids from --seed on: who wins how often, how long they take, and how each ended (no GPU)
  mail --seed 5 --secs 200         all that is told of a battle fought on the staff's table (no GPU)
  letters <out.png>                the lettering of every age
  tour  <folder>                   every fight of every age as map, camera and thermal, four moments to a sheet, and what is said in it: for a look at all of it
                                   (--era and --action: those alone; --view satellite or thermal: no other; at --size 1296x838 some ten minutes)
  seams [<worst.png>] --count 40   whether the picture runs on from tick to tick: how far it jumps as one ends and the next begins, in every fight at its busiest or --at so many
                                   seconds; --whole 1: through every optic; a file: the worst of them, before, after, and four times what differs
  tally --secs 400                 whether the legend's numbers agree with the fight, tick by tick to its end, in every fight of every age or of --era and --action
  twitch --from 30 --secs 5        whether units turn or step back and forth from tick to tick, or stop and go, as nobody would
  sync  [--count 3]                whether every gun, hit and splash at sea and in a raid is heard as it is seen, and where: all of them, or --era and --action; from --from or its first
                                   shot, for --secs of light (no GPU; armies in the field: tools/sound/sync.py, on a film)
  gaze  [--count 3]                how well the thermal sight chooses where to look, over whole fights: every one, or --era and --action, for so many seeds; --marks 1: every moment
  craft <out.png|out.mp4>          every vehicle, engine, beast, aircraft and ship there is, by age, through --view; --zoom chariot,jet: those alone, large;
                                   --set turn=,aim=,heat=,beat=,harm=,lift=,sun=,names=0, and in a clip spin=,sweep=,dies= (tools/battle/Sheet.swift)
  all:  --era powder --action battle --view strategic   the age, the sort of fight and what it is seen through: any pair of the first two, finished or not
        --seed n --size WxH --terrain t --armies 2..4 --league file.json --set name=value,... --span s [--center x,y]
        --eve 0                    a battle begins at sunrise, every man in his place, and not in camp the night before
        --curtain 1                as the saver shows it: whatever is fought out of sight is over before the light comes up (live, always)
        --minds a.genome,b.genome  who commands each side: a file, or drilled, infant, none
        --set air=1                only the first side flies (a bit for each); 0 nobody
        --headroom 4               for a screen that shows 4 times white: the picture is saved 4 times darker
        --set sun=0.1              the hour, for a mass battle and for land and sheet: 1 noon, 0 the horizon, -0.3 night
"""

struct Arguments {
    var verb = "help", file = "", size = SIMD2(1728, 1116), seed: UInt32 = 1, span: Double?, center: SIMD2<Double>?
    var times: [Double] = [30], from = 30.0, secs = 10.0, fps = 60, speed = 1.0, headroom: Float = 1, scene = "", away: Double?, every = 10.0, set: [String: Float] = [:]
    var landform: Landform?, armies: Int?, league = League(), minds: [String] = [], rival = "", bent: String?, threads = 0, count = 200, marks = false, whole = false, curtain = false, corps = 0
    var era: Era?, action: Action?, optic = Optic.strategic, turn: Double?, sound = "", power: Float = 1, bank = ""
    /// How many armies a field alone is made for.
    var sides: Int { armies ?? 2 }

    init(_ a: [String]) {
        var i = 1
        func next() -> String { i += 1; return i < a.count ? a[i] : "" }
        func numbers(_ s: String, _ by: Character = ",") -> [Double] { s.split(separator: by).compactMap { Double($0) } }
        while i < a.count {
            switch a[i] {
            case "--size": let p = numbers(next(), "x"); size = SIMD2(Int(p[0]), Int(p[1]))
            case "--seed": seed = UInt32(next()) ?? 1
            case "--span": span = Double(next())
            case "--center": let p = numbers(next()); center = SIMD2(p[0], p[1])
            case "--at": times = numbers(next())
            case "--from": from = Double(next()) ?? 30
            case "--secs": secs = Double(next()) ?? 10
            case "--fps": fps = Int(next()) ?? 60
            case "--speed": speed = Double(next()) ?? 1
            case "--against": rival = next()
            case "--house": bent = next()
            case "--minds": minds = next().split(separator: ",").map(String.init)
            case "--every": every = Double(next()) ?? 10
            case "--sound": sound = next()
            case "--bank": bank = next()
            case "--power": power = Float(next()) ?? 1
            case "--scene", "--zoom": scene = next()
            case "--away": away = Double(next())
            case "--terrain", "--landform": landform = Landform(rawValue: next())
            case "--armies": armies = Int(next())
            case "--era": era = Era(rawValue: next())
            case "--action": action = Action(rawValue: next())
            case "--turn": turn = Double(next())
            case "--view": optic = Optic(rawValue: next()) ?? .strategic
            case "--league":
                let file = next()
                guard let l = League(contentsOf: URL(fileURLWithPath: file)) else { print("no league in \(file)"); exit(2) }
                league = l
            case "--headroom": headroom = Float(next()) ?? 1
            case "--count": count = Int(next()) ?? 200
            case "--threads": threads = Int(next()) ?? 0
            case "--marks": marks = next() != "0"
            case "--corps": corps = Int(next()) ?? 1
            case "--whole": whole = next() != "0"
            case "--curtain": curtain = next() != "0"
            case "--eve": set["eve"] = Float(next()) ?? 1
            case "--set": for s in next().split(separator: ",") { let p = s.split(separator: "="); if p.count == 2 { set[String(p[0])] = Float(p[1]) } }
            default: if verb == "help" { verb = a[i] } else { file = a[i] }
            }
            i += 1
        }
        if threads < 1 { threads = verb == "survey" ? 4 : 8 }
        // A battle is fought on the landform its seed draws: the next seed that draws the one asked for.
        if let landform, ["still", "clip", "play", "bench"].contains(verb) { while Landform(drawnBy: seed) != landform { seed += 1 } }
    }
}

let a = Arguments(CommandLine.arguments)
setvbuf(stdout, nil, _IOLBF, 0)

/// What whoever looks on has been told, once each, by his own seconds.
nonisolated(unsafe) var read = Set<String>()
func words(_ c: Command) {
    for l in c.telling.lines.sorted(by: { $0.born < $1.born }) where l.born < c.clock && read.insert("\(l.side) \(l.words) \(l.born)").inserted {
        print(String(format: "  %6.1f - %5.1f  %@  %@%@", l.born, l.gone, c.houses[l.side].name.padding(toLength: 9, withPad: " ", startingAt: 0), l.words, l.struck == nil ? "" : "  (struck out)"))
    }
}
/// How each side's day has gone, once each.
func annals(_ c: Command) { for l in c.annals where read.insert("annals \(l.words)").inserted { print(String(format: "      %5.1f s  %@", l.at, l.words)) } }
/// What each general means to do, whenever one has changed his mind.
nonisolated(unsafe) var told: [Float] = []
func plans(_ c: Command) {
    for (s, p) in c.schemes.enumerated() where told.count <= s || told[s] != p.made {
        if told.count <= s { told.append(p.made) } else { told[s] = p.made }
        print(String(format: "      %5.1f s  %@: %@", p.made, c.houses[s].name, c.intent(s)))
    }
}

switch a.verb {
case "still":
    let t = theatre(), out = target(a.size)
    for s in a.times.sorted() {
        t.picture(at: s, into: out, headroom: a.headroom, fixed: fixed)
        png(pixels(out), a.size, a.times.count == 1 ? a.file : a.file.replacingOccurrences(of: ".png", with: "_\(Int(s)).png"))
        tell(t.fight)
    }
case "contrast": contrast()
case "clip":
    let t = theatre(), out = target(a.size), silent = a.file + ".silent.mp4", film = Film(silent, a.size, fps: a.fps), track = Track(seed: a.seed)
    track.warm(t, until: a.from)
    t.picture(at: a.from, into: out, fixed: fixed)
    (t.ears, track.speed, track.fps) = (track, a.speed, Double(a.fps))
    for _ in 0..<Int(a.secs * Double(a.fps)) { autoreleasepool {
        t.picture(after: a.speed / Double(a.fps), into: out, fixed: fixed)
        if let b = t.fight as? Battle { words(b.command) }
        film.add(pixels(out))
    } }
    film.end()
    track.join(silent, into: a.file)
    tell(t.fight)
case "play":
    var t = theatre(), s = 0.0
    let start = CACurrentMediaTime()
    var crossed = Crossings()
    while s < a.secs {
        // Twice a second somebody looks whether anybody walks through anybody.
        if a.marks { for k in stride(from: s - a.every + 0.5, to: s, by: 0.5) where k > 0 { guard t.run(to: k) else { break }; if let c = (t.fight as? Battle)?.command { crossed.look(c) } } }
        if let away = a.away, away <= s, away > s - a.every { t.run(to: away); t = again(t) }
        guard t.run(to: s) else { break }
        if a.corps > 0, let c = (t.fight as? Battle)?.command, case let cut = c.dispatches.filter({ $0.lost != nil }), !cut.isEmpty { print("        \(cut.count) messages lost on the way just now, \(cut.filter { $0.manner == .wire }.count) by wire") }
        if a.corps > 0, let l = (t.fight as? Battle)?.command.account { print("        " + l) }
        if a.corps > 0 { for l in (t.fight as? Battle)?.command.corps(each: a.corps > 1) ?? [] { print("        " + l) } }
        if let sky = (t.fight as? Battle)?.command.skies { print("         " + sky.story, (t.fight as! Battle).command.will.map { String(format: "%.2f", $0) }.joined(separator: ":")) }
        if let b = t.fight as? Battle { words(b.command); annals(b.command) }
        tell(t.fight, digest: true, marks: a.marks ? (t.fight as? Battle).map { contact($0.command) + "; " + astray($0) + "; " + trembling(t) + "; " + jostling($0) } : nil)
        s += a.every
    }
    if let b = t.fight as? Battle { annals(b.command) }
    tell(t.fight, digest: true)
    if a.marks { print("over \(Int((t.fight as? Battle)?.command.time ?? 0)) s, " + crossed.words); for l in crossed.worst(a.corps > 0 ? 40 : 8) { print("      " + l) } }
    print(String(format: "%.1f s of the fight in %.1f s", Double(t.fight.n) / Double(Battle.rate), CACurrentMediaTime() - start))
case "war":
    var t = theatre(), s = 0.0, slow = 0.0, fought = t.seed
    while s < a.secs { autoreleasepool {
        if let away = a.away, away >= s, away < s + 1.0 / 30 { t = again(t) }
        s += 1.0 / 30
        let before = CACurrentMediaTime(), late = t.fight
        t.pass(to: s)
        slow = max(slow, CACurrentMediaTime() - before)
        guard t.seed != fought else { return }
        fought = t.seed
        tell(late)
        print(String(format: "%5.0f s: the next, seed \(t.seed), \(t.fight.engagement.era.rawValue) \(t.fight.engagement.action.rawValue), %@; the slowest tick since the last took %.1f ms", s,
                     (t.fight as? Battle).map { "\($0.command.field.landform.rawValue), " + $0.command.houses.map { "\($0.name) (\($0.won) of \($0.fought))" }.joined(separator: " against ") } ?? t.fight.story, slow * 1000))
        slow = 0
    } }
    tell(t.fight)
case "live":
    let asked = CACurrentMediaTime(), t = theatre(), out = target(a.size), start = CACurrentMediaTime(), room = DispatchSemaphore(value: 3), slot = 1000 / Double(a.fps)
    var fought = t.seed, kinds: [String: [Double]] = [:]
    print(String(format: "made ready in %.1f s, at tick %d", start - asked, t.fight.n))
    t.warm()
    for f in 0..<Int(a.secs * Double(a.fps)) { autoreleasepool {
        Thread.sleep(forTimeInterval: max(start + Double(f) / Double(a.fps) - CACurrentMediaTime(), 0))
        room.wait()
        let began = CACurrentMediaTime(), n = t.fight.n, making = t.preparing, turns = a.turn.map { f > 0 && f % Int($0 * Double(a.fps)) == 0 } ?? false
        if turns { t.optic = t.optic.next }
        t.advance(to: began)
        let fight = (CACurrentMediaTime() - began) * 1000
        let cb = t.queue.makeCommandBuffer()!
        t.draw(cb, display: 0, into: out, headroom: a.headroom, fixed: fixed)
        cb.addCompletedHandler { _ in room.signal() }
        cb.commit()
        let took = (CACurrentMediaTime() - began) * 1000
        let kind = turns ? "a new view" : t.seed != fought ? "the change of battles" : t.fight.n == n ? "no tick" : making ? "a tick, the next battle being made" : t.preparing ? "the verdict" : "a tick"
        kinds[kind, default: []].append(took)
        if took > slot { print(String(format: "%5.1f s: late, %.1f ms, \(kind), of which the fight %.1f", began - start, took, fight)) }
        if t.seed != fought { fought = t.seed; print(String(format: "%5.1f s: the next battle, seed \(fought)", began - start)) }
    } }
    for _ in 0..<3 { room.wait() }
    for _ in 0..<3 { room.signal() }
    print(String(format: "CPU ms of the frames, of %.1f there are:", slot))
    for (k, v) in kinds.sorted(by: { $0.key < $1.key }) {
        let s = v.sorted()
        print(String(format: "  \(k): %d frames, median %.1f, p95 %.1f, worst %.1f, %d over", s.count, s[s.count / 2], s[s.count * 95 / 100], s.last!, s.filter { $0 > slot }.count))
    }
case "bench":
    let t = theatre(), out = target(a.size)
    for s in a.times.sorted() {
        t.run(to: s)
        func line(_ v: [Double]) -> String { let s = v.sorted(); return String(format: "median %.2f  p95 %.2f  worst %.2f", s[s.count / 2], s[s.count * 95 / 100], s.last!) }
        var life: [Double] = [], frame: [Double] = [], mind: [Double] = [], easel: [Double] = []
        for _ in 0..<120 { autoreleasepool {
            let one = t.queue.makeCommandBuffer()!, two = t.queue.makeCommandBuffer()!, before = CACurrentMediaTime()
            t.fight.tick(one)
            mind.append((CACurrentMediaTime() - before) * 1000)
            let drawing = CACurrentMediaTime()
            t.draw(two, display: 0, into: out, headroom: a.headroom, fixed: fixed)
            easel.append((CACurrentMediaTime() - drawing) * 1000)
            one.commit()
            two.commit()
            two.waitUntilCompleted()
            life.append((one.gpuEndTime - one.gpuStartTime) * 1000)
            frame.append((two.gpuEndTime - two.gpuStartTime) * 1000)
        } }
        print("at \(Int(s)) s, \(a.size.x)x\(a.size.y): a tick, GPU ms \(line(life)); command, CPU ms \(line(mind)); a picture, GPU ms \(line(frame)), and the CPU ms of asking for it \(line(easel))")
    }
case "din": din()
case "school": school()
case "trial": trial()
case "graduate": graduate()
case "reckon": a.scene.isEmpty ? reckon() : worksReckoned()
case "fit": fit()
case "fitted": fitted()
case "tricks": tricks()
case "lesson": lesson()
case "market": market()
case "wits": wits()
case "sky": sky()
case "council": council()
case "sieges": sieges()
case "duel": a.scene.isEmpty ? table() : play(scene: a.scene)
case "map": map()
case "survey": survey()
case "fleets": fleets()
case "camps": camps()
case "sheet", "land": lands()
case "mail": mail()
case "letters":
    guard let device, let gpu = GPU(device: device, library: "Battle"), let queue = device.makeCommandQueue() else { exit(1) }
    let out = target(a.size)
    specimen(gpu, queue, into: out, optic: a.optic, headroom: a.headroom)
    png(pixels(out), a.size, a.file)
case "ground": groundBench()
case "place": place()
case "raids": raids()
case "craft": craftSheet()
case "tour": tour()
case "seams": seams()
case "tally": tallies()
case "gaze": gaze()
case "sync": sync()
case "twitch": twitch()
default:
    print(usage)
    exit(a.verb == "help" ? 0 : 2)
}
