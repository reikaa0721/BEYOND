import SwiftUI

@main struct Beyond: App {
    @StateObject private var engine = Engine()
    var body: some Scene {
        WindowGroup {
            Observatory(engine: engine, tracker: engine.tracker)
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
        }
    }
}

extension View {
    @ViewBuilder func crystal() -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular, in: Capsule())
        } else {
            background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.19), lineWidth: 0.7))
        }
    }
}

struct Observatory: View {
    @ObservedObject var engine: Engine
    @ObservedObject var tracker: Tracker
    @AppStorage("entered") private var entered = false
    @AppStorage("sound") private var sound = true
    @AppStorage("width") private var width = 65.0
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var presenting = false
    @State private var flash = false
    @State private var hidden = false
    @State private var report = ""
    @State private var restoring = false
    private let worlds = ["INFINITY","COSMOS","ABYSS"]
    private let symbols = ["square.stack.3d.up","globe.americas","tornado"]
    private let effects = ["PORTAL","RIFT","ABYSS","DISTORTION"]
    private let tones: [Color] = [.orange, .purple, .cyan]
    private var outside: Bool { engine.state.mode == .outward }
    private var tone: Color { tones[engine.state.world] }


    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { geo in
                Surface(engine: engine)
                    .contentShape(Rectangle())
                    .gesture(gesture(geo.size))
                    .accessibilityElement()
                    .accessibilityLabel("空间画布")
                    .accessibilityIdentifier(engine.rendered ? "rendered" : "starting")
            }
            .ignoresSafeArea()
            .scaleEffect(flash && !reduced ? 1.16 : 1)
            .overlay { if flash { RadialGradient(colors: [.white,tone.opacity(0.58),.clear], center: .center, startRadius: 1, endRadius: 480).ignoresSafeArea().allowsHitTesting(false) } }
            if engine.failure != nil {
                OpticalStudy(world: engine.state.world).ignoresSafeArea()
                    .accessibilityIdentifier("software")
            }
            if entered {
                if !hidden || engine.failure != nil { controls.transition(.opacity) }
            } else { welcome.transition(.opacity) }
        }
        .buttonStyle(.plain)
        .onAppear {
            #if targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-intro") { entered = false }
            if ProcessInfo.processInfo.arguments.contains("-silent") { sound = false }
            for i in worlds.indices where ProcessInfo.processInfo.arguments.contains("-world\(i)") {
                engine.state.world = i
            }
            #endif
            resume()
        }
        .onChange(of: phase) { _, new in
            if new == .background {
                restoring = true
                engine.pause(true)
            } else if new == .active && restoring {
                restoring = false
                resume()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in engine.trim() }
        .onChange(of: engine.failure) { _, value in if value != nil { tracker.stop(); if entered { tracker.start(engine.state.mode, previewOnly: engine.failure != nil) } } }
        .sheet(isPresented: $presenting) { settings }
    }

    private func resume() {
        engine.pause(false)
        tracker.widthMM = Float(width)
        if entered {
            tracker.start(engine.state.mode, previewOnly: engine.failure != nil)
            updateAudio()
        }
    }
    private func updateAudio() {
        engine.sound.update(enabled: sound, world: outside && engine.state.effect == 2 ? 2 : engine.state.world, outward: outside)
    }
    private func transfer() {
        guard !flash else { return }
        engine.sound.pulse(transfer: true)
        withAnimation(.easeIn(duration: 0.2)) { flash = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(205))
            engine.state.transfer()
            if phase == .active { resume() }
            withAnimation(.easeOut(duration: 0.72)) { flash = false }
        }
    }
    private func gesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0).onChanged { value in
            if entered && !outside {
                tracker.pan = SIMD2(Float(value.translation.width / max(size.width,1)),
                                    Float(-value.translation.height / max(size.width,1))) * 3
            }
        }.onEnded { value in
            guard entered else { return }
            let tap = hypot(value.translation.width,value.translation.height) < 8
            if hidden || (!outside && tap) {
                withAnimation { hidden.toggle() }
            } else if outside && (tap || engine.state.effect == 1) {
                tracker.place(at: value.location, size: size, floorOnly: engine.state.effect == 2)
                if tracker.placed { engine.sound.pulse(transfer: true) }
            }
        }
    }
    private var welcome: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("BEYOND").font(.system(size: 29, weight: .medium)).tracking(9)
            Text("Reality is only the beginning.").font(.callout).foregroundStyle(.white.opacity(0.84))
            Spacer()
            Text("移动视角，探索屏幕深处。\n将世界放入现实，轻点墙面或地面。")
                .multilineTextAlignment(.center).font(.subheadline).lineSpacing(5)
            Button {
                withAnimation(.easeInOut(duration: 0.55)) { entered = true }
                resume()
            } label: {
                Label("进入空间", systemImage: "arrow.up.forward").font(.headline)
                    .padding(.horizontal,40).frame(height:56).crystal()
            }.accessibilityIdentifier("enter")
            Text("相机数据仅在本机处理，可拒绝并使用预览。").font(.caption2).foregroundStyle(.secondary)
        }.padding(.bottom,26).frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [.black.opacity(0.08),.black.opacity(0.4),.black.opacity(0.91)],startPoint:.top,endPoint:.bottom).ignoresSafeArea())
    }
    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size:17,weight:.medium)).frame(width:46,height:46).contentShape(Circle())
    }
    private var controls: some View {
        VStack(spacing: 12) {
            HStack {
                Text("BEYOND").font(.system(size:13,weight:.semibold)).tracking(4).shadow(radius: 2)
                Spacer()
                HStack(spacing: 0) {
                    Button { sound.toggle(); updateAudio() } label: { icon(sound ? "waveform" : "speaker.slash") }
                        .accessibilityLabel("环境音").accessibilityIdentifier("audio")
                    Button { report = engine.report; presenting = true } label: { icon("slider.horizontal.3") }
                        .accessibilityLabel("设置").accessibilityIdentifier("settings")
                }.crystal()
            }
            Spacer()
            if engine.failure != nil {
                Text("Metal 不可用 · 触控速写").font(.caption).padding(7).crystal()
            }
            if !tracker.status.isEmpty {
                Text(tracker.status).font(.caption).padding(.horizontal,13).padding(.vertical,8)
                    .background(.black.opacity(0.5), in: Capsule()).accessibilityIdentifier("status")
            }
            if outside {
                Menu {
                    ForEach(effects.indices, id: \.self) { i in
                        Button(effects[i]) {
                            engine.state.effect = i
                            tracker.reset()
                            updateAudio()
                        }
                    }
                } label: {
                    HStack {
                        Text(effects[engine.state.effect]).tracking(2)
                        Image(systemName:"chevron.up.chevron.down")
                    }.font(.caption.bold()).padding(.horizontal,18).frame(height:44).crystal()
                }.accessibilityIdentifier("effects")
            }
            HStack(spacing:0) {
                Menu {
                    ForEach(worlds.indices, id: \.self) { i in
                        Button {
                            engine.state.world = i
                            if engine.state.effect == 2 { engine.state.effect = 0 }
                            engine.sound.pulse(transfer: false)
                            updateAudio()
                        } label: { Label(worlds[i],systemImage:symbols[i]) }
                    }
                } label: {
                    HStack(spacing:8) {
                        Image(systemName:symbols[engine.state.world]).foregroundStyle(tone)
                        Text(worlds[engine.state.world]).tracking(1.4)
                        Image(systemName:"chevron.up").font(.caption2)
                    }.font(.system(size:13,weight:.semibold)).frame(maxWidth:.infinity,minHeight:54)
                }.accessibilityIdentifier("worlds")
                Divider().frame(height:23)
                Button(action:transfer) {
                    HStack(spacing:7) {
                        Image(systemName: outside ? "arrow.down.left" : "arrow.up.right")
                        Text(outside ? "INWARD" : "OUTWARD").tracking(1.2)
                    }.font(.system(size:13,weight:.semibold)).frame(maxWidth:.infinity,minHeight:54)
                }.accessibilityIdentifier("transfer")
            }.lineLimit(1).minimumScaleFactor(0.7).padding(4).crystal()
        }.padding(.horizontal,20).padding(.top,8).padding(.bottom,16)
    }

    private var settings: some View {
        VStack(spacing: 0) {
            HStack {
                Text(outside ? "OUTWARD" : "INWARD").font(.subheadline.bold()).tracking(2)
                Spacer()
                Button { presenting = false } label: {
                    Text("完成").font(.headline).padding(.horizontal, 18).frame(minHeight: 44).crystal()
                }
                .accessibilityIdentifier("done")
            }.padding(.horizontal,20).padding(.top,18)
            Form {
                Section("屏幕可视宽度 · \(Int(width)) mm") {
                    Slider(value: $width, in: 45...90, step: 1).onChange(of: width) { _, value in tracker.widthMM = Float(value) }
                    Text("用直尺量取亮屏区域的宽度。正视屏幕，再校准中心。").font(.footnote)
                    Button(outside ? "移除锚点" : "校准中心") {
                        if outside { tracker.reset() } else { tracker.recenter() }
                        presenting = false
                    }
                }
                Section {
                    Text("INWARD · 移动头部或拖动探索，轻点隐藏控件。\nOUTWARD · 扫描后轻点放置，划动以在终点开启裂隙。切换镜头或进入后台将清除锚点。").font(.footnote)
                    Button("重新启动追踪") { resume(); presenting = false }
                    Link("系统权限", destination: URL(string: UIApplication.openSettingsURLString)!)
                    ShareLink(item: report) { Label("分享诊断报告", systemImage:"square.and.arrow.up") }
                    Text(report).font(.caption2.monospaced()).foregroundStyle(.secondary)
                }
            }
        }.presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
    }
}
