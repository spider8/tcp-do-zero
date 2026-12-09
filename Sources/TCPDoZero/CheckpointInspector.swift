import SwiftUI
import TCPCore

/// O painel da direita num checkpoint: a leitura (o porquê da peça) ou o enunciado (o
/// contrato), as peças que o arquivo define e as dicas, abertas uma de cada vez.
struct CheckpointInspector: View {
    let session: CheckpointSession
    @AppStorage("checkpointPanel") private var panel = Panel.reading
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Panel: String {
        case reading, contract
    }

    var body: some View {
        let checkpoint = session.checkpoint
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let reading = checkpoint.reading {
                        Picker("Painel", selection: $panel) {
                            Text("Leitura").tag(Panel.reading)
                            Text("Enunciado").tag(Panel.contract)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        if panel == .reading {
                            VStack(alignment: .leading, spacing: 10) {
                                LabelText("Checkpoint \(checkpoint.number)")
                                Text(reading.title).font(.system(size: 20, weight: .bold))
                                MarkdownText(text: reading.text, size: 13.5)
                                RulesBox(rules: reading.rules)
                            }
                        } else {
                            contract(checkpoint)
                        }
                    } else {
                        contract(checkpoint)
                    }
                    hints
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .onChange(of: session.progress.hintsShown) { _, shown in
                guard shown > 0 else { return }
                withAnimation(motion) { proxy.scrollTo(hintID(shown - 1), anchor: .bottom) }
            }
        }
    }

    private func contract(_ checkpoint: Checkpoint) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                LabelText("Enunciado")
                MarkdownText(text: checkpoint.summary, size: 13.5)
            }
            VStack(alignment: .leading, spacing: 8) {
                LabelText("O seu arquivo define")
                FlowChips(items: checkpoint.pieces)
                Text("O resto da pilha nos testes é a referência: só as suas peças entram no lugar.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var hints: some View {
        let hints = session.checkpoint.hints
        let shown = min(session.progress.hintsShown, hints.count)
        return VStack(alignment: .leading, spacing: 8) {
            LabelText("Dicas")
            ForEach(0..<shown, id: \.self) { i in
                VStack(alignment: .leading, spacing: 4) {
                    LabelText("Dica \(i + 1)", color: Theme.warn)
                    MarkdownText(text: hints[i], size: 13)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: Theme.innerRadius, fill: Theme.warn.opacity(0.08))
                .id(hintID(i))
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
            HStack(spacing: 10) {
                if shown < hints.count {
                    Button { withAnimation(motion) { session.showNextHint() } } label: {
                        Label(shown == 0 ? "Mostrar uma dica" : "Mais uma dica", systemImage: "lightbulb")
                    }
                    .buttonStyle(.glass)
                    Text("\(shown + 1) de \(hints.count)").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                } else {
                    Button { session.requestSolution() } label: { Label("Ver a solução", systemImage: "eye") }
                        .buttonStyle(.glass)
                }
                Spacer()
                if shown > 0 {
                    Button("Esconder as dicas") { withAnimation(motion) { session.hideHints() } }
                        .buttonStyle(.link)
                        .font(.system(size: 12))
                }
            }
            .controlSize(.small)
        }
    }

    private var motion: Animation? { reduceMotion ? nil : .smooth }

    private func hintID(_ index: Int) -> String { "hint-\(index)" }
}

private struct FlowChips: View {
    let items: [String]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(TokenPalette.type)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Theme.inlineCode, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
    }
}
