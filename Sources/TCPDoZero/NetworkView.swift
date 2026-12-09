import SwiftUI
import TCPCore

/// A Rede de bolso: o cenário rodando passo a passo, na pilha de referência ou com as peças
/// do aluno.
struct NetworkView: View {
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScreenHeader(title: "Rede de bolso", subtitle: lab.scenario.summary) { LabControls() }
            if lab.myPieces { PiecesNote() }
            if let problem = lab.problem, !lab.loading {
                ProblemBox(message: problem)
            } else {
                Narration()
                TopologyView()
                    .frame(height: 360)
                    .overlay(alignment: .bottom) { PlayerBar().padding(.bottom, 12).environment(\.colorScheme, .dark) }
                EventList()
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .frame(maxHeight: .infinity, alignment: .top)
        .task(id: lab.scenario) { await lab.loadIfStale() }
    }
}

/// O cenário e de quem são as peças: os mesmos na Rede de bolso e na tela do Emissor.
struct LabControls: View {
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        @Bindable var lab = lab
        VStack(alignment: .trailing, spacing: 8) {
            Picker("Cenário", selection: Binding(get: { lab.scenario }, set: { lab.choose($0) })) {
                ForEach(NetworkLab.Scenario.lessons) { Text($0.title).tag($0) }
                if lab.scenario.challenge != nil {
                    Text(lab.scenario.title).tag(lab.scenario)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Picker("Peças", selection: $lab.myPieces) {
                Text("Referência").tag(false)
                Text("Minhas peças").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Rodar a rede com as peças de referência ou com as que você escreveu")
        }
    }
}

/// Quais peças são do aluno nesta execução.
struct PiecesNote: View {
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        let mine = lab.started
        HStack(spacing: 8) {
            Image(systemName: "person.crop.circle").foregroundStyle(Theme.link).accessibilityHidden(true)
            if mine.isEmpty {
                Text("Você ainda não escreveu nenhuma peça: a rede roda toda com a referência.")
            } else {
                let names = Text(mine.flatMap(\.pieces).joined(separator: ", "))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.text)
                Text("Suas: \(names). O resto é a referência.").foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 12))
        .lineLimit(1)
    }
}

/// O que o passo atual quer dizer, em uma linha de título e uma de explicação.
struct Narration: View {
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        let text = lab.loading ? nil : lab.eventText
        HStack(alignment: .center, spacing: 12) {
            Circle()
                .strokeBorder(color, lineWidth: 1.5)
                .overlay(Circle().fill(color).padding(6))
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(lab.loading ? "Rodando a simulação…" : text?.title ?? " ")
                    .font(.system(size: 13, weight: .bold))
                Text(text?.detail ?? " ")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Text("t = " + Numbers.ms(lab.clock))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .accessibilityLabel("tempo \(Numbers.ms(lab.clock))")
        }
        .padding(.horizontal, 14)
        .frame(height: 58)
        .card(radius: Theme.innerRadius)
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        guard !lab.loading, let event = lab.event else { return Theme.secondary }
        return EventTag(event: event, simulation: lab.simulation).color
    }
}

