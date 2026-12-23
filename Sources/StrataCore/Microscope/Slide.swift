/// What the microscope looks at. The raw values are the menu's stored choice and the --slide flag's.
package enum Slide: String, CaseIterable, Codable {
    case wild, dividing, soup

    package var title: String {
        switch self {
        case .wild: return "Wild Culture"
        case .dividing: return "Dividing Cells"
        case .soup: return "Primordial Soup"
        }
    }

    /// The slide a world starts on when none is chosen: the wild culture half the time, the others a quarter each.
    package static func drawn(by seed: UInt32) -> Slide { [.wild, .wild, .dividing, .soup][Int((seed &* 2_654_435_761) >> 30)] }
}

/// What the saver shows: one of its two views, or each in turn.
package enum Scene: String, CaseIterable {
    case flight, microscope, both

    package var title: String {
        switch self {
        case .flight: return "Voxel Flight"
        case .microscope: return "Microscope"
        case .both: return "Take Turns"
        }
    }
}
