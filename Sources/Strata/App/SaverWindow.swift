import AppKit

final class SaverWindow: NSWindow {
    var onInput: (() -> Void)?
    var onBugKey: (() -> Void)?
    var onShotKey: (() -> Void)?
    /// Whether what is showing has another way to be seen; if not, V is a key like any other.
    var onViewKey: (() -> Bool)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    // Swallow input here: unhandled keys would otherwise reach NSApp and beep.
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case BugReport.key: onBugKey?()
        case SaverController.shotKey: if !event.isARepeat { onShotKey?() }
        case SaverController.viewKey: if !event.isARepeat, onViewKey?() != true { onInput?() }
        default: onInput?()
        }
    }
    override func keyUp(with event: NSEvent) {}
    override func flagsChanged(with event: NSEvent) { onInput?() }
    override func mouseDown(with event: NSEvent) { onInput?() }
    override func rightMouseDown(with event: NSEvent) { onInput?() }
    override func otherMouseDown(with event: NSEvent) { onInput?() }
    override func scrollWheel(with event: NSEvent) { onInput?() }
}
