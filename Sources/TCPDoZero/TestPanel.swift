import SwiftUI
import TCPCore

/// Os testes do checkpoint: o resultado da rodada numa faixa em cima, a lista à esquerda e o
/// teste escolhido, passo a passo, à direita.
struct TestPanel: View {
    let session: CheckpointSession
    let onReveal: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            RunSummary(session: session)
            Divider().overlay(Theme.hairline)
            HStack(spacing: 0) {
                TestList(session: session)
                    .frame(width: 270)
                Divider().overlay(Theme.hairline)
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if let error = session.compileError {
            Notice(symbol: "exclamationmark.triangle", color: Theme.fail, title: "O arquivo não compila; os testes não rodaram.") {
                Text(error.message).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                if let line = error.line {
                    Button("Ir para a linha \(line)") { onReveal(line) }.buttonStyle(.link).font(.system(size: 12))
                }
            }
        } else if let failure = session.failure {
            Notice(symbol: "bolt.horizontal.circle", color: Theme.fail, title: "O app não conseguiu rodar os testes.") {
                Text(failure).font(.system(size: 12)).textSelection(.enabled)
            }
        } else if let index = session.selectedTest, let run = session.result(index) {
            TestDetail(session: session, run: run, onReveal: onReveal)
                .id(run.index)
        } else if let index = session.selectedTest, session.names.indices.contains(index) {
            ContentUnavailableView {
                Label(session.names[index], systemImage: "circle.dashed")
            } description: {
                Text("Este teste ainda não rodou. Use Testar (⌘↩).")
            }
        } else {
            ContentUnavailableView {
                Label("Escreva a peça e rode os testes", systemImage: "play.circle")
            } description: {
                Text("Use Testar (⌘↩). Cada teste mostra, passo a passo, o que a sua peça fez e o que se esperava dela.")
            }
        }
    }
}

/// O resultado da última rodada. Fica numa faixa acima da lista, e não flutuando sobre ela,
/// para nunca cobrir os últimos testes.
private struct RunSummary: View {
    let session: CheckpointSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            status
            Spacer(minLength: 8)
            if session.allPassed {
                ActionBar(spacing: 8) {
                    Button { session.requestSolution() } label: { Label("Comparar", systemImage: "eye") }
                        .buttonStyle(.glass)
                        .help("Comparar com a peça de referência")
                        .glassEffectTransition(.materialize)
                    if let next = session.nextCheckpoint {
                        Button { session.showNextCheckpoint() } label: { Label("Próxima peça", systemImage: "arrow.right") }
                            .buttonStyle(.glassProminent)
                            .tint(Theme.accent)
                            .help("Abrir \(next.title) (⌘])")
                            .glassEffectTransition(.materialize)
                    }
                }
                .transition(.opacity)
            }
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 14)
        .frame(minHeight: 46)
        .background(session.allPassed ? Theme.pass.opacity(0.1) : .clear)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: session.allPassed)
    }

    @ViewBuilder private var status: some View {
        if session.running {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Testando…").foregroundStyle(Theme.secondary)
            }
        } else if session.allPassed, let text = session.resultText {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.pass)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(text).fontWeight(.semibold).foregroundStyle(Theme.text)
                    Text(session.nextCheckpoint.map { "Próxima peça: \($0.title)." } ?? "A pilha está completa.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        } else if let text = session.resultText {
            HStack(spacing: 8) {
                if session.compileError != nil || session.failure != nil {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.fail).accessibilityHidden(true)
                } else {
                    ProgressView(value: Double(session.passedCount), total: Double(max(session.total, 1)))
                        .tint(Theme.warn)
                        .frame(width: 80)
                        .accessibilityHidden(true)
                }
                Text(text).foregroundStyle(Theme.text).contentTransition(.numericText())
            }
        } else if session.total > 0 {
            Text("\(session.total) testes, ainda sem rodar.").foregroundStyle(Theme.secondary)
        }
    }
}

private struct TestList: View {
    @Bindable var session: CheckpointSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: $session.selectedTest) {
                ForEach(Array(session.names.enumerated()), id: \.offset) { i, name in
                    TestRow(name: name, outcome: session.result(i)?.outcome, dimmed: session.running)
                        .tag(i)
                        .id(i)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .accessibilityLabel("Testes")
            .onChange(of: session.selectedTest) { _, i in
                guard let i else { return }
                withAnimation(reduceMotion ? nil : .smooth) { proxy.scrollTo(i) }
            }
        }
    }
}

private struct TestRow: View {
    let name: String
    let outcome: TestResult.Outcome?
    let dimmed: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            symbol.frame(width: 14)
            Text(name)
                .font(.system(size: 12.5))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .opacity(dimmed ? 0.55 : 1)
        .padding(.vertical, 2)
        .help(name)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name), \(state)")
    }

    private var state: String {
        switch outcome {
        case .passed: "passou"
        case .failed: "falhou"
        case .timedOut: "passou do tempo"
        case nil: "não rodou"
        }
    }

    @ViewBuilder private var symbol: some View {
        switch outcome {
        case .passed: Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.pass)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.fail)
        case .timedOut: Image(systemName: "hourglass.circle.fill").foregroundStyle(Theme.warn)
        case nil: Image(systemName: "circle.dashed").foregroundStyle(Theme.tertiary)
        }
    }
}

