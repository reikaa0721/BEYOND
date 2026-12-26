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
    private let motion = CMMotionManager()
    private var reference: CMAttitude?
    private var errors: [String] = []
    private var placementHint = ""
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
        filter = EyeFilter()
        reset()
    }

    func reset() {
        if let portal { session?.remove(anchor: portal) }
        portal = nil
        if placed { placed = false }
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
        return Spatial.portal(view: view, projection: p, anchor: anchor)
    }

    func place(at point: CGPoint, size: CGSize, floorOnly: Bool) {
        guard active == .outward, path == .rear || path == .rearDepth,
              let session, let frame = sensors.camera(session), case .normal = frame.camera.trackingState,
              size.width > 0, size.height > 0, point.x.isFinite, point.y.isFinite,
              let pose = Spatial.inverse(frame.camera.viewMatrix(for: .portrait)),
              let geometry = cameraGeometry(frame, size: size, anchor: matrix_identity_float4x4)
        else { return }
        let x = Float(2 * point.x / size.width - 1)
        let y = Float(1 - 2 * point.y / size.height)
        let d = (geometry.rays * SIMD4<Float>(x, y, 1, 0)).spatialXYZ
        guard Spatial.finite(d), simd_length(d) > 0 else { return }
        let query = ARRaycastQuery(origin: pose.columns.3.spatialXYZ, direction: simd_normalize(d),
                                    allowing: .existingPlaneGeometry, alignment: floorOnly ? .horizontal : .any)
        guard let hit = session.raycast(query).first,
              let basis = Spatial.basis(point: hit.worldTransform.columns.3.spatialXYZ,
                                        normal: hit.worldTransform.columns.1.spatialXYZ, camera: pose),
              !floorOnly || (basis.columns.2.y > 0.9 && basis.columns.3.y < pose.columns.3.y - 0.25)
        else {
            placementHint = floorOnly ? "请扫描地面" : "请靠近墙面或地面"
            report(placementHint)
            return
        }
        reset()
        let anchor = ARAnchor(transform: basis)
        session.add(anchor: anchor)
        portal = anchor
        placed = true
    }

    private func outward(_ frame: ARFrame, size: CGSize) -> SpatialSample? {
        guard case .normal = frame.camera.trackingState else {
            report("追踪受限 · 请缓慢移动")
            return nil
        }
        let anchor = frame.anchors.first { $0.identifier == portal?.identifier } ?? portal
        guard let geometry = cameraGeometry(frame, size: size, anchor: anchor?.transform ?? matrix_identity_float4x4)
        else { report("等待定位"); return nil }
        let t = frame.displayTransform(for: .portrait, viewportSize: size).inverted()
        let uv = simd_float4x4(columns: (
            SIMD4(Float(t.a), Float(t.b), 0, 0), SIMD4(Float(t.c), Float(t.d), 0, 0),
            SIMD4(0, 0, 1, 0), SIMD4(Float(t.tx), Float(t.ty), 0, 1)
        ))
        report(placed ? "" : (placementHint.isEmpty ? "扫描平面 · 轻点放置" : placementHint))
        return SpatialSample(rays: geometry.rays, uvTransform: uv, eye: geometry.eye, frame: frame,
                             metersPerUnit: Spatial.portalRadius, placed: placed)
    }

    func sample(size: CGSize, time: Double) -> SpatialSample {
        let validSize = size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
        let aspect = validSize ? Float(size.height / size.width) : 2
        let scale = Spatial.halfWidth(widthMM)
        var observation: SIMD3<Float>?
        let frame = sensors.camera(session)
        if validSize, let frame, path == .rear || path == .rearDepth,
           let result = outward(frame, size: size) { return result }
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
        return SpatialSample(rays: Spatial.window(eye: eye, aspect: aspect),
                             uvTransform: matrix_identity_float4x4, eye: eye, frame: nil,
                             metersPerUnit: scale, placed: false)
    }
}
