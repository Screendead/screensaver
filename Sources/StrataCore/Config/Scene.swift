/// What the saver shows: one of its views, or each in turn. The raw values are the menu's stored choice and the --scene flag's.
package enum Scene: String, CaseIterable {
    case flight, microscope, battle, powder, glass, turns = "both"

    /// The views themselves, in the order they take their turns.
    package static let views: [Scene] = [.flight, .microscope, .battle, .powder, .glass]
    package var title: String {
        switch self {
        case .flight: return "Voxel Flight"
        case .microscope: return "Microscope"
        case .battle: return "Battlefield"
        case .powder: return "Powder"
        case .glass: return "Glass"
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

/// When the saver may be heard: only the battlefield has anything to say. The raw values are the menu's stored choice and the --sound flag's.
package enum Aloud: String, CaseIterable {
    case never = "off", started, always

    package var title: String {
        switch self {
        case .never: return "Off"
        case .started: return "When I Start It"
        case .always: return "Always"
        }
    }
    /// `byHand`: somebody started the saver, rather than it coming up because nobody was there.
    package func allows(byHand: Bool) -> Bool { self == .always || self == .started && byHand }
}
