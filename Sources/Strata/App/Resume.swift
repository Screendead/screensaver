import Foundation
import StrataCore

/// Where each view had got to when the saver last went, on disk, as the agent does not outlive a showing: a world for each slide of
/// the microscope, a flight for each biome the menu can pin, with one for all of them, the battle last fought the moment the powder
/// was at and the glass as it was cracked.
enum Resume {
    private static let strata = BugReport.folder.deletingLastPathComponent()
    private static let folder = strata.appendingPathComponent("Resume", isDirectory: true)
    private static func file(_ name: String) -> URL { folder.appendingPathComponent(name) }
    private static func write(_ data: Data?, to name: String) {
        guard let data, (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
              (try? data.write(to: file(name), options: .atomic)) != nil else { BugLog.note("resume: \(name) was not kept"); return }
        // Tens of megabytes, new after every showing, that no one would want back from a backup.
        var folder = folder, v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? folder.setResourceValues(v)
    }

    static func keep(_ world: Kept) { write(world.data, to: "\(world.slide.rawValue).world") }
    /// The world last seen on `slide`, or on whichever slide was last seen.
    static func world(_ slide: Slide?) -> Kept? {
        func seen(_ s: Slide) -> Date? { (try? FileManager.default.attributesOfItem(atPath: file("\(s.rawValue).world").path))?[.modificationDate] as? Date }
        let last = (slide.map { [$0] } ?? Slide.allCases).compactMap { s in seen(s).map { (s, $0) } }.max { $0.1 < $1.1 }?.0
        return last.flatMap { try? Data(contentsOf: file("\($0.rawValue).world")) }.flatMap(Kept.init)
    }

    static func keep(_ voyage: Voyage, biome: Int) { write(try? JSONEncoder().encode(voyage), to: "flight-\(biome).json") }
    static func voyage(biome: Int) -> Voyage? {
        (try? Data(contentsOf: file("flight-\(biome).json"))).flatMap { try? JSONDecoder().decode(Voyage.self, from: $0) }
    }

    static func keep(_ truce: Truce) { write(truce.data, to: "battle.truce") }
    static var truce: Truce? { (try? Data(contentsOf: file("battle.truce"))).flatMap(Truce.init) }

    static func keep(_ place: Studio.Place) { write(try? JSONEncoder().encode(place), to: "powder.json") }
    static var powder: Studio.Place? { (try? Data(contentsOf: file("powder.json"))).flatMap { try? JSONDecoder().decode(Studio.Place.self, from: $0) } }

    static func keep(_ cracks: Cracks) { write(cracks.kept, to: "glass.cracks") }
    static var glass: Cracks? { (try? Data(contentsOf: file("glass.cracks"))).flatMap { Cracks($0) } }

    // What the houses have learned is no place to go on from but the work of every battle so far: not with the rest, and backed up.
    private static let houses = strata.appendingPathComponent("League.json"), clerk = DispatchQueue(label: "strata.league", qos: .utility)
    static var league: League {
        guard FileManager.default.fileExists(atPath: houses.path) else { return League() }
        if let league = League(contentsOf: houses) { return league }
        // Set aside, or the next battle's end would write over it.
        BugLog.note("league: could not be read, set aside")
        let aside = strata.appendingPathComponent("League \(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: houses, to: aside)
        return League()
    }
    static func keep(_ league: League) {
        clerk.async {
            guard let data = try? JSONEncoder().encode(league), (try? FileManager.default.createDirectory(at: strata, withIntermediateDirectories: true)) != nil,
                  (try? data.write(to: houses, options: .atomic)) != nil else { BugLog.note("league: was not kept"); return }
        }
    }
    /// Waits for a league still being written: the agent exits when a showing ends.
    static func settle() { clerk.sync {} }
}
