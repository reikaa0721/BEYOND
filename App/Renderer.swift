import SwiftUI
import MetalKit
import ARKit
import OSLog

// A read-only ownership token. The completion handler never accesses the images.
private struct FrameLifetime: @unchecked Sendable { let textures: [CVMetalTexture] }

private struct Uniforms {
    var rays, uv: simd_float4x4
    var eyeTime, settings, effects, action, control, extra: SIMD4<Float>
}

@MainActor
final class Engine: NSObject, ObservableObject, MTKViewDelegate {
    let tracker = Tracker()
    let sound = Soundscape()
    @Published var state = ViewState()
    @Published private(set) var failure: String?
    @Published var rendered = false
    @Published var notice = ""
    @Published var hidden = false
    @Published var trace = [CGPoint]()
    var content = CollectionState()
    var quality = 1
    var motion: Float = 1
    var crackWidth: Float = 0.16
    var lensTarget = SIMD2<Float>.zero
    var lensTime: Float = -99
    private var fades = Array(repeating: Float(0), count: WorldID.allCases.count)
    private var lastGeneration = -1
    private var textureErrors = 0
    private var completed = 0
    private var isSuspended = false
    private var noticeToken = 0
    private let archive = "beyond.living.v1"
    private var cache: CVMetalTextureCache?
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var black: MTLTexture?
    private let slots = DispatchSemaphore(value: 2)
    private var previous = 0.0, clock = 0.0, opened = 0.0
    private var samples = 0, accumulated = 0.0, width: CGFloat = 800
    private var lastMetrics = "No frames"
    private var frameCount = 0
    private let log = Logger(subsystem: "studio.beyond.window", category: "renderer")
    #if targetEnvironment(simulator)
    let fixed = ProcessInfo.processInfo.arguments.contains("-fixture")
    private let frameTimeout: Double = 120
    #else
    let fixed = false
    private let frameTimeout: Double = 8
    #endif
    weak var surface: MTKView?
    override init() {
        super.init()
        if !fixed {
            content = CollectionState.restore(UserDefaults.standard.data(forKey: archive))
            state.world = content.selected
        } else { content.elapsed = 5 }
        for id in WorldID.allCases { fades[id.rawValue] = content[id].expanded ? 1 : 0 }
    }
    func save() {
        guard !fixed else { return }
        content.selected = state.world
        if let data = try? JSONEncoder().encode(content) {
            UserDefaults.standard.set(data, forKey: archive)
        }
    }
    func announce(_ text: String, seconds: Double = 2.6) {
        noticeToken += 1
        let token = noticeToken
        notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, token == self.noticeToken else { return }
            self.notice = ""
        }
    }
    func resetWorld() {
        let id = state.active
        content[id] = PlayState()
        fades[id.rawValue] = 0
        tracker.pan = .zero
        save()
        announce("已重置 " + id.title)
    }
    func resetPortal() {
        tracker.reset()
        crackWidth = 0.16
        lensTarget = .zero
        lensTime = -99
        trace = []
    }
    var report: String {
        let info = Bundle.main.infoDictionary ?? [:]
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return """
        BEYOND \(info["CFBundleShortVersionString"] ?? "?") (\(info["CFBundleVersion"] ?? "?"))
        \(model) · iOS \(UIDevice.current.systemVersion)
        \(state.mode) / \(state.world) / \(state.effect)
        \(tracker.diagnostics)
        \(sound.diagnostics)
        GPU \(surface?.device?.name ?? "unavailable") · \(lastMetrics) · submitted \(frameCount) · texture errors \(textureErrors)
        \(failure ?? "")
        """
    }

    func configure(_ view: MTKView) {
        surface = view
        view.isPaused = true
        view.colorPixelFormat = .bgra8Unorm
        view.autoResizeDrawable = false
        #if targetEnvironment(simulator)
        // Keep the software GPU from starving the automation process. Same fragment pipeline.
        view.preferredFramesPerSecond = fixed ? 2 : 10
        width = 560
        #else
        view.preferredFramesPerSecond = 60
        #endif
        view.isOpaque = true
        guard let device = view.device, let commands = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { fail("Metal 不可用"); return }
        queue = commands
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "vertexMain")
        desc.fragmentFunction = library.makeFunction(name: "fragmentMain")
        guard desc.vertexFunction != nil, desc.fragmentFunction != nil else { fail("着色器缺失"); return }
        desc.colorAttachments[0].pixelFormat = view.colorPixelFormat

        let placeholder = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 1, height: 1, mipmapped: false)
        placeholder.storageMode = .shared
        black = device.makeTexture(descriptor: placeholder)
        var zero: UInt8 = 0
        black?.replace(region: MTLRegionMake2D(0,0,1,1), mipmapLevel: 0, withBytes: &zero, bytesPerRow: 1)
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        guard black != nil, cache != nil else { fail("显存不足"); return }
        view.delegate = self
        view.isPaused = true
        device.makeRenderPipelineState(descriptor: desc) { [weak self, weak view] pipeline, error in
            DispatchQueue.main.async {
                guard let self, let view, self.surface === view else { return }
                guard let pipeline else { self.fail(error?.localizedDescription ?? "Metal 初始化失败"); return }
                self.pipeline = pipeline
                view.isPaused = self.isSuspended
                self.watchForFrame()
            }
        }
    }

    private func watchForFrame() {
        let start = completed
        DispatchQueue.main.asyncAfter(deadline: .now() + frameTimeout) { [weak self] in
            guard let self, self.failure == nil, self.surface?.isPaused == false,
                  UIApplication.shared.applicationState == .active, self.completed == start else { return }
            self.fail("等待渲染帧超时")
        }
    }

    private func fail(_ text: String) {
        log.error("Metal unavailable, using Canvas: \(text, privacy: .public)")
        surface?.isPaused = true
        DispatchQueue.main.async { self.failure = text }
    }
    func trim() {
        if let cache { CVMetalTextureCacheFlush(cache, 0) }
        surface?.releaseDrawables()
        width = 480
    }
    func pause(_ paused: Bool) {
        isSuspended = paused
        surface?.isPaused = paused || failure != nil || pipeline == nil
        previous = 0
        if paused { save(); tracker.stop(); sound.stop(); trim() }
        else { watchForFrame() }
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    private func wrap(_ buffer: CVPixelBuffer, _ plane: Int, _ format: MTLPixelFormat) -> CVMetalTexture? {
        guard let cache else { return nil }
        let planar = CVPixelBufferIsPlanar(buffer)
        let w = planar ? CVPixelBufferGetWidthOfPlane(buffer, plane) : CVPixelBufferGetWidth(buffer)
        let h = planar ? CVPixelBufferGetHeightOfPlane(buffer, plane) : CVPixelBufferGetHeight(buffer)
        var ref: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, format, w, h, plane, &ref)
        return ref
    }

    func draw(in view: MTKView) {
        let size = view.bounds.size
        guard size.width > 0, size.height > 0, let pipeline, let black,
              slots.wait(timeout: .now()) == .success else { return }
        let now = CACurrentMediaTime()
        let dt = now - previous
        if previous != 0 {
            let elapsed = min(dt, 0.1)
            clock += elapsed
            if !fixed { content.elapsed += Float(elapsed) * motion }
            accumulated += dt
            samples += 1
            if samples >= 45 {
                let ms = accumulated * 1000 / Double(samples)
                lastMetrics = String(format: "%.1f ms/frame · %.0f px", ms, width)
                if !fixed {
                    let hot = ProcessInfo.processInfo.thermalState.rawValue >= 2
                    if quality == 0 { width = hot ? 400 : 560 }
                    else if hot || ms > 20 { width = max(400, width - 96) }
                    else if ms < 17.5 { width = min(quality == 2 ? 1296 : 960, width + 48) }
                }
                if frameCount < 60 || frameCount % 900 < 45 {
                    log.info("Surface: \(self.lastMetrics, privacy: .public)")
                }
                samples = 0
                accumulated = 0
            }
        }
        previous = now
        let target = CGSize(width: width, height: (width * size.height / size.width).rounded())
        if view.drawableSize != target { view.drawableSize = target }
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let command = queue?.makeCommandBuffer(), let encoder = command.makeRenderCommandEncoder(descriptor: pass)
        else { slots.signal(); return }
        let s = tracker.sample(size: size, time: now)
        var textures = [black, black, black]
        var retained = [CVMetalTexture]()
        var hasDepth: Float = 0
        var mode: Float = 0
        if let f = s.frame {
            let p = f.capturedImage
            if CVPixelBufferGetPlaneCount(p) == 2, let y = wrap(p,0,.r8Unorm), let c = wrap(p,1,.rg8Unorm),
               let luma = CVMetalTextureGetTexture(y), let chroma = CVMetalTextureGetTexture(c) {
                retained = [y,c]
                textures[0] = luma
                textures[1] = chroma
                mode = s.placed ? 2 : 1
                if let d = (f.smoothedSceneDepth ?? f.sceneDepth)?.depthMap,
                   let ref = wrap(d,0,.r32Float), let depth = CVMetalTextureGetTexture(ref) {
                    textures[2] = depth
                    retained.append(ref)
                    hasDepth = 1
                }
            } else {
                encoder.endEncoding()
                slots.signal()
                textureErrors += 1
                if textureErrors == 1 || textureErrors % 120 == 0 {
                    log.error("Camera texture skipped")
                    if let cache { CVMetalTextureCacheFlush(cache, 0) }
                }
                if textureErrors == 120 { announce("相机纹理异常，请重新启动追踪") }
                return
            }
        }
        if mode != 2 || tracker.generation != lastGeneration {
            opened = now
            lastGeneration = tracker.generation
        }
        if state.mode == .outward && frameCount % 4 == 0 {
            sound.locate(tracker.sourcePosition)
        }
        let id = state.active
        let play = content[id]
        let t = content.elapsed
        let lens = mode == 2 && state.effect == .distortion
        let targetPoint = lens ? lensTarget : play.target
        let age = min(99, max(0,t - (lens ? lensTime : play.lastTouch)))
        let to: Float = play.expanded ? 1 : 0
        let k = id.rawValue
        fades[k] += (to - fades[k]) * (fixed ? 1 : Float(1 - exp(-min(dt,0.1)*6)))
        var marks = Array(repeating: SIMD4<Float>.zero, count:36)
        for (i,seed) in play.seeds.prefix(12).enumerated() {
            marks[i] = SIMD4(seed.center.x,seed.center.y,max(0,t-seed.time),seed.hue)
        }
        for (i,point) in tracker.stroke.prefix(24).enumerated() {
            marks[i+12] = SIMD4(point.x,point.y,0,0)
        }
        var u = Uniforms(rays: s.rays, uv: s.uvTransform, eyeTime: SIMD4(s.eye,t),
                         settings: SIMD4(Float(k), mode, Float(state.effect.rawValue), min(1,Float(width / 1080))),
                         effects: SIMD4(hasDepth, s.metersPerUnit, Float(min(1,(now-opened)*1.8)), Float(width)),
                         action: SIMD4(targetPoint.x,targetPoint.y,age,fades[k]),
                         control: SIMD4(play.turn.x, play.turn.y, min(99,max(0,t-play.burst)), Float(state.lens.rawValue)),
                         extra: SIMD4(Float(play.seeds.count),Float(min(24,tracker.stroke.count)),crackWidth,play.zoom))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        marks.withUnsafeBytes { data in
            if let base = data.baseAddress { encoder.setFragmentBytes(base, length:data.count, index:1) }
        }
        encoder.setFragmentTextures(textures.map { Optional($0) }, range: 0..<3)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        command.present(drawable)
        frameCount += 1
        let first = frameCount == 1
        let submitted = frameCount
        command.addCompletedHandler { [weak self, slots, retained = FrameLifetime(textures: retained)] buffer in
            withExtendedLifetime(retained) {}
            slots.signal()
            let error = buffer.error?.localizedDescription
            if first || error != nil || submitted % 2 == 0 {
                DispatchQueue.main.async {
                    if let error { self?.fail(error) } else {
                        self?.completed = submitted
                        if first {
                            self?.log.notice("First Metal frame completed")
                            self?.rendered = true
                        }
                    }
                }
            }
        }
        command.commit()
    }
}

struct Surface: UIViewRepresentable {
    let engine: Engine
    func makeCoordinator() -> CanvasInput { CanvasInput(engine: engine) }
    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        context.coordinator.install(on:view)
        engine.configure(view)
        return view
    }
    func updateUIView(_ view: MTKView, context: Context) {}
}
