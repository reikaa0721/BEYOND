import Foundation

enum WorldID: Int, CaseIterable, Codable {
    case infinity, cosmos, abyss, prism, bloom

    var title: String { String(describing: self).uppercased() }
    var hint: String {
        switch self {
        case .infinity: return "拖动折叠长廊，长按开启暗门"
        case .cosmos: return "拨动星轨，长按引发引力风暴"
        case .abyss: return "轻点发出声呐，长按唤醒深海"
        case .prism: return "横拖对齐光束，长按拆解或聚合"
        case .bloom: return "划动播种，长按让花园盛开"
        }
    }
    var discovery: String {
        switch self {
        case .infinity: return "长廊尽头"
        case .cosmos: return "日食"
        case .abyss: return "深海回声"
        case .prism: return "光束共振"
        case .bloom: return "星海盛放"
        }
    }
}

enum EffectID: Int, CaseIterable {
    case portal, rift, abyss, distortion
    var title: String { String(describing: self).uppercased() }
}
enum Lens: Int, CaseIterable {
    case gravity, ripple, vortex
    var title: String { String(describing: self).capitalized }
}

struct ViewState: Equatable {
    var mode = Mode.inward
    var world = WorldID.prism
    var effect = EffectID.portal
    var lens = Lens.gravity
    var active: WorldID { mode == .outward && effect == .abyss ? .abyss : world }
    mutating func transfer() {
        mode = mode == .inward ? .outward : .inward
        effect = .portal
    }
    mutating func select(_ id: WorldID) {
        world = id
        if effect == .abyss || effect == .distortion { effect = .portal }
    }
}

struct Seed: Equatable, Codable {
    // Aperture coordinates for stroke spacing and fixed 3D coordinates for rendering.
    let point: SIMD2<Float>
    let center: SIMD2<Float>
    let time: Float
    let hue: Float
}

struct PlayState: Equatable, Codable {
    var turn = SIMD2<Float>.zero
    var zoom: Float = 1
    var expanded = false
    var found = false
    var seeds = [Seed]()
    var taps = 0
    var target = SIMD2<Float>.zero
    var lastTouch: Float = -99
    var burst: Float = -99

    var valid: Bool {
        func point(_ xy: SIMD2<Float>, _ range: Float) -> Bool {
            abs(xy.x) <= range && abs(xy.y) <= range
        }
        return point(turn,315) && point(target,26) && (0.65...1.6).contains(zoom)
            && seeds.count <= 12 && (0...2).contains(taps) && lastTouch.isFinite && burst.isFinite
            && seeds.allSatisfy { point($0.point,26) && point($0.center,300) && $0.time.isFinite && (0...1).contains($0.hue) }
    }
    mutating func center() { turn = .zero; zoom = 1 }
    mutating func magnify(_ factor: Float) {
        guard factor.isFinite && factor > 0 else { return }
        zoom = max(0.65, min(1.6, zoom * factor))
    }

    enum Input { case tap, hold, drag }
    @discardableResult
    mutating func apply(_ input: Input, in world: WorldID, at xy: SIMD2<Float>,
                        delta: SIMD2<Float> = .zero, time: Float,
                        eye: SIMD3<Float> = SIMD3(0,0,9)) -> Bool {
        guard time.isFinite, xy.x.isFinite, xy.y.isFinite, delta.x.isFinite, delta.y.isFinite else { return false }
        guard abs(delta.x) <= 64, abs(delta.y) <= 64, eye.x.isFinite, eye.y.isFinite,
              eye.z.isFinite, eye.z > 0.0001 else { return false }
        let p = SIMD2<Float>(min(26,max(-26,xy.x)),min(26,max(-26,xy.y)))
        let previous = turn
        var unwrappedX = previous.x
        target = p
        if input == .hold { expanded.toggle() }
        if input == .drag {
            let d = turn + 3 * delta
            unwrappedX = d.x
            // The shader uses hundredths of a turn for secondary orbits.
            let cycle = 200 * Float.pi
            turn = SIMD2(d.x.remainder(dividingBy: cycle), d.y.remainder(dividingBy: cycle))
        }
        if input == .tap {
            taps = time - lastTouch < 2 ? (taps + 1) % 3 : 1
        }
        if input != .drag || time - lastTouch > 0.36 { lastTouch = time }
        if world == .bloom && input != .hold {
            if let seed = seeds.last, input == .drag {
                let d = seed.point - p
                if d.x*d.x + d.y*d.y < 0.037 { return false }
            }
            let hue = ((seeds.last?.hue ?? 0) + 0.618034).truncatingRemainder(dividingBy: 1)
            // Match the shader: zoom affects the ray origin at the aperture,
            // while its slope still uses the unscaled point and current eye.
            let depth = 1.05 + 1.46 * hue
            let center = p + (p * zoom - SIMD2(eye.x,eye.y)) * (depth / eye.z)
            guard abs(center.x) <= 300, abs(center.y) <= 300 else { return false }
            if seeds.count >= 12 { seeds.removeFirst() }
            seeds.append(Seed(point: p, center: center, time: time, hue: hue))
        }
        let trigger: Bool
        switch world {
        case .infinity: trigger = input == .hold && expanded
        case .cosmos: trigger = input == .hold || (input == .tap && taps == 0)
        case .abyss: trigger = input == .tap && taps == 0
        case .prism:
            let period = Float.pi * 2
            let near = abs(abs(turn.x.remainder(dividingBy: period)) - Float.pi) < 0.16
            let crossed = floor((previous.x + Float.pi) / period) != floor((unwrappedX + Float.pi) / period)
            trigger = input == .drag && (near || crossed)
        case .bloom: trigger = seeds.count >= 8 && (input == .hold || seeds.count == 8)
        }
        guard trigger && time - burst > 2.5 else { return false }
        found = true
        burst = time
        return true
    }
}

// Persist only virtual content. No camera buffers, face poses, or real-world anchors.
struct CollectionState: Codable, Equatable {
    var version = 1
    var selected = WorldID.prism
    var elapsed: Float = 0
    var entries = Array(repeating: PlayState(), count: WorldID.allCases.count)
    subscript(_ id: WorldID) -> PlayState {
        get { entries[id.rawValue] }
        set { entries[id.rawValue] = newValue }
    }
    static func restore(_ data: Data?) -> Self {
        guard let data, data.count < 32768, let copy = try? JSONDecoder().decode(Self.self, from: data),
              copy.version == 1, copy.entries.count == WorldID.allCases.count,
              copy.elapsed.isFinite, copy.elapsed >= 0, copy.entries.allSatisfy({ $0.valid }) else { return Self() }
        return copy
    }
}