/// Início, anterior, reproduzir, próximo, o relógio e a velocidade, em vidro sobre o palco.
struct PlayerBar: View {
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        @Bindable var lab = lab
        ActionBar(spacing: 6) {
            Button { lab.go(0) } label: { Label("Voltar ao início", systemImage: "backward.end.fill") }
                .help("Voltar ao início (⌥⌘←)")
                .disabled(lab.step == 0)
            Button { lab.go(lab.step - 1) } label: { Label("Passo anterior", systemImage: "backward.frame.fill") }
                .help("Passo anterior (⌘←)")
                .disabled(lab.step == 0)
            Button { lab.togglePlay() } label: {
                Label(lab.playing ? "Pausar" : "Reproduzir", systemImage: lab.playing ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.accent)
            .help(lab.playing ? "Pausar (⌘↩)" : "Reproduzir (⌘↩)")
            Button { lab.go(lab.step + 1) } label: { Label("Próximo passo", systemImage: "forward.frame.fill") }
                .help("Próximo passo (⌘→)")
                .disabled(lab.atEnd)
            HStack(spacing: 10) {
                Picker("Velocidade", selection: $lab.speed) {
                    ForEach(NetworkLab.Speed.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .help("Velocidade da reprodução")
                Text(lab.ready ? "passo \(lab.step + 1) de \(lab.stepCount)" : "carregando…")
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .glassEffect(.regular, in: .capsule)
        }
        .buttonStyle(.glass)
        .labelStyle(.iconOnly)
        .controlSize(.large)
        .disabled(!lab.ready)
    }
}

/// A cor e o rótulo curto de um evento na lista.
struct EventTag {
    let text: String
    let color: Color

    init(event: NetEvent, simulation: Simulation?) {
        switch event.kind {
        case .app:
            (text, color) = ("app", Theme.secondary)
        case .crash:
            (text, color) = ("erro", Theme.fail)
        case .drop:
            (text, color) = ("perdido", SegmentPalette.lost)
        case .send, .arrive:
            guard let frame = event.frame.flatMap({ simulation?.frames[$0] }) else {
                (text, color) = ("?", Theme.secondary)
                return
            }
            text = frame.tcp?.retransmit == true ? frame.kindName + " ↻" : frame.kindName
            color = SegmentPalette.color(for: frame)
        }
    }
}

/// Todos os eventos do registro, em sincronia com o passo: escolher uma linha (com o mouse
/// ou com as setas) leva até ela, e a reprodução leva a seleção junto.
private struct EventList: View {
    @Environment(NetworkLab.self) private var lab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                LabelText("Eventos")
                Spacer()
                if let sim = lab.simulation {
                    Text("\(Numbers.integer(sim.events.count)) eventos · \(Numbers.ms(sim.endedAt))")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider()
            ScrollViewReader { proxy in
                List(selection: selection) {
                    if let sim = lab.simulation {
                        ForEach(sim.events.indices, id: \.self) { i in
                            EventRow(event: sim.events[i], simulation: sim)
                        }
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .disabled(lab.loading)
                .onChange(of: lab.step) { _, step in
                    // Na reprodução o passo fica no meio; escolhido à mão, a lista só rola se ele
                    // estiver fora de vista.
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                        proxy.scrollTo(step, anchor: lab.playing ? .center : nil)
                    }
                }
            }
            .frame(minHeight: 100)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .card(fill: Theme.panelRaised.opacity(0.7))
    }

    private var selection: Binding<Int?> {
        Binding(
            get: { lab.simulation == nil ? nil : lab.step },
            set: { if let step = $0 { lab.go(step) } }
        )
    }
}

private struct EventRow: View {
    let event: NetEvent
    let simulation: Simulation
    /// Na linha escolhida, com a lista em foco, o fundo é a cor de destaque: o texto fica no
    /// branco do sistema em vez das cores do tema.
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let text = simulation.text(for: event)
        let tag = EventTag(event: event, simulation: simulation)
        HStack(spacing: 12) {
            Text(Numbers.ms(event.t))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(ink(Theme.secondary))
                .frame(width: 72, alignment: .trailing)
            Text(text.route)
                .font(.system(size: 11.5))
                .foregroundStyle(ink(Theme.secondary))
                .lineLimit(1)
                .frame(width: 150, alignment: .leading)
            Text(tag.text)
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(ink(tag.color))
                .lineLimit(1)
                .frame(width: 84, alignment: .leading)
            Text(text.title)
                .font(.system(size: 12))
                .foregroundStyle(ink(event.ignored == true ? Theme.secondary : Theme.text))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func ink(_ color: Color) -> AnyShapeStyle {
        prominence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(color)
    }
}

struct ProblemBox: View {
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("A simulação não rodou", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.fail)
            Text(message).font(.system(size: 12)).foregroundStyle(Theme.secondary).textSelection(.enabled)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: Theme.fail.opacity(0.1))
    }
}
