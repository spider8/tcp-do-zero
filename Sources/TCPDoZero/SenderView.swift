import SwiftUI
import TCPCore

/// O Emissor e a retransmissão: a mesma execução da Rede de bolso, vista do lado de quem
/// manda os dados. Diagrama de sequência, tempo × sequência e a janela do emissor.
struct SenderView: View {
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        // Como na Rede de bolso, a altura do palco sai da altura da janela; o que sobra embaixo
        // rola, porque a fila do emissor cresce com os segmentos em voo.
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(title: "Emissor e retransmissão", subtitle: subtitle, stacksBelow: 700) { LabControls() }
                if lab.myPieces { PiecesNote() }
                if let problem = lab.problem {
                    ProblemBox(message: problem)
                } else if let trace = lab.trace {
                    Narration()
                    stage(trace)
                        .frame(height: min(max(geo.size.height - 400, 225), 420))
                        .stage()
                        .overlay(alignment: .bottom) { PlayerBar().padding(.bottom, 12).environment(\.colorScheme, .dark) }
                    ScrollView { SenderState(trace: trace) }
                        .scrollBounceBehavior(.basedOnSize)
                } else {
                    Narration()
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 16)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .task(id: lab.scenario) { await lab.loadIfStale() }
    }

    private var subtitle: String {
        guard let trace = lab.trace else { return lab.scenario.summary }
        return "A conexão de \(trace.sender) com \(trace.receiver), vista por quem manda os dados."
    }

    private func stage(_ trace: SenderTrace) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                LabelText("Diagrama de sequência", color: Stage.muted)
                Spacer()
                if lab.traceClients.count > 1 { clientPicker }
                Spacer()
                LabelText("Tempo × sequência · estilo tcptrace", color: Stage.muted)
            }
            ShrinkToFit(minWidth: 640) {
                HStack(alignment: .top, spacing: 24) {
                    SequenceDiagram(trace: trace, step: lab.step)
                        .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 8) {
                        TimeSequenceChart(trace: trace, step: lab.step, clock: lab.clock)
                        legend
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 58)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
    }

    private var clientPicker: some View {
        Picker("Conexão", selection: Binding(get: { lab.trace?.sender ?? "" }, set: { lab.traceClient = $0 })) {
            ForEach(lab.traceClients, id: \.self) { client in
                Text("\(client) → \(lab.traces[client]?.receiver ?? "")").tag(client)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .controlSize(.small)
    }

    private var legend: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
            GridRow {
                swatch(SegmentPalette.color(.data), "segmento enviado", bar: true)
                swatch(SegmentPalette.retransmit, "\(MessageStyle.retransmitMark) retransmitido", bar: true)
            }
            GridRow {
                swatch(SegmentPalette.color(.ack), "ack recebido", bar: false)
                swatch(SegmentPalette.color(.ack).opacity(0.45), "limite da janela", bar: false, dashed: true)
            }
        }
        .font(.subheadline)
        .foregroundStyle(Stage.address)
        .padding(.leading, 48)
    }

    private func swatch(_ color: Color, _ text: String, bar: Bool, dashed: Bool = false) -> some View {
        HStack(spacing: 6) {
            if bar {
                Rectangle().fill(color).frame(width: 3, height: 12)
            } else {
                Path { $0.addLines([CGPoint(x: 0, y: 1), CGPoint(x: 14, y: 1)]) }
                    .stroke(color, style: StrokeStyle(lineWidth: 2, dash: dashed ? [4, 3] : []))
                    .frame(width: 14, height: 2)
            }
            Text(text).lineLimit(1).fixedSize()
        }
    }
}

/// A janela do emissor em bytes do fluxo, a fila do que está guardado e os números do
/// temporizador, no passo atual.
private struct SenderState: View {
    @Environment(NetworkLab.self) private var lab
    let trace: SenderTrace

    var body: some View {
        let moment = trace.moment(atStep: lab.step)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) {
                WindowCard(trace: trace, moment: moment, step: lab.step).frame(minWidth: 420)
                metrics(moment).frame(width: 300)
            }
            VStack(spacing: 12) {
                WindowCard(trace: trace, moment: moment, step: lab.step)
                metrics(moment)
            }
        }
    }

    private func metrics(_ moment: SenderTrace.Moment) -> some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                metric("RTO", moment.timer.map { Numbers.ms(Int($0.rto)) } ?? "—",
                       color: (moment.timer?.rto ?? 0) > 1000 ? SegmentPalette.retransmit : Theme.text,
                       help: moment.timer == nil ? "Esta peça não mostra o RTO (falta o método inspect)" : nil)
                metric("Temporizador", timerText(moment), color: timerColor(moment), mono: false)
            }
            GridRow {
                metric("Retransmissões", moment.retransmissions == 1 ? "1 seguida" : "\(moment.retransmissions) seguidas")
                metric("Próximo seq", Numbers.integer(moment.next))
            }
        }
    }

    private func timerText(_ moment: SenderTrace.Moment) -> String {
        let text = Numbers.timer(moment.timer, at: lab.clock)
        return moment.timer?.deadline == nil ? text : "vence em " + text
    }

    private func timerColor(_ moment: SenderTrace.Moment) -> Color {
        guard let left = moment.timer?.remaining(at: lab.clock) else { return Theme.secondary }
        return left < 200 ? SegmentPalette.retransmit : Theme.pass
    }

    private func metric(_ title: String, _ value: String, color: Color = Theme.text, mono: Bool = true, help: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabelText(title)
            Text(value)
                .font(mono ? .title3.bold().monospaced() : .headline)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .contentTransition(.numericText())
                // Os quatro cartões com a mesma altura, com o valor em mono ou não.
                .frame(height: 22)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .help(help ?? "")
        .accessibilityElement(children: .combine)
    }
}

