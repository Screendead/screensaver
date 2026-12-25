import Foundation
import simd

/// Somewhere on a field, as those who fight there call it: the north ford, and at, in or on it.
package struct Spot: Codable {
    package var name: String, how: String
    /// Only a part of the front, which nobody can carry or lose as he can a hill.
    package var loose: Bool
    /// Only near the place that is named: what happens there does not happen to it.
    var beside = false
    package init(_ name: String, _ how: String, loose: Bool = false) { (self.name, self.how, self.loose) = (name, how, loose) }
    /// By it, and not at it.
    var by: Spot { var s = Spot(name, "by", loose: true); s.beside = true; return s }
    package var at: String { how + " " + name }
    /// Nothing one could point at.
    var dull: Bool { loose || name.hasSuffix("plain") }
    /// A road is there to be fought on, but nobody holds one as he does a hill.
    var road: Bool { name.hasSuffix("road") }
    /// At the beginning of a sentence.
    package var start: String { name.prefix(1).uppercased() + name.dropFirst() }
}

extension Era {
    /// What those who fight in it call an arm of theirs.
    func calls(_ arm: Arm) -> String {
        switch arm {
        case .horse:
            switch self { case .bronze: return "chariots"; case .antiquity: return "horsemen"; case .medieval: return "knights"; case .powder: return "cavalry"; case .greatWar, .worldWar, .jets, .drones: return "tanks" }
        case .guns: return self == .bronze || self == .antiquity || self == .medieval ? "engines" : "guns"
        case .rangers, .raiders: return "scouts"
        case .foot, .rifles: return "men"
        }
    }
}

/// Whom an order is for.
enum Party { case horse, reserve, men(Spot) }

/// Something that is so, or that is to be done, in few plain words, as whoever says it would. What a general hears is what somebody has seen, and is true when it is said; what he
/// answers is what happens next. Command (Eve+Turns.swift, Command+Telling.swift) sees to both.
enum Word {
    // By night. What a general means to do, `end`: the end of their line that he goes round, `show`: where he makes his show, `foe`: whom it is against, if there are several; and
    // how often that wins, in ten.
    case plan(Idea.Kind, Spot, end: Spot, show: Spot, foe: String?), odds(Int), chance
    // A ring that is to close where there is a way round one end of their line only, or round neither.
    case oneEnd(foe: String?), bothWings(foe: String?)
    // What his scouts have found: nobody at a place, or at either end of their line; few of them, or most, in one place; more of an arm than he has; more of them, or fewer; a place that
    // nobody holds; what lies between them; that they are awake. And why he does not take the best plan there is; or that this is the one.
    case open(Spot), ends, thin(Spot), strong(Spot), more(Arm), outnumbered, few, free(Spot), between(String), awake, expected, unlike, agreed
    // What he hears by day: how it goes somewhere, which he never had if he is `driven` back there; that nobody guards their camp; that they are behind him; that his men are spent, or too few; that a plan does not come off; that a
    // house is beaten, or that one alone is left; that he has had no word from his men. `after`: how many of his corps gave way before these.
    case losing(Spot), driven(Spot), giving(Spot), bare, behind, spent(Spot, after: Int), weak, costly(Spot), solid(Spot), stuck(Spot), finished(String), only(String), silence(Spot)
    // What he answers.
    case go(Party, Spot), after(Party, Spot), round(Party, Spot), seize(Party), back(Party), home(Spot), stand, again
    // How a day ends: no further; away, behind a rearguard; that they are going, and after them; and to whoever went round and found them waiting.
    case counterstroke, halt, lost, half, retreat, fleeing, pursue, advance, screen, relieve(Party)
    // A siege: how he means to get in, by which wall, and how they mean to keep him out; that it begins, and they come; where they come, and who goes there; that the mine has failed; a sally; that he was thrown back; that the
    // outer wall is lost; that he gives up, for want of men or of light.
    case assault(Siege.Way, String), defence(Siege.Stand), dawn, walls, press(String), dud, sally(String), repulsed(Siege.Way, Siege.Try.End), retry(Siege.Why, Siege.Way, String), leave(Siege.Why), keep, drawOff, nightfall, kept, stormed
    // A city: what a building is worth, how it is to be taken, and how that goes: it is cut off, or not quite; they are in, by the wall or the door; they lose a room again; and the end. Why a building is brought down
    // instead, that it is, and that it was; that nobody was in it any more, or that they were lying in wait.
    case house(String, String), storm(Campaign.How), cutOff, gap, inside(Campaign.How), room, held(String), thrownOut, keptOut, hard(String), fell, felled(String), slipped, lurking
    // Trenches: why an attack is made as it is, how it is ordered, and how it ended.
    case wind, dark, brief, alone, fewest(Spot), theirs(Spot), wire(Spot), shells(Spot), gas(Spot), tanks(Spot), across(Spot), retake, over(Spot), won(Spot), regained(Spot), thrownBack(Spot), nobody
    // News that needs no answer. `wings`: what flies, against whom, and where.
    case taken(Spot), gone(Spot), straw, mine(Spot), powder, general, marshal(Spot), lead, camp, cut(Spot), victory, wings(Craft, Arm, Spot)

