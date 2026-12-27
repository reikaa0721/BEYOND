import XCTest
@testable import BEYOND

final class StateTests: XCTestCase {
    func testRoundTrip() {
        for world in WorldID.allCases {
            var state = ViewState()
            state.select(world)
            for _ in 1...10 {
                state.transfer()
                XCTAssertEqual(state.mode, .outward)
                XCTAssertEqual(state.active, world)
                state.effect = .abyss
                XCTAssertEqual(state.active, .abyss)
                state.transfer()
                XCTAssertEqual(state.mode, .inward)
                XCTAssertEqual(state.active, world)
                XCTAssertEqual(state.effect, .portal)
            }
        }
    }
    func testGrowthPersistsAndIsBounded() throws {
        var collection = CollectionState()
        for i in 0..<30 {
            collection[.bloom].apply(.drag, in: .bloom, at: SIMD2(Float(i%5)/4,0), time: Float(i))
        }
        XCTAssertEqual(collection[.bloom].seeds.count, 12)
        XCTAssertTrue(collection[.bloom].found)
        XCTAssertTrue(collection[.prism].seeds.isEmpty)
        let data = try JSONEncoder().encode(collection)
        XCTAssertEqual(CollectionState.restore(data), collection)
        collection.entries.removeLast()
        XCTAssertEqual(CollectionState.restore(try JSONEncoder().encode(collection)), CollectionState())
        XCTAssertEqual(CollectionState.restore(Data([0,1])), CollectionState())
    }
    func testGesturesAndSecrets() {
        var prism = PlayState()
        XCTAssertTrue(prism.apply(.drag, in:.prism, at:.zero, delta:SIMD2(1.1,0), time:1))
        XCTAssertFalse(prism.apply(.drag, in:.prism, at:.zero, delta:SIMD2(-0.1,0), time:2))
        prism.apply(.hold, in:.prism, at:.zero, time:3)
        XCTAssertTrue(prism.expanded)
        prism.apply(.hold, in:.prism, at:.zero, time:4)
        XCTAssertFalse(prism.expanded)
        prism.magnify(100)
        XCTAssertEqual(prism.zoom,1.6)
        prism.magnify(0.01)
        XCTAssertEqual(prism.zoom,0.65)
        prism.magnify(.nan)
        prism.apply(.drag, in:.prism, at:.zero, delta:SIMD2(.nan,0), time:8)
        XCTAssertTrue(prism.valid)
        prism.center()
        XCTAssertEqual(prism.zoom,1)
        var abyss = PlayState()
        for i in 0..<3 { abyss.apply(.tap, in:.abyss, at:.zero, time: Float(i)) }
        XCTAssertTrue(abyss.found)
    }
}
