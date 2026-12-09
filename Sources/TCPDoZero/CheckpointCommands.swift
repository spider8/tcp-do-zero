import SwiftUI

extension FocusedValues {
    /// O checkpoint aberto na janela da frente, publicado pela `CheckpointView`.
    @Entry var checkpoint: CheckpointSession?
}

/// O menu Checkpoint. Fora de um checkpoint os itens ficam desligados, e um item desligado deixa
/// o ⌘↩ passar para a Rede e o Emissor.
struct CheckpointCommands: Commands {
    @FocusedValue(\.checkpoint) private var session

    var body: some Commands {
        CommandMenu("Checkpoint") {
            Button("Testar") { session?.runTests() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(session == nil)
            Divider()
            Button("Restaurar o código inicial…") { session?.requestReset() }
                .disabled(session?.canReset != true)
            Button("Mostrar a solução") { session?.requestSolution() }
                .disabled(session == nil)
            Button("Ver na rede") { session?.openInNetwork() }
                .disabled(session == nil)
            Divider()
            Button("Checkpoint anterior") { session?.showPreviousCheckpoint() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(session?.previousCheckpoint == nil)
            Button("Próximo checkpoint") { session?.showNextCheckpoint() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(session?.nextCheckpoint == nil)
        }
    }
}
