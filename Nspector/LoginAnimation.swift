import SwiftUI
import Combine

struct LoginMotionPolicy {
    let reduceMotion: Bool
    let isActive: Bool
    let lowPower: Bool
    let isTyping: Bool
    var isPaused: Bool { reduceMotion || !isActive }
    var frameInterval: TimeInterval { 1 / (lowPower ? 12 : isTyping ? 18 : 30) }
    func time(elapsed: TimeInterval) -> TimeInterval { reduceMotion ? 3.8 : max(0, elapsed) }
}

struct LoginSceneFrame {
    let time: TimeInterval
    var cycle: Double { time.truncatingRemainder(dividingBy: 9) / 9 }
    var float: Double { sin(time * 0.75) * 4 }
    var scan: Double { min(1, max(0, (cycle - 0.08) / 0.65)) }
    var scanOpacity: Double { min(1, max(0, min((cycle - 0.04) / 0.08, (0.82 - cycle) / 0.12))) }
    func confirmation(for level: Int) -> Double {
        let arrival = 0.19 + Double(level) * 0.18
        return min(1, max(0, min((cycle - arrival) / 0.055, (0.94 - cycle) / 0.12)))
    }
}

struct LoginAnimatedBackground: View, Animatable {
    var formProgress: Double
    var isTyping: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var started = Date()
    var animatableData: Double {
        get { formProgress }
        set { formProgress = newValue }
    }
    var body: some View {
        let policy = LoginMotionPolicy(reduceMotion: reduceMotion, isActive: scenePhase == .active, lowPower: lowPower, isTyping: isTyping)
        TimelineView(.animation(minimumInterval: policy.frameInterval, paused: policy.isPaused)) { timeline in
            let frame = LoginSceneFrame(time: policy.time(elapsed: timeline.date.timeIntervalSince(started)))
            Canvas(opaque: true, rendersAsynchronously: true) { context, size in
                drawBackground(context: context, size: size, frame: frame)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    private func drawBackground(context: GraphicsContext, size: CGSize, frame: LoginSceneFrame) {
        let bounds = CGRect(origin: .zero, size: size)
        context.fill(Path(bounds), with: .color(Color(hex: 0x060A1F)))
        let wide = size.width > 700 && size.width > size.height
        let centerX = size.width * (wide ? 0.27 : 0.5)
        let heroWidth = min(wide ? size.width * 0.32 : size.width * 0.69, 350)
        let heroTop = wide ? max(52, size.height * 0.2) : min(120, size.height * 0.13)
        let drift = sin(frame.time * 0.15)
        glow(context, center: CGPoint(x: centerX + drift * 35, y: heroTop + 100), radius: max(size.width * 0.8, 380), color: Color(hex: 0x285FCE), opacity: 0.48 - formProgress * 0.18)
        glow(context, center: CGPoint(x: size.width * 0.9, y: size.height * 0.88 + cos(frame.time * 0.19) * 45), radius: size.width * 0.9, color: Color(hex: 0x2764B8), opacity: 0.18)
        glow(context, center: CGPoint(x: size.width * 0.05, y: size.height * 0.57), radius: size.width * 0.8, color: Color(hex: 0x234C9C), opacity: 0.12)
        drawGrid(context, size: size, time: frame.time)
        drawBlueprint(context, center: CGPoint(x: size.width * 0.91, y: size.height * 0.72), scale: size.width * 0.75, time: frame.time)

        var hero = context
        hero.opacity = 1 - formProgress * 0.65
        let lift = formProgress * -40 + frame.float
        let separation = heroWidth * 0.235
        glow(hero, center: CGPoint(x: centerX, y: heroTop + separation * 2 + heroWidth * 0.64), radius: heroWidth * 0.65, color: Color(hex: 0x4C99ED), opacity: 0.18)
        for level in 0..<3 {
            let y = heroTop + Double(2 - level) * separation + lift
            drawFloor(hero, origin: CGPoint(x: centerX, y: y), width: heroWidth, level: level, frame: frame)
        }
        let scanY = heroTop + separation * 2 + heroWidth * 0.2 - frame.scan * (separation * 2 + heroWidth * 0.28) + lift
        var scanner = hero
        scanner.opacity = frame.scanOpacity
        let plane = diamond(origin: CGPoint(x: centerX, y: scanY), width: heroWidth * 1.12)
        scanner.fill(plane, with: .linearGradient(Gradient(colors: [Color(hex: 0xBBE5FF).opacity(0.01), Color(hex: 0x8ECFFF).opacity(0.12)]), startPoint: CGPoint(x: centerX, y: scanY), endPoint: CGPoint(x: centerX, y: scanY + heroWidth * 0.57)))
        var bloom = scanner
        bloom.addFilter(.blur(radius: 7))
        bloom.stroke(plane, with: .color(Color(hex: 0x78BAFF).opacity(0.6)), lineWidth: 6)
        scanner.stroke(plane, with: .color(Color(hex: 0xE2F3FF).opacity(0.9)), lineWidth: 1.2)

        // The lower veil keeps the moving drawing behind the controls quiet.
        context.fill(Path(bounds), with: .linearGradient(Gradient(stops: [.init(color: .clear, location: 0.12), .init(color: Color(hex: 0x060A1F).opacity(wide ? 0.15 : 0.5), location: 0.52), .init(color: Color(hex: 0x060A1F).opacity(0.4), location: 1)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
    }
    private func glow(_ context: GraphicsContext, center: CGPoint, radius: CGFloat, color: Color, opacity: Double) {
        context.fill(Path(CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)), with: .radialGradient(Gradient(colors: [color.opacity(opacity), color.opacity(opacity * 0.35), color.opacity(0)]), center: center, startRadius: 0, endRadius: radius))
    }
    private func drawGrid(_ context: GraphicsContext, size: CGSize, time: Double) {
        var lines = Path()
        let horizon = size.height * 0.03
        let vanishing = CGPoint(x: size.width * 0.53, y: horizon)
        for column in -9...9 {
            lines.move(to: vanishing)
            lines.addLine(to: CGPoint(x: size.width * 0.5 + CGFloat(column) * size.width * 0.3, y: size.height * 1.3))
        }
        let drift = time.truncatingRemainder(dividingBy: 32) / 32
        for row in 0..<19 {
            let distance = (Double(row) + drift) / 18
            let y = horizon + pow(distance, 1.9) * size.height * 1.2
            lines.move(to: CGPoint(x: 0, y: y)); lines.addLine(to: CGPoint(x: size.width, y: y))
        }
        context.stroke(lines, with: .color(Color(hex: 0x8ABFFA).opacity(0.055)), lineWidth: 0.55)
        for index in 0..<13 {
            let x = size.width * CGFloat((index * 37 + 13) % 101) / 100
            let y = size.height * CGFloat((index * 23 + 7) % 97) / 100
            let opacity = 0.08 + 0.09 * (sin(time * 0.5 + Double(index)) + 1) / 2
            let center = CGPoint(x: x, y: y)
            var cross = Path()
            cross.move(to: CGPoint(x: center.x - 3, y: y)); cross.addLine(to: CGPoint(x: center.x + 3, y: y))
            cross.move(to: CGPoint(x: x, y: y - 3)); cross.addLine(to: CGPoint(x: x, y: y + 3))
            context.stroke(cross, with: .color(Color(hex: 0x8ABFFA).opacity(opacity)), lineWidth: 0.65)
        }
    }
    private func drawBlueprint(_ context: GraphicsContext, center: CGPoint, scale: CGFloat, time: Double) {
        var drawing = context
        drawing.translateBy(x: center.x, y: center.y)
        drawing.rotate(by: .degrees(-28 + sin(time * 0.12) * 2))
        drawing.scaleBy(x: scale, y: scale)
        var plan = Path(CGRect(x: -0.5, y: -0.5, width: 1, height: 1))
        plan.addRect(CGRect(x: -0.46, y: -0.46, width: 0.92, height: 0.92))
        for (start, end) in [(CGPoint(x: -0.1, y: -0.46), CGPoint(x: -0.1, y: 0.46)), (CGPoint(x: -0.46, y: -0.08), CGPoint(x: 0.46, y: -0.08)), (CGPoint(x: 0.2, y: -0.46), CGPoint(x: 0.2, y: -0.08)), (CGPoint(x: -0.1, y: 0.2), CGPoint(x: 0.46, y: 0.2))] {
            plan.move(to: start); plan.addLine(to: end)
        }
        drawing.stroke(plan, with: .color(Color(hex: 0x85BAF5).opacity(0.1)), lineWidth: 0.002)
        drawing.stroke(plan.trimmedPath(from: max(0, sin(time * 0.18) * 0.45 + 0.4), to: min(1, sin(time * 0.18) * 0.45 + 0.55)), with: .color(Color(hex: 0xADDBFF).opacity(0.35)), lineWidth: 0.003)
    }
    private func diamond(origin: CGPoint, width: CGFloat) -> Path {
        polygon([origin, CGPoint(x: origin.x + width / 2, y: origin.y + width * 0.289), CGPoint(x: origin.x, y: origin.y + width * 0.578), CGPoint(x: origin.x - width / 2, y: origin.y + width * 0.289)])
    }
    private func polygon(_ points: [CGPoint]) -> Path {
        Path { path in guard let first = points.first else { return }; path.move(to: first); for point in points.dropFirst() { path.addLine(to: point) }; path.closeSubpath() }
    }
    private func drawFloor(_ context: GraphicsContext, origin: CGPoint, width: CGFloat, level: Int, frame: LoginSceneFrame) {
        func point(_ u: Double, _ v: Double) -> CGPoint { CGPoint(x: origin.x + (u - v) * width / 2, y: origin.y + (u + v) * width * 0.289) }
        let right = point(1, 0), bottom = point(1, 1), left = point(0, 1)
        let thickness = width * 0.026
        context.fill(polygon([left, bottom, CGPoint(x: bottom.x, y: bottom.y + thickness), CGPoint(x: left.x, y: left.y + thickness)]), with: .color(Color(hex: 0x0F1C55)))
        context.fill(polygon([bottom, right, CGPoint(x: right.x, y: right.y + thickness), CGPoint(x: bottom.x, y: bottom.y + thickness)]), with: .color(Color(hex: 0x1C367F)))
        let floor = diamond(origin: origin, width: width)
        context.fill(floor, with: .linearGradient(Gradient(colors: [Color(hex: 0x2F53AD), Color(hex: 0x152455)]), startPoint: left, endPoint: right))
        context.stroke(floor, with: .color(Color(hex: 0x9CC8F5).opacity(0.75)), lineWidth: 1)
        let partitions: [[(Double, Double)]] = [
            [(0, 0.43), (1, 0.43), (0.57, 0.43), (0.57, 1), (0.28, 0), (0.28, 0.43)],
            [(0.5, 0), (0.5, 1), (0.5, 0.57), (1, 0.57), (0, 0.35), (0.5, 0.35)],
            [(0, 0.64), (1, 0.64), (0.36, 0), (0.36, 0.64), (0.68, 0.64), (0.68, 1)]
        ]
        var walls = Path()
        let coordinates = partitions[level]
        for index in stride(from: 0, to: coordinates.count, by: 2) {
            walls.move(to: point(coordinates[index].0, coordinates[index].1))
            walls.addLine(to: point(coordinates[index + 1].0, coordinates[index + 1].1))
        }
        context.stroke(walls, with: .color(Color(hex: 0xA7D1FF).opacity(0.42)), lineWidth: 0.85)
        let confirmation = frame.confirmation(for: level)
        context.fill(floor, with: .color(Color(hex: 0xA2D8FF).opacity(confirmation * 0.12)))
        var marker = context
        marker.opacity = confirmation
        let position = CGPoint(x: right.x + 1, y: right.y - 7)
        glow(marker, center: position, radius: 25, color: Color(hex: 0x8CCFFF), opacity: 0.4)
        marker.fill(Path(ellipseIn: CGRect(x: position.x - 10, y: position.y - 10, width: 20, height: 20)), with: .color(Color(hex: 0xE4F3FF)))
        var tick = Path()
        tick.move(to: CGPoint(x: position.x - 4, y: position.y)); tick.addLine(to: CGPoint(x: position.x - 1, y: position.y + 3)); tick.addLine(to: CGPoint(x: position.x + 5, y: position.y - 4))
        marker.stroke(tick, with: .color(Color(hex: 0x142752)), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
    }
}
