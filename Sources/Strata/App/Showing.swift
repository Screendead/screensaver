import Foundation

/// A lock held while the saver is on the screen: tools/vrgpu and tools/bugfix/fixer look at it, and the kernel lets it go if the saver dies.
enum Showing {
    private static var held: Int32 = -1

    static func begin() {
        guard held < 0 else { return }
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("vrgpu", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        held = open(folder.appendingPathComponent("saver").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
        // Whoever looks at it holds it for that moment, and must not keep it from the saver for the whole showing.
        for _ in 0..<50 where held >= 0 {
            if flock(held, LOCK_EX | LOCK_NB) == 0 { return }
            usleep(1000)
        }
        end()
    }
    static func end() {
        guard held >= 0 else { return }
        close(held)
        held = -1
    }
}