private struct WindowCard: View {
    let trace: SenderTrace
    let moment: SenderTrace.Moment
    let step: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let acked = Theme.pass
    private static let flying = Theme.accent
    /// Segmentos guardados mostrados na fila; o resto vira "e mais N".
    private static let queueRows = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                LabelText("Janela do emissor · números de sequência")
                Spacer()
                Text("0 a \(Numbers.integer(trace.span))")
                    .font(.caption.monospaced())
                    .foregroundStyle(Theme.secondary)
            }
            bar
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 5) {
                GridRow {
                    key(Self.acked, "confirmados \(Numbers.integer(moment.acked))")
                    key(Self.flying, "em voo \(Numbers.integer(moment.next - moment.acked))")
                }
                GridRow {
                    key(SegmentPalette.color(.ack), "cabem na janela \(Numbers.integer(room))", dashed: true)
                    if !lost.isEmpty { key(Theme.fail, "perdido, sem ninguém saber", dashed: true) }
                }
            }
            .font(.callout)
            .foregroundStyle(Theme.prose)
            Divider().overlay(Theme.hairline)
            queue
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// Quanto ainda cabe: até o último ack mais a janela, com a janela zero valendo 1.
    private var room: Int {
        guard let window = moment.window else { return max(0, 1 - moment.next) }
        return max(0, moment.acked + max(window, 1) - moment.next)
    }

    private var lost: [SenderTrace.Message] {
        moment.outstanding.filter { $0.fate == .lost && $0.endStep <= step }
    }

    private var bar: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let unit = w / CGFloat(max(trace.span, 1))
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous).fill(Theme.track)
                Rectangle().fill(Self.acked).frame(width: unit * CGFloat(moment.acked))
                Rectangle().fill(Self.flying)
                    .frame(width: unit * CGFloat(moment.next - moment.acked))
                    .offset(x: unit * CGFloat(moment.acked))
                if room > 0 {
                    RoundedRectangle(cornerRadius: Theme.rowRadius - 3, style: .continuous)
                        .strokeBorder(SegmentPalette.color(.ack), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .frame(width: max(4, unit * CGFloat(min(room, trace.span - moment.next))))
                        .padding(.vertical, 3)
                        .offset(x: unit * CGFloat(moment.next))
                }
                ForEach(lost) { m in
                    Rectangle()
                        .fill(Theme.fail.opacity(0.3))
                        .overlay(Rectangle().strokeBorder(Theme.fail, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                        .frame(width: max(3, unit * CGFloat(m.length)))
                        .offset(x: unit * CGFloat(m.seq))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous))
        }
        .frame(height: 34)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: moment.acked)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: moment.next)
        .accessibilityElement()
        .accessibilityLabel("Janela do emissor")
        .accessibilityValue(barSummary)
    }

    private var barSummary: String {
        var parts = [
            "\(Numbers.integer(moment.acked)) confirmados",
            "\(Numbers.integer(moment.next - moment.acked)) em voo",
            "cabem mais \(Numbers.integer(room))",
        ]
        if !lost.isEmpty { parts.append(lost.count == 1 ? "1 segmento perdido" : "\(lost.count) segmentos perdidos") }
        return parts.joined(separator: ", ") + " de \(Numbers.integer(trace.span))"
    }

    private func key(_ color: Color, _ text: String, dashed: Bool = false) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3)
                .strokeBorder(color, style: StrokeStyle(lineWidth: dashed ? 1.5 : 0, dash: dashed ? [3, 2] : []))
                .background(dashed ? .clear : color, in: RoundedRectangle(cornerRadius: 3))
                .frame(width: 10, height: 10)
            Text(text).lineLimit(1).fixedSize()
        }
    }

    private var queue: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
            GridRow {
                LabelText("Guardado")
                LabelText("Ocupa")
                LabelText("Enviado em")
                LabelText("Situação")
            }
            if moment.outstanding.isEmpty {
                GridRow {
                    Text("Nada em voo. O temporizador fica parado.")
                        .font(.callout)
                        .foregroundStyle(Theme.secondary)
                        .gridCellColumns(4)
                }
            }
            ForEach(moment.outstanding.prefix(Self.queueRows)) { m in
                GridRow {
                    Text("seq \(Numbers.integer(m.seq))").fontWeight(.bold).foregroundStyle(MessageStyle.color(m))
                    Text("\(m.length)")
                    Text(Numbers.ms(m.sentAt) + (m.retransmit ? " " + MessageStyle.retransmitMark : ""))
                    situation(m)
                }
                .font(.subheadline.monospaced())
            }
            if moment.outstanding.count > Self.queueRows {
                GridRow {
                    Text("e mais \(moment.outstanding.count - Self.queueRows)").font(.subheadline).foregroundStyle(Theme.tertiary).gridCellColumns(4)
                }
            }
        }
    }

    @ViewBuilder private func situation(_ m: SenderTrace.Message) -> some View {
        let arrived = m.endStep <= step
        Group {
            if m.fate == .lost, arrived {
                Text("perdido, e \(trace.sender) não sabe").foregroundStyle(Theme.fail)
            } else if m.fate == .arrived, arrived {
                Text("chegou; o ack está a caminho").foregroundStyle(Theme.pass)
            } else {
                Text("a caminho").foregroundStyle(Theme.secondary)
            }
        }
        .font(.callout)
    }
}

