import Accessibility
import SwiftUI
import TCPCore

/// Como cada segmento aparece nos gráficos do emissor: rótulo, cor e o que o VoiceOver lê.
enum MessageStyle {
    /// Marca de retransmissão, para ela não depender só da cor (a do SYN é quase a mesma).
    static let retransmitMark = "↻"

    static func name(_ m: SenderTrace.Message) -> String {
        let tcp = m.tcp
        switch tcp.kind {
        case .syn: return "SYN"
        case .synack: return "SYN+ACK"
        case .rst: return "RST"
        case .fin: return m.outbound ? "FIN \(m.seq)" : "FIN+ACK \(tcp.relAck ?? 0)"
        case .data: return "DATA \(m.seq)" + (tcp.flags.contains("FIN") ? " FIN" : "")
        case .ack: return "ACK \(tcp.relAck ?? 0)"
        }
    }

    static func label(_ m: SenderTrace.Message) -> String {
        m.retransmit ? name(m) + " " + retransmitMark : name(m)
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

    /// "DATA 1001, retransmitido, de ana para web aos 250 ms: perdido".
    static func spoken(_ m: SenderTrace.Message, in trace: SenderTrace, step: Int) -> String {
        let from = m.outbound ? trace.sender : trace.receiver
        let to = m.outbound ? trace.receiver : trace.sender
        let fate = switch (m.fate, m.endStep <= step) {
        case (.lost, true): "perdido"
        case (.arrived, true): "chegou"
        default: "a caminho"
        }
        return name(m) + (m.retransmit ? ", retransmitido" : "") + ", de \(from) para \(to) aos \(Numbers.ms(m.sentAt)): \(fate)"
    }
}

/// Tintas dos gráficos do emissor. Eles moram sempre no palco escuro, então são fixas; o
/// texto passa de 4,5:1 sobre `Stage.background`.
enum StageChart {
    static let grid = Color(hex: 0x222D5A)
    /// 5,8:1 sobre o palco.
    static let axisLabel = Color(hex: 0x8494C9)
    static let lostLine = Color(hex: 0x8E8E93)
    /// 6,6:1 sobre o palco.
    static let lostLabel = Color(hex: 0xA1A1A6)
    static let lostMark = Color(hex: 0x3A1D1D)
    static let now = Color.white.opacity(0.4)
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
        guard let first = knots.first, let last = knots.last else { return 0 }
        if step <= first.step { return first.y }
        for (a, b) in zip(knots, knots.dropFirst()) where step <= b.step {
            return a.y + (b.y - a.y) * CGFloat(step - a.step) / CGFloat(b.step - a.step)
        }
        return last.y
    }
}

/// A conversa entre as duas pontas, de cima para baixo no tempo. Os nomes das pontas ficam
/// fora da rolagem, para não sumirem quando o diagrama desce.
struct SequenceDiagram: View {
    let trace: SenderTrace
    let step: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let top: CGFloat = 14
    /// Onde ficam as duas linhas de vida, em fração da largura.
    private static let lanes: (left: CGFloat, right: CGFloat) = (0.28, 0.72)
    private static let mono = Font.system(size: 10.5, weight: .semibold, design: .monospaced)

    var body: some View {
        VStack(spacing: 0) {
            hosts
            diagram
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Diagrama de sequência entre \(trace.sender) e \(trace.receiver)")
    }

    private var hosts: some View {
        GeometryReader { geo in
            Text(trace.sender).position(x: geo.size.width * Self.lanes.left, y: geo.size.height / 2)
            Text(trace.receiver).position(x: geo.size.width * Self.lanes.right, y: geo.size.height / 2)
        }
        .font(Self.mono)
        .foregroundStyle(Stage.text)
        .frame(height: 22)
        .accessibilityHidden(true)
    }

    private var diagram: some View {
        let scale = TimeScale(events: trace.messages.flatMap { [($0.sentStep, $0.sentAt), ($0.endStep, $0.endAt)] }, top: Self.top)
        let sent = trace.messages.filter { $0.sentStep <= step }
        return ScrollViewReader { proxy in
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
                    .accessibilityLabel(sent.isEmpty ? "Nenhum segmento ainda" : "\(sent.count) segmentos até agora")
                    .accessibilityChildren {
                        ForEach(sent) { m in Text(MessageStyle.spoken(m, in: trace, step: step)) }
                    }
            }
            .onChange(of: step, initial: true) { _, _ in
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { proxy.scrollTo("now", anchor: .top) }
            }
        }
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, scale: TimeScale) {
        let left = size.width * Self.lanes.left
        let right = size.width * Self.lanes.right

        // As duas linhas de vida, cortadas nas quebras de tempo.
        for x in [left, right] {
            var life = Path()
            var y: CGFloat = 0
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
            let text = gap.ms >= 1000 ? "≈ \(Challenge.seconds(gap.ms)) sem novidade" : "\(Numbers.ms(gap.ms)) sem novidade"
            ctx.draw(Text(text).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Stage.muted),
                     at: CGPoint(x: (left + right) / 2, y: gap.y))
        }

