import SwiftUI

struct ExpandedTestView: View {
    @ObservedObject var model: Runtime
    let collapse: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Text("Пробная прокрутка").font(.title3.bold())
                Text(String(format: "%.2f×", model.preferences.motion.speed))
                    .foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button(action: collapse) {
                    Label("К настройкам", systemImage: "arrow.down.right.and.arrow.up.left")
                }
                .keyboardShortcut(.cancelAction)
                .help("Вернуться к настройкам (Esc)")
            }
            TestPad(settings: model.preferences.motion, opacity: model.preferences.opacity, expanded: true)
        }
        .padding(.horizontal, 16).padding(.bottom, 16).padding(.top, 6)
        .frame(minWidth: 526, minHeight: 340)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private final class PadState: ObservableObject {
    @Published var pointer: CGPoint?
    @Published var distance = CGPoint.zero
    @Published var velocity = CGPoint.zero
}

/// A self-contained sample. It uses local hover coordinates and never posts events.
struct TestPad: View {
    private struct MotionTask: Equatable {
        let size: CGSize
        let settings: ScrollSettings
    }

    let settings: ScrollSettings
    let opacity: Double
    var expanded = false
    @StateObject private var pad = PadState()
    private let mint = Color(red: 0.39, green: 1, blue: 0.85)

    var body: some View {
        GeometryReader { proxy in
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            ZStack {
                LinearGradient(colors: [Color(red: 0.10, green: 0.12, blue: 0.28),
                                        Color(red: 0.20, green: 0.22, blue: 0.52)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { context, size in
                    if expanded { drawScale(in: &context, size: size, center: center) }
                    let step = 25.0
                    let rows = Int(ceil(center.y / step)) + 1
                    let rightInset: CGFloat = expanded ? 22 : 52
                    let width = max(0, center.x - 82 - rightInset)
                    let columns = Int(ceil(width / 144))
                    let startY = center.y - pad.distance.y.truncatingRemainder(dividingBy: step)
                    let startX = pad.distance.x.truncatingRemainder(dividingBy: 144)
                    let firstColumn = Int(pad.distance.x / 144) % 61
                    let offset = Int(pad.distance.y / step) % 100
                    for index in -rows...rows {
                        let y = startY + CGFloat(index) * step
                        let n = ((offset + index) % 100 + 100) % 100
                        let highlight = abs(y - center.y) < step / 2
                        let tone: Color = highlight ? mint : .white.opacity(0.52)
                        let id = Text(String(format: "%02d", n)).font(.system(size: 11, design: .monospaced))
                            .foregroundColor(tone)
                        context.draw(id, at: CGPoint(x: center.x + 62, y: y))
                        var row = context
                        row.clip(to: Path(CGRect(x: center.x + 82, y: 0, width: width, height: size.height)))
                        for column in -1...columns {
                            let x = center.x + 82 + 144 * CGFloat(column) - startX
                            let columnID = (column + firstColumn + 122) % 61
                            let length = 64 + CGFloat((n * 17 + 3 + columnID * 29) % 61)
                            let path = Path(roundedRect: CGRect(x: x, y: y - 2.5, width: length, height: 5),
                                            cornerRadius: 2.5)
                            row.fill(path, with: .color(tone.opacity(highlight ? 0.94 : 0.46)))
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 7) {
                    Text(expanded ? "СКОРОСТЬ" : "ПРОБНАЯ ПРОКРУТКА")
                        .font(.system(size: 10, weight: .bold)).tracking(1.0)
                        .foregroundStyle(mint)
                    if pad.pointer == nil {
                        Text("Ведите курсор выше\nили ниже точки").font(.system(size: 15, weight: .medium))
                    } else {
                        Text("\(direction)  \(Int(hypot(pad.velocity.x, pad.velocity.y))) пикс/с")
                            .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        if expanded, let point = pad.pointer {
                            Text("От центра по Y  \(Int(abs(point.y - center.y).rounded())) пт")
                                .monospacedDigit().font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
                        } else {
                            Text("В центре — пауза").font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 20)
                PreviewMarker(horizontal: settings.horizontal)
                    .frame(width: 34, height: 34).opacity(opacity).allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onContinuousHover { phase in
                switch phase {
                case let .active(point): pad.pointer = point
                case .ended: pad.pointer = nil
                }
            }
            .task(id: pad.pointer == nil ? nil : MotionTask(size: proxy.size, settings: settings)) {
                if pad.velocity != .zero { pad.velocity = .zero }
                guard pad.pointer != nil else { return }
                var engine = ScrollEngine()
                var previous = ProcessInfo.processInfo.systemUptime
                var started = previous
                var total = CGPoint.zero
                while !Task.isCancelled, let point = pad.pointer {
                    let now = ProcessInfo.processInfo.systemUptime
                    let movement = engine.step(dx: point.x - center.x, dy: point.y - center.y,
                                               elapsed: now - previous, settings: settings)
                    previous = now
                    if movement.x != 0 || movement.y != 0 {
                        total.x += CGFloat(movement.x)
                        total.y += CGFloat(movement.y)
                        pad.distance = CGPoint(x: pad.distance.x + CGFloat(movement.x),
                                               y: pad.distance.y + CGFloat(movement.y))
                    }
                    if now - started >= 0.12 {
                        let velocity = CGPoint(x: total.x / (now - started), y: total.y / (now - started))
                        if pad.velocity != velocity { pad.velocity = velocity }
                        total = .zero
                        started = now
                    }
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
        }
        .frame(height: expanded ? nil : 110)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Пробная прокрутка. Ведите указатель вверх или вниз от центра.")
    }

    private func drawScale(in context: inout GraphicsContext, size: CGSize, center: CGPoint) {
        let halfWidth = settings.horizontal ? settings.deadZone : center.x
        let zone = CGRect(x: center.x - halfWidth, y: center.y - settings.deadZone,
                          width: 2 * halfWidth, height: 2 * settings.deadZone)
        context.fill(Path(zone), with: .color(mint.opacity(0.08)))
        let count = Int(center.y / 50)
        for i in -count...count where i != 0 {
            let y = center.y + CGFloat(i * 50)
            let longTick = i.isMultiple(of: 2)
            let tick = CGRect(x: center.x - (longTick ? 10 : 4), y: y, width: longTick ? 20 : 8, height: 1)
            context.fill(Path(tick), with: .color(.white.opacity(0.42)))
            if longTick && y > 10 && y < size.height - 10 {
                let label = Text("\(abs(i) * 50) пт").font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.65))
                context.draw(label, at: CGPoint(x: center.x - 22, y: y), anchor: .trailing)
            }
        }
    }

    private var direction: String {
        if abs(pad.velocity.x) > abs(pad.velocity.y) { return pad.velocity.x > 0 ? "→" : "←" }
        return pad.velocity.y == 0 ? "•" : (pad.velocity.y > 0 ? "↓" : "↑")
    }
}

private struct PreviewMarker: NSViewRepresentable {
    let horizontal: Bool
    func makeNSView(context: Context) -> MarkerView { MarkerView(frame: .zero) }
    func updateNSView(_ view: MarkerView, context: Context) {
        if view.horizontal != horizontal { view.horizontal = horizontal }
    }
}
