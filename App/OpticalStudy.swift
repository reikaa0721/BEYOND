import SwiftUI

/// A touch-driven study when no Metal drawable is available. It never starts
/// a sensor, interprets a touch as an AR hit, or needs a Metal device.
struct OpticalStudy: View {
    let world: Int
    @State private var eye = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reduced
    private let still = ProcessInfo.processInfo.arguments.contains("-fixture")

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduced || still)) { frame in
            Canvas(opaque: true, rendersAsynchronously: true) { context, size in
                let time = CGFloat(frame.date.timeIntervalSinceReferenceDate)
                let study = Study(size: size, offset: eye, time: reduced || still ? 5 : time)
                study.draw(&context, world: world)
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2).onChanged { value in
            eye = value.translation
        }.onEnded { _ in
            withAnimation(reduced ? nil : .spring(duration: 0.56)) { eye = .zero }
        })
        .accessibilityElement()
        .accessibilityLabel("空间速写 · 拖动改变视角")
    }
}

private struct Study {
    let size: CGSize
    let offset: CGSize
    let time: CGFloat
    private var unit: CGFloat { size.width * 0.5 }
    private var bounds: CGRect { CGRect(origin: .zero, size: size) }

    // Project parallel slices through the moving eye onto the device plane.
    private func scale(_ depth: CGFloat) -> CGFloat { 9 / (9 + depth) }

    private func center(_ depth: CGFloat) -> CGPoint {
        let ratio = 1 - scale(depth)
        let x = min(unit, max(-unit, offset.width))
        let y = min(unit, max(-unit, offset.height))
        return CGPoint(x: unit + x * ratio, y: size.height * 0.5 + y * ratio)
    }

