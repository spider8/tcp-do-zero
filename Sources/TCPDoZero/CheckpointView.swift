import AppKit
import SwiftUI
import TCPCore

/// Um checkpoint: o editor em cima e, embaixo, os testes com o passo a passo de cada um.
/// O enunciado e as dicas ficam no painel da direita.
struct CheckpointView: View {
    @Bindable var session: CheckpointSession
    @State private var revealLine: LineReveal?

    var body: some View {
        VStack(spacing: 0) {
            CheckpointHeader(session: session)
            Divider().overlay(Theme.hairline)
            VSplitView {
                CodeEditor(text: $session.code, marks: session.marks, revealLine: revealLine) { session.runTests() }
                    .frame(minHeight: 160, idealHeight: 380)
                    .background(Theme.panel.opacity(0.5))
                TestPanel(session: session) { revealLine = LineReveal(line: $0) }
                    .frame(minHeight: 220, idealHeight: 320)
            }
        }
        .toolbar { actions }
        .focusedSceneValue(\.checkpoint, session)
        .task { await session.loadNames() }
        .onChange(of: session.resultText) { _, text in
            if let text { AccessibilityNotification.Announcement(text).post() }
        }
        .confirmationDialog("Ver a solução antes de terminar?", isPresented: $session.confirmingSolution) {
            Button("Ver a solução") { session.openSolution() }
            Button("Continuar tentando", role: .cancel) {}
        } message: {
            Text("Ela continua aqui depois. Uma dica costuma bastar para destravar.")
        }
        .confirmationDialog("Restaurar o código inicial?", isPresented: $session.confirmingReset) {
            Button("Restaurar", role: .destructive) { session.resetToStarter() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O seu código dá lugar ao esqueleto do checkpoint.")
        }
        .sheet(isPresented: $session.showingSolution) {
            SolutionSheet(session: session)
        }
    }

    // Os atalhos ficam no menu Checkpoint (CheckpointCommands), que chama as mesmas ações.
    @ToolbarContentBuilder
    private var actions: some ToolbarContent {
        ToolbarSpacer(.flexible, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            Button { session.showPreviousCheckpoint() } label: {
                Label("Checkpoint anterior", systemImage: "chevron.left")
            }
            .disabled(session.previousCheckpoint == nil)
            .help(session.previousCheckpoint.map { "Checkpoint anterior: \($0.title) (⌘[)" } ?? "Este é o primeiro checkpoint")
            Button { session.showNextCheckpoint() } label: {
                Label("Próximo checkpoint", systemImage: "chevron.right")
            }
            .disabled(session.nextCheckpoint == nil)
            .help(session.nextCheckpoint.map { "Próximo checkpoint: \($0.title) (⌘])" } ?? "Este é o último checkpoint")
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            Button { session.requestReset() } label: {
                Label("Restaurar o código inicial", systemImage: "arrow.counterclockwise")
            }
            .disabled(!session.canReset)
            .help("Restaurar o código inicial")
            Button { session.requestSolution() } label: {
                Label("Mostrar a solução", systemImage: "eye")
            }
            .help("Mostrar a peça de referência")
            Button { session.openInNetwork() } label: {
                Label("Ver na rede", systemImage: "point.3.connected.trianglepath.dotted")
            }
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
            .accessibilityLabel("Testar")
            .help("Rodar todos os testes (⌘↩)")
        }
    }
}

private struct CheckpointHeader: View {
    @Environment(AppModel.self) private var app
    let session: CheckpointSession

    var body: some View {
        let checkpoint = session.checkpoint
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                LabelText(eyebrow, color: Theme.link)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(checkpoint.title).font(Theme.screenTitle).foregroundStyle(Theme.text)
                    Text(checkpoint.concept)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                        .help(checkpoint.concept)
                }
            }
            Spacer(minLength: 12)
            status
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

private struct SolutionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.textScale) private var scale
    let session: CheckpointSession

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                LabelText("Peça de referência")
                Text(session.checkpoint.title).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.text)
            }
            ScrollView {
                Text(CodePalette.attributed(session.checkpoint.solution, size: 12.5 * scale))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            .card(radius: Theme.innerRadius, fill: Theme.panel)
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
