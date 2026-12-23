import Foundation
import StrataCore

/// Where each view had got to when the saver last went, on disk, as the agent does not outlive a showing: a world for each slide of
/// the microscope, and a flight for each biome the menu can pin, with one for all of them.
enum Resume {
    private static let folder = BugReport.folder.deletingLastPathComponent().appendingPathComponent("Resume", isDirectory: true)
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
}
