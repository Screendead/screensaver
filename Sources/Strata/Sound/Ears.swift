import StrataCore

/// Whoever listens to a fight.
package protocol Ears: AnyObject {
    /// Called on the main thread after every tick that is shown as it happens.
    func hear(_ fight: any Fight)
}
