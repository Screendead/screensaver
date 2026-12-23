import simd

/// A flight put away between two showings: its world, its sky, and where each display had got to in it.
package struct Voyage: Codable {
    package var seed: UInt32, clock: SkyClock, places: [FlightCamera.Place]
    /// Seconds flown, by which the clouds drift and the water runs, and how far the eye had opened.
    package var time: Double, exposure: Double

    package init(seed: UInt32, clock: SkyClock, places: [FlightCamera.Place], time: Double, exposure: Double) {
        (self.seed, self.clock, self.places, self.time, self.exposure) = (seed, clock, places, time, exposure)
    }

    // A new flight starts within 750,000 voxels of the world's centre. The shader's floats, a sixteenth of a voxel apart at the
    // edge of that, are no coarser out to here; and its clock moves by less than a frame for longer than anyone watches from here.
    static let edge = 1_048_576.0, hours = 2.0

    /// The same flight to go on with, or nil if it has gone too far out. Its clouds start over every couple of hours.
    package func onward() -> Voyage? {
        guard !places.isEmpty, places.allSatisfy({ max(abs($0.position.x), abs($0.position.z)) < Voyage.edge }) else { return nil }
        var v = self
        v.time = time.truncatingRemainder(dividingBy: Voyage.hours * 3600)
        return v
    }
}

extension FlightCamera {
    /// Where a flight has got to: enough for another to go on from there.
    package struct Place: Codable, Equatable {
        var position: SIMD3<Double>, yaw: Double, pitch: Double, roll: Double
        // The clock it wanders by, and the giants it has been to.
        var time: Double, visited: Set<SIMD2<Int>>
    }
    package var place: Place { Place(position: position, yaw: yaw, pitch: pitch, roll: roll, time: time, visited: visitedGiants) }
    package func resume(_ p: Place) { (position, yaw, pitch, roll, time, visitedGiants) = (p.position, p.yaw, p.pitch, p.roll, p.time, p.visited) }
}
