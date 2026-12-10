import Foundation
import Observation
import TCPCore

/// Os resultados dos desafios: cada um roda com as peças que o aluno começou e, uma vez, com
/// a referência, para comparar.
@MainActor
@Observable
final class ChallengeBoard {
    enum Outcome: Hashable {
        case verdict(Challenge.Verdict)
        /// Não deu para rodar: erro de compilação, laço infinito, defeito do motor.
        case problem(String)

        var passed: Bool {
            if case .verdict(let v) = self { v.passed } else { false }
        }
    }

    private(set) var mine: [String: Outcome] = [:]
    /// Os desafios cuja última rodada teve ao menos uma peça do aluno.
    private(set) var ranWithMine: Set<String> = []
    private(set) var reference: [String: Challenge.Verdict] = [:]
    private(set) var running: Set<String> = []

    private let runner: NetworkRunner
    private let lab: NetworkLab
    private let progress: ProgressStore

    init(runner: NetworkRunner, lab: NetworkLab, progress: ProgressStore) {
        self.runner = runner
        self.lab = lab
        self.progress = progress
    }

    /// Venceu com ao menos uma peça sua, nesta execução ou numa anterior.
    func won(_ challenge: Challenge) -> Bool {
        progress.state.challenges.contains(challenge.id)
    }

    var wonCount: Int {
        Challenge.all.filter(won).count
    }

    func run(_ challenge: Challenge) async {
        guard !running.contains(challenge.id) else { return }
        running.insert(challenge.id)
        defer { running.remove(challenge.id) }

        if reference[challenge.id] == nil, case .finished(let sim) = await runner.run(scenario: challenge.id) {
            reference[challenge.id] = challenge.verdict(sim)
        }
        let files = lab.started.map { SourceFile(name: $0.id, code: progress.progress($0.id).code ?? $0.starter) }
        let outcome: Outcome = switch await runner.run(scenario: challenge.id, files: files) {
        case .finished(let sim): .verdict(challenge.verdict(sim))
        case .compileFailed(let error): .problem("\(error.file).ts\(error.line.map { ", linha \($0)" } ?? ""): \(error.message)")
        case .timeout: .problem("A simulação passou de \(Int(NetworkRunner.timeLimit)) s. Provável laço infinito numa peça.")
        case .failed(let message): .problem(message)
        }
        mine[challenge.id] = outcome
        if files.isEmpty { ranWithMine.remove(challenge.id) } else { ranWithMine.insert(challenge.id) }
        if !files.isEmpty { progress.setChallenge(challenge.id, won: outcome.passed) }
    }

    /// Esquece os resultados com as peças do aluno; os da referência não dependem dele.
    func forgetMine() {
        mine.removeAll()
        ranWithMine.removeAll()
    }

    func runAll() async {
        for challenge in Challenge.all { await run(challenge) }
    }
}
