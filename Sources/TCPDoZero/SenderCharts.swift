import SwiftUI
import TCPCore

/// Como cada segmento aparece nos gráficos do emissor: rótulo e cor.
enum MessageStyle {
    static func label(_ m: SenderTrace.Message) -> String {
        let tcp = m.tcp
        let fin = tcp.flags.contains("FIN")
        var text: String
        switch tcp.kind {
        case .syn: text = "SYN"
        case .synack: text = "SYN+ACK"
        case .rst: text = "RST"
        case .fin: text = m.outbound ? "FIN \(m.seq)" : "FIN+ACK \(tcp.relAck ?? 0)"
        case .data: text = "DATA \(m.seq)" + (fin ? " FIN" : "")
        case .ack: text = "ACK \(tcp.relAck ?? 0)"
        }
        if m.retransmit { text += " ↻" }
        return text
    }

    static func color(_ m: SenderTrace.Message) -> Color {
        if m.retransmit { return SegmentPalette.retransmit }
        switch m.tcp.kind {
        case .syn, .synack: return SegmentPalette.color(.syn)
        case .data: return SegmentPalette.color(.data)
        case .ack: return SegmentPalette.color(.ack)
        case .fin: return SegmentPalette.color(.fin)
        case .rst: return SegmentPalette.color(.rst)
        }
    }
}

/// Mapeia os passos da execução para a vertical do diagrama de sequência. A distância segue o
/// relógio, com um mínimo entre dois eventos para que rótulos do mesmo instante não se
/// sobreponham; trechos parados (o emissor esperando o temporizador) viram uma quebra curta.
struct TimeScale {
    struct Gap: Hashable {
        let y: CGFloat
        let ms: Int
    }

    private var knots: [(step: Int, y: CGFloat)] = []
    private(set) var gaps: [Gap] = []
    private(set) var height: CGFloat = 0

    static let pointsPerMs: CGFloat = 1.1
    static let minimumSpacing: CGFloat = 17
    /// Acima disso, o intervalo vira uma quebra.
    static let longestRun = 90
    static let gapHeight: CGFloat = 34

    init(events: [(step: Int, t: Int)], top: CGFloat) {
        var seen = Set<Int>()
        let sorted = events.sorted { $0.step < $1.step }.filter { seen.insert($0.step).inserted }
        guard let first = sorted.first else { height = top; return }
        var y = top
        knots.append((first.step, y))
        for (a, b) in zip(sorted, sorted.dropFirst()) {
            let dt = b.t - a.t
            if dt > Self.longestRun {
                gaps.append(Gap(y: y + Self.gapHeight / 2, ms: dt))
                y += Self.gapHeight
            } else {
                y += max(CGFloat(dt) * Self.pointsPerMs, Self.minimumSpacing)
            }
            knots.append((b.step, y))
        }
        height = y
    }

    func y(_ step: Int) -> CGFloat {
        guard let first = knots.first else { return 0 }
        if step <= first.step { return first.y }
        for (a, b) in zip(knots, knots.dropFirst()) where step <= b.step {
            return a.y + (b.y - a.y) * CGFloat(step - a.step) / CGFloat(b.step - a.step)
        }
        return knots.last!.y
    }
}

/// A conversa entre as duas pontas, de cima para baixo no tempo.
struct SequenceDiagram: View {
    let trace: SenderTrace
    let step: Int

    private static let top: CGFloat = 34

