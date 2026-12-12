import SwiftUI
import TCPCore

/// Checkpoint test panel: summary strip on top, test list on the left, and step-by-step detail
/// for the selected test on the right.
struct TestPanel: View {
    @Environment(\.appLanguage) private var lang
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
            Notice(
                symbol: "exclamationmark.triangle",
                color: Theme.fail,
                title: lang.t("The file does not compile; tests did not run.", "O arquivo não compila; os testes não rodaram.")
            ) {
                Text(error.message).font(.callout.monospaced()).textSelection(.enabled)
                if let line = error.line {
                    Button(lang.t("Go to line \(line)", "Ir para a linha \(line)")) { onReveal(line) }.buttonStyle(.link).font(.callout)
                }
            }
        } else if let failure = session.failure {
            Notice(
                symbol: "bolt.horizontal.circle",
                color: Theme.fail,
                title: lang.t("The app could not run the tests.", "O app não conseguiu rodar os testes.")
            ) {
                Text(failure).font(.callout).textSelection(.enabled)
            }
        } else if let index = session.selectedTest, let run = session.result(index) {
            TestDetail(session: session, run: run, onReveal: onReveal)
                .id(run.index)
        } else if let index = session.selectedTest, session.names.indices.contains(index) {
            EmptyState(
                symbol: "circle.dashed",
                title: session.names[index],
                text: lang.t("This test hasn't run yet. Click Test or press ⌘↩.", "Este teste ainda não rodou. Use Testar (⌘↩).")
            )
        } else {
            EmptyState(
                symbol: "play.circle",
                title: lang.t("Write the piece and run the tests", "Escreva a peça e rode os testes"),
                text: lang.t(
                    "Click Test or press ⌘↩. Each test shows, step by step, what your piece did and what was expected.",
                    "Use Testar (⌘↩). Cada teste mostra, passo a passo, o que a sua peça fez e o que se esperava dela."
                )
            )
        }
    }
}

/// Summary strip for the last run.
private struct RunSummary: View {
    let session: CheckpointSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appLanguage) private var lang

    var body: some View {
        HStack(spacing: 12) {
            status
            Spacer(minLength: 8)
            if session.allPassed {
                HStack(spacing: 8) {
                    Button { session.requestSolution() } label: { Label(lang.t("Compare", "Comparar"), systemImage: "eye") }
                        .help(lang.t("Compare with the reference piece", "Comparar com a peça de referência"))
                    if let next = session.nextCheckpoint {
                        Button { session.showNextCheckpoint() } label: { Label(lang.t("Next piece", "Próxima peça"), systemImage: "arrow.right") }
                            .buttonStyle(.borderedProminent)
                            .help(lang.t("Open \(next.title) (⌘])", "Abrir \(next.title) (⌘])"))
                    }
                }
                .transition(.opacity)
            }
        }
        .font(.body)
        .padding(.horizontal, 14)
        .frame(minHeight: 46)
        .background(session.allPassed ? Theme.pass.opacity(0.1) : .clear)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: session.allPassed)
    }

    @ViewBuilder private var status: some View {
        if session.running {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(lang.t("Testing…", "Testando…")).foregroundStyle(Theme.secondary)
            }
        } else if session.allPassed, let text = session.resultText {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.pass)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(text).fontWeight(.semibold).foregroundStyle(Theme.text)
                    Text(session.nextCheckpoint.map {
                        lang.t("Next piece: \($0.title).", "Próxima peça: \($0.title).")
                    } ?? lang.t("Your stack is complete.", "A pilha está completa."))
                        .font(.callout)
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
            Text(lang.t("\(session.total) tests, not run yet.", "\(session.total) testes, ainda sem rodar."))
                .foregroundStyle(Theme.secondary)
        }
    }
}

private struct TestList: View {
    @Bindable var session: CheckpointSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appLanguage) private var lang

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
            .accessibilityLabel(lang.t("Tests", "Testes"))
            .onChange(of: session.selectedTest) { _, i in
                guard let i else { return }
                withAnimation(reduceMotion ? nil : .smooth) { proxy.scrollTo(i) }
            }
        }
    }
}

