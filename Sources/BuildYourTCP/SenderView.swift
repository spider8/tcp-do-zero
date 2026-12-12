import SwiftUI
import TCPCore

/// Sender & Retransmission: the same Pocket Network run seen from the data sender's perspective.
/// Sequence diagram, time-sequence plot, and sender window.
struct SenderView: View {
    @Environment(NetworkLab.self) private var lab
    @Environment(\.appLanguage) private var lang

    var body: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(
                    title: lang.t("Sender & Retransmission", "Emissor e retransmissão"),
                    subtitle: subtitle,
                    stacksBelow: 700
                ) { LabControls() }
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
        guard let trace = lab.trace else { return lab.scenario.summary(language: lang) }
        return lang.t(
            "\(trace.sender)'s connection to \(trace.receiver), seen from the sender's side.",
            "A conexão de \(trace.sender) com \(trace.receiver), vista por quem manda os dados."
        )
    }

    private func stage(_ trace: SenderTrace) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                LabelText(lang.t("Sequence diagram", "Diagrama de sequência"), color: Stage.muted)
                Spacer()
                if lab.traceClients.count > 1 { clientPicker }
                Spacer()
                LabelText(lang.t("Time × sequence · tcptrace style", "Tempo × sequência · estilo tcptrace"), color: Stage.muted)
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
        Picker(lang.t("Connection", "Conexão"), selection: Binding(get: { lab.trace?.sender ?? "" }, set: { lab.traceClient = $0 })) {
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
                swatch(SegmentPalette.color(.data), lang.t("segment sent", "segmento enviado"), bar: true)
                swatch(SegmentPalette.retransmit, "\(MessageStyle.retransmitMark) " + lang.t("retransmitted", "retransmitido"), bar: true)
            }
            GridRow {
                swatch(SegmentPalette.color(.ack), lang.t("ack received", "ack recebido"), bar: false)
                swatch(SegmentPalette.color(.ack).opacity(0.45), lang.t("window edge", "limite da janela"), bar: false, dashed: true)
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

/// Sender window in stream sequence numbers, outstanding segment queue, and timer metrics.
private struct SenderState: View {
    @Environment(NetworkLab.self) private var lab
    @Environment(\.appLanguage) private var lang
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
                metric("RTO", moment.timer.map { Numbers.ms(Int($0.rto), language: lang) } ?? "—",
                       color: (moment.timer?.rto ?? 0) > 1000 ? SegmentPalette.retransmit : Theme.text,
                       help: moment.timer == nil
                           ? lang.t("This piece does not expose RTO (missing inspect method)", "Esta peça não mostra o RTO (falta o método inspect)")
                           : nil)
                metric(lang.t("Timer", "Temporizador"), timerText(moment), color: timerColor(moment), mono: false)
            }
            GridRow {
                metric(
                    lang.t("Retransmissions", "Retransmissões"),
                    moment.retransmissions == 1
                        ? lang.t("1 in a row", "1 seguida")
                        : lang.t("\(moment.retransmissions) in a row", "\(moment.retransmissions) seguidas")
                )
                metric(lang.t("Next seq", "Próximo seq"), Numbers.integer(moment.next, language: lang))
            }
        }
    }

    private func timerText(_ moment: SenderTrace.Moment) -> String {
        let text = Numbers.timer(moment.timer, at: lab.clock, language: lang)
        return moment.timer?.deadline == nil ? text : lang.t("expires in ", "vence em ") + text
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
    @Environment(\.appLanguage) private var lang
    let trace: SenderTrace
    let moment: SenderTrace.Moment
    let step: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let acked = Theme.pass
    private static let flying = Theme.accent
    private static let queueRows = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                LabelText(lang.t("Sender window · sequence numbers", "Janela do emissor · números de sequência"))
                Spacer()
                Text(lang.t("0 to ", "0 a ") + Numbers.integer(trace.span, language: lang))
                    .font(.caption.monospaced())
                    .foregroundStyle(Theme.secondary)
            }
            bar
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 5) {
                GridRow {
                    key(Self.acked, lang.t("acked ", "confirmados ") + Numbers.integer(moment.acked, language: lang))
                    key(Self.flying, lang.t("in flight ", "em voo ") + Numbers.integer(moment.next - moment.acked, language: lang))
                }
                GridRow {
                    key(SegmentPalette.color(.ack), lang.t("window room ", "cabem na janela ") + Numbers.integer(room, language: lang), dashed: true)
                    if !lost.isEmpty {
                        key(Theme.fail, lang.t("lost, unnoticed", "perdido, sem ninguém saber"), dashed: true)
                    }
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
        .accessibilityLabel(lang.t("Sender window", "Janela do emissor"))
        .accessibilityValue(barSummary)
    }

    private var barSummary: String {
        var parts = [
            Numbers.integer(moment.acked, language: lang) + lang.t(" acked", " confirmados"),
            Numbers.integer(moment.next - moment.acked, language: lang) + lang.t(" in flight", " em voo"),
            lang.t("room for ", "cabem mais ") + Numbers.integer(room, language: lang),
        ]
        if !lost.isEmpty {
            parts.append(lost.count == 1
                ? lang.t("1 lost segment", "1 segmento perdido")
                : lang.t("\(lost.count) lost segments", "\(lost.count) segmentos perdidos"))
        }
        return parts.joined(separator: ", ") + lang.t(" of ", " de ") + Numbers.integer(trace.span, language: lang)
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
                LabelText(lang.t("Queued", "Guardado"))
                LabelText(lang.t("Length", "Ocupa"))
                LabelText(lang.t("Sent at", "Enviado em"))
                LabelText(lang.t("Status", "Situação"))
            }
            if moment.outstanding.isEmpty {
                GridRow {
                    Text(lang.t("Nothing in flight. The timer is stopped.", "Nada em voo. O temporizador fica parado."))
                        .font(.callout)
                        .foregroundStyle(Theme.secondary)
                        .gridCellColumns(4)
                }
            }
            ForEach(moment.outstanding.prefix(Self.queueRows)) { m in
                GridRow {
                    Text("seq \(Numbers.integer(m.seq, language: lang))").fontWeight(.bold).foregroundStyle(MessageStyle.color(m))
                    Text("\(m.length)")
                    Text(Numbers.ms(m.sentAt, language: lang) + (m.retransmit ? " " + MessageStyle.retransmitMark : ""))
                    situation(m)
                }
                .font(.subheadline.monospaced())
            }
            if moment.outstanding.count > Self.queueRows {
                GridRow {
                    Text(lang.t("and \(moment.outstanding.count - Self.queueRows) more", "e mais \(moment.outstanding.count - Self.queueRows)"))
                        .font(.subheadline)
                        .foregroundStyle(Theme.tertiary)
                        .gridCellColumns(4)
                }
            }
        }
    }

    @ViewBuilder private func situation(_ m: SenderTrace.Message) -> some View {
        let arrived = m.endStep <= step
        Group {
            if m.fate == .lost, arrived {
                Text(lang.t("lost, and \(trace.sender) doesn't know", "perdido, e \(trace.sender) não sabe")).foregroundStyle(Theme.fail)
            } else if m.fate == .arrived, arrived {
                Text(lang.t("arrived; ack is on the way", "chegou; o ack está a caminho")).foregroundStyle(Theme.pass)
            } else {
                Text(lang.t("in transit", "a caminho")).foregroundStyle(Theme.secondary)
            }
        }
        .font(.callout)
    }
}