    /// As its age would put it: a herald, or whoever ran with it; a staff officer; a man at a field telephone; an operator at a wireless.
    func said(_ era: Era) -> String {
        func say(_ herald: String, _ officer: String, _ wire: String, _ radio: String) -> String {
            switch era {
            case .bronze, .antiquity, .medieval: return herald
            case .powder: return officer
            case .greatWar: return wire
            case .worldWar, .jets, .drones: return radio
            }
        }
        func whom(_ p: Party) -> String {
            switch p {
            case .horse: return era.calls(.horse).prefix(1).uppercased() + era.calls(.horse).dropFirst()
            case .reserve: return say("Fresh men", "The reserve", "Reserves", "Reserves")
            case .men(let at) where at.beside || at.road: return say("Men ", "Men ", "Men ", "Everyone ") + at.at
            case .men(let at): return say("Men of ", "Men of ", "Men of ", "Everyone in ") + at.name
            }
        }
        // Whoever leads them all.
        let chief = era == .bronze || era == .medieval ? "king" : era == .drones || era == .jets ? "commander" : "general"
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
        case .oneEnd(let foe):
            let of = foe.map { " of \($0)" } ?? ""
            return say("Ride round one end\(of). Break through the other.", "Round one end\(of), and through the other.", "Round one end\(of). Through the other.", "Round one end\(of). Punch through the other.")
        case .bothWings(let foe): return foe.map { "Break both wings of \($0)." } ?? say("Break both their wings. Close the ring.", "Through both wings, and close the ring.", "Through both wings. Close the ring.", "Punch through both wings. Close the ring.")
        // It is what he believes: both may.
        case .odds(let n): return n <= 0 ? "We never win that." : n == 1 ? "We win that once in 10." : "We win that \(n) times in 10."
        case .chance: return "It is our best chance."
        case .open(let p): return say("They do not guard \(p.name).", "They are not watching \(p.name).", "They are not watching \(p.name).", "They're not watching \(p.name).")
        case .ends: return say("They guard neither end of their line.", "They are watching neither end.", "They are watching neither flank.", "They're watching neither flank.")
        case .thin(let p): return say("They are few \(p.at).", "They are thin \(p.at).", "They are thin \(p.at).", "They're thin \(p.at).")
        case .strong(let p): return say("Most of them lie \(p.at).", "Most of them are \(p.at).", "Most of them are \(p.at).", "Most of them are \(p.at).")
        case .more(let arm): return say("They have more \(era.calls(arm)) than we.", "They have more \(era.calls(arm)) than we have.", "They have more \(era.calls(arm)) than us.", "They have more \(era.calls(arm)) than us.")
        case .outnumbered: return say("They are more than we are.", "There are more of them than of us.", "They outnumber us.", "They outnumber us.")
        case .few: return say("They are fewer than we are.", "There are fewer of them than of us.", "We outnumber them.", "We outnumber them.")
        case .free(let p): return say("Nobody holds \(p.name).", "Nobody holds \(p.name).", "Nobody holds \(p.name).", "Nobody's holding \(p.name).")
        case .unlike: return say("But that is not our way.", "But that is not our way.", "But that is not our way.", "But that's not how we fight.")
        case .agreed: return say("So it shall be.", "That is what we do.", "That is what we do.", "That's the plan. Go.")
        case .between(let what): return say("Between us lies only \(what).", "There is only \(what) between us.", "There is only \(what) between us.", "There's only \(what) between us.")
        case .awake: return say("They are awake, and waiting.", "They are awake, and waiting for us.", "They know we are here.", "They know we're here.")
        case .expected: return say("But they expect that.", "But they expect that of us.", "But they expect that.", "But that's what they expect.")

        case .losing(let p) where p.beside || p.road: return Word.driven(p).said(era)
        case .losing(let p): return p.dull ? say("We are being driven back \(p.at).", "We are losing \(p.name).", "We are losing \(p.name).", "We're losing \(p.name).") : say("\(p.start) is falling.", "\(p.start) is falling.", "\(p.start) is going.", "We're losing \(p.name).")
        case .driven(let p): return say("We are being driven back \(p.at).", "We are being driven back \(p.at).", "We are being pushed back \(p.at).", "They're pushing us back \(p.at).")
        case .giving(let p): return say("They are giving way \(p.at).", "They are giving way \(p.at).", "They are falling back \(p.at).", "They're falling back \(p.at).")
        case .bare: return say("Nobody guards their \(era.camp).", "Their \(era.camp) is not guarded.", "Their \(era.camp) is not guarded.", "Their \(era.camp) is wide open.")
        case .behind: return say("They are behind us.", "They are behind us.", "They have got behind us.", "They're behind us.")
        case .spent(let p, let after):
            switch after {
            case ..<1: return say("We can stand no longer \(p.at).", "We cannot hold out \(p.at).", "We are done for \(p.at).", "We've had it \(p.at).")
            case 1: return say("Our men run \(p.at).", "We have given way \(p.at).", "We have given way \(p.at).", "They've broken us \(p.at).")
            default: return say("We are broken \(p.at).", "We are broken \(p.at).", "Nobody is left \(p.at).", "We've lost everyone \(p.at).")
            }
        case .weak: return say("We are too few now.", "There are too few of us left.", "There are not enough of us left.", "There aren't enough of us left.")
        case .costly(let p) where p.beside: return say("Too many of us are dying \(p.at).", "We are losing too many \(p.at).", "We are losing too many \(p.at).", "We're losing too many \(p.at).")
        case .costly(let p): return say("Too many of us are dying \(p.at).", "\(p.start) is costing us too many.", "\(p.start) is costing us too many.", "We're losing too many \(p.at).")
        case .solid(let p): return say("They are too strong \(p.at).", "They are too strong \(p.at).", "They are too strong \(p.at).", "They're too strong \(p.at).")
        case .stuck(let p): return say("They will not break \(p.at).", "They will not break \(p.at).", "We are not getting through \(p.at).", "We're not getting through \(p.at).")
        case .finished(let house): return "\(house) is beaten."
        case .only(let house): return "Only \(house) is left."
        case .silence(let p): return say("No word from the men \(p.at).", "No answer from \(p.name).", "The line to \(p.name) is dead.", "\(p.start) doesn't answer.")

        // Whoever is there already.
        case .go(.men(let at), let p) where at.name == p.name: return "\(whom(.men(at))), " + say("stand.", "stand your ground.", "hold on.", "hold on.")
        case .go(let who, let p): return "\(whom(who)), to \(p.name)."
        case .after(.men(let at), let p) where at.name == p.name: return "\(whom(.men(at))), forward."
        case .after(let who, let p): return say("\(whom(who)), break them \(p.at).", "\(whom(who)), break through \(p.at).", "\(whom(who)), push on \(p.at).", "\(whom(who)), push \(p.at). Now.")
        case .round(let who, let p): return say("\(whom(who)), ride round by \(p.name).", "\(whom(who)), go round by \(p.name).", "\(whom(who)), go round by \(p.name).", "\(whom(who)), swing round \(p.name).")
        case .seize(let who): return say("\(whom(who)), take it, and their \(chief).", "\(whom(who)), take it, and their \(chief).", "\(whom(who)), go and take it.", "\(whom(who)), go and get it.")
        case .back(let who): return say("\(whom(who)), back to me.", "\(whom(who)), back to me.", "\(whom(who)), come back. At once.", "\(whom(who)), get back here.")
        case .home(let p): return say("Then come back from \(p.name).", "Then fall back from \(p.name).", "Then fall back from \(p.name).", "Pull out of \(p.name).")
        case .stand: return say("All of you, stand by me.", "Everyone, back to the \(era.camp).", "Everyone, fall back on \(era.camp).", "Everyone, fall back to me.")
        case .again: return say("Send another man.", "Send another rider.", "Send a runner.", "Try them again.")
        case .counterstroke: return say("Now. Strike back.", "Now we strike back.", "Now we hit back.", "Now. Hit back.")
        case .halt: return say("No further. Hold what we have.", "No further. Hold what we have.", "Stop the attack. Hold what we have.", "Stop the attack. Hold what you've got.")
        case .relieve(let who): return say("\(whom(who)), the attack is yours now.", "\(whom(who)), take over the attack.", "\(whom(who)), take over the attack.", "\(whom(who)), you take over the attack.")
        case .lost: return say("The day is lost.", "The day is lost.", "We cannot win this.", "We can't win this.")
        case .half: return say("Half the army is broken.", "Half the army is broken.", "Half of us are gone.", "We've lost half our people.")
        case .retreat: return say("Sound the retreat. The rearguard stands.", "Sound the retreat. The rearguard will cover it.", "General retirement. Rearguard to cover.", "All units pull out. Rearguard, hold them off.")
        case .fleeing: return say("They are leaving the field.", "They are leaving the field.", "They are pulling out.", "They're pulling out.")
        case .advance: return say("Forward, all of you, into their \(era.camp).", "The whole line will advance.", "General advance.", "Everyone, forward.")
        case .pursue: return "\(whom(.horse)), after them. " + say("The rest, into their \(era.camp).", "The line will advance.", "General advance.", "Everyone else, forward.")
        case .screen: return say("Hold them there.", "Hold them there.", "Hold them there.", "Pin them there.")

        case .assault(let way, let wall):
            switch way {
            case .breach: return "Batter down the \(wall)."
            case .mine: return "Dig under the \(wall), and " + say("bring it down.", "blow it up.", "blow it up.", "blow it up.")
            case .escalade: return "Ladders to the \(wall), at first light."
            case .ram: return "A ram to the \(wall)."
            }
        case .defence(let s): return s.sally == 1 ? "By night we go out and burn their engines." : s.yield > 0.25 ? "Hold the walls. Then hold the keep." : "Hold the walls to the last man."
        case .dawn: return "It is light. Go in."
        case .walls: return "They are coming. Every man to his post."
        case .press(let wall): return "They are at the \(wall). A company there, now."
        case .dud: return "The mine has failed. Bring ladders."
        case .sally(let gate): return "Open the \(gate). Burn their engines."
        case .repulsed(let way, let end):
            switch way {
            case .escalade: return end == .shut ? "They threw our ladders down." : "They threw us off the wall."
            case .ram: return end == .shut ? "They burnt our ram." : "They threw us back from the gate."
            case .breach, .mine: return "They threw us back out of the breach."
            }
        case .retry(let why, let way, let wall):
            let how = way == .escalade ? "Ladders, to the \(wall)." : why == .few ? "Fresh men, at once." : "Fresh men, in again."
            switch why {
            case .few: return "They are few now. " + how
            case .drawn: return "They are all here. " + how
            default: return (way == .escalade ? "" : way == .ram ? "The gate again. " : "The wall is still open. ") + how
            }
        case .leave(let why):
            switch why {
            case .noWay: return "There is no way in. We leave it."
            case .late: return "The day is too far gone. We leave it."
            case .noMen: return "We have no fresh men left. We leave it."
            default: return "It would cost us too many. We leave it."
            }
        case .keep: return "The wall is lost. Back to the keep."
        case .drawOff: return "Too many are dead. We leave it."
        case .nightfall: return "It is getting dark. We leave it."
        case .kept: return "They are going. We have held."
        case .stormed: return "The keep is ours."

        case .house(let house, let what): return house.prefix(1).uppercased() + house.dropFirst() + " commands " + (house.hasSuffix(what) ? "it." : "\(what).")
        case .storm(let how):
            switch how {
            case .wall: return "Cut it off. Go in from next door."
            case .side: return "Cut it off. Blow in the side wall."
            case .roof: return "Cut it off. Then down ropes, onto the roof."
            case .window: return "Look in at every window. Go in where nobody is."
            default: return "Cut it off. Then in by the front door."
            }
        case .hard(let house): return "They threw us out of \(house)."
        case .fell: return "Then nobody shall have it. Bring it down."
        case .felled(let house): return "\(house.prefix(1).uppercased() + house.dropFirst()) is down. Nobody has it now."
        case .slipped: return "Nobody is in here. They slipped away."
        case .lurking: return "We are in. They were waiting for us."
        case .cutOff: return "Nobody gets in or out now."
        case .gap: return "We have not closed the back."
        case .inside(let how): return how == .door ? "We are in, by the door." : how == .roof ? "We are in, by the roof." : how == .window ? "We are in, by the window." : "We are in, through the wall."
        case .room: return "They have thrown us out of a room."
        case .held(let house): return "\(house.prefix(1).uppercased() + house.dropFirst()) is ours."
        case .thrownOut: return "They threw us out again."
        case .keptOut: return "We did not get in."
        case .wind: return "The wind is blowing their way."
        case .dark: return "It is dark enough."
        case .theirs(let p): return "They are in our trench \(p.at)."
        case .wire(let p): return "Their wire \(p.at) is not cut."
        case .shells(let p): return "Shell it. Then over the top \(p.at)."
        case .gas(let p): return "Gas. Then over the top \(p.at)."
        case .tanks(let p): return "Tanks first \(p.at). Then over the top."
        case .across(let p): return "A few of you, across \(p.at). Quietly."
        case .brief: return "Keep it short. They must not see it coming."
        case .alone: return "Men alone do not get through their wire."
        case .fewest(let p): return "They have the fewest men \(p.at)."
        case .retake: return "Throw them out, before they settle in."
        case .over(let p): return "Over the top \(p.at)."
        case .won(let p): return "Their trench \(p.at) is ours."
        case .regained(let p): return "We have our trench \(p.at) again."
        case .thrownBack(let p): return "They threw us back \(p.at)."
        case .nobody: return "Hardly anybody came back."

        case .taken(let p): return say("\(p.start) is ours.", "\(p.start) is ours.", "We have taken \(p.name).", "We've got \(p.name).")
        case .gone(let p): return say("\(p.start) is lost.", "We have lost \(p.name).", "We have lost \(p.name).", "We've lost \(p.name).")
        case .straw: return say("Those are men of straw.", "Those are only dummies.", "Those are only dummies.", "Those are decoys. Nobody's there.")
        case .mine(let p): return say("The ground opened under them \(p.at).", "Our mine went up under them \(p.at).", "Our mine went up under them \(p.at).", "They ran onto our mines \(p.at).")
        case .powder: return say("Our men burnt their engines.", "We have blown up their powder.", "We have blown up their shells.", "We blew up their ammunition.")
        case .general: return "Our \(chief) is dead."
        case .marshal(let p): return say("Our captain \(p.at) has fallen.", "Our marshal \(p.at) has fallen.", "We lost the brigadier \(p.at).", "We lost the colonel \(p.at).")
        case .lead: return say("I lead now. Follow me.", "I lead now. Hold on.", "I am in command now. Carry on.", "I have command. Carry on.")
        case .camp: return say("They are in our \(era.camp)!", "They are in our \(era.camp)!", "They are at \(era.camp)!", "They're at the \(era.camp)!")
        case .cut(let p): return say("Our men \(p.at) are cut off.", "Our men \(p.at) are cut off.", "We are cut off \(p.at).", "We're cut off \(p.at).")
        case .victory: return say("The field is ours.", "The day is ours.", "The field is ours.", "It's over. We won.")
        case .wings(let craft, let arm, let p):
            let what = switch craft { case .biplane: "Aeroplanes"; case .diveBomber: "Dive bombers"; case .fighter: "Fighters"; case .gunship: "Gunships"; case .quadcopter: "Drones"; default: "Jets" }
            return "\(what) are coming for their \(era.calls(arm)) \(p.at)."
        }
    }
}

