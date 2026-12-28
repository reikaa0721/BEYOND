import UIKit
import simd

/// Resolve a gesture against the aperture once. A stroke starting on the rim
/// cannot accidentally trigger an object as it passes across the opening.
@MainActor
final class CanvasInput: NSObject {
    private enum Route { case world, look, move, draw, widen, none }
    private let engine: Engine
    private var tracker: Tracker { engine.tracker }
    private var id: WorldID { engine.state.active }
    private var route = Route.none
    private var previous = SIMD2<Float>.zero
    private var startPoint = CGPoint.zero
    private var size = CGSize.zero
    private var rear: Bool { tracker.isRearActive }
    private var rift: Bool { engine.state.effect == .rift }
    init(engine: Engine) { self.engine = engine }

    func install(on view: UIView) {
        let touch = UITapGestureRecognizer(target:self, action:#selector(tap(_:)))
        let twice = UITapGestureRecognizer(target:self, action:#selector(doubleTap(_:)))
        twice.numberOfTapsRequired = 2
        touch.require(toFail:twice)
        let pan = UIPanGestureRecognizer(target:self, action:#selector(drag(_:)))
        pan.maximumNumberOfTouches = 1
        let hold = UILongPressGestureRecognizer(target:self, action:#selector(press(_:)))
        hold.minimumPressDuration = 0.44
        let pinch = UIPinchGestureRecognizer(target:self, action:#selector(scale(_:)))
        for g in [touch,twice,pan,hold,pinch] as [UIGestureRecognizer] { view.addGestureRecognizer(g) }
    }

    private func local(_ p: CGPoint) -> SIMD2<Float>? {
        guard size.width > 0 else { return nil }
        if rear { return tracker.localPoint(at:p,size:size) }
        return SIMD2(Float(2*p.x/size.width-1), Float((size.height-2*p.y)/size.width))
    }
    private func distance(_ p: SIMD2<Float>) -> Float {
        if rift, rear { return (tracker.riftDistance(to:p) ?? abs(p.x)) / engine.crackWidth }
        return simd_length(p)
    }
    private func action(_ input: PlayState.Input, point: SIMD2<Float>, delta: SIMD2<Float> = .zero) {
        if rear && engine.state.effect == .distortion {
            engine.lensTarget = point
            engine.lensTime = engine.content.elapsed
            return
        }
        let zoom = engine.content[id].zoom
        let time = engine.content.elapsed
        let event = engine.content[id].apply(input, in:id, at:point/zoom, delta:delta/zoom, time:time, eye:tracker.touchEye)
        if event || input != .drag {
            if engine.fixed { engine.content.elapsed += 1.1 }
            engine.objectWillChange.send()
            engine.sound.interact(world:id.rawValue, secret:event)
            if event { engine.announce(id.discovery,seconds:1.6) }
            engine.save()
        }
    }
    private func relocate(_ p: CGPoint) {
        if tracker.place(at:p,size:size,floorOnly:engine.state.effect == .abyss) {
            engine.sound.pulse(transfer:true)
        }
    }
    @objc private func tap(_ g: UITapGestureRecognizer) {
        guard let v = g.view else { return }
        size = v.bounds.size
        let point = g.location(in:v)
        if engine.hidden { engine.hidden = false; return }
        if rear {
            if let p = local(point), distance(p) <= 1 { action(.tap,point:p) }
            else { relocate(point) }
        } else if let p = local(point) {
            if id != .bloom && simd_length(p) > 1.14 * engine.content[id].zoom {
                engine.hidden = true
            } else { action(.tap,point:p) }
        }
    }
    @objc private func doubleTap(_ g: UITapGestureRecognizer) {
        guard let v = g.view else { return }
        size = v.bounds.size
        if rear, rift, let p = local(g.location(in:v)), distance(p) < 1.6 {
            engine.resetPortal()
            engine.sound.pulse(transfer:false)
        } else {
            engine.content[id].center()
            tracker.pan = .zero
            tracker.radius = Spatial.portalRadius
            engine.hidden = false
            engine.save()
        }
    }
    @objc private func press(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let v = g.view else { return }
        size = v.bounds.size
        if let p = local(g.location(in:v)), !rear || distance(p) <= 1 {
            action(.hold, point:p)
        }
    }
    @objc private func scale(_ g: UIPinchGestureRecognizer) {
        if rear && tracker.placed { tracker.radius *= Float(g.scale) }
        else if !rear { engine.content[id].magnify(Float(g.scale)) }
        g.scale = 1
        if g.state == .ended { engine.save() }
    }
    @objc private func drag(_ g: UIPanGestureRecognizer) {
        guard let v = g.view else { return }
        size = v.bounds.size
        let raw = g.location(in:v)
        let point = CGPoint(x:min(max(raw.x,0),size.width),y:min(max(raw.y,0),size.height))
        if g.state == .began {
            let d = g.translation(in:v)
            startPoint = CGPoint(x:point.x-d.x,y:point.y-d.y)
            route = .none
            if let start = local(startPoint) {
                previous = start
                if rear {
                    let r = distance(start)
                    if r < 0.78 { route = .world }
                    else if r < 1.35 { route = rift ? .widen : .move }
                    else if rift { route = .draw }
                } else {
                    route = id == .bloom || simd_length(start) < 1.15 ? .world : .look
                }
            } else if rear && rift { route = .draw }
            if route == .draw { engine.trace = [startPoint] }
        }
        if g.state == .cancelled || g.state == .failed { route = .none; engine.trace = []; return }
        switch route {
        case .draw:
            if engine.trace.count < 512 { engine.trace.append(point) }
            if g.state == .ended && tracker.drawRift(engine.trace,size:size) {
                engine.sound.pulse(transfer:true)
            }
        case .move:
            engine.trace = [startPoint, point]
            if g.state == .ended {
                // Drag the rim with the finger, retaining the initial grab offset.
                if let center = tracker.projectedCenter(size:size) {
                    relocate(CGPoint(x:center.x+point.x-startPoint.x,y:center.y+point.y-startPoint.y))
                } else { relocate(point) }
            }
        case .widen:
            if let position = local(point), let d = tracker.riftDistance(to:position) {
                engine.crackWidth = min(0.65,max(0.05,d))
            }
        case .look, .world:
            if let p = local(point) {
                if route == .look { tracker.pan = simd_clamp(tracker.pan + (p-previous)*2, SIMD2(repeating:-3), SIMD2(repeating:3)) }
                else { action(.drag,point:p,delta:p-previous) }
                previous = p
            }
        case .none: break
        }
        if g.state == .ended {
            if engine.fixed && route == .world { engine.content.elapsed += 1.1 }
            route = .none
            engine.trace = []
            engine.save()
        }
    }
}