        // O agora: uma linha tracejada atravessando as duas pontas.
        let nowY = scale.y(step)
        var now = Path()
        now.move(to: CGPoint(x: left - 30, y: nowY))
        now.addLine(to: CGPoint(x: right + 30, y: nowY))
        ctx.stroke(now, with: .color(StageChart.now), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))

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
            ctx.stroke(line, with: .color(lost ? StageChart.lostLine : color),
                       style: StrokeStyle(lineWidth: 2, dash: lost ? [4, 4] : []))

            if lost {
                cross(&ctx, at: end)
            } else if done || progress > 0.05 {
                arrowHead(&ctx, from: start, to: end, color: color)
            }

            let label = Text(MessageStyle.label(m)).font(Self.mono).foregroundStyle(lost ? StageChart.lostLabel : color)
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
        ctx.fill(circle, with: .color(StageChart.lostMark))
        ctx.stroke(circle, with: .color(Theme.fail), lineWidth: 1.5)
        var x = Path()
        x.move(to: CGPoint(x: p.x - 3, y: p.y - 3))
        x.addLine(to: CGPoint(x: p.x + 3, y: p.y + 3))
        x.move(to: CGPoint(x: p.x + 3, y: p.y - 3))
        x.addLine(to: CGPoint(x: p.x - 3, y: p.y + 3))
        ctx.stroke(x, with: .color(Theme.fail), lineWidth: 1.5)
    }
}

/// O gráfico do tcptrace: cada segmento enviado é um traço vertical no instante em que saiu,
/// do primeiro ao último número de sequência que ele ocupa; a escada verde é o ack recebido.
struct TimeSequenceChart: View {
    let trace: SenderTrace
    let step: Int
    let clock: Int

    private let insets = EdgeInsets(top: 14, leading: 48, bottom: 22, trailing: 10)

