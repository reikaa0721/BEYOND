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
    func testObliquePlantingKeepsDepthAcrossZoomAndTransfer() throws {
        let location = SIMD2<Float>(0.32, -0.21)
        for eye in [SIMD3<Float>(0,0,9), SIMD3(2,0,2), SIMD3(-3,1.7,4)] {
            for zoom: Float in [0.65, 1, 1.6] {
                var garden = PlayState()
                garden.magnify(zoom)
                garden.apply(.tap, in:.bloom, at:location/zoom, time:1, eye:eye)
                let seed = try XCTUnwrap(garden.seeds.first)
                let depth = 1.05 + 1.46 * seed.hue
                // Reverse the ray from the stored 3D center to the aperture.
                let projected = (seed.center * eye.z + SIMD2(eye.x, eye.y) * depth) / (eye.z/zoom + depth)
                XCTAssertEqual(projected.x, location.x, accuracy:1e-5)
                XCTAssertEqual(projected.y, location.y, accuracy:1e-5)
                garden.apply(.drag, in:.bloom, at:location/zoom, time:2, eye:SIMD3(1,0,5))
                XCTAssertEqual(garden.seeds, [seed])
                garden.apply(.tap, in:.bloom, at:.zero, time:3, eye:SIMD3(1,0,0))
                XCTAssertEqual(garden.seeds, [seed])
                XCTAssertTrue(garden.valid)
            }
        }
    }
    func testRotationDoesNotSaturate() {
        var play = PlayState()
        for i in 1...500 {
            let old = play.turn
            play.apply(.drag, in:.prism, at:.zero, delta:SIMD2(1,-1), time:Float(i))
            XCTAssertTrue(play.valid)
            XCTAssertEqual(cos(old.x+3),cos(play.turn.x),accuracy:0.0001)
            XCTAssertEqual(sin((old.y-3)*0.34),sin(play.turn.y*0.34),accuracy:0.0001)
            XCTAssertNotEqual(play.turn,old)
        }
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