private struct TestRow: View {
    @Environment(\.appLanguage) private var lang
    let name: String
    let outcome: TestResult.Outcome?
    let dimmed: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            symbol.frame(width: 14)
            Text(name)
                .font(.body)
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
        case .passed: lang.t("passed", "passou")
        case .failed: lang.t("failed", "falhou")
        case .timedOut: lang.t("timed out", "passou do tempo")
        case nil: lang.t("not run", "não rodou")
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

/// Selected test: tape visualization (for Reassembler), steps, and console.log output.
private struct TestDetail: View {
    let session: CheckpointSession
    let run: TestResult
    let onReveal: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appLanguage) private var lang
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
                            Notice(
                                symbol: "hourglass",
                                color: Theme.warn,
                                title: lang.t(
                                    "Exceeded \(Int(NetworkRunner.testTimeLimit)) s and was interrupted.",
                                    "Passou de \(Int(NetworkRunner.testTimeLimit)) s e foi interrompido."
                                )
                            ) {
                                Text(lang.t(
                                    "Probable infinite loop: check the exit conditions of your `while` and `for` loops.",
                                    "Provável laço sem fim: confira as condições de parada dos seus `while` e `for`."
                                ))
                                    .font(.callout)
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
                .accessibilityLabel(lang.t("Test steps", "Passos do teste"))
                .onAppear { scroll(proxy) }
                .onChange(of: session.selectedStep) { _, _ in scroll(proxy) }
            }
        }
    }

    /// Tape step: the selected step, or the latest `insert` before it.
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
                Text(line).font(.subheadline.monospaced()).foregroundStyle(Theme.secondary).textSelection(.enabled)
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
    @Environment(\.appLanguage) private var lang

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
        .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(step.label)
        .accessibilityValue(spokenState)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityActions {
            if let at = step.at {
                Button(lang.t("Go to line \(at.line)", "Ir para a linha \(at.line)")) { onReveal(at.line) }
            }
        }
    }

    private var spokenState: String {
        if let error = step.error { return lang.t("exception: \(error)", "exceção: \(error)") }
        if !step.ok {
            return lang.t(
                "failed. Expected \(step.expected ?? ""), got \(step.actual ?? "")",
                "falhou. Esperado \(step.expected ?? ""), obtido \(step.actual ?? "")"
            )
        }
        if step.kind == .action { return lang.t("action", "ação") }
        return step.actual.map { lang.t("passed, \($0)", "passou, \($0)") } ?? lang.t("passed", "passou")
    }

    @ViewBuilder private var icon: some View {
        if !step.ok {
            Image(systemName: "xmark").foregroundStyle(Theme.fail).font(.caption.bold())
        } else if step.kind == .check {
            Image(systemName: "checkmark").foregroundStyle(Theme.pass).font(.caption.bold())
        } else {
            Image(systemName: "arrow.forward").foregroundStyle(Theme.tertiary).font(.caption.weight(.semibold))
        }
    }

    @ViewBuilder private var failure: some View {
        if let error = step.error {
            VStack(alignment: .leading, spacing: 4) {
                Text(error).font(.system(size: size, design: .monospaced)).foregroundStyle(Theme.fail).textSelection(.enabled)
                if let at = step.at {
                    Button(lang.t("Go to line \(at.line) of \(at.file).ts", "Ir para a linha \(at.line) de \(at.file).ts")) { onReveal(at.line) }
                        .buttonStyle(.link)
                        .font(.callout)
                }
            }
        } else {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow {
                    LabelText(lang.t("expected", "esperado"))
                    value(step.expected ?? "", color: Theme.pass)
                }
                GridRow {
                    LabelText(lang.t("actual", "obtido"))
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

/// Banner with symbol and title when there is no step list to display.
private struct Notice<Content: View>: View {
    let symbol: String
    let color: Color
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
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
