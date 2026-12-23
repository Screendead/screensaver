import Foundation
@testable import StrataCore
import XCTest

final class VoyageTests: XCTestCase {
    // The saver writes a flight to a file as it goes and reads it as it next comes up: the camera is where it was, to the last digit,
    // under the same sky. One that has flown out past where the shader's floats are fine begins anew instead.
    func testAFlightComesBackWhereItWas() throws {
        let gone = Flight(seed: 303, phase: 0.05), back = Flight(seed: 303, phase: 0.6)
        gone.fly(seconds: 40)
        var put = Voyage(seed: 303, clock: gone.clock, places: [gone.camera.place], time: 9000, exposure: 1.3)
        let v = try XCTUnwrap(JSONDecoder().decode(Voyage.self, from: JSONEncoder().encode(put)).onward())
        back.camera.resume(v.places[0])
        XCTAssertEqual(back.camera.place, gone.camera.place)
        XCTAssertEqual(back.camera.position, gone.poses.last?.position)
        XCTAssertEqual([v.clock.phase, Double(v.clock.day), v.exposure], [gone.clock.phase, Double(gone.clock.day), 1.3])
        XCTAssertEqual(v.time, 9000 - Voyage.hours * 3600)
        put.places[0].position.z = -Voyage.edge
        XCTAssertNil(put.onward())
    }
}
