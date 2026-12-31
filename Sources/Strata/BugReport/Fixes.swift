import Foundation

/// What tools/bugfix/fixer, where it is switched on, tells the app and hears from it.
enum Fixes {
    private static let folder = BugReport.folder.deletingLastPathComponent().appendingPathComponent("Fixes", isDirectory: true)

    /// How the last report stands.
    struct Last: Decodable {
        enum State: String, Decodable { case note, waiting, running, needs, fixed }
        let state: State, words: String, folder: String
        let film: String?, pr: String?, account: String?
    }
    static var last: Last? { (try? Data(contentsOf: folder.appendingPathComponent("last.json"))).flatMap { try? JSONDecoder().decode(Last.self, from: $0) } }

    /// A note is saved. launchd watches this file, which is there once the fixer has been switched on.
    static func ring() {
        guard let bell = FileHandle(forWritingAtPath: folder.appendingPathComponent("doorbell").path) else { return }
        try? bell.truncate(atOffset: 0)
        try? bell.write(contentsOf: Data("\(Date())\n".utf8))
        try? bell.close()
    }
}
