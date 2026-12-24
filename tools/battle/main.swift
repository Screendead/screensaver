// The battle's workbench: fights the saver's own battles offline. `make battle` builds it to build/battle/battle; run it under
// tools/vrgpu. With no arguments it lists its verbs.
import Foundation
import Metal
import QuartzCore
import Strata
import StrataCore
import simd

let usage = """
  still <out.png> --at 10,60       pictures after that many seconds of battle (one file per time)
  clip  <out.mp4> --from 30 --secs 10 [--fps 60] [--speed 1]
  map   <out.png>                  the ground alone, with its camps and places (no GPU)
  play  --secs 300                 fights it out and logs the armies and a digest of every man, every ten seconds or --every 1;
                                   --marks 1: and how many men are astray, or tremble
        --away 40                  and puts the battle away after that many seconds, to take it up again
  war   --secs 900                 battles one after another as the saver shows them, --away s as well; logs each one's end
  live  --secs 60 [--fps 60]       the saver's own clock and frames in real time; logs the CPU ms of each kind of frame
  school <out.genome> --secs 600   schools a genome against itself on the staff's table, from --against or from noise (no GPU)
        --house Rosalind           within that house's leaning among the arms
  graduate <House+Schooled.swift> --against <folder>   writes the houses' genomes into the source that ships them (no GPU)
  duel  [<out.mp4|out.png>] [--scene name]
                                   trials of units on made-up ground: with no scene, the table of who beats whom (tools/battle/Duel.swift)
  lesson <a.genome> --against <b.genome> --house Rosalind --secs 230 --threads 2   what a beaten house learns while the next battle is on,
                                   and whether it holds (no GPU)
  wits full --against none --set battles=60   what it is worth to have a general who plans: full, quick, rash or none (no GPU)
  foresee --set battles=150,fit=0  whether the generals' exercise foretells what comes of their plans; fit: tries at better odds for it (no GPU)
  market <a.genome>                what more of each arm is worth to an army; about half the battles each, if the prices are right (no GPU)
  tricks [--minds a.genome] --count 6   how often phantoms, saboteurs, mines and rockets tell, over whole battles on the table (no GPU)
  reckon                           the same duels on the staff's table, beside what the soldiers did (no GPU)
  trial  <a.genome> --against <b.genome> --set battles=200   how often the first beats the second, on fresh fields (no GPU)
  bench --at 20,60                 GPU ms of a tick and of a picture at each time (run it under tools/vrgpu --time)
  survey --count 200 [--threads 4] makes that many fields and says which fall short, and how long they take (no GPU)
  sheet <out.png> [--marks 1]      every landform's ground, drawn small on one sheet; marks: its camps and places too
  land  <out.png> [--marks 1]      one field's ground
  ground                           GPU ms of the ground alone (run it under tools/vrgpu --time)
  all:  --seed n --size WxH --terrain t --armies 2..4 --league file.json --set name=value,... --span s [--center x,y]
        --minds a.genome,b.genome  who commands each side: a file, or drilled, infant, none
        --headroom 4               for a screen that shows 4 times white: the picture is saved 4 times darker
"""

struct Arguments {
    var verb = "help", file = "", size = SIMD2(1728, 1116), seed: UInt32 = 1, span: Double?, center: SIMD2<Double>?
    var times: [Double] = [30], from = 30.0, secs = 10.0, fps = 60, speed = 1.0, headroom: Float = 1, scene = "", away: Double?, every = 10.0, set: [String: Float] = [:]
    var landform: Landform?, armies: Int?, league = League(), minds: [String] = [], rival = "", bent: String?, threads = 0, count = 200, marks = false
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
            case "--scene": scene = next()
            case "--away": away = Double(next())
            case "--terrain", "--landform": landform = Landform(rawValue: next())
            case "--armies": armies = Int(next())
            case "--league":
                let file = next()
                guard let l = League(contentsOf: URL(fileURLWithPath: file)) else { print("no league in \(file)"); exit(2) }
                league = l
            case "--headroom": headroom = Float(next()) ?? 1
            case "--count": count = Int(next()) ?? 200
            case "--threads": threads = Int(next()) ?? 0
            case "--marks": marks = next() != "0"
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
        plans(t.battle.command)
        print(measure(t.battle.command))
    }
case "clip":
    let t = theatre(), out = target(a.size), film = Film(a.file, a.size, fps: a.fps)
    t.picture(at: a.from, into: out, fixed: fixed)
    for f in 0..<Int(a.secs * Double(a.fps)) { autoreleasepool {
        t.picture(at: a.from + Double(f + 1) * a.speed / Double(a.fps), into: out, lead: 0, fixed: fixed)
        film.add(pixels(out))
    } }
    film.end()
    print(measure(t.battle.command))
