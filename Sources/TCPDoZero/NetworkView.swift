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
            if let problem = lab.problem {
                ProblemBox(message: problem)
            } else {
                Narration()
                TopologyView()
                    .frame(height: 360)
                    .overlay(alignment: .bottom) { PlayerBar().padding(.bottom, 12) }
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
            Image(systemName: "person.crop.circle").foregroundStyle(Theme.link)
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
        HStack(alignment: .center, spacing: 12) {
            Circle()
                .strokeBorder(color, lineWidth: 1.5)
                .overlay(Circle().fill(color).padding(6))
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(lab.eventText?.title ?? " ").font(.system(size: 13, weight: .bold))
                Text(lab.eventText?.detail ?? " ")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Text("t = " + Numbers.ms(lab.clock))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .frame(height: 58)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous).strokeBorder(Theme.hairline))
    }

    private var color: Color {
        guard let event = lab.event else { return Theme.secondary }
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
                .disabled(lab.step == 0)
            Button { lab.go(lab.step - 1) } label: { Label("Passo anterior", systemImage: "backward.frame.fill") }
                .disabled(lab.step == 0)
            Button { lab.togglePlay() } label: {
                Label(lab.playing ? "Pausar" : "Reproduzir", systemImage: lab.playing ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.accent)
            .help(lab.playing ? "Pausar (⌘↩)" : "Reproduzir (⌘↩)")
            Button { lab.go(lab.step + 1) } label: { Label("Próximo passo", systemImage: "forward.frame.fill") }
                .disabled(lab.atEnd)
            HStack(spacing: 10) {
                Picker("Velocidade", selection: $lab.speed) {
                    ForEach(NetworkLab.Speed.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                Text("passo \(lab.step + 1) de \(lab.stepCount)")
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
    }
}

/// A cor e o rótulo curto de um evento na lista.
struct EventTag {
    let text: String
    let color: Color

    init(event: NetEvent, simulation: Simulation?) {
        switch event.kind {
        case .app:
            text = "app"
            color = Theme.secondary
        case .crash:
            text = "erro"
            color = Theme.fail
        case .drop:
            text = "perdido"
            color = SegmentPalette.lost
        case .send, .arrive:
            let frame = event.frame.flatMap { simulation?.frames[$0] }
            text = frame.map { $0.arp != nil ? "ARP" : $0.tcp.map { $0.flags.joined(separator: "+") } ?? $0.type } ?? "?"
            if frame?.tcp?.retransmit == true {
                color = SegmentPalette.retransmit
            } else {
                color = frame.map { SegmentPalette.color($0.tag) } ?? Theme.secondary
            }
        }
    }
}

/// Todos os eventos do registro; o atual fica marcado e um clique leva até ele.
private struct EventList: View {
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                LabelText("Eventos")
                Spacer()
                if let sim = lab.simulation {
                    Text("\(sim.events.count) eventos · \(Numbers.ms(sim.endedAt))")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider().overlay(Theme.hairline)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if let sim = lab.simulation {
                            ForEach(Array(sim.events.enumerated()), id: \.offset) { i, event in
                                EventRow(index: i, event: event, simulation: sim, current: i == lab.step) { lab.go(i) }
                                    .id(i)
                            }
                        }
                    }
                    .padding(6)
                }
                .frame(minHeight: 100)
                .onChange(of: lab.step) { _, step in
                    withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(step, anchor: .center) }
                }
            }
        }
        .background(Theme.panelRaised.opacity(0.7), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.hairline))
    }
}

private struct EventRow: View {
    let index: Int
    let event: NetEvent
    let simulation: Simulation
    let current: Bool
    let select: () -> Void

    var body: some View {
        let text = simulation.text(for: event)
        let tag = EventTag(event: event, simulation: simulation)
        Button(action: select) {
            HStack(spacing: 12) {
                Text(Numbers.ms(event.t))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.tertiary)
                    .frame(width: 72, alignment: .trailing)
                Text(text.route)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .frame(width: 150, alignment: .leading)
                Text(tag.text)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(tag.color)
                    .lineLimit(1)
                    .frame(width: 76, alignment: .leading)
                Text(text.title)
                    .font(.system(size: 12))
                    .foregroundStyle(event.ignored == true ? Theme.tertiary : Theme.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(current ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        .glassEffect(.regular.tint(Theme.fail.opacity(0.12)), in: .rect(cornerRadius: Theme.cardRadius))
    }
}
