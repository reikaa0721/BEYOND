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

extension WorldID {
    var symbol: String {
        switch self {
        case .infinity: return "square.stack.3d.up"
        case .cosmos: return "globe.americas"
        case .abyss: return "tornado"
        case .prism: return "diamond"
        case .bloom: return "camera.macro"
        }
    }
    var color: Color {
        switch self {
        case .infinity: return .orange
        case .cosmos: return .purple
        case .abyss: return .cyan
        case .prism: return Color(red:0.69,green:0.83,blue:1)
        case .bloom: return .mint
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
    @State private var choosing = false
    @AppStorage("volume") private var volume = 0.8
    @AppStorage("haptics") private var haptics = true
    @AppStorage("motion") private var motion = 1.0
    @AppStorage("quality") private var quality = 1
    @State private var report = ""
    @State private var restoring = false
    private var outside: Bool { engine.state.mode == .outward }
    private var world: WorldID { engine.state.active }
    private var tone: Color { world.color }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { geo in
                Surface(engine: engine)
                    .contentShape(Rectangle())
                    .allowsHitTesting(entered && !flash)
                    .accessibilityElement()
                    .accessibilityLabel("空间画布")
                    .accessibilityIdentifier(engine.rendered ? "rendered" : "starting")
            }
            .ignoresSafeArea()
            .scaleEffect(flash && !reduced ? 1.16 : 1)
            .overlay { if flash { RadialGradient(colors: [.white,tone.opacity(0.58),.clear], center: .center, startRadius: 1, endRadius: 480).ignoresSafeArea().allowsHitTesting(false) } }
            if !engine.trace.isEmpty {
                Path { path in path.addLines(engine.trace) }
                    .stroke(tone,style:StrokeStyle(lineWidth:3,lineCap:.round,lineJoin:.round))
                    .shadow(color:tone,radius:8).ignoresSafeArea().allowsHitTesting(false)
            }
            if engine.failure != nil {
                OpticalStudy(world: world.rawValue).ignoresSafeArea()
                    .accessibilityIdentifier("software")
            }
            if entered {
                if !engine.hidden || engine.failure != nil { controls.transition(.opacity) }
            } else { welcome.transition(.opacity) }
        }
        .buttonStyle(.plain)
        .onAppear {
            #if targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-intro") { entered = false }
            if ProcessInfo.processInfo.arguments.contains("-silent") { sound = false }
            for id in WorldID.allCases where ProcessInfo.processInfo.arguments.contains("-world\(id.rawValue)") {
                engine.state.world = id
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
        .sheet(isPresented: $choosing) { library }
        .onChange(of: volume) { _, value in engine.sound.volume = Float(value) }
        .onChange(of: haptics) { _, value in engine.sound.hapticsEnabled = value }
        .onChange(of: motion) { _, value in engine.motion = Float(value) }
        .onChange(of: quality) { _, value in engine.quality = value }
    }

    private func resume() {
        engine.pause(false)
        engine.sound.volume = Float(volume)
        engine.sound.hapticsEnabled = haptics
        engine.motion = Float(motion)
        engine.quality = quality
        tracker.widthMM = Float(width)
        if entered {
            tracker.start(engine.state.mode, previewOnly: engine.failure != nil)
            updateAudio()
            if !outside { teach() }
        }
    }
    private func teach() {
        guard !engine.fixed else { return }
        let key = "hint." + world.title
        guard !UserDefaults.standard.bool(forKey:key) else { return }
        engine.announce(world.hint,seconds:5)
        UserDefaults.standard.set(true, forKey:key)
    }
    private func updateAudio() {
        engine.sound.update(enabled: sound, world: world.rawValue, outward: outside)
    }
    private func transfer() {
        guard !flash else { return }
        engine.sound.pulse(transfer: true)
        withAnimation(.easeIn(duration: 0.2)) { flash = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(205))
            engine.resetPortal()
            engine.state.transfer()
            if phase == .active { resume() }
            withAnimation(.easeOut(duration: 0.72)) { flash = false }
        }
    }
    private var library: some View {
        VStack(spacing:0) {
            HStack {
                Text("世界").font(.title2.weight(.semibold))
                Spacer()
                Button { choosing = false } label: { icon("xmark").crystal() }
                    .accessibilityLabel("关闭")
            }.padding(.horizontal,22).padding(.top,20).padding(.bottom,10)
            ScrollView {
                VStack(spacing:4) {
                    ForEach([WorldID.prism,.bloom,.infinity,.cosmos,.abyss],id: \.self) { item in
                        Button {
                            engine.state.select(item)
                            engine.sound.pulse(transfer:false)
                            updateAudio()
                            engine.save()
                            choosing = false
                            teach()
                        } label: {
                            HStack(spacing:16) {
                                WorldPreview(world:item.rawValue)
                                    .frame(width:72,height:76).clipShape(RoundedRectangle(cornerRadius:17))
                                    .accessibilityHidden(true)
                                VStack(alignment:.leading,spacing:7) {
                                    Text(item.title).font(.subheadline.weight(.semibold)).tracking(2)
                                    Text(item.hint).font(.caption).foregroundStyle(.secondary)
                                        .fixedSize(horizontal:false,vertical:true)
                                }
                                Spacer(minLength:0)
                                if world == item { Image(systemName:"checkmark.circle.fill").foregroundStyle(item.color) }
                                else if engine.content[item].found { Image(systemName:"sparkle").foregroundStyle(item.color) }
                            }.padding(.horizontal,8).padding(.vertical,6)
                                .background(world == item ? item.color.opacity(0.09) : .clear,in:RoundedRectangle(cornerRadius:22))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(item.title).accessibilityIdentifier("pick-"+item.title)
                    }
                }.padding(.horizontal,14).padding(.bottom,20)
            }
        }.presentationDetents([.height(580),.large]).presentationDragIndicator(.visible)
    }
    private var welcome: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("BEYOND").font(.system(size: 29, weight: .medium)).tracking(9)
            Text("Reality is only the beginning.").font(.callout).foregroundStyle(.white.opacity(0.84))
            Spacer()
            Text("转动晶体，长按让它分解。\n选择 OUTWARD，将世界放入现实。")
                .multilineTextAlignment(.center).font(.subheadline).lineSpacing(5)
            Button {
                withAnimation(.easeInOut(duration: 0.55)) { entered = true }
                resume()
            } label: {
                Label("进入空间", systemImage: "arrow.up.forward").font(.headline)
                    .padding(.horizontal,40).frame(height:56).crystal()
            }.accessibilityValue(engine.rendered ? "就绪" : "准备中").accessibilityIdentifier("enter")
            Text("相机数据仅在本机处理，可拒绝并使用预览。").font(.caption2).foregroundStyle(.secondary)
        }.padding(.bottom,26).frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [.black.opacity(0.08),.black.opacity(0.4),.black.opacity(0.91)],startPoint:.top,endPoint:.bottom).ignoresSafeArea())
    }
    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size:17,weight:.medium)).frame(width:46,height:46).contentShape(Circle())
    }
    private var canvasState: String {
        if engine.failure != nil { return "触控速写" }
        if !engine.rendered { return "准备中" }
        let play = engine.content[world]
        if world == .bloom { return "已播种 \(play.seeds.count)" }
        if world == .prism { return play.expanded ? "已拆解" : "已聚合" }
        return play.expanded ? "已激活" : "探索中"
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
            if !engine.notice.isEmpty {
                Text(engine.notice).font(.callout.weight(.medium)).padding(.horizontal,16).padding(.vertical,10)
                    .background(.black.opacity(0.62),in:Capsule()).allowsHitTesting(false)
            }
            if engine.failure != nil {
                Text("Metal 不可用 · 触控速写").font(.caption).padding(7).crystal()
            }
            if !tracker.status.isEmpty {
                Text(tracker.status).font(.caption).padding(.horizontal,13).padding(.vertical,8)
                    .background(.black.opacity(0.5), in: Capsule()).accessibilityIdentifier("status")
            }
            if outside {
                HStack {
                    Menu {
                        ForEach(EffectID.allCases,id: \.self) { effect in
                            Button(effect.title) {
                                engine.resetPortal()
                                engine.state.effect = effect
                                updateAudio()
                                if effect == .rift { engine.announce("沿已识别的平面画出裂隙") }
                            }
                        }
                    } label: {
                        Label(engine.state.effect.title,systemImage:"chevron.up.chevron.down")
                            .font(.caption.bold()).padding(.horizontal,18).frame(height:44).crystal()
                    }.accessibilityLabel(engine.state.effect.title).accessibilityIdentifier("effects")
                    if engine.state.effect == .distortion {
                        Menu {
                            ForEach(Lens.allCases,id: \.self) { lens in
                                Button(lens.title) { engine.state.lens = lens }
                            }
                        } label: {
                            Text(engine.state.lens.title).padding(.horizontal,16).frame(height:44).crystal()
                        }.accessibilityIdentifier("lenses")
                    }
                    if tracker.placed {
                        Button { engine.resetPortal() } label: { icon("xmark").crystal() }.accessibilityLabel("移除入口")
                    }
                }
            }
            HStack(spacing:0) {
                Button { choosing = true } label: {
                    HStack(spacing:8) {
                        Image(systemName:world.symbol).foregroundStyle(tone)
                        Text(world.title).tracking(1.4)
                        Image(systemName:"chevron.up").font(.caption2)
                    }.font(.system(size:13,weight:.semibold)).frame(maxWidth:.infinity,minHeight:54)
                        .contentShape(Rectangle())
                }.accessibilityLabel(world.title).accessibilityValue(canvasState).accessibilityIdentifier("worlds")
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
                Section(world.title) {
                    Text(world.hint).font(.footnote)
                    Button("重置当前世界") { engine.resetWorld(); presenting = false }
                    if engine.failure == nil {
                        Button("隐藏控件") { engine.hidden = true; presenting = false }
                    }
                }
                Section("感官与画质") {
                    Toggle("触觉反馈",isOn:$haptics)
                    LabeledContent("音量") { Slider(value:$volume,in:0...1).frame(maxWidth:190) }
                    LabeledContent("动态速度") { Slider(value:$motion,in:0.25...1.5,step:0.05).frame(maxWidth:190) }
                    Picker("画质",selection:$quality) {
                        Text("节能").tag(0)
                        Text("自动").tag(1)
                        Text("精细").tag(2)
                    }.pickerStyle(.segmented)
                }
                Section("屏幕可视宽度 · \(Int(width)) mm") {
                    Slider(value: $width, in: 45...90, step: 1).onChange(of: width) { _, value in tracker.widthMM = Float(value) }
                    Text("用直尺量取亮屏区域的宽度。正视屏幕，再校准中心。").font(.footnote)
                    Button(outside ? "移除锚点" : "校准中心") {
                        if outside { engine.resetPortal() } else { tracker.recenter() }
                        presenting = false
                    }
                }
                Section {
                    Text("INWARD · 轻点或拖动中央物体，长按激活能力。捏合缩放，双击复位。\nOUTWARD · 扫描平面后轻点放置。拖动门户边缘重新定位，捏合缩放。划出裂隙后拉动边缘改变宽度，双击关闭。切换镜头或进入后台将清除锚点。").font(.footnote)
                    Button("重新启动追踪") { resume(); presenting = false }
                    Link("系统权限", destination: URL(string: UIApplication.openSettingsURLString)!)
                    ShareLink(item: report) { Label("分享诊断报告", systemImage:"square.and.arrow.up") }
                    Text(report).font(.caption2.monospaced()).foregroundStyle(.secondary)
                }
            }
        }.presentationDetents([.large]).presentationDragIndicator(.visible)
    }
}
