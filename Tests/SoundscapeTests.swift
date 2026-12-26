import XCTest
@testable import BEYOND

final class SoundscapeTests: XCTestCase {
    func testAmbientLoops() {
        var signatures = Set<[Float]>()
        for world in 0...2 {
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
        XCTAssertEqual(signatures.count, 3)
    }
}
