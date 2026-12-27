import XCTest
@testable import BEYOND

final class SoundscapeTests: XCTestCase {
    func testAmbientLoops() {
        var signatures = Set<[Float]>()
        for world in 0...4 {
            let loop = Soundscape.compose(world)
            XCTAssertEqual(loop.count, 24 * 48_000)
            guard let start = loop.first, let end = loop.last else { return }
            // All oscillators complete whole cycles. Check the actual wrap step.
            XCTAssertLessThan(abs(start - end), 0.015)
            var energy = 0.0
            var peak: Float = 0
            for sample in loop {
                energy += Double(sample) * Double(sample)
                peak = max(peak, abs(sample))
            }
            let rms = (energy / Double(loop.count)).squareRoot()
            XCTAssertTrue(rms.isFinite)
            XCTAssertGreaterThan(rms, 0.02)
            XCTAssertLessThan(peak, 0.45)
            signatures.insert(Array(loop.prefix(128)))
            print("Soundscape world=\(world) peak=\(peak) rms=\(rms) wrap=\(abs(start - end))")
        }
        XCTAssertEqual(signatures.count, 5)
    }

    func testActionMotifs() throws {
        var attacks = Set<[Float]>()
        for world in 0...4 {
            for step in 0...2 {
                let note = Soundscape.note(world, secret: false, step: step)
                XCTAssertEqual(note.count, 17_280)
                attacks.insert(Array(note.prefix(128)))
                XCTAssertEqual(note.first, 0)
                XCTAssertLessThan(abs(try XCTUnwrap(note.last)), 0.0001)
                XCTAssertTrue(note.allSatisfy { $0.isFinite && abs($0) < 0.16 })
            }
            let flourish = Soundscape.note(world, secret: true, step: 0)
            XCTAssertEqual(flourish.count, 57_600)
            XCTAssertLessThan(abs(try XCTUnwrap(flourish.last)), 0.0001)
            XCTAssertTrue(flourish.allSatisfy { $0.isFinite && abs($0) < 0.26 })
            XCTAssertTrue(flourish[9600...].contains { abs($0) > 0.04 })
        }
        XCTAssertEqual(attacks.count, 15)
        XCTAssertTrue(Soundscape.compose(-1).isEmpty)
        XCTAssertTrue(Soundscape.note(5, secret: false, step: 0).isEmpty)
        XCTAssertTrue(Soundscape.note(0, secret: false, step: -1).isEmpty)
    }
}
