import XCTest
@testable import BEYOND

final class StateTests: XCTestCase {
    func testRoundTrip() {
        for world in 0...2 {
            var state = ViewState()
            state.world = world
            for _ in 1...10 {
                state.transfer()
                XCTAssertEqual(state.mode, .outward)
                XCTAssertEqual(state.world, world)
                state.effect = 1
                state.transfer()
                XCTAssertEqual(state.mode, .inward)
                XCTAssertEqual(state.world, world)
                XCTAssertEqual(state.effect, 0)
            }
        }
    }
}
