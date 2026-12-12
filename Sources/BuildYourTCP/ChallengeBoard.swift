import Foundation
import Observation
import TCPCore

/// Challenge results: each runs with the student's started pieces and once with the reference stack
/// for comparison.
@MainActor
@Observable
final class ChallengeBoard {
    enum Outcome: Hashable {
        case verdict(Challenge.Verdict)
        /// Could not run: compile error, infinite loop, engine defect.
        case problem(String)

        var passed: Bool {
            if case .verdict(let v) = self { v.passed } else { false }
        }
    }

    private(set) var language: AppLanguage
    private(set) var mine: [String: Outcome] = [:]
    /// Challenges whose last run included at least one student piece.
    private(set) var ranWithMine: Set<String> = []
    private(set) var reference: [String: Challenge.Verdict] = [:]
    private(set) var running: Set<String> = []

    private let runner: NetworkRunner
    private let lab: NetworkLab
    private let progress: ProgressStore

    init(runner: NetworkRunner, lab: NetworkLab, progress: ProgressStore, language: AppLanguage = .en) {
        self.runner = runner
        self.lab = lab
        self.progress = progress
        self.language = language
    }

    var challenges: [Challenge] {
        Challenge.all(language: language)
    }

    /// Won with at least one student piece, in this session or a previous one.
    func won(_ challenge: Challenge) -> Bool {
        progress.state.challenges.contains(challenge.id)
    }

    var wonCount: Int {
        challenges.filter(won).count
    }

    func reload(language: AppLanguage) {
        self.language = language
        mine.removeAll()
        ranWithMine.removeAll()
        reference.removeAll()
    }

    func run(_ challenge: Challenge) async {
        guard !running.contains(challenge.id) else { return }
        running.insert(challenge.id)
        defer { running.remove(challenge.id) }

        let lang = language
        if reference[challenge.id] == nil, case .finished(let sim) = await runner.run(scenario: challenge.id, language: lang) {
            reference[challenge.id] = challenge.verdict(sim, language: lang)
        }
        let files = lab.started.map { SourceFile(name: $0.id, code: progress.progress($0.id).code ?? $0.starter) }
        let outcome: Outcome = switch await runner.run(scenario: challenge.id, files: files, language: lang) {
        case .finished(let sim):
            .verdict(challenge.verdict(sim, language: lang))
        case .compileFailed(let error):
            .problem("\(error.file).ts\(error.line.map { lang.t(", line \($0)", ", linha \($0)") } ?? ""): \(error.message)")
        case .timeout:
            .problem(lang.t(
                "Simulation exceeded \(Int(NetworkRunner.timeLimit)) s. Probable infinite loop in one of your pieces.",
                "A simulação passou de \(Int(NetworkRunner.timeLimit)) s. Provável laço infinito numa peça."
            ))
        case .failed(let message):
            .problem(message)
        }
        mine[challenge.id] = outcome
        if files.isEmpty { ranWithMine.remove(challenge.id) } else { ranWithMine.insert(challenge.id) }
        if !files.isEmpty { progress.setChallenge(challenge.id, won: outcome.passed) }
    }

    /// Forgets results with student pieces; reference results do not depend on student progress.
    func forgetMine() {
        mine.removeAll()
        ranWithMine.removeAll()
    }

    func runAll() async {
        for challenge in challenges { await run(challenge) }
    }
}