/// O teste escolhido: a fita (no Reassembler), os passos e o que a peça imprimiu. As setas
/// percorrem os passos.
private struct TestDetail: View {
    let session: CheckpointSession
    let run: TestResult
    let onReveal: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var stepsFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if session.checkpoint.view == .tape, let step = tapeStep {
                TapeView(run: run, upTo: step)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                Divider().overlay(Theme.hairline)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        if run.outcome == .timedOut {
                            Notice(symbol: "hourglass", color: Theme.warn, title: "Passou de \(Int(NetworkRunner.testTimeLimit)) s e foi interrompido.") {
                                Text("Provável laço sem fim: confira as condições de parada dos seus `while` e `for`.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.secondary)
                            }
                        }
                        ForEach(Array(run.steps.enumerated()), id: \.offset) { i, step in
                            StepRow(step: step, selected: session.selectedStep == i, onReveal: onReveal)
                                .id(i)
                                .contentShape(Rectangle())
                                .onTapGesture { select(i) }
                                .accessibilityAction { select(i) }
                        }
                        if !run.logs.isEmpty { logs }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .focusable()
                .focused($stepsFocused)
                .onMoveCommand { direction in
                    switch direction {
                    case .up: move(by: -1)
                    case .down: move(by: 1)
                    default: break
                    }
                }
                .accessibilityLabel("Passos do teste")
                .onAppear { scroll(proxy) }
                .onChange(of: session.selectedStep) { _, _ in scroll(proxy) }
            }
        }
    }

    /// O passo da fita: o escolhido, ou o último `insert` antes dele.
    private var tapeStep: Int? {
        let upTo = min(session.selectedStep ?? run.steps.count - 1, run.steps.count - 1)
        guard upTo >= 0 else { return nil }
        return run.steps[...upTo].lastIndex { $0.ref != nil || $0.snap != nil }
    }

    private func select(_ step: Int) {
        session.selectedStep = step
        stepsFocused = true
    }

    private func move(by delta: Int) {
        guard !run.steps.isEmpty else { return }
        let current = session.selectedStep ?? (delta > 0 ? -1 : run.steps.count)
        session.selectedStep = min(max(current + delta, 0), run.steps.count - 1)
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        guard let i = session.selectedStep else { return }
        withAnimation(reduceMotion ? nil : .smooth) { proxy.scrollTo(i, anchor: .center) }
    }

    private var logs: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabelText("console.log")
            ForEach(Array(run.logs.enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.secondary).textSelection(.enabled)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: Theme.innerRadius)
        .padding(.top, 10)
    }
}

private struct StepRow: View {
    let step: TestStep
    let selected: Bool
    let onReveal: (Int) -> Void
    @Environment(\.textScale) private var scale

    private var size: CGFloat { 12 * scale }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                icon.frame(width: 14)
                Text(step.label)
                    .font(.system(size: size, design: .monospaced))
                    .foregroundStyle(step.kind == .action ? Theme.text : Theme.prose)
                    .lineLimit(2)
                Spacer(minLength: 8)
                if step.kind == .check, step.ok, let actual = step.actual {
                    Text(actual)
                        .font(.system(size: size, design: .monospaced))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            if !step.ok { failure.padding(.leading, 22) }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        // A linha tem um botão e texto selecionável dentro: o VoiceOver recebe tudo como um
        // elemento só, com o botão virando uma ação.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(step.label)
        .accessibilityValue(spokenState)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityActions {
            if let at = step.at {
                Button("Ir para a linha \(at.line)") { onReveal(at.line) }
            }
        }
    }

    private var spokenState: String {
        if let error = step.error { return "exceção: \(error)" }
        if !step.ok { return "falhou. Esperado \(step.expected ?? ""), obtido \(step.actual ?? "")" }
        if step.kind == .action { return "ação" }
        return step.actual.map { "passou, \($0)" } ?? "passou"
    }

    @ViewBuilder private var icon: some View {
        if !step.ok {
            Image(systemName: "xmark").foregroundStyle(Theme.fail).font(.system(size: 10, weight: .bold))
        } else if step.kind == .check {
            Image(systemName: "checkmark").foregroundStyle(Theme.pass).font(.system(size: 10, weight: .bold))
        } else {
            Image(systemName: "arrow.forward").foregroundStyle(Theme.tertiary).font(.system(size: 10, weight: .semibold))
        }
    }

    @ViewBuilder private var failure: some View {
        if let error = step.error {
            VStack(alignment: .leading, spacing: 4) {
                Text(error).font(.system(size: size, design: .monospaced)).foregroundStyle(Theme.fail).textSelection(.enabled)
                if let at = step.at {
                    Button("Ir para a linha \(at.line) de \(at.file).ts") { onReveal(at.line) }
                        .buttonStyle(.link)
                        .font(.system(size: 12))
                }
            }
        } else {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow {
                    LabelText("esperado")
                    value(step.expected ?? "", color: Theme.pass)
                }
                GridRow {
                    LabelText("obtido")
                    value(step.actual ?? "", color: Theme.fail)
                }
            }
        }
    }

    private func value(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: size, design: .monospaced))
            .foregroundStyle(color)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Um aviso com ícone e título, para quando não há passo a passo para mostrar.
private struct Notice<Content: View>: View {
    let symbol: String
    let color: Color
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.text)
                content
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .card(radius: Theme.innerRadius, fill: color.opacity(0.08))
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
