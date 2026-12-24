import Foundation
import simd

/// Somewhere on a field, as those who fight there call it: the north ford, and at, in or on it.
package struct Spot {
    package var name: String, how: String
    /// Only a part of the front, which nobody can carry or lose as he can a hill.
    package var loose: Bool
    package init(_ name: String, _ how: String, loose: Bool = false) { (self.name, self.how, self.loose) = (name, how, loose) }
    package var at: String { how + " " + name }
    /// Nothing one could point at.
    var dull: Bool { loose || name.hasSuffix("plain") || name.hasSuffix("road") }
    /// At the beginning of a sentence.
    package var start: String { name.prefix(1).uppercased() + name.dropFirst() }
}

extension Era {
    /// What those who fight in it call an arm of theirs.
    func calls(_ arm: Arm) -> String {
        switch arm {
        case .horse: return self == .bronze ? "chariots" : self == .medieval ? "knights" : [.antiquity, .powder, .greatWar].contains(self) ? "horse" : "armour"
        case .guns: return self == .bronze || self == .antiquity ? "engines" : "guns"
        case .rangers, .raiders: return "scouts"
        case .foot, .rifles: return "men"
        }
    }
}

/// Something that is so, to be told in few words: what a commander has decided, what somebody has seen, what has just happened. Whoever sends one sees to it that it is true.
package enum Word {
    // By night. What a general means to do, `end`: the end of their line that he goes round, `show`: where he makes his show, `foe`: whom it is against, if there are several; and how often that wins, in ten.
    case plan(Idea.Kind, Spot, end: Spot, show: Spot, foe: String?), odds(Int)
    // What his scouts have found: nobody at one end of their line, or at either; few of them, or most, in one place; more of an arm than he has; more of them, or fewer; a place that
    // nobody holds; what lies between them; that they are awake. And why he does not take the best plan there is.
    case open(Spot), ends, thin(Spot), strong(Spot), more(Arm), outnumbered, few, free(Spot), between(String), awake, expected, unlike
    // Orders by night.
    case scout(Spot), camp(Spot), dig(Spot), march, hide(Spot), bridge(Spot), mine(Spot), ready, advance
    // Orders for the day. `left`: round the enemy's left, as he stands. `last`: whatever it costs.
    case round(left: Bool), pincers(left: Bool), strike(Spot), later(Spot), storm, roll(Spot), draw(Spot), hold(Spot, last: Bool), wait(Spot), show(Spot), lure(Spot), seat, behind, home
    // Reports.
    case nobody(Spot), fires(Spot), met(Spot), guns(Spot), horse(Spot), many(Spot), shadows(Spot), taken(Spot), gone(Spot), through(Spot), cut, beset, failing(Spot), reserve, danger
    case marshal, general, command, powder, sprung(Spot), rockets(Spot), broken(String), victory

    /// As its age would put it. `pick`: which of the ways to say it.
    package func said(_ era: Era, _ pick: Int = 0) -> String {
        /// By a herald, or whoever ran with it; a staff officer with a pencil; a man at a field telephone; an operator at a wireless.
        func say(_ herald: String, _ officer: String, _ wire: String, _ radio: String) -> String {
            let all: String
            switch era {
            case .bronze, .antiquity, .medieval: all = herald
            case .powder: all = officer
            case .greatWar: all = wire
            case .worldWar, .jets, .drones: all = radio
            }
            let ways = all.split(separator: "|")
            return String(ways[pick % ways.count])
        }
        // What an army fights to keep.
        let keep = say("CAMP", "HEADQUARTERS", "H.Q.", "COMMAND POST")
        switch self {
        case .plan(let kind, let main, let end, let show, let foe):
            let at = main.at, them = foe ?? "them"
            switch kind {
            case .through: return foe == nil ? say("Break through \(at).", "Break through \(at).", "Break through \(at).", "Punch through \(at).") : "Break through \(them)."
            case .hook: return say("Ride round \(them) by \(end.name).", "Go round \(them) by \(end.name).", "Go round \(them) by \(end.name).", "Swing round \(them) by \(end.name).")
            case .pincers: return foe == nil ? say("Ride round both ends. Close the ring.", "Round both ends, and close the ring.", "Round both ends. Close the ring.", "Round both ends. Close the ring.") : "Close a ring round \(them)."
            case .oblique: return foe == nil ? say("Crush \(main.name). Then roll them up.", "Crush \(main.name), then roll them up.", "Crush \(main.name). Then roll them up.", "Crush \(main.name). Then roll them up.") : "Crush one wing of \(them)."
            case .feint: return foe != nil || show.name == main.name ? say("Make a show. Then strike \(foe ?? at).", "Make a show, then strike \(foe ?? at).", "Make a show. Then strike \(foe ?? at).", "Fake it. Then hit \(foe ?? main.name).")
                                                                    : say("A show \(show.at). Strike \(at).", "A show \(show.at). Strike \(at).", "A show \(show.at). Strike \(at).", "Fake \(show.name). Hit \(main.name).")
            case .counter: return say("Let \(them) come. Then strike back.", "Let \(them) come. Then strike back.", "Let \(them) come. Then hit back.", "Let \(them) come. Then hit back.")
            case .storm: return foe.map { "All of us, at \($0)." } ?? say("All of us, forward.", "The whole line, forward.", "Over the top, all of us.", "Everybody goes at once.")
            }
        case .odds(let n): return n <= 0 ? "never wins" : "wins \(n) in 10"
        case .open(let p): return say("Nobody guards \(p.name).", "Nobody is watching \(p.name).", "\(p.start) is not held.", "\(p.start) is wide open.")
        case .ends: return say("Nobody guards the ends of their line.", "Both ends of their line hang loose.", "Neither flank is covered.", "Both flanks are wide open.")
        case .thin(let p): return say("They are few \(p.at).", "They are thin \(p.at).", "They are thin \(p.at).", "They're thin \(p.at).")
        case .strong(let p): return say("Most of them lie \(p.at).", "Most of them are \(p.at).", "Most of them are \(p.at).", "Most of them are \(p.at).")
        case .more(let arm): return say("They have more \(era.calls(arm)) than we.", "They have more \(era.calls(arm)) than we have.", "They have more \(era.calls(arm)) than us.", "They have more \(era.calls(arm)) than us.")
        case .outnumbered: return say("They are more than we are.", "There are more of them than of us.", "They outnumber us.", "They outnumber us.")
        case .few: return say("They are fewer than we are.", "There are fewer of them than of us.", "We outnumber them.", "We outnumber them.")
        case .free(let p): return say("Nobody holds \(p.name).", "Nobody holds \(p.name).", "Nobody holds \(p.name).", "Nobody's holding \(p.name).")
        case .unlike: return say("That is not our way.", "That is not our way.", "That is not our way.", "That's not how we fight.")
        case .between(let what): return say("Between us lies only \(what).", "There is only \(what) between us.", "There is only \(what) between us.", "There's only \(what) between us.")
        case .awake: return say("They are awake, and waiting.", "They are awake, and waiting for us.", "They know we are here.", "They know we're here.")
        case .expected: return say("That is what they expect.", "That is what they expect of us.", "That is what they expect.", "That's what they expect.")
        case .scout(let p): return say("RIDE OUT. SEE WHAT LIES \(p.at)", "RECONNOITRE \(p.name)", "PATROL TO \(p.name)", "RECON \(p.name)")
        case .camp(let p): return say("THEIR FIRES BURN \(p.at)", "THEY ARE ENCAMPED \(p.at)", "ENEMY BIVOUAC \(p.at)", "ENEMY LAAGER \(p.at)")
        case .dig(let p): return say("PLANT STAKES \(p.at)", "THROW UP WORKS \(p.at)", "DIG IN \(p.at)", "DIG IN \(p.at)")
        case .march: return say("MARCH BY NIGHT. NO TORCHES", "MARCH TONIGHT, AND NOT A SOUND", "MOVE UP AFTER DARK", "MOVE NOW. NO LIGHTS")
        case .hide(let p): return say("LIE HIDDEN \(p.at) UNTIL DAY", "LIE CONCEALED \(p.at)", "LIE UP \(p.at)", "GO TO GROUND \(p.at)")
        case .bridge(let p): return say("LAY A BRIDGE \(p.at)", "BRIDGE THE RIVER \(p.at)", "SAPPERS TO BRIDGE \(p.at)", "BRIDGING \(p.at)")
        case .mine(let p): return say("DIG PITS \(p.at)", "MINE \(p.name)", "MINES \(p.at)", "MINES LAID \(p.at)")
        case .ready: return say("ALL STAND READY", "ALL IS READY", "ALL READY", "IN POSITION")
        case .advance: return say("FORWARD", "THE ARMY WILL ADVANCE", "OVER THE TOP", "GO. GO. GO.")

        case .round(let left): let l = left ? "LEFT" : "RIGHT"; return say("GO ROUND THEIR \(l). TAKE THEM IN THE BACK", "HOOK ROUND THEIR \(l)|TURN THEIR \(l) FLANK", "TURN THEIR \(l) FLANK", "FLANK \(l). GET BEHIND THEM")
        case .pincers(let left): let l = left ? "LEFT" : "RIGHT"; return say("CLOSE ROUND THEIR \(l). THE OTHERS COME TO MEET YOU", "ROUND THEIR \(l), AND CLOSE THE RING", "CLOSE ROUND THEIR \(l)", "\(l) PINCER. CLOSE THE RING")
        case .strike(let p): return say("BREAK THEM \(p.at)|STRIKE \(p.at)", p.loose ? "BREAK THROUGH \(p.at)|ATTACK \(p.at)" : "BREAK THROUGH \(p.at)|CARRY \(p.name)", "ATTACK \(p.at)", "PUSH THROUGH \(p.at)|ATTACK \(p.at)")
        case .later(let p): return say("WAIT FOR THE HORNS. THEN STRIKE \(p.at)", "WAIT FOR THE HOUR. THEN BREAK THROUGH \(p.at)", "AT ZERO HOUR ATTACK \(p.at)", "ON MY SIGNAL ATTACK \(p.at)")
        case .storm: return say("ALL OF YOU, FORWARD", "THE WHOLE LINE WILL ADVANCE", "GENERAL ATTACK. ALL UNITS", "ALL UNITS ATTACK")
        case .roll(let p): return say("BREAK THEM \(p.at), THEN ROLL THEM UP", "CRUSH THEM \(p.at) AND ROLL UP THEIR LINE", "BREAK IN \(p.at), THEN WHEEL", "BREAK IN \(p.at) AND ROLL THEM UP")
        case .draw(let p): return say("LET THEM COME. THEN STRIKE \(p.at)", "LET THEM COME ON. THEN BREAK THEM \(p.at)", "LET THEM COME, THEN COUNTER-ATTACK \(p.at)", "LET THEM COME. COUNTER \(p.at)")
        case .hold(let p, let last): return last ? say("HOLD \(p.name) TO THE LAST MAN", "HOLD \(p.name) TO THE LAST MAN", "HOLD \(p.name) AT ALL COSTS", "HOLD \(p.name) AT ALL COSTS")
                                                 : say("HOLD \(p.name)|STAND FAST \(p.at)", "HOLD \(p.name)|KEEP THEM BUSY \(p.at)", "HOLD \(p.name)", "HOLD \(p.name)")
        case .wait(let p): return say("KEEP BACK \(p.at) UNTIL I CALL", "STAND IN RESERVE \(p.at)", "RESERVE \(p.at). STAND BY", "RESERVE \(p.at). STAND BY")
        case .show(let p): return say("MAKE A SHOW \(p.at)", "MAKE A SHOW \(p.at)", "DEMONSTRATE \(p.at)", "FEINT \(p.at)")
        case .lure(let p): return say("GIVE GROUND \(p.at). DRAW THEM ON", "FALL BACK SLOWLY. DRAW THEM ON", "GIVE GROUND. DRAW THEM ON", "FALL BACK. DRAW THEM IN")
        case .seat: return say("ON TO THEIR CAMP", "ON TO THEIR HEADQUARTERS", "PRESS ON TO THEIR H.Q.", "GO FOR THEIR COMMAND POST")
        case .behind: return say("THEY ARE BEHIND US. COME BACK", "THEY ARE IN OUR REAR. COME BACK", "ENEMY IN REAR. RETURN AT ONCE", "ENEMY BEHIND US. GET BACK HERE")
        case .home: return say("COME BACK AND STAND BY ME", "FALL BACK UPON \(keep)", "FALL BACK ON \(keep)", "FALL BACK TO THE \(keep)")

        case .nobody(let p): return say("NOBODY \(p.at)", "NOT A SOUL \(p.at)", "ALL QUIET \(p.at)", "\(p.name) IS CLEAR")
        case .fires(let p): return say("MANY FIRES \(p.at)", "A GREAT MANY FIRES \(p.at)", "ENEMY FIRES \(p.at)", "HEAT \(p.at). MANY OF THEM")
        case .met(let p): return say("WE HAVE MET THEM \(p.at)|WE ARE AT THEM \(p.at)", "WE ARE ENGAGED \(p.at)", "IN CONTACT \(p.at)", "CONTACT \(p.at)")
        case .guns(let p): return say("THEIR ENGINES STAND \(p.at)", "THEIR GUNS ARE \(p.at)", "ENEMY BATTERY \(p.at)", "ENEMY GUNS \(p.at)")
        case .horse(let p): return say("THEIR HORSE IS \(p.at)", "THEIR CAVALRY IS \(p.at)", "CAVALRY \(p.at)", "ENEMY ARMOUR \(p.at)")
        case .many(let p): return say("A GREAT HOST \(p.at)", "THEY ARE IN STRENGTH \(p.at)", "ENEMY MASSING \(p.at)", "ENEMY IN STRENGTH \(p.at)")
        case .shadows(let p): return say("THOSE \(p.at) ARE MEN OF STRAW", "THE TROOPS \(p.at) ARE DUMMIES", "\(p.at): DUMMIES", "DECOYS \(p.at)")
        case .taken(let p): return say("\(p.name) IS OURS", "\(p.name) IS OURS|WE HAVE CARRIED \(p.name)", "\(p.name) TAKEN", "\(p.name) IS OURS")
        case .gone(let p): return say("\(p.name) IS LOST", "WE HAVE LOST \(p.name)", "\(p.name) LOST", "WE LOST \(p.name)")
        case .through(let p): return say("WE HAVE BROKEN THEM \(p.at)", "WE ARE THROUGH \(p.at)", "BROKEN THROUGH \(p.at)", "WE'RE THROUGH \(p.at)")
        case .cut: return say("WE ARE CUT OFF", "WE ARE CUT OFF", "SURROUNDED", "WE'RE CUT OFF")
        case .beset: return say("THEY ARE ON BOTH SIDES OF US", "THEY ARE ON BOTH OUR FLANKS", "ENEMY ON BOTH FLANKS", "TAKING FIRE FROM BOTH SIDES")
        case .failing(let p): return p.loose ? say("WE CANNOT STAND MUCH LONGER", "WE CANNOT HOLD MUCH LONGER", "CANNOT HOLD MUCH LONGER", "WE CAN'T HOLD THEM")
                                             : say("WE CANNOT KEEP \(p.name) MUCH LONGER", "WE CANNOT HOLD \(p.name) MUCH LONGER", "CANNOT HOLD \(p.name) MUCH LONGER", "WE CAN'T HOLD \(p.name)")
        case .reserve: return say("WE ARE FAILING. SEND HELP", "SEND THE RESERVE", "SEND UP THE RESERVE", "NEED REINFORCEMENTS NOW")
        case .danger: return say("THEY ARE IN THE CAMP", "THEY ARE AT HEADQUARTERS", "ENEMY AT H.Q.", "THEY'RE AT THE COMMAND POST")

        case .marshal: return say("OUR CAPTAIN HAS FALLEN", "THE MARSHAL IS DOWN", "THE BRIGADIER IS HIT", "WE LOST THE COLONEL")
        case .general: return say("THE KING HAS FALLEN", "THE GENERAL IS DEAD", "THE GENERAL IS DEAD", "THE GENERAL IS DOWN")
        case .command: return say("I LEAD NOW. FOLLOW ME", "I HAVE THE COMMAND", "I HAVE TAKEN COMMAND", "I HAVE COMMAND")
        case .powder: return say("THEIR ENGINES BURN", "WE HAVE BLOWN UP THEIR POWDER", "THEIR SHELLS ARE BLOWN UP", "AMMO DUMP DESTROYED")
        case .sprung(let p): return say("THE PITS HAVE THEM \(p.at)", "THE MINE IS SPRUNG \(p.at)", "MINE BLOWN \(p.at)", "MINES HIT THEM \(p.at)")
        case .rockets(let p): return say("OUR FIRE FALLS ON THEM \(p.at)", "OUR ROCKETS ARE UPON THEM \(p.at)", "ROCKETS FALLING \(p.at)", "ROCKETS AWAY. TARGET \(p.at)")
        case .broken(let house): return say("\(house) IS BROKEN", "\(house) IS BROKEN", "\(house) IS BROKEN", "\(house) IS FINISHED")
        case .victory: return say("THE FIELD IS OURS", "THE DAY IS OURS", "THE FIELD IS OURS", "THE FIELD IS OURS")
        }
    }
}