/// O painel do Emissor: a leitura do checkpoint 3 e uma dica sobre o passo atual.
struct SenderInspector: View {
    @Environment(AppModel.self) private var app
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let checkpoint = app.book.checkpoint(id: "sender") {
                    LabelText("Checkpoint \(checkpoint.number)")
                    if let reading = checkpoint.reading {
                        Text(reading.title).font(Theme.panelTitle)
                        MarkdownText(text: reading.text, size: 13.5)
                        RulesBox(rules: reading.rules)
                    } else {
                        Text(checkpoint.title).font(Theme.panelTitle)
                        MarkdownText(text: checkpoint.summary, size: 13.5)
                    }
                    if let tip { TipBox(title: tip.title, text: tip.text) }
                    Button { app.route = .checkpoint(checkpoint.id) } label: {
                        Label("Escrever o meu emissor", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }

    /// O que olhar agora, pelo estado do emissor neste passo.
    private var tip: (title: String, text: String)? {
        guard let trace = lab.trace else { return nil }
        let moment = trace.moment(atStep: lab.step)
        let current = trace.messages.last { $0.sentStep == lab.step }
        if let current, current.outbound, current.retransmit {
            let rto = moment.timer.map { " O RTO agora é " + Numbers.ms(Int($0.rto)) + "." } ?? ""
            return ("O temporizador venceu",
                    "Saiu de novo só o segmento mais antigo sem ack, o seq \(Numbers.integer(current.seq)).\(rto)")
        }
        if moment.outstanding.contains(where: { $0.fate == .lost && $0.endStep <= lab.step }) {
            return ("Perdido, e \(trace.sender) não sabe",
                    "Nada avisa o emissor de uma perda. Os acks param de avançar, e só quando o temporizador vencer o segmento mais antigo sai de novo.")
        }
        if moment.window == 0 {
            return ("Janela zero",
                    "\(trace.receiver) não tem espaço. O emissor trata a janela como 1 e manda um byte de sondagem a cada RTO, sem dobrar o RTO, até a janela abrir.")
        }
        if moment.outstanding.isEmpty {
            return ("Nada em voo", "Sem segmento guardado, o temporizador para. Ele volta a correr quando o próximo segmento sair.")
        }
        return ("Dados a caminho",
                "\(Numbers.integer(moment.next - moment.acked)) números de sequência em voo. Um ack novo tira da fila o que ele cobre, volta o RTO ao inicial e reinicia o temporizador.")
    }
}

/// As regras de ouro de uma peça, numeradas.
struct RulesBox: View {
    @Environment(\.textScale) private var scale
    let rules: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabelText(rules.count == 4 ? "As quatro regras" : "As regras")
            ForEach(Array(rules.enumerated()), id: \.offset) { i, rule in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(i + 1).").fontWeight(.bold)
                    Text(MarkdownText.attributed(rule, size: 12 * scale))
                }
                .font(.system(size: 12 * scale))
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: Theme.innerRadius)
    }
}

/// Uma dica curta no painel, num cartão levemente tingido para se destacar do texto.
struct TipBox: View {
    @Environment(\.textScale) private var scale
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13 * scale, weight: .semibold)).foregroundStyle(Theme.text)
            Text(text).font(.system(size: 12 * scale)).foregroundStyle(Theme.prose).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: Theme.innerRadius, fill: Theme.link.opacity(0.1))
        .accessibilityElement(children: .combine)
    }
}