    var body: some View {
        let data = TimeSequenceData(trace: trace, step: step)
        Canvas { ctx, size in draw(&ctx, size: size, data: data) }
            .accessibilityElement()
            .accessibilityLabel("Tempo × sequência de \(trace.sender)")
            .accessibilityValue(data.summary)
            .accessibilityChartDescriptor(data)
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, data: TimeSequenceData) {
        let plot = CGRect(
            x: insets.leading, y: insets.top,
            width: size.width - insets.leading - insets.trailing,
            height: size.height - insets.top - insets.bottom
        )
        let maxT = max(trace.lastAt, 1)
        let maxSeq = max(trace.span, 1)
        func x(_ t: Int) -> CGFloat { plot.minX + plot.width * CGFloat(t) / CGFloat(maxT) }
        func y(_ s: Int) -> CGFloat { plot.maxY - plot.height * CGFloat(s) / CGFloat(maxSeq) }
        let axisFont = Font.system(size: Theme.minimumSize, weight: .medium, design: .monospaced)

        for s in Self.ticks(upTo: maxSeq) {
            var grid = Path()
            grid.move(to: CGPoint(x: plot.minX, y: y(s)))
            grid.addLine(to: CGPoint(x: plot.maxX, y: y(s)))
            ctx.stroke(grid, with: .color(StageChart.grid), lineWidth: 1)
            ctx.draw(Text(Numbers.integer(s)).font(axisFont).foregroundStyle(StageChart.axisLabel),
                     at: CGPoint(x: plot.minX - 6, y: y(s)), anchor: .trailing)
        }
        for t in Self.ticks(upTo: maxT) {
            ctx.draw(Text(t >= 1000 ? Challenge.seconds(t) : Numbers.ms(t)).font(axisFont).foregroundStyle(StageChart.axisLabel),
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
        var ackLine = Path()
        var windowLine = Path()
        var acked = 0
        var limitY: CGFloat?
        ackLine.move(to: CGPoint(x: x(0), y: y(0)))
        for a in data.acks {
            let ack = max(acked, a.tcp.relAck ?? acked)
            ackLine.addLine(to: CGPoint(x: x(a.endAt), y: y(acked)))
            ackLine.addLine(to: CGPoint(x: x(a.endAt), y: y(ack)))
            let limit = y(ack + max(a.tcp.window, 1))
            if let limitY {
                windowLine.addLine(to: CGPoint(x: x(a.endAt), y: limitY))
                windowLine.addLine(to: CGPoint(x: x(a.endAt), y: limit))
            } else {
                windowLine.move(to: CGPoint(x: x(a.endAt), y: limit))
            }
            limitY = limit
            acked = ack
        }
        ackLine.addLine(to: CGPoint(x: x(clock), y: y(acked)))
        if let limitY { windowLine.addLine(to: CGPoint(x: x(clock), y: limitY)) }
        clipped.stroke(windowLine, with: .color(SegmentPalette.color(.ack).opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        clipped.stroke(ackLine, with: .color(SegmentPalette.color(.ack)), lineWidth: 2)

        for m in data.sent {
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
            if m.retransmit {
                ctx.draw(Text(MessageStyle.retransmitMark).font(.system(size: 11, weight: .bold)).foregroundStyle(color),
                         at: CGPoint(x: px, y: top - 8))
            }
            if m.fate == .lost, m.endStep <= step {
                let mid = CGPoint(x: px, y: (bottom + top) / 2)
                let circle = Path(ellipseIn: CGRect(x: mid.x - 6, y: mid.y - 6, width: 12, height: 12))
                clipped.fill(circle, with: .color(StageChart.lostMark))
                clipped.stroke(circle, with: .color(Theme.fail), lineWidth: 1.5)
            }
        }

        var now = Path()
        now.move(to: CGPoint(x: x(clock), y: plot.minY))
        now.addLine(to: CGPoint(x: x(clock), y: plot.maxY))
        clipped.stroke(now, with: .color(StageChart.now), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
    }

    /// Marcas redondas no eixo: 0, 1000, 2000… ou 0, 500 ms, 1 s…
    static func ticks(upTo max: Int) -> [Int] {
        let raw = Double(max) / 4
        let magnitude = pow(10, floor(log10(raw)))
        let step = [1.0, 2, 2.5, 5, 10].map { $0 * magnitude }.first { $0 >= raw } ?? raw
        return stride(from: 0, through: Double(max), by: step).map { Int($0) }
    }
}

/// O que o gráfico tempo × sequência mostra até o passo atual, também para o VoiceOver e os
/// gráficos de áudio.
private struct TimeSequenceData: AXChartDescriptorRepresentable {
    let trace: SenderTrace
    let step: Int
    /// Segmentos com dados, SYN ou FIN que já saíram.
    let sent: [SenderTrace.Message]
    /// Acks que já chegaram ao emissor.
    let acks: [SenderTrace.Message]

    init(trace: SenderTrace, step: Int) {
        self.trace = trace
        self.step = step
        sent = trace.messages.filter { $0.outbound && $0.sentStep <= step && $0.length > 0 }
        acks = trace.messages.filter { !$0.outbound && $0.fate == .arrived && $0.endStep <= step }
    }

    private var lastAck: Int {
        acks.reduce(0) { max($0, $1.tcp.relAck ?? $0) }
    }

    var summary: String {
        guard !sent.isEmpty else { return "Nada enviado ainda." }
        let retransmitted = sent.filter(\.retransmit).count
        let lost = sent.filter { $0.fate == .lost && $0.endStep <= step }.count
        var parts = [sent.count == 1 ? "1 segmento enviado" : "\(sent.count) segmentos enviados"]
        if retransmitted > 0 { parts.append(retransmitted == 1 ? "1 retransmitido" : "\(retransmitted) retransmitidos") }
        if lost > 0 { parts.append(lost == 1 ? "1 perdido" : "\(lost) perdidos") }
        parts.append("ack em \(Numbers.integer(lastAck)) de \(Numbers.integer(trace.span))")
        return parts.joined(separator: ", ") + "."
    }

    func makeChartDescriptor() -> AXChartDescriptor {
        let time = AXNumericDataAxisDescriptor(
            title: "Tempo", range: 0...Double(max(trace.lastAt, 1)), gridlinePositions: []
        ) { Numbers.ms(Int($0)) }
        let sequence = AXNumericDataAxisDescriptor(
            title: "Número de sequência", range: 0...Double(max(trace.span, 1)), gridlinePositions: []
        ) { Numbers.integer(Int($0)) }

        func points(_ messages: [SenderTrace.Message]) -> [AXDataPoint] {
            messages.map {
                AXDataPoint(x: Double($0.sentAt), y: Double($0.seq + $0.length),
                            label: MessageStyle.spoken($0, in: trace, step: step))
            }
        }
        let ackPoints = acks.map {
            AXDataPoint(x: Double($0.endAt), y: Double($0.tcp.relAck ?? 0), label: MessageStyle.name($0))
        }
        return AXChartDescriptor(
            title: "Tempo × sequência de \(trace.sender) para \(trace.receiver)",
            summary: summary,
            xAxis: time,
            yAxis: sequence,
            additionalAxes: [],
            series: [
                AXDataSeriesDescriptor(name: "Segmentos enviados", isContinuous: false, dataPoints: points(sent.filter { !$0.retransmit })),
                AXDataSeriesDescriptor(name: "Retransmitidos", isContinuous: false, dataPoints: points(sent.filter(\.retransmit))),
                AXDataSeriesDescriptor(name: "Ack recebido", isContinuous: true, dataPoints: ackPoints),
            ]
        )
    }
}
