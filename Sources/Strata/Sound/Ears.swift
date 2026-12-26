import StrataCore

/// Whoever listens to a fight.
package protocol Ears: AnyObject {
    /// Called on the main thread after every tick that is shown as it happens. `light`: 0 to 1, how far the picture has come up out of the dark, or not yet gone back into it. `optic`: what it
    /// is seen through, for a sight that shows a part of the field is heard from there.
    func hear(_ fight: any Fight, light: Float, through optic: Optic)
}