    var body: some View {
        let scale = TimeScale(events: trace.messages.flatMap { [($0.sentStep, $0.sentAt), ($0.endStep, $0.endAt)] }, top: Self.top)
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                Canvas { ctx, size in draw(&ctx, size: size, scale: scale) }
                    .frame(height: scale.height + 24)
                    .overlay(alignment: .topLeading) {
                        // Um espaçador, e não offset: o scrollTo segue o layout, e offset não muda o layout.
                        VStack(spacing: 0) {
                            Color.clear.frame(width: 1, height: max(0, scale.y(step) - 120))
                            Color.clear.frame(width: 1, height: 1).id("now")
                        }
                    }
            }
            .onChange(of: step, initial: true) { _, _ in
                withAnimation(.smooth(duration: 0.3)) { proxy.scrollTo("now", anchor: .top) }
            }
        }
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, scale: TimeScale) {
        let left = size.width * 0.28
        let right = size.width * 0.72
        let mono = Font.system(size: 10.5, weight: .semibold, design: .monospaced)

        // As duas linhas de vida, cortadas nas quebras de tempo.
        for (x, name) in [(left, trace.sender), (right, trace.receiver)] {
            ctx.draw(Text(name).font(mono).foregroundStyle(Stage.text), at: CGPoint(x: x, y: 12))
            var life = Path()
            var y = Self.top - 8
            for gap in scale.gaps {
                life.move(to: CGPoint(x: x, y: y))
                life.addLine(to: CGPoint(x: x, y: gap.y - 6))
                y = gap.y + 6
                var mark = Path()
                mark.move(to: CGPoint(x: x - 6, y: gap.y - 2))
                mark.addLine(to: CGPoint(x: x + 6, y: gap.y - 6))
                mark.move(to: CGPoint(x: x - 6, y: gap.y + 6))
                mark.addLine(to: CGPoint(x: x + 6, y: gap.y + 2))
                ctx.stroke(mark, with: .color(Stage.muted.opacity(0.7)), lineWidth: 1.5)
            }
            life.move(to: CGPoint(x: x, y: y))
            life.addLine(to: CGPoint(x: x, y: size.height))
            ctx.stroke(life, with: .color(Stage.wire), lineWidth: 1.5)
        }
        for gap in scale.gaps {
            let text = gap.ms >= 1000 ? "≈ \(Self.seconds(gap.ms)) sem novidade" : "\(gap.ms) ms sem novidade"
            ctx.draw(Text(text).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Stage.muted),
                     at: CGPoint(x: (left + right) / 2, y: gap.y))
        }

        // O agora: uma linha tracejada atravessando as duas pontas.
        let nowY = scale.y(step)
        var now = Path()
        now.move(to: CGPoint(x: left - 30, y: nowY))
        now.addLine(to: CGPoint(x: right + 30, y: nowY))
        ctx.stroke(now, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))

        for m in trace.messages where m.sentStep <= step {
            let color = MessageStyle.color(m)
            let fromX = m.outbound ? left : right
            let toX = m.outbound ? right : left
            let start = CGPoint(x: fromX, y: scale.y(m.sentStep))
            let finish = scale.y(m.endStep)
            // O perdido para no meio do caminho; o que ainda voa para na linha do agora.
            let reach: CGFloat = m.fate == .lost ? 0.5 : 1
            let done = m.endStep <= step
            let progress = done || finish <= start.y ? 1 : min(1, max(0, (nowY - start.y) / (finish - start.y)))
            let end = CGPoint(
                x: fromX + (toX - fromX) * reach * progress,
                y: start.y + (finish - start.y) * progress
            )

            var line = Path()
            line.move(to: start)
            line.addLine(to: end)
            let lost = m.fate == .lost && done
            ctx.stroke(line, with: .color(lost ? Color(hex: 0x8E8E93) : color),
                       style: StrokeStyle(lineWidth: 2, dash: lost ? [4, 4] : []))

            if lost {
                cross(&ctx, at: end)
            } else if done || progress > 0.05 {
                arrowHead(&ctx, from: start, to: end, color: color)
            }

            let label = Text(MessageStyle.label(m)).font(mono).foregroundStyle(lost ? Color(hex: 0xA1A1A6) : color)
            if m.outbound {
                ctx.draw(label, at: CGPoint(x: left - 8, y: start.y + 3), anchor: .trailing)
            } else {
                ctx.draw(label, at: CGPoint(x: right + 8, y: start.y + 3), anchor: .leading)
            }
        }
    }

    private func arrowHead(_ ctx: inout GraphicsContext, from: CGPoint, to: CGPoint, color: Color) {
        let angle = atan2(to.y - from.y, to.x - from.x)
        var head = Path()
        head.move(to: to)
        head.addLine(to: CGPoint(x: to.x - 8 * cos(angle - .pi / 7), y: to.y - 8 * sin(angle - .pi / 7)))
        head.addLine(to: CGPoint(x: to.x - 8 * cos(angle + .pi / 7), y: to.y - 8 * sin(angle + .pi / 7)))
        head.closeSubpath()
        ctx.fill(head, with: .color(color))
    }

    private func cross(_ ctx: inout GraphicsContext, at p: CGPoint) {
        let circle = Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14))
        ctx.fill(circle, with: .color(Color(hex: 0x3A1D1D)))
        ctx.stroke(circle, with: .color(Theme.fail), lineWidth: 1.5)
        var x = Path()
        x.move(to: CGPoint(x: p.x - 3, y: p.y - 3))
        x.addLine(to: CGPoint(x: p.x + 3, y: p.y + 3))
        x.move(to: CGPoint(x: p.x + 3, y: p.y - 3))
        x.addLine(to: CGPoint(x: p.x - 3, y: p.y + 3))
        ctx.stroke(x, with: .color(Theme.fail), lineWidth: 1.5)
    }

    static func seconds(_ ms: Int) -> String {
        let s = Double(ms) / 1000
        return s.formatted(.number.precision(.fractionLength(s < 10 ? 1 : 0)).locale(Locale(identifier: "pt_BR"))) + " s"
    }
}

/// O gráfico do tcptrace: cada segmento enviado é um traço vertical no instante em que saiu,
/// do primeiro ao último número de sequência que ele ocupa; a escada verde é o ack recebido.
struct TimeSequenceChart: View {
    let trace: SenderTrace
    let step: Int
    let clock: Int

    private let insets = EdgeInsets(top: 10, leading: 48, bottom: 22, trailing: 10)