case "play":
    var t = theatre(), s = 0.0
    let start = CACurrentMediaTime()
    while s < a.secs {
        if let away = a.away, away <= s, away > s - a.every { t.run(to: away); t = again(t) }
        guard t.run(to: s) else { break }
        plans(t.battle.command)
        print(measure(t.battle.command), String(format: "%016llx", t.battle.likeness), a.marks ? contact(t.battle.command) + "; " + astray(t.battle) + "; " + trembling(t) : "")
        s += a.every
    }
    print(measure(t.battle.command), String(format: "%016llx", t.battle.likeness))
    print(String(format: "%.1f s of battle in %.1f s", t.battle.command.time, CACurrentMediaTime() - start))
case "war":
    var t = theatre(), s = 0.0, slow = 0.0, fought = t.seed
    while s < a.secs { autoreleasepool {
        if let away = a.away, away >= s, away < s + 1.0 / 30 { t = again(t) }
        s += 1.0 / 30
        let before = CACurrentMediaTime(), late = t.battle.command
        t.pass(to: s)
        slow = max(slow, CACurrentMediaTime() - before)
        guard t.seed != fought else { return }
        fought = t.seed
        print(measure(late))
        print(String(format: "%5.0f s: the next, seed \(t.seed), %@, %@; the slowest tick since the last took %.1f ms", s, t.battle.command.field.landform.rawValue,
                     t.battle.command.houses.map { "\($0.name) (\($0.won) of \($0.fought))" }.joined(separator: " against "), slow * 1000))
        slow = 0
    } }
    print(measure(t.battle.command))
case "live":
    let t = theatre(), out = target(a.size), start = CACurrentMediaTime(), room = DispatchSemaphore(value: 3), slot = 1000 / Double(a.fps)
    var fought = t.seed, kinds: [String: [Double]] = [:]
    for f in 0..<Int(a.secs * Double(a.fps)) { autoreleasepool {
        Thread.sleep(forTimeInterval: max(start + Double(f) / Double(a.fps) - CACurrentMediaTime(), 0))
        room.wait()
        let began = CACurrentMediaTime(), n = t.battle.n, making = t.preparing
        t.advance(to: began)
        let cb = t.queue.makeCommandBuffer()!
        t.draw(cb, display: 0, into: out, headroom: a.headroom, fixed: fixed)
        cb.addCompletedHandler { _ in room.signal() }
        cb.commit()
        let took = (CACurrentMediaTime() - began) * 1000
        let kind = t.seed != fought ? "the change of battles" : t.battle.n == n ? "no tick" : making ? "a tick, the next battle being made" : t.preparing ? "the verdict" : "a tick"
        kinds[kind, default: []].append(took)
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
        var life: [Double] = [], frame: [Double] = [], mind: [Double] = []
        for _ in 0..<120 { autoreleasepool {
            let one = t.queue.makeCommandBuffer()!, two = t.queue.makeCommandBuffer()!, before = CACurrentMediaTime()
            t.battle.tick(one)
            mind.append((CACurrentMediaTime() - before) * 1000)
            t.draw(two, display: 0, into: out, headroom: a.headroom, fixed: fixed)
            one.commit()
            two.commit()
            two.waitUntilCompleted()
            life.append((one.gpuEndTime - one.gpuStartTime) * 1000)
            frame.append((two.gpuEndTime - two.gpuStartTime) * 1000)
        } }
        print("at \(Int(s)) s, \(a.size.x)x\(a.size.y): a tick, GPU ms \(line(life)); command, CPU ms \(line(mind)); a picture, GPU ms \(line(frame))")
    }
case "school": school()
case "trial": trial()
case "graduate": graduate()
case "reckon": reckon()
case "tricks": tricks()
case "lesson": lesson()
case "market": market()
case "wits": wits()
case "toll": toll()
case "foresee": foresee()
case "duel": a.scene.isEmpty ? table() : play(scene: a.scene)
case "map":
    let field = Field(seed: a.seed, size: SIMD2(1728, 1120), landform: a.landform, sides: a.sides), g = field.grid
    var px = [UInt8](repeating: 0, count: g.x * g.y * 4)
    for i in 0..<(g.x * g.y) {
        let line = i % g.x + 1 < g.x && Int(field.height[i] / 5) != Int(field.height[i + 1] / 5) || i + g.x < field.height.count && Int(field.height[i] / 5) != Int(field.height[i + g.x] / 5)
        px[i * 4] = field.water[i] > 0 ? 200 : line ? 150 : 0
        px[i * 4 + 1] = UInt8(min(field.cover[i] * 90, 255)) + (line ? 90 : 0)
        px[i * 4 + 2] = field.going[i] <= 0 && field.water[i] <= 0 ? 160 : line ? 90 : 0
    }
    png(px, g, a.file)
case "survey": survey()
case "camps": camps()
case "sheet", "land": lands()
case "ground": groundBench()
default:
    print(usage)
    exit(a.verb == "help" ? 0 : 2)
}