    private func disk(_ p: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: p.x-r, y: p.y-r, width: r*2, height: r*2))
    }

    private func gradient(_ colors: [Color], _ p: CGPoint, _ radius: CGFloat) -> GraphicsContext.Shading {
        .radialGradient(Gradient(colors: colors), center: p, startRadius: 0, endRadius: radius)
    }

    private func glow(_ g: inout GraphicsContext, _ p: CGPoint, _ r: CGFloat, _ color: Color) {
        g.fill(disk(p,r), with: gradient([color, color.opacity(0.32), .clear], p, r))
    }

    private func light(_ g: inout GraphicsContext, _ path: Path, _ ink: Color, _ width: CGFloat) {
        g.stroke(path, with: .color(ink.opacity(0.12)), lineWidth: width*8)
        g.stroke(path, with: .color(ink.opacity(0.28)), lineWidth: width*3)
        g.stroke(path, with: .color(ink), lineWidth: width)
    }

    private func dust(_ g: inout GraphicsContext, count: Int) {
        for i in 1...count {
            let k = CGFloat(i)
            let p = center(1 + k.truncatingRemainder(dividingBy: 38))
            let x = p.x + unit*1.87*sin(k*31.41)
            let y = p.y + size.height*0.84*sin(k*1.273) + 7*sin(k + time*0.32)
            let r = 0.45 + 0.43*(1 + cos(k*1.325))
            let intensity = 0.56 + 0.34*Double(sin(k*5 + time))
            g.fill(disk(CGPoint(x: x, y: y), r), with: .color(.white.opacity(intensity)))
        }
    }

    func draw(_ g: inout GraphicsContext, world: Int) {
        guard size.width > 0, size.height > 0 else { return }
        let ink = Color(red: 0.019, green: 0.026, blue: 0.064)
        g.fill(Path(bounds), with: .color(ink))
        switch world {
        case 1: orbit(&g)
        case 2: deep(&g)
        default: hall(&g)
        }
    }

    private func hall(_ g: inout GraphicsContext) {
        let amber = Color(red: 1, green: 0.68, blue: 0.4)
        let slate = Color(red: 0.20, green: 0.30, blue: 0.44)
        glow(&g, center(30), 2.4*unit, slate)
        for i in (0..<17).reversed() {
            let z = 0.44 + CGFloat(i) * 2.38
            let p = center(z)
            let r = unit * scale(z)
            let w = r * (0.86 + 0.053*sin(time*0.4 + CGFloat(i)))
            let h = r * 1.46
            let rect = CGRect(x: p.x-w, y: p.y-h, width: 2*w, height: 2*h)
            let aperture = Path(roundedRect: rect, cornerRadius: r * 0.15)
            var outer = Path(bounds)
            outer.addPath(aperture)
            let steel = gradient([slate, .black, slate.opacity(0.94), .black], p, 2.52*r)
            g.fill(outer, with: steel, style: FillStyle(eoFill: true))
            g.stroke(aperture, with: .color(.black.opacity(0.72)), lineWidth: r*0.085)
            let strength = 0.70 + 0.30*Double(cos(time + CGFloat(i)))
            light(&g, aperture, amber.opacity(strength), max(0.65,r*0.012))
            let trim = Path(roundedRect: rect.insetBy(dx: -0.064*r, dy: -0.064*r), cornerRadius: r*0.21)
            g.stroke(trim, with: .color(.white.opacity(0.46)), lineWidth: 0.74)
            if i == 4 {
                let orb = CGPoint(x: p.x, y: p.y + 0.18*r*sin(time*0.67))
                glow(&g, orb, r*1.87, amber)
                g.fill(disk(orb,r*0.59), with: gradient([.black, .indigo, amber], orb, r*0.66))
                light(&g, disk(orb,r*0.59), .white, 1.2)
            }
        }
        dust(&g, count: 102)
    }

    private func orbit(_ g: inout GraphicsContext) {
        let p = center(3.6)
        let r = unit*scale(3.6)
        let lilac = Color(red: 0.46, green: 0.33, blue: 0.74)
        glow(&g, center(12), unit*2.7, lilac.opacity(0.65))
        glow(&g, CGPoint(x: 0, y: p.y-r), unit*1.5, .orange.opacity(0.36))
        dust(&g, count: 600)
        let tilt = 0.26 + 0.09*sin(time*0.22)
        let orbit = CGAffineTransform(translationX: p.x, y: p.y)
            .rotated(by: -0.37).scaledBy(x: 1, y: tilt)
        for side in 0...1 {
            if side == 1 {
                let light = CGPoint(x: p.x-0.68*r, y: p.y-0.86*r)
                let night = Color(red: 0.039, green: 0.043, blue: 0.121)
                let haze = gradient([.white, .orange, lilac, night, .black, .blue], light, r*2.24)
                g.fill(disk(p,r), with: haze)
                g.stroke(disk(p,r), with: .color(.white.opacity(0.48)), lineWidth: 0.94)
            }
            for i in 0..<29 where i != 18 && i != 19 {
                let radius = (1.27 + 0.032*CGFloat(i))*r
                var path = Path()
                let start = Angle.degrees(side == 0 ? 180 : 0)
                let end = Angle.degrees(side == 0 ? 360 : 180)
                path.addArc(center: .zero, radius: radius, startAngle: start, endAngle: end,
                            clockwise: false, transform: orbit)
                let ink: Color = i % 5 == 1 ? .orange : .white
                g.stroke(path, with: .color(ink.opacity(0.46 + 0.29*sin(Double(i)))), lineWidth: 1.32)
            }
        }
        let c = center(1.75)
        let moon = CGPoint(x: c.x+0.75*r*cos(time*0.18), y: c.y-1.45*r+0.2*r*sin(time*0.18))
        g.fill(disk(moon,0.14*r), with: gradient([.white, lilac, .black], moon, r*0.15))
    }

    private func deep(_ g: inout GraphicsContext) {
        let sea = Color(red: 0, green: 0.18, blue: 0.34)
        let mint = Color(red: 0.19, green: 1, blue: 0.94)
        g.fill(Path(bounds), with: gradient([.black, sea, .black], center(8), unit*2.24))
        for i in (0..<24).reversed() {
            let k = CGFloat(i)
            let z = 0.48 + 1.55*k
            let r = unit*1.33*scale(z)
            let c = center(z)
            let p = CGPoint(x: c.x+r*0.086*cos(k+time*0.22), y: c.y+r*0.064*sin(k))
            g.stroke(disk(p,r), with: .color(.black.opacity(0.5)), lineWidth: r*0.11)
            let ink = i.isMultiple(of: 3) ? mint : Color.cyan
            for j in 0..<6 {
                let spin = 3*Double(time)*sin(Double(k)+2)
                let start = 60*Double(j) + 24*Double(k) + spin.truncatingRemainder(dividingBy: 360)
                let span = 12 + 36*abs(cos(Double(i+j)))
                var arc = Path()
                arc.addArc(center: p, radius: r, startAngle: .degrees(start),
                           endAngle: .degrees(start+span), clockwise: false)
                light(&g, arc, ink.opacity(0.88*Double(scale(z))), max(0.78,r*0.012))
            }
        }
        dust(&g, count: 192)
    }
}
