import SwiftUI
import TCPCore

extension FocusedValues {
    /// The checkpoint currently open in the frontmost window, published by `CheckpointView`.
    @Entry var checkpoint: CheckpointSession?
}

/// The Checkpoint menu. Outside a checkpoint its items are disabled, letting ⌘↩ pass through
/// to Pocket Network and Sender.
struct CheckpointCommands: Commands {
    @FocusedValue(\.checkpoint) private var session
    let language: AppLanguage

    var body: some Commands {
        CommandMenu("Checkpoint") {
            Button(language.t("Run Tests", "Testar")) { session?.runTests() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(session == nil)
            Divider()
            Button(language.t("Reset Starter Code…", "Restaurar o código inicial…")) { session?.requestReset() }
                .disabled(session?.canReset != true)
            Button(language.t("Show Solution", "Mostrar a solução")) { session?.requestSolution() }
                .disabled(session == nil)
            Button(language.t("View in Network", "Ver na rede")) { session?.openInNetwork() }
                .disabled(session == nil)
            Divider()
            Button(language.t("Previous Checkpoint", "Checkpoint anterior")) { session?.showPreviousCheckpoint() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(session?.previousCheckpoint == nil)
            Button(language.t("Next Checkpoint", "Próximo checkpoint")) { session?.showNextCheckpoint() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(session?.nextCheckpoint == nil)
        }
    }
}
