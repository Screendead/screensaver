import Metal
import simd
import StrataCore

/// One battle: the soldiers, who live on the GPU (Shaders/Battle, whose Rules and records this mirrors), and the command that posts them.
package final class Battle: Fight {
    struct Rules {
        var size: SIMD2<Float>, cells: SIMD2<Int32>
        var n: UInt32 = 0, seed: UInt32, shots: UInt32, bursts: UInt32, units: UInt32
        var fear: Float, calm: Float, dread: Float, shove: Float, blast: Float, wrath: Float, shock: Float = 0, cut: Float = 0
        var squares = SIMD2<Int32>(), goals = SIMD2<Int32>(), open: UInt32 = 1, pace: Float = 8, kinds: UInt32 = 6, rigs: UInt32 = 0, works: UInt32 = 0, tinder: UInt32 = 0
    }
    static let soldier = 48, figure = 16, sense = 32, shot = 32, burst = 32, grave = 16, burstTicks = 64, fallen = 1024
    /// Ticks in a second of battle, by which soldiers and command reckon.
    package static let rate = 30
    private static let rush: Float = 900
    /// Ticks in a second of whoever looks on. At five, a unit is 0.4 m and all goes as fast as it does in life: foot march at a metre and a half a second and charge at a run, horse trot
    /// and gallop. All that is not a man, a flash, a flag, a falling shell, keeps the onlooker's time. What happens in a tick is seen between the last one and it.
    /// While the councils of a night sit, and hardly anybody stirs, it goes by at `haste`; and what nobody needs to see goes by in the dark, at `rush`.
    package private(set) var pace: Float
    package private(set) var seconds: Float
    private let life: Float, haste: Float
    /// The onlooker's seconds at each whole second of the fight so far: when he saw what the battle's clock says was done.
    private var clock: [Float] = []
    /// `hour`: where a trial has the sun stand, if it is not -9. A siege has days and nights of its own.
    package var sun: Float { hour > -9 ? hour : command.besieging?.sun(command.time) ?? command.light ?? command.sun }
    private let hour: Float
    /// Where it stood as the last tick ended and as the one before did, and between the two: daylight does not come by steps.
    private var suns: (was: Float, now: Float)?
    func sun(_ part: Float) -> Float { suns.map { $0.was + ($0.now - $0.was) * part } ?? sun }
    /// Ticks before command hears what a tick did: long enough that it never waits for the GPU, and always the same, so that a battle is
    /// always the same battle.
    static let late = 3

    package let lab: Lab, engagement: Engagement
    package let command: Command
    package internal(set) var n = 0
    private(set) var rules: Rules
    let count: Int, ground: Ground, havoc: Havoc, reek: Reek, rigs: Rigs, guises: Guises
    /// What else there is to see, lowest first.
    private(set) var layers: [any Layer] = []
    /// Where one looks in a city.
    var glide: Glide?
    package private(set) var gunner: Gunner, heats: [Gunner.Heat] = []
    /// The men as the last tick left them, and room to sort them in.
    let men: MTLBuffer
    private let sorted: MTLBuffer, figures: MTLBuffer, order: MTLBuffer, tallies: MTLBuffer, rows: MTLBuffer, start: MTLBuffer
    private let senses: MTLBuffer, wounds: MTLBuffer
    /// `drills`: what its troops can do (Drill).
    let drills: MTLBuffer, shots: MTLBuffer, bursts: MTLBuffer, graves: MTLBuffer, heads: MTLBuffer
    private let fallen: MTLBuffer, versus: MTLBuffer, unitOf: MTLBuffer, places: MTLBuffer, ranks: MTLBuffer, dressed: MTLBuffer, hosts: MTLBuffer
    /// How many men each unit had in hand when it last dressed its ranks.
    let numbers: MTLBuffer
    /// The way from each place to the nearest where men can take cover.
    private let lodge: MTLTexture
    /// Where whatever drives can go in a city, which is not into its houses.
    private let lanes: MTLTexture?
    /// What is built on the field, and the roads round it, which change when that does.
    let works: Works
    private var paths: Paths
    private let flights: MTLBuffer
    /// The corners of the wall that a garrison keeps to.
    private let wall: MTLBuffer?
    /// For each tick not yet reported: what command told the men, what they report, and the work that reports it.
    var posts: [MTLBuffer], trails: [MTLBuffer], musters: [MTLBuffer]
    /// And what there was to hear of it, counted where it happened (Shaders/Battle/Din.metal); the last of these made into what the fight says.
    let heard: [MTLBuffer]
    /// How likely a single shot of small arms is to be told of by itself, and a machine gun's: by how many fired when it was last listened to.
    var odds = SIMD2<Float>(1, 1)
    package internal(set) var din = Din()
    /// If somebody listens: told on the main thread, with the tick's number, as soon as the GPU has done with a tick and `din` is what it had to say. What
    /// is heard is no part of the battle, so it need not wait three ticks as command's news must.
    package var aloud: ((Int) -> Void)?
    private var flying: [MTLCommandBuffer?]
    package private(set) var won: Int?
    /// How dark the picture was kept a tick ago, and is now.
    private var dim: (was: Float, now: Float) = (0, 0)
    package func dark(_ part: Float) -> Float { dim.was + (dim.now - dim.was) * part }
    /// (Chosen as the light goes.)
    package private(set) var ahead = ""
    /// Flags command does not give yet, by unit, for trials.
    package var also: [Int: UInt32] = [:]
    /// Strikes of a trial's own, by side 0, for the next tick.
    package var bolts: [(at: SIMD2<Float>, size: Float, kind: Strike.Kind)] = []
    package private(set) var reports: [Report]

    package init(_ lab: Lab, _ command: Command, _ engagement: Engagement = Engagement(Wish(era: .powder, action: .battle), seed: 0)) {
        self.lab = lab
        self.command = command
        self.engagement = engagement
        gunner = command.gunner
        (life, haste) = (lab.number("pace", Command.life), lab.number("haste", 60))
        pace = command.cadence ?? (command.night > 0 ? haste : life)
        seconds = -1 / pace
        let field = command.field, size = SIMD2<Float>(field.size), units = command.units.count
        count = command.soldiers
        works = Works(lab, command, slots: Battle.late + 1)
        if let siege = command.besieging { command.fortify(lab.number("walls", siege.walls)) }
        paths = Works.paths(lab, command)
        rigs = Rigs(lab, command)
        guises = Guises(lab, men: count, units: units)
        rules = Rules(size: size, cells: SIMD2(Int32(field.size.x / 4), Int32(field.size.y / 4)), seed: lab.seed, shots: 32768, bursts: 64, units: UInt32(units),
                      fear: lab.number("fear", 0.035), calm: lab.number("calm", 0.08), dread: lab.number("dread", 0.32),
                      shove: lab.number("shove", 0.25), blast: lab.number("blast", 30), wrath: lab.number("wrath", 0.02), shock: lab.number("shock", 0.22) * command.sting, cut: lab.number("cut", 0.028),
                      squares: paths.squares, goals: paths.goals, open: paths.open ? 1 : 0, pace: pace, kinds: UInt32(command.era.troops.count), rigs: UInt32(rigs.count), tinder: command.afield && !rigs.plain ? 1 : 0)
        ground = Ground(lab, field)
        havoc = Havoc(lab, field, minded: command.afield ? Battle.late + 1 : 0)
        lodge = Fronts.lodgings(lab, field)
        lanes = engagement.action == .streets ? Paths.shore(lab, field.grid, field.driven.map { !$0 }) : nil
        reek = Reek(lab, field)
        hour = lab.number("sun", -9)
        let cells = Int(rules.cells.x * rules.cells.y)
        men = lab.buffer(count * Battle.soldier)
        sorted = lab.buffer(count * Battle.soldier)
        figures = lab.buffer(count * Battle.figure)
        order = lab.buffer(count * 8)
        places = lab.buffer(count * 8)
        ranks = lab.buffer(count * 8)
        dressed = lab.buffer(count * 4)
        hosts = lab.buffer(Int((rules.cells.x + 1) / 2 * ((rules.cells.y + 1) / 2)) * 16)
        fallen = lab.buffer(Battle.fallen * Battle.burst)
        tallies = lab.buffer(cells * 4)
        rows = lab.buffer(Int(rules.cells.y + 1) * 4)
        start = lab.buffer((cells + 1) * 4)
        senses = lab.buffer(count * Battle.sense)
        wounds = lab.buffer(count * 4)
        numbers = lab.buffer(units * 4)
        shots = lab.buffer(Int(rules.shots) * Battle.shot)
        bursts = lab.buffer(Int(rules.bursts) * Battle.burstTicks * Battle.burst)
        graves = lab.buffer(count * Battle.grave)
        heads = lab.buffer(32)
        for b in [tallies, wounds, numbers, shots, bursts, graves] { lab.clear(b) }
        // Shots fired, bursts this tick, and the graves, as the arguments of a draw.
        lab.write([0, 0, 0, 1, 0, 0] as [UInt32], to: heads)
        let device = lab.gpu.device
        func filled<T>(_ values: [T]) -> MTLBuffer { values.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: max($0.count, 16))! } }
        // What is shot and thrown keeps the onlooker's time, in which its speed was laid down, eight ticks to a second.
        let quicker = 8 / (command.cadence ?? life)
        drills = filled((command.afield ? command.era.age.fielded : command.era.troops.map(\.drill)).map { var d = $0; d.flight *= quicker; return d })
        versus = filled(command.era.age.versus)
        flights = filled(paths.flights)
        wall = command.field.stronghold.map { filled($0.corners) }
        unitOf = filled(command.units.enumerated().flatMap { i, u in repeatElement(UInt32(i), count: u.men) })
        posts = (0...Battle.late).map { _ in lab.buffer(units * MemoryLayout<Post>.stride, shared: true) }
        trails = (0...Battle.late).map { _ in lab.buffer(units * Command.trail * 8, shared: true) }
        musters = (0...Battle.late).map { _ in lab.buffer(units * 32, shared: true) }
        heard = (0...Battle.late).map { _ in lab.buffer(Battle.heardWords * 4, shared: true) }
        flying = Array(repeating: nil, count: Battle.late + 1)
        reports = command.units.map(\.report)
        let told = Told(self)
        layers = [works, told]
        if command.night > 0 { layers.insert(contentsOf: Night(self, with: told.teller).parts, at: 1) }

        if let f = ground.fronts { layers.append(f); works.others = command.field.works.count }
        if let f = Flares(field) { layers.append(f) }
        if command.besieging != nil { layers.append(Leaguer()); layers.append(Breaches()) }
        tell(0)
        lab.now { $0.run("enlist", SIMD2(count, 1), buffers: [men, unitOf, posts[0], drills], rules) }
        rigs.harness(self)
        if rigs.count > 0 { layers.append(rigs) }
        for s in 0..<command.sides where Int(lab.number("air", 15)) >> s & 1 == 0 { command.skies?.ground(s) }
        if command.skies != nil { layers += [ShieldLayer(), SkiesLayer(lab)] as [any Layer] }
    }

    /// Command's posts, but that a unit takes up a new shape, or a new number of files, only as it dresses its ranks. It does so every
    /// second, oftener while it wheels, and at once when it is told to stand otherwise.
    private func tell(_ slot: Int) {
        func told(_ slot: Int) -> UnsafeMutablePointer<Post> { posts[slot].contents().bindMemory(to: Post.self, capacity: reports.count) }
        let to = told(slot), was = told((slot + posts.count - 1) % posts.count)
        for (i, u) in command.units.enumerated() {
            var p = command.posts[i]
            let old = was[i], r = reports[i], men = max(Float(p.men), 1), wheels = simd_dot(p.face, old.face) < 0.9998
            // In camp every man keeps the fire he lies by; they are numbered afresh as they fall in.
            let camped = p.flags & Post.camped != 0, falls = (p.flags ^ old.flags) & Post.camped != 0 && n > 0
            let dress = !camped && (n == 0 || falls || p.shape != old.shape || abs(p.gap - old.gap) > 0.01 || (n + i * 7) % (wheels ? 8 : 32) == 0)
            if !dress, !camped { (p.files, p.gap) = (old.files, old.gap) }
            let lost = UInt32(max(1 - (r.men + r.broken) / men, 0) * 127), runs = UInt32(min(r.broken / men, 1) * 127)
            p.orders = (dress ? 1 : 0) | lost << 1 | runs << 8 | UInt32((u.target ?? -1) + 1) << 15 | UInt32(min(r.engaged, 1) * 127) << 25
            p.flags |= also[i] ?? 0
            // Those behind press on after a front that gains ground.
            if u.charges, r.engaged > 0.02, u.arm != .horse { p.at += p.face * min(max(simd_dot(r.at - u.middle, p.face), 0) + 4, 60) }
            to[i] = p
        }
        command.trails.withUnsafeBytes { trails[slot].contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        memset(musters[slot].contents(), 0, musters[slot].length)
        works.clear(slot)
        havoc.clear(slot)
        memset(heard[slot].contents(), 0, heard[slot].length)
    }
    /// Goes on from where another left off.
    fileprivate func resume(_ was: Battle) { (n, seconds, pace, clock, also, gunner) = (was.n, was.seconds, was.pace, was.clock, was.also, was.gunner) }
    /// The posts of the last tick, for drawing.
    var latest: MTLBuffer { posts[max(n - 1, 0) % posts.count] }

    /// What the units reported `late` ticks ago.
    private func hear() {
        guard n >= Battle.late else { return }
        let slot = (n - Battle.late) % posts.count
        if let f = flying[slot] {
            if f.status != .completed { f.waitUntilCompleted() }
            // Work the GPU gave up on counted nobody. That is no news of anybody; and the battle is no longer the one its seed makes, which whoever compares it has to know.
            if let e = f.error {
                let what = "battle: the tick \(n - Battle.late) failed on the GPU: \(e.localizedDescription)"
                BugLog.note(what)
                fputs(what + "\n", stderr)
                return
            }
        }
        let m = musters[slot].contents().bindMemory(to: SIMD8<Int32>.self, capacity: reports.count), p = posts[slot].contents().bindMemory(to: Post.self, capacity: reports.count)
        for i in reports.indices {
            let v = m[i], in_hand = Float(v[0])
            guard v[0] > 0 else { reports[i] = Report(men: 0, broken: Float(v[1]), at: reports[i].at, nerve: 0); continue }
            // How far they are from their middle on average is a little less than the root of the mean square.
            let middle = SIMD2(Float(v[2]), Float(v[3])) / (8 * in_hand), spread = max(Float(v[4]) / in_hand - simd_length_squared(middle), 0).squareRoot() * 0.94
            reports[i] = Report(men: in_hand, broken: Float(v[1]), at: p[i].at + middle, spread: spread, nerve: Float(v[5]) / (256 * in_hand), engaged: Float(v[6]) / in_hand)
        }
        works.hear(slot, command)
        havoc.hear(slot, command)
        let fired = heard[slot].contents().bindMemory(to: UInt32.self, capacity: Battle.heardWords) + Battle.heardSpent
        for s in command.houses.indices { command.pay(s, (0..<16).map { Int(fired[s * 16 + $0]) }) }
    }
    /// For whoever listens off the main thread's own time, as the workbench does: waits for the last tick's work, and has `din` say what there was to hear in it.
    package func settle() {
        guard n > 0 else { return }
        let slot = (n - 1) % posts.count
        flying[slot]?.waitUntilCompleted()
        listen(to: heard[slot])
    }

    struct Shot { var from: SIMD2<Float>, to: SIMD2<Float>, born: UInt32, lands: UInt32, side: UInt32, burst: UInt32 }
    /// Command's own strikes join the shots in flight, as if units there are not had fired them.
    private func launch(_ p: Pass) {
        func shot(_ k: Int, _ from: SIMD2<Float>, _ to: SIMD2<Float>, _ delay: Float, _ size: Float, _ side: Int, _ kind: Strike.Kind) -> Shot {
            Shot(from: from, to: to, born: UInt32(n), lands: UInt32(n + max(2, Int(delay * Float(Battle.rate)))),
                 side: UInt32(side) | UInt32(command.era.troop(.guns)?.slot ?? 0) << 2 | UInt32(0xFFFFF - k) << 5 | (command.era == .powder ? 0 : 15 << 26), burst: UInt32(size) | kind.rawValue << 10)
        }
        let new = command.strikes.enumerated().map { k, s in shot(k, s.from, s.to, s.delay, s.size, s.side, s.kind) }
            + bolts.enumerated().map { k, b in shot(1000 + k, b.at, b.at, 0.1, b.size, 0, b.kind) }
        bolts = []
        guard !new.isEmpty, let b = new.withUnsafeBytes({ lab.gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
        p.run("launch", SIMD2(new.count, 1), buffers: [b, shots, heads], rules)
    }

    /// A tick of battle. Each needs a command buffer that is committed before the next `late` are asked for.
    package func tick(_ cb: MTLCommandBuffer) {
        hear()
        // In the dark no less happens than would have been seen.
        (command.tempo, command.clock) = (pace == Battle.rush ? wanted : pace, seconds)
        command.advance(by: 1 / Float(Battle.rate), reports)
        let slot = n % posts.count
        tell(slot)
        if n % Battle.rate == 0 { clock.append(seconds + 1 / pace) }
        if let roads = works.lay(cb, self) { (paths, rules.squares, rules.goals, rules.open) = (roads, roads.squares, roads.goals, roads.open ? 1 : 0) }
        rules.works = command.field.built.isEmpty ? 0 : command.besieging != nil ? 3 : engagement.action == .streets ? 2 : 1
        n += 1
        // What there is nothing to see in is left out: the light goes, the fight goes on behind it as fast as it can, and the light comes back.
        let idle = command.idle, dark = dim.now
        if idle, dark == 0 { ahead = command.ahead }
        if idle, dark >= 1 { pace = Battle.rush }
        // In the light the pace changes within about half a second of the onlooker's, never at once.
        else if pace == Battle.rush { pace = wanted } else { pace += (wanted - pace) * min(2 / pace, 1) }
        seconds += 1 / pace
        suns = (suns?.now ?? sun, sun)
        dim = (dark, min(max(dark + (idle ? 1 : -1) / (pace * 0.8), 0), 1))
        (rules.n, rules.pace) = (UInt32(n), pace)
        if won == nil, victor != nil { won = n }
        let p = Pass(cb, lab.gpu), all = SIMD2(count, 1), cells = Int(rules.cells.x * rules.cells.y), lines = SIMD2(Int(rules.cells.y), 1), one = SIMD2(1, 1), was = posts[(slot + posts.count - 1) % posts.count]
        p.run("clearPlaces", all, buffers: [places])
        p.run("stand", all, buffers: [men, places, posts[slot], trails[slot]])
        p.run("rows", all, buffers: [places, unitOf, posts[slot], ranks, numbers])
        p.run("files", all, buffers: [places, unitOf, posts[slot], ranks, dressed])
        p.run("tally", all, buffers: [men, tallies], rules)
        p.run("rowSum", lines, buffers: [tallies, rows], rules)
        p.run("rowScan", one, buffers: [rows, start], rules)
        p.run("rowFill", lines, buffers: [tallies, rows, start], rules)
        p.run("place", all, buffers: [men, order, tallies, start, posts[slot], dressed], rules)
        p.run("settle", SIMD2(cells, 1), buffers: [order, start, tallies])
        p.run("gather", all, buffers: [men, order, sorted, figures, wounds, start, posts[slot]], rules)
        rigs.gather(p, self, sorted, start, posts[slot])
        p.run("wipe", SIMD2(hosts.length / 4, 1), buffers: [hosts])
        p.run("host", all, buffers: [figures, start, hosts], rules)
        p.run("newTick", SIMD2(Int(rules.bursts), 1), buffers: [heads, bursts], rules)
        launch(p)
        p.run(rigs.plain ? "fight" : "fightRich", all, textures: [ground.relief, works.built], buffers: [figures, start, posts[slot], drills, senses, wounds, shots, heads, sorted, numbers, trails[slot], was, versus] + rigs.about(n), rules)
        if rules.works != 0 { p.run("ward", SIMD2(Int(rules.shots), 1), textures: [works.built], buffers: [shots], rules) }
        p.run(rigs.plain ? "land" : "landRich", SIMD2(Int(rules.shots), 1), textures: [ground.land], buffers: [shots, figures, start, drills, wounds, fallen, heads] + rigs.about(n).prefix(3), rules)
        p.run("fall", one, buffers: [fallen, bursts, heads], rules)
        if rules.works != 0 { p.run(rigs.plain ? "shield" : "shieldRich", all, textures: [works.built, ground.land], buffers: [sorted, start, drills, bursts], rules) }
        if case let gas = Flares.gas(command), !gas.isEmpty, let b = gas.withUnsafeBytes({ lab.gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) {
            p.run("choke", all, buffers: [sorted, start, drills, b], UInt32(gas.count), rules)
        }
        p.run(rigs.plain ? "move" : command.afield ? "moveField" : "moveRich", all, textures: [ground.land, paths.shore, lodge, lanes ?? paths.shore, havoc.blaze],
              buffers: [sorted, men, start, posts[slot], drills, senses, wounds, bursts, trails[slot], flights, musters[slot], numbers, graves, heads, paths.roads, paths.stands,
                        was, hosts, rigs.was(n), rigs.now(n), rigs.crews, rigs.of, shots], rules, havoc.wind)
        if let wall { p.run("hem", all, buffers: [men, posts[slot], wall], rules, UInt32(wall.length / 8)) }
        guises.tick(p, self, order: order, start: start, posts: posts[slot])
        p.run("dinCount", SIMD2(max(count, Int(rules.shots)), 1), buffers: [men, senses, start, bursts, shots, heard[slot], drills], rules, odds)
        // The plans that havoc draws are made by generals: a scripted battle has none.
        havoc.tick(p, self, slot)
        for l in layers { l.tick(p, self) }
        if let c = command.campaign, let to = command.quarter { glide = (glide ?? Glide(field: command.field.size, now: seconds)).toward(to, c.count, now: seconds) }
        p.add(lab.gpu.points("dentVertex", "dentFragment", into: ground.relief.pixelFormat), Int(rules.bursts), into: ground.relief, clearing: false, buffers: [bursts], rules, SIMD2<Float>(ground.relief.size))
        p.end()
        reek.tick(cb, self)
        // As the light comes back he is where it is wanted, and nobody has seen him go there.
        let unseen = dark >= 1 && !idle, asks = unseen || gunner.asks(at: seconds), rate = pace / Float(Battle.rate)
        if unseen { gunner.forget() }
        if asks { heats = command.heats(&gunner, dt: rate / 2, ahead: Gunner.ahead * rate) }
        gunner.tick(asks ? heats : nil, at: seconds, dt: 1 / pace)
        flying[slot] = cb
        if let aloud {
            let tick = n
            cb.addCompletedHandler { [weak self] _ in DispatchQueue.main.async {
                // Unless the battle has gone four ticks on meanwhile, and the numbers are another tick's.
                guard let self, self.n < tick + Battle.late else { return }
                self.listen(to: self.heard[slot])
                aloud(tick)
            } }
        }
    }

    /// Ticks a second the onlooker ought to see just now.
    private var wanted: Float {
        if let c = command.cadence { return c }
        // By night, while the councils sit, nobody stirs but the scouts and the messengers.
        return command.eve.map { $0.spoken < command.sides } ?? false ? haste : life
    }
    /// The onlooker's seconds at a moment of the battle's clock, in seconds: one that is still to come is as far off as the pace of this moment makes it.
    func seen(at time: Float) -> Float {
        guard time < 1e6 else { return time }
        let x = max(time + command.night, 0), k = Int(x)
        guard k + 1 < clock.count else { return seconds + 1 / pace + (time - command.time) * Float(Battle.rate) / pace }
        return clock[k] + (clock[k + 1] - clock[k]) * (x - Float(k))
    }
    /// A digest of every man, every body and the ground: two battles that agree in it are the same battle.
    package var likeness: UInt64 {
        let g = ground.relief.size, bodies = rigs.count > 0 ? rigs.now(n) : nil, all = lab.buffer(men.length + g.x * g.y * 4 + (bodies?.length ?? 0), shared: true), cb = lab.queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!
        e.copy(from: men, sourceOffset: 0, to: all, destinationOffset: 0, size: men.length)
        e.copy(from: ground.relief, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: g.x, height: g.y, depth: 1),
               to: all, destinationOffset: men.length, destinationBytesPerRow: g.x * 4, destinationBytesPerImage: g.x * g.y * 4)
        if let bodies { e.copy(from: bodies, sourceOffset: 0, to: all, destinationOffset: men.length + g.x * g.y * 4, size: bodies.length) }
        e.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        let w = all.contents().bindMemory(to: UInt32.self, capacity: all.length / 4)
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for i in 0..<count where w[i * 12 + 11] & 1 != 0 { for k in 0..<12 { h = (h ^ UInt64(w[i * 12 + k])) &* 0x100_0000_01B3 } }
        for i in (men.length / 4)..<(all.length / 4) { h = (h ^ UInt64(w[i])) &* 0x100_0000_01B3 }
        for k in command.works { h = (h ^ UInt64(k.stands.bitPattern)) &* 0x100_0000_01B3 }
        return h
    }
}

// What the theatre asks of a fight.
extension Battle {
    package convenience init?(_ lab: Lab, _ e: Engagement, _ houses: [House], from put: (n: Int, parts: [Data])? = nil) {
        let sides = houses.count, old = e.era.number < Era.powder.number
        // Nobody built star forts before there were guns to keep off.
        let field = Field(seed: lab.seed, size: lab.grid, landform: e.terrain ?? (old && Landform(drawnBy: lab.seed) == .fortress ? .mesas : nil), sides: sides, for: e)
        guard let put else {
            // On a front the night before is part of the battle, and in a city both sides are still feeling their way in.
            self.init(lab, Command(field: field, houses: houses, men: Int(lab.number("men", Float(Command.men(sides) * sides))) / sides, seed: lab.seed,
                                   wit: [.none, .rash, .quick, .full][min(max(Int(lab.number("wit", 3)), 0), 3)], eve: field.setting == nil && lab.number("eve", 1) > 0), e)
            return
        }
        guard put.parts.count > 3, put.parts[1].count >= 8, put.parts[1].count % 4 == 0, let command = Command(field: field, kept: put.parts[0]), let gunner = try? PropertyListDecoder().decode(Gunner.self, from: put.parts[2]) else { return nil }
        self.init(lab, command, e)
        guard lab.unpack(Array(put.parts.dropFirst(3)), into: living) else { return nil }
        (n, self.gunner) = (put.n, gunner)
        let clocks = put.parts[1].withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        (seconds, pace, clock) = (clocks[0], clocks[1], Array(clocks.dropFirst(2)))
    }
    package var kept: [Data]? {
        guard let command = command.kept, let gunner = try? PropertyListEncoder().encode(gunner), let parts = lab.pack(living) else { return nil }
        return [command, ([seconds, pace] + clock).withUnsafeBytes { Data($0) }, gunner] + parts
    }

    package var victor: Int? { command.victor }
    /// Whoever has the most men in hand.
    package var leader: Int {
        var men = [Float](repeating: 0, count: command.sides)
        for u in command.units where !u.phantom { men[u.side] += u.report.men }
        // When night comes on a siege the place is still its garrison's.
        return command.besieging != nil ? 1 : men.indices.max { men[$0] < men[$1] }!
    }
    /// Its night does not count towards how long it may last.
    package var longest: Int { Int((lab.number("longest", command.campaign != nil ? 240 : command.besieging == nil ? 180 : Siege.dawn + Siege.last + 30) + command.night) * Float(Battle.rate)) }
    package func award(to side: Int) { command.award(to: side) }
    package var plans: [Int?]? { command.kinds }
    package var patient: Bool { get { command.patient } set { command.patient = newValue } }
    package func easel() -> any Easel { Board(self) }
    package var telling: Telling? { command.telling }
    package var tally: Tally { command.tally }
    package var labels: [Label] { command.labels }
    package var story: String { zip(command.houses.indices, command.houses).map { s, h in "\(h.name) \(Int(command.units.reduce(0) { $0 + ($1.side == s && !$1.phantom ? $1.report.men : 0) }))" }.joined(separator: ", ") }
    package var account: [String: Any] {
        ["terrain": command.field.landform.rawValue, "terrainChosen": engagement.terrain != nil, "armies": command.sides, "men": command.soldiers, "houses": command.houses.map(\.name)]
    }
}

extension Battle {
    package struct Man { package var at: SIMD2<Float>, pace: Float, unit: Int, rank: Int, broken: Bool }
    /// Every man on the field, for the workbench to look into.
    package var people: [Man] {
        let all = lab.buffer(men.length, shared: true), cb = lab.queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!
        e.copy(from: men, sourceOffset: 0, to: all, destinationOffset: 0, size: men.length)
        e.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        return (0..<count).compactMap { i in
            let m = all.contents() + i * Battle.soldier, mood = m.load(fromByteOffset: 44, as: UInt32.self)
            guard mood & 1 != 0 else { return nil }
            return Man(at: m.load(as: SIMD2<Float>.self), pace: simd_length(m.load(fromByteOffset: 8, as: SIMD2<Float>.self)) * Float(Battle.rate),
                       unit: Int(m.load(fromByteOffset: 32, as: UInt32.self)), rank: Int(m.load(fromByteOffset: 36, as: UInt32.self)), broken: mood & 2 != 0)
        }
    }
}

/// A battle that someone scripts, and a board to watch it on.
package final class Trial {
    package private(set) var battle: Battle
    package let queue: MTLCommandQueue
    private var board: Board

    package init?(gpu: GPU, seed: UInt32, command: Command, overrides: [String: Float] = [:]) {
        guard let queue = gpu.device.makeCommandQueue(), let lab = Lab(gpu: gpu, queue: queue, seed: seed, aspect: 1, grid: command.field.size, overrides: overrides) else { return nil }
        self.queue = queue
        battle = Battle(lab, command)
        board = Board(battle)
    }
    /// Puts the soldiers away and takes them up again, under the same command.
    package func renew() {
        let was = battle, parts = was.lab.pack(was.living)!
        battle = Battle(was.lab, was.command)
        guard battle.lab.unpack(parts, into: battle.living) else { return }
        battle.resume(was)
        board = Board(battle)
    }
    package func tick() {
        let cb = queue.makeCommandBuffer()!
        battle.tick(cb)
        cb.commit()
    }
    package func draw(_ part: Float, into out: MTLTexture, optic: Optic = .strategic, fixed: (SIMD2<Double>, Double)? = nil) {
        let cb = queue.makeCommandBuffer()!
        board.draw(cb, part: part, into: out, headroom: 1, optic: optic, dawn: 1, dusk: 0, fixed: fixed)
        cb.commit()
        cb.waitUntilCompleted()
    }
}
