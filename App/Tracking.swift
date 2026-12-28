import ARKit
import AVFoundation
import Combine
import CoreMotion
import UIKit

struct SpatialSample {
    let rays: simd_float4x4
    let uvTransform: simd_float4x4
    let eye: SIMD3<Float>
    let frame: ARFrame?
    let metersPerUnit: Float
    let placed: Bool
}

// Capture providers are injected separately so tests can drive e.g. transient
// face loss while the inertial estimate continues, without fabricating ARFrames.
struct SensorSources {
    var camera: (ARSession?) -> ARFrame? = { $0?.currentFrame }
    var eye: (ARFrame?, Double) -> SIMD3<Float>? = { frame, _ in
        guard let frame,
              let face = frame.anchors.compactMap({ $0 as? ARFaceAnchor }).first,
              face.isTracked else { return nil }
        let eyes = (face.leftEyeTransform.columns.3 + face.rightEyeTransform.columns.3) * 0.5
        let pose = frame.camera.viewMatrix(for: .portrait) * face.transform
        return (pose * eyes).spatialXYZ
    }
    var attitude: (CMMotionManager) -> CMAttitude? = { $0.deviceMotion?.attitude }
}

@MainActor
final class Tracker: NSObject, ObservableObject, @preconcurrency ARSessionDelegate {
    @Published private(set) var status = ""
    @Published private(set) var placed = false
    private(set) var generation = 0
    private(set) var stroke = [SIMD2<Float>]()
    var radius = Spatial.portalRadius {
        didSet { radius = Spatial.boundedRadius(radius) }
    }
    var isRearActive: Bool { active == .outward && (path == .rear || path == .rearDepth) }
    var widthMM: Float = 65
    var pan = SIMD2<Float>.zero
    var sensors = SensorSources()
    private var session: ARSession?
    private var portal: ARAnchor?
    private var active: Mode?
    private var epoch = 0
    private var path = CapturePath.motion
    private var filter = EyeFilter()
    private var calibration = SIMD2<Float>.zero
    private var lastEye: SIMD3<Float>?
    private(set) var touchEye = Spatial.center
    private let motion = CMMotionManager()
    private var reference: CMAttitude?
    private var errors: [String] = []
    private var placementHint = ""
    private var hintUntil = 0.0
    private var fixedEye: SIMD3<Float>?
    private let face = ARFaceTrackingConfiguration.isSupported
    private let world = ARWorldTrackingConfiguration.isSupported
    private let depth = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
    private var inertialHint: String {
        motion.isDeviceMotionAvailable ? "倾斜预览" : "触控预览"
    }

    var sourcePosition: SIMD3<Float> {
        guard let frame = sensors.camera(session), let portal else { return SIMD3(0, 0, -1) }
        let anchor = frame.anchors.first { $0.identifier == portal.identifier } ?? portal
        return (frame.camera.viewMatrix(for: .portrait) * anchor.transform.columns.3).spatialXYZ
    }

    var diagnostics: String {
        """
        face=\(face) world=\(world) depth=\(depth) motion=\(motion.isDeviceMotionAvailable)
        capture=\(path) status=\(status) placed=\(placed) widthMM=\(widthMM)
        radius=\(radius) strokeVertices=\(stroke.count) placements=\(generation)
        events=\(errors.joined(separator: ", "))
        """
    }

    private func report(_ message: String) {
        if status != message { status = message }
    }

