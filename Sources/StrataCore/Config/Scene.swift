/// What the saver shows: one of its views, or each in turn. The raw values are the menu's stored choice and the --scene flag's.
package enum Scene: String, CaseIterable {
    case flight, microscope, battle, turns = "both"

    /// The views themselves, in the order they take their turns.
    package static let views: [Scene] = [.flight, .microscope, .battle]
    package var title: String {
        switch self {
        case .flight: return "Voxel Flight"
        case .microscope: return "Microscope"
        case .battle: return "Battlefield"
        case .turns: return "Take Turns"
        }
    }
    /// The views this choice lets come up, the next first, after `last` was shown.
    package func next(after last: Scene) -> [Scene] {
        guard self == .turns else { return [self] }
        let i = Scene.views.firstIndex(of: last) ?? 0
        return Array(Scene.views[(i + 1)...] + Scene.views[...i])
    }
}
