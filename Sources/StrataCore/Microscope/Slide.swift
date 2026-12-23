/// What the microscope looks at. The raw values are the menu's stored choice and the --slide flag's.
package enum Slide: String, CaseIterable {
    case wild, dividing

    package var title: String {
        switch self {
        case .wild: return "Wild Culture"
        case .dividing: return "Dividing Cells"
        }
    }

    /// The slide a world starts on when none is chosen: the wild culture two times in three.
    package static func drawn(by seed: UInt32) -> Slide { (seed &* 2_654_435_761) >> 16 % 3 == 0 ? .dividing : .wild }
}

/// What the saver shows.
package enum Scene: String, CaseIterable {
    case flight, microscope, both

    package var title: String {
        switch self {
        case .flight: return "Flight"
        case .microscope: return "Microscope"
        case .both: return "Take Turns"
        }
    }
}