    var body: some View {
        Canvas { ctx, size in draw(&ctx, size: size) }
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize) {
        let plot = CGRect(
            x: insets.leading, y: insets.top,
            width: size.width - insets.leading - insets.trailing,
            height: size.height - insets.top - insets.bottom
        )
        let maxT = max(trace.lastAt, 1)
        let maxSeq = max(trace.span, 1)
        func x(_ t: Int) -> CGFloat { plot.minX + plot.width * CGFloat(t) / CGFloat(maxT) }
        func y(_ s: Int) -> CGFloat { plot.maxY - plot.height * CGFloat(s) / CGFloat(maxSeq) }
        let axisFont = Font.system(size: 9.5, weight: .medium, design: .monospaced)

        for s in Self.ticks(upTo: maxSeq) {
            var grid = Path()
            grid.move(to: CGPoint(x: plot.minX, y: y(s)))
            grid.addLine(to: CGPoint(x: plot.maxX, y: y(s)))
            ctx.stroke(grid, with: .color(Color(hex: 0x222D5A)), lineWidth: 1)
            ctx.draw(Text(Numbers.integer(s)).font(axisFont).foregroundStyle(Color(hex: 0x6F7FB3)),
                     at: CGPoint(x: plot.minX - 6, y: y(s)), anchor: .trailing)
        }
        for t in Self.ticks(upTo: maxT) {
            ctx.draw(Text(t >= 1000 ? SequenceDiagram.seconds(t) : "\(t) ms").font(axisFont).foregroundStyle(Color(hex: 0x6F7FB3)),
                     at: CGPoint(x: x(t), y: plot.maxY + 12))
        }
        var axes = Path()
        axes.move(to: CGPoint(x: plot.minX, y: plot.minY))
        axes.addLine(to: CGPoint(x: plot.minX, y: plot.maxY))
        axes.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
        ctx.stroke(axes, with: .color(Stage.wire), lineWidth: 1.5)

        var clipped = ctx
        clipped.clip(to: Path(plot.insetBy(dx: -4, dy: -4)))

        // A escada do ack e, tracejada, o limite que a janela permite.
        let acks = trace.messages.filter { !$0.outbound && $0.fate == .arrived && $0.endStep <= step }
        var ackLine = Path()
        var windowLine = Path()
        var acked = 0
        ackLine.move(to: CGPoint(x: x(0), y: y(0)))
        for a in acks {
            let ack = max(acked, a.tcp.relAck ?? acked)
            ackLine.addLine(to: CGPoint(x: x(a.endAt), y: y(acked)))
            ackLine.addLine(to: CGPoint(x: x(a.endAt), y: y(ack)))
            let limit = ack + max(a.tcp.window, 1)
            if windowLine.isEmpty {
                windowLine.move(to: CGPoint(x: x(a.endAt), y: y(limit)))
            } else {
                windowLine.addLine(to: CGPoint(x: x(a.endAt), y: windowLine.currentPoint!.y))
                windowLine.addLine(to: CGPoint(x: x(a.endAt), y: y(limit)))
            }
            acked = ack
        }
        ackLine.addLine(to: CGPoint(x: x(clock), y: y(acked)))
        if !windowLine.isEmpty { windowLine.addLine(to: CGPoint(x: x(clock), y: windowLine.currentPoint!.y)) }
        clipped.stroke(windowLine, with: .color(SegmentPalette.color(.ack).opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        clipped.stroke(ackLine, with: .color(SegmentPalette.color(.ack)), lineWidth: 2)

        for m in trace.messages where m.outbound && m.sentStep <= step && m.length > 0 {
            let color = MessageStyle.color(m)
            let px = x(m.sentAt)
            let bottom = y(m.seq)
            let top = y(m.seq + m.length)
            var bar = Path()
            bar.move(to: CGPoint(x: px, y: bottom))
            bar.addLine(to: CGPoint(x: px, y: top))
            bar.move(to: CGPoint(x: px - 3, y: bottom))
            bar.addLine(to: CGPoint(x: px + 3, y: bottom))
            bar.move(to: CGPoint(x: px - 3, y: top))
            bar.addLine(to: CGPoint(x: px + 3, y: top))
            clipped.stroke(bar, with: .color(color), lineWidth: 2)
            if m.fate == .lost, m.endStep <= step {
                let mid = CGPoint(x: px, y: (bottom + top) / 2)
                let circle = Path(ellipseIn: CGRect(x: mid.x - 6, y: mid.y - 6, width: 12, height: 12))
                clipped.fill(circle, with: .color(Color(hex: 0x3A1D1D)))
                clipped.stroke(circle, with: .color(Theme.fail), lineWidth: 1.5)
            }
        }

        var now = Path()
        now.move(to: CGPoint(x: x(clock), y: plot.minY))
        now.addLine(to: CGPoint(x: x(clock), y: plot.maxY))
        clipped.stroke(now, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
    }

    /// Marcas redondas no eixo: 0, 1000, 2000… ou 0, 500 ms, 1 s…
    static func ticks(upTo max: Int) -> [Int] {
        let raw = Double(max) / 4
        let magnitude = pow(10, floor(log10(raw)))
        let step = [1.0, 2, 2.5, 5, 10].map { $0 * magnitude }.first { $0 >= raw } ?? raw
        return stride(from: 0, through: Double(max), by: step).map { Int($0) }
    }
}