/// Sender inspector: Checkpoint 3 reading and a live tip for the current step.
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
                        Label(app.t("Write my sender", "Escrever o meu emissor"), systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }

    private var tip: (title: String, text: String)? {
        guard let trace = lab.trace else { return nil }
        let lang = app.language
        let moment = trace.moment(atStep: lab.step)
        let current = trace.messages.last { $0.sentStep == lab.step }
        if let current, current.outbound, current.retransmit {
            let rto = moment.timer.map {
                lang.t(" RTO is now ", " O RTO agora é ") + Numbers.ms(Int($0.rto), language: lang) + "."
            } ?? ""
            return (
                lang.t("The timer expired", "O temporizador venceu"),
                lang.t(
                    "Only the oldest unacked segment was resent: seq \(Numbers.integer(current.seq, language: lang)).\(rto)",
                    "Saiu de novo só o segmento mais antigo sem ack, o seq \(Numbers.integer(current.seq, language: lang)).\(rto)"
                )
            )
        }
        if moment.outstanding.contains(where: { $0.fate == .lost && $0.endStep <= lab.step }) {
            return (
                lang.t("Lost, and \(trace.sender) doesn't know", "Perdido, e \(trace.sender) não sabe"),
                lang.t(
                    "Nothing notifies the sender of a loss. Acks stop advancing, and only when the timer expires is the oldest segment resent.",
                    "Nada avisa o emissor de uma perda. Os acks param de avançar, e só quando o temporizador vencer o segmento mais antigo sai de novo."
                )
            )
        }
        if moment.window == 0 {
            return (
                lang.t("Zero window", "Janela zero"),
                lang.t(
                    "\(trace.receiver) has no space left. The sender treats window size as 1 and sends a 1-byte probe each RTO without doubling RTO until the window opens.",
                    "\(trace.receiver) não tem espaço. O emissor trata a janela como 1 e manda um byte de sondagem a cada RTO, sem dobrar o RTO, até a janela abrir."
                )
            )
        }
        if moment.outstanding.isEmpty {
            return (
                lang.t("Nothing in flight", "Nada em voo"),
                lang.t(
                    "With no outstanding segments, the timer stops. It restarts when the next segment is sent.",
                    "Sem segmento guardado, o temporizador para. Ele volta a correr quando o próximo segmento sair."
                )
            )
        }
        return (
            lang.t("Data in transit", "Dados a caminho"),
            lang.t(
                "\(Numbers.integer(moment.next - moment.acked, language: lang)) sequence numbers in flight. A new ack removes everything it covers from the queue, resets RTO to initial, and restarts the timer.",
                "\(Numbers.integer(moment.next - moment.acked, language: lang)) números de sequência em voo. Um ack novo tira da fila o que ele cobre, volta o RTO ao inicial e reinicia o temporizador."
            )
        )
    }
}

/// Numbered golden rules for a stack piece.
struct RulesBox: View {
    @Environment(\.textScale) private var scale
    @Environment(\.appLanguage) private var lang
    let rules: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabelText(rules.count == 4 ? lang.t("The four rules", "As quatro regras") : lang.t("The rules", "As regras"))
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

/// Short tip card in the inspector, lightly tinted to stand out from prose.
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
