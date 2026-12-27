import XCTest
import simd
@testable import BEYOND

final class SpatialTests: XCTestCase {
    private let identity = matrix_identity_float4x4
    // Right-handed, Metal depth in [0, 1], asymmetric principal point.
    private let projection = simd_float4x4(columns: (
        SIMD4(2, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0.1, -0.2, -1.01, -1), SIMD4(0, 0, -0.101, 0)
    ))

    func testScreenIsInvariantAcrossEyePositions() {
        for x: Float in [-2, 0, 2] {
            for y: Float in [-1, 0, 1] {
                let eye = SIMD3(x, y, 8)
                let m = Spatial.window(eye: eye, aspect: 2.16)
                for u: Float in [-1, 0, 1] {
                    let ray = (m * SIMD4<Float>(u, -0.5, 1, 0)).spatialXYZ
                    XCTAssertLessThan(simd_distance(eye + ray, SIMD3(u, -1.08, 0)), 1e-5)
                    let far = eye + 2 * ray
                    XCTAssertEqual(far.x, 2 * u - x, accuracy: 1e-5)
                    XCTAssertEqual(far.y, -2.16 - y, accuracy: 1e-5)
                }
            }
        }
    }

    func testLensOffsetAndPhysicalScale() throws {
        let m = Spatial.halfWidth(64)
        let p = try XCTUnwrap(Spatial.observer(SIMD3(-0.032, -0.054, -0.32), scale: m, aspect: 2))
        XCTAssertEqual(p.x, 1, accuracy: 1e-5)
        XCTAssertEqual(p.y, 0, accuracy: 1e-5)
        XCTAssertEqual(p.z, 10, accuracy: 1e-5)
        XCTAssertEqual(Spatial.halfWidth(.nan), Spatial.halfWidth(65))
        XCTAssertNil(Spatial.observer(SIMD3(0, 0, 0.3), scale: m, aspect: 2))
        XCTAssertNil(Spatial.observer(SIMD3(.infinity, 0, -0.3), scale: m, aspect: 2))
    }

    func testWallPoseAndDepthPreservingUnprojection() throws {
        let wall = try XCTUnwrap(Spatial.basis(point: SIMD3(0, 0, -2), normal: SIMD3(0, 0, -1), camera: identity))
        var view = identity
        view.columns.3.x = -0.52
        let pose = try XCTUnwrap(Spatial.portal(view: view, projection: projection, anchor: wall))
        XCTAssertEqual(pose.eye.x, 1, accuracy: 1e-5)
        XCTAssertEqual(pose.eye.z * Spatial.portalRadius, 2, accuracy: 1e-5)
        for x: Float in [-1, -0.6, 0, 0.2, 1] {
            let dir = pose.rays * SIMD4<Float>(x, -0.4, 1, 0)
            XCTAssertEqual(dir.z, -1, accuracy: 1e-5)
            let projected = projection * SIMD4(dir.spatialXYZ, 1)
            XCTAssertEqual(projected.x / projected.w, x, accuracy: 1e-5)
            XCTAssertEqual(projected.y / projected.w, -0.4, accuracy: 1e-5)
        }
    }

    func testFloorBasisAndRotatedRays() throws {
        let floor = try XCTUnwrap(Spatial.basis(point: SIMD3(0, -1.6, -1), normal: SIMD3(0, 1, 0), camera: identity))
        XCTAssertEqual(simd_determinant(floor), 1, accuracy: 1e-5)
        let pose = try XCTUnwrap(Spatial.portal(view: identity, projection: projection, anchor: floor))
        XCTAssertEqual(pose.eye.z * Spatial.portalRadius, 1.6, accuracy: 1e-5)
        let down = pose.rays * SIMD4<Float>(-0.1, -0.8, 1, 0)
        XCTAssertEqual(down.z, -1, accuracy: 1e-5)
        XCTAssertEqual(down.y, 1, accuracy: 1e-5)
    }

