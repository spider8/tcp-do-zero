import AppKit
import SwiftUI
import TCPCore

/// A checkpoint: the editor on top and, below, the tests with step-by-step traces.
/// The reading, specification, and hints live in the right inspector.
struct CheckpointView: View {
    @Environment(\.appLanguage) private var lang
    @Bindable var session: CheckpointSession
    @State private var revealLine: LineReveal?

    var body: some View {
        VStack(spacing: 0) {
            CheckpointHeader(session: session)
            Divider().overlay(Theme.hairline)
            VSplitView {
                CodeEditor(text: $session.code, marks: session.marks, revealLine: revealLine) { session.runTests() }
                    .frame(minHeight: 160, idealHeight: 380)
                    .background(Theme.panel)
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
        .confirmationDialog(lang.t("View solution before finishing?", "Ver a solução antes de terminar?"), isPresented: $session.confirmingSolution) {
            Button(lang.t("View solution", "Ver a solução")) { session.openSolution() }
            Button(lang.t("Keep trying", "Continuar tentando"), role: .cancel) {}
        } message: {
            Text(lang.t(
                "It will still be here later. A single hint is usually enough to get unstuck.",
                "Ela continua aqui depois. Uma dica costuma bastar para destravar."
            ))
        }
        .confirmationDialog(lang.t("Reset to starter code?", "Restaurar o código inicial?"), isPresented: $session.confirmingReset) {
            Button(lang.t("Reset", "Restaurar"), role: .destructive) { session.resetToStarter() }
            Button(lang.t("Cancel", "Cancelar"), role: .cancel) {}
        } message: {
            Text(lang.t(
                "Your code will be replaced by the checkpoint's starter template.",
                "O seu código dá lugar ao esqueleto do checkpoint."
            ))
        }
        .sheet(isPresented: $session.showingSolution) {
            SolutionSheet(session: session)
                .environment(\.appLanguage, lang)
        }
    }

    // Keyboard shortcuts live in CheckpointCommands, which invokes the same actions.
    @ToolbarContentBuilder
    private var actions: some ToolbarContent {
        ToolbarSpacer(.flexible, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            Button { session.showPreviousCheckpoint() } label: {
                Label(lang.t("Previous checkpoint", "Checkpoint anterior"), systemImage: "chevron.left")
            }
            .disabled(session.previousCheckpoint == nil)
            .help(session.previousCheckpoint.map {
                lang.t("Previous checkpoint: \($0.title) (⌘[)", "Checkpoint anterior: \($0.title) (⌘[)")
            } ?? lang.t("This is the first checkpoint", "Este é o primeiro checkpoint"))
            Button { session.showNextCheckpoint() } label: {
                Label(lang.t("Next checkpoint", "Próximo checkpoint"), systemImage: "chevron.right")
            }
            .disabled(session.nextCheckpoint == nil)
            .help(session.nextCheckpoint.map {
                lang.t("Next checkpoint: \($0.title) (⌘])", "Próximo checkpoint: \($0.title) (⌘])")
            } ?? lang.t("This is the last checkpoint", "Este é o último checkpoint"))
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            Button { session.requestReset() } label: {
                Label(lang.t("Reset starter code", "Restaurar o código inicial"), systemImage: "arrow.counterclockwise")
            }
            .disabled(!session.canReset)
            .help(lang.t("Reset starter code", "Restaurar o código inicial"))
            Button { session.requestSolution() } label: {
                Label(lang.t("Show solution", "Mostrar a solução"), systemImage: "eye")
            }
            .help(lang.t("Show reference implementation", "Mostrar a peça de referência"))
            Button { session.openInNetwork() } label: {
                Label(lang.t("View in network", "Ver na rede"), systemImage: "point.3.connected.trianglepath.dotted")
            }
            .help(lang.t("Run the Pocket Network with your pieces", "Rodar a Rede de bolso com as suas peças"))
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button { session.runTests() } label: {
                HStack(spacing: 6) {
                    Label(lang.t("Run Tests", "Testar"), systemImage: "play.fill").labelStyle(.titleAndIcon)
                    KeyHint(keys: "⌘↩")
                }
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.accent)
            .accessibilityLabel(lang.t("Run Tests", "Testar"))
            .help(lang.t("Run all tests (⌘↩)", "Rodar todos os testes (⌘↩)"))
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
                        .font(.body)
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
        return app.t(
            "Checkpoint \(session.checkpoint.number) · \(session.checkpoint.fileName) · \(n) of \(all.count)",
            "Checkpoint \(session.checkpoint.number) · \(session.checkpoint.fileName) · \(n) de \(all.count)"
        )
    }

    @ViewBuilder private var status: some View {
        let saved = session.progress
        if session.running {
            Pill(text: app.t("Testing", "Testando"), color: Theme.secondary, symbol: "circle.dotted")
        } else if session.compileError != nil {
            Pill(text: app.t("Compile error", "Não compila"), color: Theme.fail, symbol: "exclamationmark.triangle.fill")
        } else if session.allPassed || (!session.finishedOnce && saved.solved) {
            Pill(text: app.t("Solved", "Resolvido"), color: Theme.pass, symbol: "checkmark")
        } else if session.finishedOnce, session.total > 0 {
            Pill(text: app.t("\(session.passedCount) of \(session.total) tests", "\(session.passedCount) de \(session.total) testes"), color: Theme.warn)
        } else if saved.total > 0 {
            Pill(text: app.t("\(saved.passed) of \(saved.total) tests", "\(saved.passed) de \(saved.total) testes"), color: Theme.warn)
        } else if session.total > 0 {
            Pill(text: app.t("\(session.total) tests", "\(session.total) testes"), color: Theme.secondary)
        }
    }
}

private struct SolutionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.textScale) private var scale
    @Environment(\.appLanguage) private var lang
    let session: CheckpointSession

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                LabelText(lang.t("Reference piece", "Peça de referência"))
                Text(session.checkpoint.title).font(.title2.weight(.semibold)).foregroundStyle(Theme.text)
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
                } label: { Label(lang.t("Copy", "Copiar"), systemImage: "doc.on.doc") }
                Spacer()
                Button(lang.t("Close", "Fechar")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(lang.t("Load into editor", "Carregar no editor")) {
                    session.loadSolution()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .help(lang.t("Replace your code with the reference implementation", "Troca o seu código pela referência"))
            }
        }
        .padding(20)
        .frame(width: 680, height: 560)
    }
}
