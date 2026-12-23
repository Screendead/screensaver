import Foundation
@testable import StrataCore
import XCTest

final class VoyageTests: XCTestCase {
    // The saver writes a flight to a file as it goes and reads it as it next comes up: the camera is where it was, to the last digit,
    // under the same sky. One that has flown out past where the shader's floats are fine begins anew instead.
    func testAFlightComesBackWhereItWas() throws {
        let gone = Flight(seed: 303, phase: 0.05), back = Flight(seed: 303, phase: 0.6)
        gone.fly(seconds: 40)
        gone.camera.visitedGiants = [SIMD2(3, -7)]
        var put = Voyage(seed: 303, clock: gone.clock, places: [gone.camera.place], time: 9000, exposure: 1.3)
        let v = try XCTUnwrap(JSONDecoder().decode(Voyage.self, from: JSONEncoder().encode(put)).onward())
        back.camera.resume(v.places[0])
        // The camera itself, not its place read back: that would lose the same thing twice and look the same.
        let c = back.camera, was = try XCTUnwrap(gone.poses.last)
        XCTAssertEqual(Flight.Pose(position: c.position, yaw: c.yaw, pitch: c.pitch, roll: c.roll), was)
        XCTAssertNotEqual(was.roll, 0, "level: it would not show a lost roll")
        XCTAssertEqual(c.time, gone.camera.time)
        XCTAssertEqual(c.visitedGiants, gone.camera.visitedGiants)
        XCTAssertEqual([v.clock.phase, Double(v.clock.day), v.exposure], [gone.clock.phase, Double(gone.clock.day), 1.3])
        XCTAssertEqual(v.time, 9000 - Voyage.hours * 3600)
        put.places[0].position.z = -Voyage.edge
        XCTAssertNil(put.onward())
    }
}