    func testPortalScalePreservesMetricDepthAndMapsTouches() throws {
        let wall = try XCTUnwrap(Spatial.basis(point: SIMD3(0, 0, -2), normal: SIMD3(0, 0, 1), camera: identity))
        let size = CGSize(width: 400, height: 800)
        for r in [Spatial.radiusRange.lowerBound, Spatial.portalRadius, Spatial.radiusRange.upperBound] {
            let g = try XCTUnwrap(Spatial.portal(view: identity, projection: projection, anchor: wall, radius: r))
            XCTAssertEqual(g.eye.z * r, 2, accuracy: 0.00001)
            for p in [CGPoint.zero, CGPoint(x: 180, y: 320), CGPoint(x: 400, y: 800)] {
                let xy = try XCTUnwrap(Spatial.onPlane(at: p, size: size, eye: g.eye, rays: g.rays))
                let cameraPoint = wall * SIMD4<Float>(xy.x * r, xy.y * r, 0, 1)
                let restored = try XCTUnwrap(Spatial.project(cameraPoint, view: identity,
                                                             projection: projection, size: size))
                XCTAssertEqual(restored.x, p.x, accuracy: 0.0002)
                XCTAssertEqual(restored.y, p.y, accuracy: 0.0002)
                let ray = try XCTUnwrap(Spatial.direction(at: p, size: size, rays: g.rays))
                XCTAssertEqual(-g.eye.z / ray.z * r, 2, accuracy: 0.00001)
            }
        }
        XCTAssertEqual(Spatial.boundedRadius(.nan), Spatial.portalRadius)
        XCTAssertEqual(Spatial.boundedRadius(-1), Spatial.radiusRange.lowerBound)
        XCTAssertEqual(Spatial.boundedRadius(2), Spatial.radiusRange.upperBound)
        XCTAssertNil(Spatial.portal(view: identity, projection: projection, anchor: wall, radius: 0))
    }

    func testPlaneRejectsBackFaceHorizonAndInvalidScreenInput() {
        let center = CGPoint(x: 160, y: 320)
        let size = CGSize(width: 320, height: 640)
        XCTAssertNil(Spatial.project(SIMD4(0, 0, 2, 1), view: identity, projection: projection, size: size))
        XCTAssertNil(Spatial.project(SIMD4(0, 0, 0, 1), view: identity, projection: projection, size: size))
        var horizontal = identity
        horizontal.columns.2 = SIMD4(1, 0, 0, 0)
        XCTAssertNil(Spatial.onPlane(at: center, size: size, eye: Spatial.center, rays: horizontal))
        XCTAssertNil(Spatial.onPlane(at: center, size: size, eye: Spatial.center, rays: identity))
        let rays = Spatial.window(eye: Spatial.center, aspect: 2)
        XCTAssertNil(Spatial.onPlane(at: center, size: size, eye: SIMD3(0, 0, -1), rays: rays))
        XCTAssertNil(Spatial.direction(at: center, size: .zero, rays: rays))
        XCTAssertNil(Spatial.direction(at: CGPoint(x: -1, y: 200), size: size, rays: rays))
        XCTAssertNil(Spatial.direction(at: CGPoint(x: CGFloat.nan, y: 100), size: size, rays: rays))
    }