/// What the places of a field are called, from what they are. North is the top of the picture, so that whoever looks on can find them.
struct Gazetteer {
    private let names: [Spot], at: [SIMD2<Float>]

    init(_ field: Field) {
        at = field.places.map(\.at)
        let plain = field.places.map { p -> Spot in
            let near = field.strokes.filter { s in ([.bridge, .ford] as [Field.Stroke.Kind]).contains(s.kind) && simd_distance((s.a + s.b) / 2, p.at) < 40 + simd_distance(s.a, s.b) / 2 }
            switch p.kind {
            case .crossing: return Spot(near.contains { $0.kind == .bridge } ? "bridge" : near.contains { $0.kind == .ford } ? "ford" : field.landform == .volcano ? "causeway" : "crossing", "at")
            case .height: return Gazetteer.height(field, p.at)
            case .town: return field.landform == .fortress ? Spot("fort", "at") : field.landform == .city ? Spot("square", "on") : Spot("town", "in")
            case .pass: return Gazetteer.pass(field, p.at)
            }
        }
        // Several of one kind are told apart by where they lie among themselves.
        let at = at
        names = plain.indices.map { i in
            let same = plain.indices.filter { plain[$0].name == plain[i].name }
            var which = ""
            if same.count > 1 {
                let low = same.reduce(SIMD2(repeating: Float.infinity)) { simd_min($0, at[$1]) }, high = same.reduce(SIMD2(repeating: -Float.infinity)) { simd_max($0, at[$1]) }, wide = high - low
                if same.count <= 3 {
                    let axis = wide.x > wide.y ? 0 : 1, rank = same.sorted { at[$0][axis] < at[$1][axis] }.firstIndex(of: i)!
                    which = same.count == 3 && rank == 1 ? "middle" : axis == 0 ? (rank == 0 ? "west" : "east") : (rank == 0 ? "north" : "south")
                } else {
                    let x = (at[i] - low) / simd_max(wide, SIMD2(1, 1)), across = x.x < 0.36 ? "west" : x.x > 0.64 ? "east" : "", down = x.y < 0.36 ? "north" : x.y > 0.64 ? "south" : ""
                    which = down + across
                    if which.isEmpty { which = "middle" }
                }
            }
            return Spot("the " + (which.isEmpty ? "" : which + " ") + plain[i].name, plain[i].how)
        }
    }
    /// The narrowest place on a way: between rocks, between waters, between houses; or there is room enough, and it is only a road.
    private static func pass(_ field: Field, _ p: SIMD2<Float>) -> Spot {
        var shut = 0, wet = 0
        for k in 0..<48 {
            let a = Float(k % 16) / 16 * 2 * .pi, q = p + SIMD2(cos(a), sin(a)) * (30 + 25 * Float(k / 16))
            guard all(q .> 4), all(q .< SIMD2<Float>(field.size) - 4), case let c = field.index(q), field.going[c] <= 0.05 else { continue }
            shut += 1
            if field.water[c] > 0 { wet += 1 }
        }
        if shut > 9 { return wet * 2 > shut ? Spot("narrows", "at") : field.landform == .city ? Spot("street", "in") : Spot("pass", "in") }
        let road = field.strokes.contains { $0.kind == .road && simd_distance(($0.a + $0.b) / 2, p) < 30 + simd_distance($0.a, $0.b) / 2 }
        return field.landform == .city ? Spot("crossroads", "at") : road ? Spot("road", "on") : Spot("plain", "on")
    }
    /// A height is a hill, or a ridge if it is longer than wide.
    private static func height(_ field: Field, _ p: SIMD2<Float>) -> Spot {
        let top = field.height(at: p)
        var sum = SIMD2<Float>(), xx: Float = 0, yy: Float = 0, xy: Float = 0, n: Float = 0
        for y in stride(from: Float(-160), through: 160, by: 10) { for x in stride(from: Float(-160), through: 160, by: 10) {
            let q = p + SIMD2(x, y)
            guard all(q .> 4), all(q .< SIMD2<Float>(field.size) - 4), field.height(at: q) > top - 9 else { continue }
            (sum, xx, yy, xy, n) = (sum + SIMD2(x, y), xx + x * x, yy + y * y, xy + x * y, n + 1)
        } }
        guard n > 6 else { return Spot("hill", "on") }
        let m = sum / n, a = xx / n - m.x * m.x, b = yy / n - m.y * m.y, c = xy / n - m.x * m.y, mid = (a + b) / 2, off = ((a - b) * (a - b) / 4 + c * c).squareRoot(), long = (mid + off).squareRoot(), wide = max(mid - off, 1).squareRoot()
        if field.landform == .dunes { return Spot("great dune", "on") }
        return long > 2 * wide ? Spot(long > 80 ? "long ridge" : "ridge", "on") : Spot(n > 420 ? "high ground" : "hill", "on")
    }
    func name(_ place: Int) -> Spot { names[place] }
    /// The place near by, if there is one.
    func near(_ p: SIMD2<Float>, _ reach: Float) -> Spot? { at.indices.filter { simd_distance(at[$0], p) < reach }.min { simd_distance(at[$0], p) < simd_distance(at[$1], p) }.map(name) }
}