    func start(_ mode: Mode, previewOnly: Bool = false) {
        stop()
        active = mode
        #if targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-denied") {
            path = .denied
            report("相机未授权 · 触控预览")
        } else if args.contains("-fixture") {
            fixedEye = SIMD3(0.36, -0.16, 9)
            report("模拟追踪 · 预览")
        } else {
            report("模拟器 · 触控预览")
        }
        return
        #else
        if previewOnly { report(""); return }
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 60
            motion.startDeviceMotionUpdates()
        }
        guard mode == .inward ? face : world else {
            report("设备不支持 · " + inertialHint)
            return
        }
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            report("等待相机授权")
            let token = epoch
            Task { [weak self] in
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                guard let self, self.epoch == token else { return }
                self.configure(mode, granted)
            }
        } else {
            configure(mode, AVCaptureDevice.authorizationStatus(for: .video) == .authorized)
        }
        #endif
    }

    private func configure(_ mode: Mode, _ granted: Bool) {
        path = CapturePath.choose(mode: mode, face: face, world: world, depth: depth, authorized: granted)
        let config: ARConfiguration
        switch path {
        case .face:
            config = ARFaceTrackingConfiguration()
        case .rear, .rearDepth:
            let back = ARWorldTrackingConfiguration()
            back.planeDetection = [.horizontal, .vertical]
            if path == .rearDepth { back.frameSemantics.insert(.sceneDepth) }
            config = back
        case .denied, .motion:
            report("相机未授权 · " + inertialHint)
            return
        }
        report("正在定位")
        let next = ARSession()
        next.delegateQueue = .main
        next.delegate = self
        session = next
        next.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    func stop() {
        epoch += 1
        active = nil
        session?.delegate = nil
        session?.pause()
        session = nil
        path = .motion
        motion.stopDeviceMotionUpdates()
        reference = nil
        fixedEye = nil
        lastEye = nil
        touchEye = Spatial.center
        filter = EyeFilter()
        reset()
    }

    func reset() {
        if let portal { session?.remove(anchor: portal) }
        portal = nil
        if placed { placed = false }
        radius = Spatial.portalRadius
        stroke.removeAll()
        hintUntil = 0
        placementHint = ""
        pan = .zero
    }

    func recenter() {
        if let p = lastEye { calibration = SIMD2(p.x, p.y) }
        reference = nil
        pan = .zero
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        guard session === self.session else { return }
        let e = error as NSError
        errors = Array((errors + ["\(e.domain)#\(e.code)"]).suffix(8))
        reset()
        session.pause()
        session.delegate = nil
        self.session = nil
        path = .motion
        report("相机异常 · " + inertialHint)
    }

    func sessionWasInterrupted(_ session: ARSession) {
        guard session === self.session else { return }
        reset()
        path = .motion
        report("相机已暂停")
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        guard session === self.session, let active else { return }
        start(active)
    }

    private func tilt() -> SIMD3<Float> {
        guard let attitude = sensors.attitude(motion) else { return Spatial.center }
        if reference == nil { reference = attitude.copy() as? CMAttitude }
        guard let reference else { return Spatial.center }
        attitude.multiply(byInverseOf: reference)
        let q = attitude.quaternion
        let rotation = simd_quatf(ix: Float(q.x), iy: Float(q.y), iz: Float(q.z), r: Float(q.w))
        let offset = rotation.inverse.act(SIMD3(0, 0, 3))
        return SIMD3(offset.x, offset.y, 9)
    }

    private func cameraGeometry(_ frame: ARFrame, size: CGSize, anchor: simd_float4x4)
        -> (eye: SIMD3<Float>, rays: simd_float4x4)? {
        let camera = frame.camera
        let view = camera.viewMatrix(for: .portrait)
        let p = camera.projectionMatrix(for: .portrait, viewportSize: size, zNear: 0.01, zFar: 100)
        return Spatial.portal(view: view, projection: p, anchor: anchor, radius: radius)
    }

    func projectedCenter(size: CGSize) -> CGPoint? {
        guard isRearActive, valid(size), let portal, let frame = sensors.camera(session),
              case .normal = frame.camera.trackingState else { return nil }
        let anchor = frame.anchors.first { $0.identifier == portal.identifier } ?? portal
        let view = frame.camera.viewMatrix(for: .portrait)
        let projection = frame.camera.projectionMatrix(for: .portrait, viewportSize: size, zNear: 0.01, zFar: 100)
        return Spatial.project(anchor.transform.columns.3, view: view, projection: projection, size: size)
    }

    func localPoint(at point: CGPoint, size: CGSize) -> SIMD2<Float>? {
        guard isRearActive, let portal, let frame = sensors.camera(session),
              case .normal = frame.camera.trackingState, valid(size) else { return nil }
        let anchor = frame.anchors.first { $0.identifier == portal.identifier } ?? portal
        guard let g = cameraGeometry(frame, size: size, anchor: anchor.transform) else { return nil }
        touchEye = g.eye
        return Spatial.onPlane(at: point, size: size, eye: g.eye, rays: g.rays)
    }

    func riftDistance(to point: SIMD2<Float>) -> Float? {
        placed ? RiftPath.hitDistance(point, stroke: stroke) : nil
    }

    @discardableResult
    func place(at point: CGPoint, size: CGSize, floorOnly: Bool) -> Bool {
        place(at: point, size: size, floorOnly: floorOnly, drawing: nil)
    }

    @discardableResult
    func drawRift(_ points: [CGPoint], size: CGSize) -> Bool {
        guard let first = points.first, points.count >= 2, valid(size) else { return false }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points {
            guard p.x.isFinite, p.y.isFinite else { return false }
            minX = min(minX, p.x)
            maxX = max(maxX, p.x)
            minY = min(minY, p.y)
            maxY = max(maxY, p.y)
        }
        let center = CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
        return place(at: center, size: size, floorOnly: false, drawing: points)
    }

    private func miss(_ message: String, frame: ARFrame) -> Bool {
        placementHint = message
        hintUntil = frame.timestamp + 1.8
        report(message)
        return false
    }

    // Stage the complete replacement before touching the current anchor. All
    // rays of a stroke are projected onto the same plane in the same AR frame.
    private func place(at point: CGPoint, size: CGSize, floorOnly: Bool, drawing: [CGPoint]?) -> Bool {
        guard isRearActive, valid(size), let session, let frame = sensors.camera(session),
              case .normal = frame.camera.trackingState,
              let pose = Spatial.inverse(frame.camera.viewMatrix(for: .portrait)),
              let g = cameraGeometry(frame, size: size, anchor: matrix_identity_float4x4),
              let d = Spatial.direction(at: point, size: size, rays: g.rays) else { return false }
        let query = ARRaycastQuery(origin: pose.columns.3.spatialXYZ, direction: simd_normalize(d),
                                    allowing: .existingPlaneGeometry, alignment: floorOnly ? .horizontal : .any)
        guard let hit = session.raycast(query).first,
              let basis = Spatial.basis(point: hit.worldTransform.columns.3.spatialXYZ,
                                        normal: hit.worldTransform.columns.1.spatialXYZ, camera: pose),
              !floorOnly || (basis.columns.2.y > 0.9 && basis.columns.3.y < pose.columns.3.y - 0.25)
        else { return miss(floorOnly ? "请扫描地面" : "请靠近墙面或地面", frame: frame) }
        var path = stroke
        if let drawing {
            guard let local = cameraGeometry(frame, size: size, anchor: basis) else { return false }
            let projected = drawing.compactMap {
                Spatial.onPlane(at: $0, size: size, eye: local.eye, rays: local.rays)
            }
            guard projected.count == drawing.count, let simplified = RiftPath.simplify(projected)
            else { return miss("请在同一平面上划出裂隙", frame: frame) }
            path = simplified
        }
        let anchor = ARAnchor(transform: basis)
        session.add(anchor: anchor)
        if let portal { session.remove(anchor: portal) }
        portal = anchor
        stroke = path
        generation += 1
        placementHint = ""
        hintUntil = 0
        placed = true
        return true
    }

    private func outward(_ frame: ARFrame, size: CGSize) -> SpatialSample {
        let t = frame.displayTransform(for: .portrait, viewportSize: size).inverted()
        let uv = simd_float4x4(columns: (
            SIMD4(Float(t.a), Float(t.b), 0, 0), SIMD4(Float(t.c), Float(t.d), 0, 0),
            SIMD4(0, 0, 1, 0), SIMD4(Float(t.tx), Float(t.ty), 0, 1)
        ))
        // Never switch from a live rear frame to an inward projection on
        // transient tracking loss. The shader's scanning mode ignores the rays.
        let cameraOnly = SpatialSample(rays: matrix_identity_float4x4, uvTransform: uv, eye: Spatial.center,
                                       frame: frame, metersPerUnit: radius, placed: false)
        guard case .normal = frame.camera.trackingState else {
            report("追踪受限 · 请缓慢移动")
            return cameraOnly
        }
        let hint = frame.timestamp < hintUntil ? placementHint : ""
        guard let portal else {
            report(hint.isEmpty ? "扫描平面 · 轻点放置" : hint)
            return cameraOnly
        }
        let anchor = frame.anchors.first { $0.identifier == portal.identifier } ?? portal
        guard let geometry = cameraGeometry(frame, size: size, anchor: anchor.transform)
        else { report("等待定位"); return cameraOnly }
        report(hint)
        return SpatialSample(rays: geometry.rays, uvTransform: uv, eye: geometry.eye, frame: frame,
                             metersPerUnit: radius, placed: true)
    }

    private func valid(_ size: CGSize) -> Bool {
        size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
    }

    func sample(size: CGSize, time: Double) -> SpatialSample {
        let validSize = valid(size)
        let aspect = validSize ? Float(size.height / size.width) : 2
        let scale = Spatial.halfWidth(widthMM)
        var observation: SIMD3<Float>?
        let frame = sensors.camera(session)
        if validSize, isRearActive, let frame { return outward(frame, size: size) }
        if validSize, active == .inward {
            if let eyes = sensors.eye(frame, time) {
                observation = Spatial.observer(eyes, scale: scale, aspect: aspect)
            }
            if path == .face { report(observation == nil ? "请面向屏幕" : "") }
        }
        lastEye = observation
        observation = observation.map { $0 - SIMD3(calibration.x, calibration.y, 0) }
        var eye = fixedEye ?? filter.update(observation, at: time, fallback: tilt())
        if pan.x.isFinite, pan.y.isFinite { eye += SIMD3(pan.x, pan.y, 0) }
        touchEye = eye
        return SpatialSample(rays: Spatial.window(eye: eye, aspect: aspect),
                             uvTransform: matrix_identity_float4x4, eye: eye, frame: nil,
                             metersPerUnit: scale, placed: false)
    }
}