    func testRiftCornerPreservationAndHitTesting() throws {
        let points = (0...200).map { SIMD2<Float>(Float($0) / 200, 0) }
        let corner = try XCTUnwrap(RiftPath.simplify(points + [SIMD2(1, 0), SIMD2(1, 1)]))
        XCTAssertEqual(corner, [.zero, SIMD2(1, 0), SIMD2(1, 1)])
        XCTAssertEqual(RiftPath.hitDistance(SIMD2(0.9, 0.7), stroke: corner), 0.1, accuracy: 1e-5)
        XCTAssertEqual(RiftPath.hitDistance(SIMD2(0.15, 0.5), stroke: []), 0.2, accuracy: 1e-5)
        XCTAssertTrue(RiftPath.hitDistance(SIMD2(0, 1.1), stroke: []).isInfinite)
        XCTAssertEqual(RiftPath.distance(SIMD2(0.7, 0.1), from: .zero, to: SIMD2(1, 0)), 0.1, accuracy: 1e-5)
        XCTAssertEqual(RiftPath.distance(SIMD2(3, 4), from: .zero, to: .zero), 5)
        XCTAssertEqual(RiftPath.distance(SIMD2(2, 0), from: .zero, to: SIMD2(1, 0)), 1)
        XCTAssertNil(RiftPath.simplify([.zero, .zero]))
        XCTAssertNil(RiftPath.simplify([.zero, SIMD2(0, 0.001)]))
        XCTAssertNil(RiftPath.simplify([.zero, SIMD2(.nan, 0)]))
        XCTAssertNil(RiftPath.simplify([.zero, SIMD2(0, 100)]))
    }

    func testRiftCurvesStayWithinShaderCapacity() throws {
        let curve = (0...500).map { n -> SIMD2<Float> in
            let t = Float(n) * Float.pi / 250
            return SIMD2(cos(t), sin(t))
        }
        let simplified = try XCTUnwrap(RiftPath.simplify(curve))
        XCTAssertEqual(simplified.count, 24)
        XCTAssertEqual(simplified.first, curve.first)
        XCTAssertEqual(simplified.last, curve.last)
        for p in curve {
            let nearest = zip(simplified, simplified.dropFirst()).map { a, b in
                RiftPath.distance(p, from: a, to: b)
            }.min()
            XCTAssertLessThan(try XCTUnwrap(nearest), 0.03)
        }
    }

    func testDegenerateTransforms() {
        var invalid = identity
        invalid.columns.2 = invalid.columns.3
        XCTAssertNil(Spatial.portal(view: identity, projection: invalid, anchor: identity))
        XCTAssertNil(Spatial.portal(view: invalid, projection: projection, anchor: identity))
        invalid.columns.2.y = .nan
        XCTAssertNil(Spatial.inverse(invalid))
        XCTAssertNil(Spatial.basis(point: .zero, normal: .zero, camera: identity))
        XCTAssertNil(Spatial.basis(point: .zero, normal: SIMD3(0, 1, 0), camera: identity))
    }

    func testFilterConvergenceHoldFallbackAndReacquisition() {
        var filter = EyeFilter()
        let goal = SIMD3<Float>(1, -1, 10)
        for i in 1...60 { _ = filter.update(goal, at: Double(i) / 60, fallback: Spatial.center) }
        XCTAssertLessThan(simd_distance(filter.value, goal), 0.001)
        let locked = filter.value
        XCTAssertEqual(filter.update(nil, at: 1.1, fallback: Spatial.center), locked)
        for i in 67...180 { _ = filter.update(nil, at: Double(i) / 60, fallback: Spatial.center) }
        XCTAssertLessThan(simd_distance(filter.value, Spatial.center), 0.01)
        let first = filter.update(goal, at: 3.017, fallback: Spatial.center)
        XCTAssertGreaterThan(first.x, 0)
        XCTAssertLessThan(first.x, 0.4)
        XCTAssertEqual(filter.update(goal, at: .nan, fallback: Spatial.center), first)
        XCTAssertEqual(filter.update(goal, at: 1, fallback: Spatial.center), first)
        XCTAssertEqual(filter.update(SIMD3(.nan, 0, 5), at: 3.03, fallback: Spatial.center), first)
    }