/// What the places of a field are called, from what they are. North is the top of the picture, so that whoever looks on can find them.
struct Gazetteer {
    private let names: [Spot], at: [SIMD2<Float>]

    init(_ field: Field) {
        at = field.places.map(\.at)
        let plain = field.places.map { p -> Spot in
            if let n = p.name { return Spot(n.0, n.1) }
            let near = field.strokes.filter { s in ([.bridge, .ford] as [Field.Stroke.Kind]).contains(s.kind) && simd_distance((s.a + s.b) / 2, p.at) < 40 + simd_distance(s.a, s.b) / 2 }
            switch p.kind {
            case .crossing: return Spot(near.contains { $0.kind == .bridge } ? "bridge" : near.contains { $0.kind == .ford } ? "ford" : field.landform == .volcano ? "causeway" : field.landform == .city ? "crossroads" : "crossing", "at")
            case .height: return Gazetteer.height(field, p.at)
            case .town: return field.landform == .fortress ? Spot("fort", "at") : field.landform == .city ? Spot("square", "on") : Spot("town", "in")
            case .pass: return Gazetteer.pass(field, p.at)
            }
        }
        var names = plain.map { Spot("the " + $0.name, $0.how, loose: true) }
        // A name is that of one place. Of two hills side by side, or two that would come out the same, the lesser has none.
        func lesser(_ i: Int, _ same: (Int) -> Bool) -> Bool { plain.indices.contains { $0 != i && same($0) && (field.places[$0].worth, i) > (field.places[i].worth, $0) } }
        let at = at, own = plain.indices.filter { i in !lesser(i) { plain[$0].name == plain[i].name && simd_distance(at[$0], at[i]) < 220 } }
        for (i, s) in zip(own, Gazetteer.told(own.map { plain[$0] }, own.map { at[$0] }, SIMD2<Float>(field.size))) { names[i] = s }
        let told = names
        for i in own where lesser(i, { told[$0].name == told[i].name && !told[$0].loose }) { names[i].loose = true }
        self.names = names
    }
    /// Several of one kind are told apart by where they lie on the picture, as the compass on it has it.
    static func told(_ plain: [Spot], _ at: [SIMD2<Float>], _ size: SIMD2<Float>) -> [Spot] {
        func zone(_ v: Float, _ low: String, _ high: String) -> String { v < 0.42 ? low : v > 0.58 ? high : "" }
        func both(_ down: String, _ across: String) -> String { down.isEmpty || across.isEmpty ? down + across : down + "-" + across }
        return plain.indices.map { i in
            let same = plain.indices.filter { plain[$0].name == plain[i].name }
            var which = ""
            if same.count > 1 {
                let low = same.reduce(SIMD2(repeating: Float.infinity)) { simd_min($0, at[$1]) }, high = same.reduce(SIMD2(repeating: -Float.infinity)) { simd_max($0, at[$1]) }, wide = high - low
                let spots = same.map { at[$0] / size }, me = same.firstIndex(of: i)!
                let across = spots.map { zone($0.x, "west", "east") }, down = spots.map { zone($0.y, "north", "south") }
                if let told = (wide.x > wide.y ? [across, down] : [down, across]).appending(zip(down, across).map(both)).first(where: { Set($0).count == same.count }) {
                    which = told[me].isEmpty ? "middle" : told[me]
                } else { which = parts(spots)[me] }
            }
            return Spot("the " + (which.isEmpty ? "" : which + " ") + plain[i].name, plain[i].how)
        }
    }
    /// The part of the picture each lies in, or the next to it if no two are to have the same.
    private static func parts(_ spots: [SIMD2<Float>]) -> [String] {
        let names = ["north-west", "north", "north-east", "west", "middle", "east", "south-west", "south", "south-east"]
        func off(_ i: Int, _ part: Int) -> Float { simd_distance_squared(spots[i], SIMD2(Float(part % 3) * 2 + 1, Float(part / 3) * 2 + 1) / 6) }
        var part = [Int?](repeating: nil, count: spots.count)
        for _ in spots {
            let free = part.contains(nil) && Set(part.compactMap { $0 }).count < 9 ? names.indices.filter { !part.contains($0) } : Array(names.indices)
            let next = spots.indices.filter { part[$0] == nil }.flatMap { i in free.map { (i, $0) } }.min { off($0.0, $0.1) < off($1.0, $1.1) }!
            part[next.0] = next.1
        }
        // And none would be nearer the truth with another's.
        for _ in spots { for i in spots.indices { for j in 0..<i where off(i, part[j]!) + off(j, part[i]!) < off(i, part[i]!) + off(j, part[j]!) - 1e-5 { part.swapAt(i, j) } } }
        return part.map { names[$0!] }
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
    /// The place near by, if there is one; or of those one could point at.
    func near(_ p: SIMD2<Float>, _ reach: Float, plain: Bool = true) -> Spot? { at.indices.filter { simd_distance(at[$0], p) < reach && (plain || !names[$0].dull) }.min { simd_distance(at[$0], p) < simd_distance(at[$1], p) }.map(name) }
}

private extension Array {
    func appending(_ last: Element) -> [Element] { self + [last] }
}
