import Foundation
import simd

enum Mode: String, CaseIterable {
    case inward, outward
}

enum CapturePath: Equatable {
    case motion, face, rear, rearDepth, denied
    static func choose(mode: Mode, face: Bool, world: Bool, depth: Bool, authorized: Bool) -> Self {
        guard mode == .inward ? face : world else { return .motion }
        guard authorized else { return .denied }
        if mode == .inward { return .face }
        return depth ? .rearDepth : .rear
    }
}

extension SIMD4 where Scalar == Float {
    var spatialXYZ: SIMD3<Float> { SIMD3(x, y, z) }
}

enum Spatial {
    static let center = SIMD3<Float>(0, 0, 9)
    static let portalRadius: Float = 0.52

    static func finite(_ value: SIMD3<Float>) -> Bool {
        value.x.isFinite && value.y.isFinite && value.z.isFinite
    }

    static func halfWidth(_ mm: Float) -> Float {
        min(max(mm.isFinite ? mm : 65, 45), 90) / 2000
    }

    // The front lens sits near the top. Rotate from optical space to the display
    // looking out at the observer. Recentring compensates lateral lens offsets.
    static func observer(_ cameraEye: SIMD3<Float>, scale: Float, aspect: Float) -> SIMD3<Float>? {
        guard finite(cameraEye), (-1.5 ... -0.1).contains(cameraEye.z),
              scale > 0, scale.isFinite, aspect.isFinite else { return nil }
        let position = SIMD3(-cameraEye.x, cameraEye.y - 0.010, -cameraEye.z) / scale
        return position + SIMD3(0, aspect, 0)
    }

    // Off-axis projection in inverse (ray generation) form. For every eye,
    // eye + rays * (x, y, 1, 0) intersects the same screen point (x, y*h/w, 0).
    static func window(eye: SIMD3<Float>, aspect: Float) -> simd_float4x4 {
        let e = finite(eye) && eye.z > 0 ? eye : center
        let a = aspect.isFinite && aspect > 0 ? aspect : 2
        return simd_float4x4(columns: (
            SIMD4(1, 0, 0, 0), SIMD4(0, a, 0, 0), SIMD4(-e, 0), SIMD4(0, 0, 0, 1)
        ))
    }

    static func inverse(_ matrix: simd_float4x4) -> simd_float4x4? {
        let det = simd_determinant(matrix)
        guard det.isFinite, abs(det) > 1e-7 else { return nil }
        let result = simd_inverse(matrix)
        for i in 0..<4 where !finite(result[i].spatialXYZ) || !result[i].w.isFinite { return nil }
        return result
    }

    // Portal local +Z faces the camera. Keep the horizon level on walls and
    // align a floor opening's X with the initial orientation of the phone.
    static func basis(point: SIMD3<Float>, normal: SIMD3<Float>, camera: simd_float4x4) -> simd_float4x4? {
        let delta = camera.columns.3.spatialXYZ - point
        guard finite(delta), finite(normal), simd_length(normal) > 1e-4 else { return nil }
        var z = simd_normalize(normal)
        if simd_dot(delta, z) < 0 { z = -z }
        guard simd_dot(delta, z) > 0.08 else { return nil }
        var x = simd_cross(SIMD3(0, 1, 0), z)
        if abs(z.y) > 0.95 {
            let right = camera.columns.0.spatialXYZ
            x = right - simd_dot(right, z) * z
            if simd_length(x) < 1e-4 { x = SIMD3(1, 0, 0) - z.x * z }
        }
        x = simd_normalize(x)
        let y = simd_cross(z, x)
        guard finite(x), finite(y) else { return nil }
        return simd_float4x4(columns: (SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(point, 1)))
    }

    // Invert the actual ARKit projection (including sensor crop/principal point).
    // Keep optical depth = 1 per ray parameter, matching ARDepthData.depthMap.
    static func portal(view: simd_float4x4, projection: simd_float4x4, anchor: simd_float4x4)
        -> (eye: SIMD3<Float>, rays: simd_float4x4)? {
        guard let pose = inverse(view * anchor), let undo = inverse(projection) else { return nil }
        func ray(_ x: Float, _ y: Float) -> SIMD4<Float>? {
            let point = undo * SIMD4<Float>(x, y, 0.5, 1)
            guard abs(point.z) > 1e-6 else { return nil }
            let v = pose * SIMD4(point.spatialXYZ / -point.z, 0)
            return finite(v.spatialXYZ) ? v : nil
        }
        guard let c = ray(0, 0), let r = ray(1, 0), let u = ray(0, 1) else { return nil }
        let rays = simd_float4x4(columns: (r - c, u - c, c, SIMD4(0, 0, 0, 1)))
        return (pose.columns.3.spatialXYZ / portalRadius, rays)
    }
}

// A speed-adaptive first-order filter. Brief dropouts hold the last observation,
// then drift toward the inertial estimate. Reacquisition uses a longer time constant.
struct EyeFilter {
    private(set) var value = Spatial.center
    private var previous: Double?
    private var lastSeen = -Double.infinity
    private var recoverUntil = -Double.infinity

    mutating func update(_ sample: SIMD3<Float>?, at time: Double, fallback: SIMD3<Float>) -> SIMD3<Float> {
        guard time.isFinite, time > (previous ?? -.infinity) else { return value }
        let dt = Float(min(0.08, time - (previous ?? (time - 1.0/60))))
        previous = time
        let target: SIMD3<Float>
        let tau: Float
        if let position = sample, Spatial.finite(position), position.z > 0 {
            if time - lastSeen > 0.18 { recoverUntil = time + 0.16 }
            lastSeen = time
            target = simd_clamp(position, SIMD3(-9, -9, 3), SIMD3(9, 9, 42))
            let speed = simd_distance(target, value) / max(dt, 0.001)
            tau = time < recoverUntil ? 0.072 : 0.012 + 0.042 / (1 + 0.23 * speed)
        } else {
            guard time - lastSeen > 0.18 else { return value }
            target = Spatial.finite(fallback) && fallback.z > 0 ? fallback : Spatial.center
            tau = 0.32
        }
        value += (target - value) * (1 - exp(-dt / tau))
        return value
    }
}