    func testJitterSuppressionAndStepResponseAcrossCadences() {
        for hz in [30, 60, 120] {
            var filter = EyeFilter()
            var peak: Float = 0
            // Approximately ±0.8 mm on a 64 mm display, alternating every sample.
            for i in 1...(2 * hz) {
                let x: Float = i.isMultiple(of: 2) ? 0.025 : -0.025
                let eye = filter.update(SIMD3(x, 0, 9), at: Double(i) / Double(hz), fallback: Spatial.center)
                if i > hz { peak = max(peak, abs(eye.x)) }
            }
            XCTAssertLessThan(peak, 0.0125, "jitter at \(hz) Hz")
            // Follow at least 80% of a 48 mm step within 1/15 s of filter time.
            for i in 1...(hz / 15) {
                _ = filter.update(SIMD3(1.5, 0, 9), at: 2 + Double(i) / Double(hz), fallback: Spatial.center)
            }
            XCTAssertGreaterThan(filter.value.x, 1.2, "step at \(hz) Hz")
            XCTAssertLessThanOrEqual(filter.value.x, 1.5)
        }
    }

    func testCapabilities() {
        XCTAssertEqual(CapturePath.choose(mode: .inward, face: false, world: true, depth: true, authorized: true), .motion)
        XCTAssertEqual(CapturePath.choose(mode: .inward, face: true, world: false, depth: false, authorized: true), .face)
        XCTAssertEqual(CapturePath.choose(mode: .outward, face: true, world: false, depth: true, authorized: true), .motion)
        XCTAssertEqual(CapturePath.choose(mode: .outward, face: true, world: true, depth: false, authorized: true), .rear)
        XCTAssertEqual(CapturePath.choose(mode: .outward, face: true, world: true, depth: true, authorized: true), .rearDepth)
        XCTAssertEqual(CapturePath.choose(mode: .outward, face: true, world: true, depth: true, authorized: false), .denied)
    }
}

#if targetEnvironment(simulator)
import ARKit
import CoreMotion
import UIKit

final class SensorInjectionTests: XCTestCase {
    @MainActor
    func testSyntheticEyeLossAndCameraSwitch() {
        let tracker = Tracker()
        let size = CGSize(width: 360, height: 720)
        var reads = 0
        tracker.sensors.camera = { session in
            XCTAssertNil(session)
            reads += 1
            return nil
        }
        tracker.sensors.eye = { _, time in
            time <= 1 ? SIMD3(-0.032, -0.054, -0.32) : nil
        }
        tracker.sensors.attitude = { _ in nil }
        tracker.widthMM = 64
        tracker.start(.inward)
        defer { tracker.stop() }
        var observation = tracker.sample(size: size, time: 0)
        for i in 1...60 { observation = tracker.sample(size: size, time: Double(i)/60) }
        XCTAssertEqual(observation.eye.x, 1, accuracy: 0.001)
        XCTAssertNil(observation.frame)
        XCTAssertEqual(reads, 61)
        let brieflyLost = tracker.sample(size: size, time: 1.05)
        XCTAssertEqual(brieflyLost.eye, observation.eye)
        for i in 64...180 { observation = tracker.sample(size: size, time: Double(i)/60) }
        XCTAssertEqual(observation.eye.x, 0, accuracy: 0.01)
        tracker.start(.outward)
        let unavailable = tracker.sample(size: size, time: 4)
        XCTAssertNil(unavailable.frame)
        XCTAssertFalse(unavailable.placed)
        XCTAssertFalse(tracker.place(at: .zero, size: size, floorOnly: false))
        XCTAssertFalse(tracker.drawRift([.zero, CGPoint(x: 30, y: 20)], size: size))
        XCTAssertNil(tracker.localPoint(at: .zero, size: size))
        XCTAssertTrue(tracker.stroke.isEmpty)
        XCTAssertEqual(tracker.generation, 0)
        tracker.radius = 2
        XCTAssertEqual(tracker.radius, Spatial.radiusRange.upperBound)
        tracker.reset()
        XCTAssertEqual(tracker.radius, Spatial.portalRadius)
        XCTAssertFalse(tracker.placed)
    }
}
#endif
