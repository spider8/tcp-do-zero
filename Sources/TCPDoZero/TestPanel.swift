import SwiftUI
import TCPCore

/// Os testes do checkpoint: a lista à esquerda, o teste escolhido passo a passo à direita.
struct TestPanel: View {
    let session: CheckpointSession
    let onReveal: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            TestList(session: session)
                .frame(width: 270)
            Divider().overlay(Theme.hairline)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            Notice(symbol: "bolt.horizontal.circle", color: Theme.fail, title: "Os testes não rodaram.") {
                Text(failure).font(.system(size: 12)).textSelection(.enabled)
            }
        } else if let index = session.selectedTest, let run = session.result(index) {
            TestDetail(session: session, run: run, onReveal: onReveal)
                .id(run.index)
        } else if let index = session.selectedTest, session.names.indices.contains(index) {
            Notice(symbol: "play.circle", color: Theme.link, title: session.names[index]) {
                Text("Este teste ainda não rodou. Use Testar ou ⌘↩ no editor.").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
        } else {
            Notice(symbol: "info.circle", color: Theme.link, title: "Escreva a peça e rode os testes.") {
                Text("Use Testar ou ⌘↩ no editor. Cada teste mostra, passo a passo, o que a sua peça fez e o que se esperava dela.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
            }
        }
    }
}

private struct TestList: View {
    let session: CheckpointSession

    var body: some View {
        VStack(spacing: 0) {
            summary
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            Divider().overlay(Theme.hairline)
            ScrollViewReader { proxy in
                List(selection: Binding(get: { session.selectedTest }, set: { session.selectedTest = $0 })) {
                    ForEach(Array(session.names.enumerated()), id: \.offset) { i, name in
                        row(i, name).tag(i).id(i)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .onChange(of: session.selectedTest) { _, i in
                    guard let i else { return }
                    withAnimation(.smooth) { proxy.scrollTo(i) }
                }
            }
        }
    }

    private var summary: some View {
        HStack(spacing: 10) {
            ProgressView(value: Double(session.passedCount), total: Double(max(session.total, 1)))
                .tint(session.allPassed ? Theme.pass : Theme.warn)
                .frame(width: 80)
            Text(session.finishedOnce && !session.results.isEmpty ? "\(session.passedCount) de \(session.total)" : "\(session.total) testes")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.secondary)
                .contentTransition(.numericText())
            Spacer()
            if session.running { ProgressView().controlSize(.small) }
        }
    }

    private func row(_ i: Int, _ name: String) -> some View {
        HStack(spacing: 8) {
            icon(session.result(i))
                .frame(width: 14)
            Text(name)
                .font(.system(size: 12.5))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .opacity(session.running ? 0.55 : 1)
        .padding(.vertical, 2)
    }

    @ViewBuilder private func icon(_ run: TestResult?) -> some View {
        switch run?.outcome {
        case .passed: Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.pass)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.fail)
        case .timedOut: Image(systemName: "hourglass.circle.fill").foregroundStyle(Theme.warn)
        case nil: Image(systemName: "circle").foregroundStyle(Theme.tertiary)
        }
    }
}

/// O teste escolhido: a fita (no Reassembler), os passos e o que a peça imprimiu.
private struct TestDetail: View {
    let session: CheckpointSession
    let run: TestResult
    let onReveal: (Int) -> Void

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
                                .onTapGesture { session.selectedStep = i }
                        }
                        if !run.logs.isEmpty { logs }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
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

    private func scroll(_ proxy: ScrollViewProxy) {
        guard let i = session.selectedStep else { return }
        withAnimation(.smooth) { proxy.scrollTo(i, anchor: .center) }
    }

    private var logs: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabelText("console.log", color: Theme.tertiary)
            ForEach(Array(run.logs.enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.secondary).textSelection(.enabled)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        .padding(.top, 10)
    }
}

private struct StepRow: View {
    let step: TestStep
    let selected: Bool
    let onReveal: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                icon.frame(width: 14)
                Text(step.label)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(step.kind == .action ? Theme.text : Theme.prose)
                    .lineLimit(2)
                Spacer(minLength: 8)
                if step.kind == .check, step.ok, let actual = step.actual {
                    Text(actual)
                        .font(.system(size: 12, design: .monospaced))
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
                Text(error).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.fail).textSelection(.enabled)
                if let at = step.at {
                    Button("Ir para a linha \(at.line) de \(at.file).ts") { onReveal(at.line) }
                        .buttonStyle(.link)
                        .font(.system(size: 12))
                }
            }
        } else {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow {
                    LabelText("esperado", color: Theme.tertiary)
                    value(step.expected ?? "", color: Theme.pass)
                }
                GridRow {
                    LabelText("obtido", color: Theme.tertiary)
                    value(step.actual ?? "", color: Theme.fail)
                }
            }
        }
    }

    private func value(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(color)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Um aviso com ícone e título, para os estados sem teste para mostrar.
struct Notice<Content: View>: View {
    let symbol: String
    let color: Color
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                content
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
