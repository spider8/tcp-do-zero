import AppKit
import SwiftUI
import TCPCore

/// Um checkpoint: o editor em cima e, embaixo, os testes com o passo a passo de cada um.
/// O enunciado e as dicas ficam no painel da direita.
struct CheckpointView: View {
    @Environment(AppModel.self) private var app
    @Bindable var session: CheckpointSession
    @State private var revealLine: LineReveal?
    @State private var confirmReset = false

    var body: some View {
        VStack(spacing: 0) {
            CheckpointHeader(session: session) { app.route = .checkpoint($0.id) }
            Divider().overlay(Theme.hairline)
            VSplitView {
                CodeEditor(text: $session.code, marks: session.marks, revealLine: revealLine) { session.runTests() }
                    .frame(minHeight: 160, idealHeight: 380)
                    .background(Theme.panel.opacity(0.5))
                TestPanel(session: session) { revealLine = LineReveal(line: $0) }
                    .frame(minHeight: 220, idealHeight: 320)
                    .safeAreaInset(edge: .bottom) {
                        if session.allPassed {
                            SolvedBar(session: session, onSolution: session.requestSolution)
                                .padding(12)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(.smooth(duration: 0.25), value: session.allPassed)
            }
        }
        .toolbar { actions }
        .task { await session.loadNames() }
        .overlay(alignment: .top) {
            if session.justSolved {
                SolvedToast().padding(.top, 12).transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.25), value: session.justSolved)
        .task(id: session.justSolved) {
            guard session.justSolved else { return }
            try? await Task.sleep(for: .seconds(3))
            session.dismissSolvedBanner()
        }
        .confirmationDialog("Ver a solução antes de terminar?", isPresented: $session.confirmingSolution) {
            Button("Ver a solução") { session.openSolution() }
            Button("Continuar tentando", role: .cancel) {}
        } message: {
            Text("Ela continua aqui depois. Uma dica costuma bastar para destravar.")
        }
        .confirmationDialog("Restaurar o código inicial?", isPresented: $confirmReset) {
            Button("Restaurar", role: .destructive) { session.resetToStarter() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O seu código dá lugar ao esqueleto do checkpoint.")
        }
        .sheet(isPresented: $session.showingSolution) {
            SolutionSheet(session: session)
        }
    }

    @ToolbarContentBuilder
    private var actions: some ToolbarContent {
        ToolbarSpacer(.flexible, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            Button { confirmReset = true } label: { Label("Restaurar", systemImage: "arrow.counterclockwise") }
                .help("Restaurar o código inicial")
                .disabled(session.code == session.checkpoint.starter)
            Button { session.requestSolution() } label: { Label("Solução", systemImage: "eye") }
                .help("Ver a peça de referência")
            Button { openInNetwork() } label: { Label("Ver na rede", systemImage: "point.3.connected.trianglepath.dotted") }
                .help("Rodar a Rede de bolso com as suas peças")
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button { session.runTests() } label: {
                HStack(spacing: 6) {
                    Label("Testar", systemImage: "play.fill").labelStyle(.titleAndIcon)
                    KeyHint(keys: "⌘↩")
                }
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.accent)
            .keyboardShortcut(.return, modifiers: .command)
            .help("Rodar todos os testes (⌘↩)")
        }
    }

    private func openInNetwork() {
        app.lab.myPieces = true
        app.route = .network
    }
}

private struct CheckpointHeader: View {
    @Environment(AppModel.self) private var app
    let session: CheckpointSession
    let onGo: (Checkpoint) -> Void

    var body: some View {
        let checkpoint = session.checkpoint
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                LabelText(eyebrow, color: Theme.link)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(checkpoint.title).font(Theme.screenTitle)
                    Text(checkpoint.concept).font(.system(size: 13)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            status
            ActionBar(spacing: 4) {
                Button { session.previousCheckpoint.map(onGo) } label: { Image(systemName: "chevron.left") }
                    .disabled(session.previousCheckpoint == nil)
                    .help(session.previousCheckpoint.map { "Anterior: \($0.title)" } ?? "Este é o primeiro checkpoint")
                Button { session.nextCheckpoint.map(onGo) } label: { Image(systemName: "chevron.right") }
                    .disabled(session.nextCheckpoint == nil)
                    .help(session.nextCheckpoint.map { "Próximo: \($0.title)" } ?? "Este é o último checkpoint")
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var eyebrow: String {
        let all = app.book.checkpoints
        let n = (all.firstIndex { $0.id == session.checkpoint.id } ?? 0) + 1
        return "Checkpoint \(session.checkpoint.number) · \(session.checkpoint.fileName) · \(n) de \(all.count)"
    }

    @ViewBuilder private var status: some View {
        let saved = session.progress
        if session.running {
            Pill(text: "Testando", color: Theme.secondary, symbol: "circle.dotted")
        } else if session.compileError != nil {
            Pill(text: "Não compila", color: Theme.fail, symbol: "exclamationmark.triangle.fill")
        } else if session.allPassed || (!session.finishedOnce && saved.solved) {
            Pill(text: "Resolvido", color: Theme.pass, symbol: "checkmark")
        } else if session.finishedOnce, session.total > 0 {
            Pill(text: "\(session.passedCount) de \(session.total) testes", color: Theme.warn)
        } else if saved.total > 0 {
            Pill(text: "\(saved.passed) de \(saved.total) testes", color: Theme.warn)
        } else if session.total > 0 {
            Pill(text: "\(session.total) testes", color: Theme.secondary)
        }
    }
}

/// Faixa sobre os testes quando todos passam.
private struct SolvedBar: View {
    @Environment(AppModel.self) private var app
    let session: CheckpointSession
    let onSolution: () -> Void

    var body: some View {
        ActionBar(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.pass)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Todos os \(session.total) testes passaram.").font(.system(size: 13, weight: .semibold))
                    Text(session.nextCheckpoint.map { "Próxima peça: \($0.title)." } ?? "A pilha está completa.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(.regular.tint(Theme.pass.opacity(0.18)), in: .capsule)
            Spacer(minLength: 0)
            Button { onSolution() } label: { Label("Comparar", systemImage: "eye") }
                .buttonStyle(.glass)
            if let next = session.nextCheckpoint {
                Button { app.route = .checkpoint(next.id) } label: { Label("Próxima peça", systemImage: "arrow.right") }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.accent)
            }
        }
        .controlSize(.regular)
    }
}

private struct SolvedToast: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.pass)
            Text("Peça pronta.").fontWeight(.semibold)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular.tint(Theme.pass.opacity(0.2)), in: .capsule)
    }
}

private struct SolutionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let session: CheckpointSession

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                LabelText("Peça de referência")
                Text(session.checkpoint.title).font(.system(size: 18, weight: .semibold))
            }
            ScrollView {
                Text(CodePalette.attributed(session.checkpoint.solution, size: 12.5))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
            .frame(minHeight: 280)
            HStack {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(session.checkpoint.solution, forType: .string)
                } label: { Label("Copiar", systemImage: "doc.on.doc") }
                Spacer()
                ActionBar {
                    Button("Fechar") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button("Carregar no editor") {
                        session.loadSolution()
                        dismiss()
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.accent)
                    .keyboardShortcut(.defaultAction)
                    .help("Troca o seu código pela referência")
                }
            }
            .buttonStyle(.glass)
        }
        .padding(20)
        .frame(width: 680, height: 560)
    }
}
