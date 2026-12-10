import Foundation
import Observation
import TCPCore

/// Um checkpoint aberto: o código, a última rodada de testes e o passo escolhido nela.
@MainActor
@Observable
final class CheckpointSession {
    let checkpoint: Checkpoint
    @ObservationIgnored unowned let app: AppModel

    var code: String {
        didSet {
            guard code != oldValue else { return }
            app.progress.update(checkpoint.id) { $0.code = code }
            scheduleAutoRun()
        }
    }

    /// Os nomes dos testes, para a lista existir antes da primeira rodada.
    private(set) var names: [String] = []
    /// O resultado de cada teste da última rodada, na ordem de `names`.
    private(set) var results: [TestResult] = []
    private(set) var compileError: CompileError?
    /// Falha do app, e não do código do aluno.
    private(set) var failure: String?
    private(set) var running = false
    private(set) var finishedOnce = false
    /// O código da última rodada, para as marcas do editor valerem só enquanto ele não muda.
    private(set) var testedCode: String?

    var selectedTest: Int? {
        didSet { if selectedTest != oldValue { selectedStep = selectedTest.flatMap(defaultStep) } }
    }
    var selectedStep: Int?

    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var autoRun: Task<Void, Never>?

    init(checkpoint: Checkpoint, app: AppModel) {
        self.checkpoint = checkpoint
        self.app = app
        code = app.progress.progress(checkpoint.id).code ?? checkpoint.starter
    }

    func loadNames() async {
        guard names.isEmpty else { return }
        names = await app.runner.testNames(checkpoint)
    }

    /// Para tudo o que ainda poderia gravar no progresso depois de ele ser zerado.
    func cancelPending() {
        runTask?.cancel()
        autoRun?.cancel()
    }

    var progress: CheckpointProgress { app.progress.progress(checkpoint.id) }
    var total: Int { names.count }
    var passedCount: Int { results.filter(\.passed).count }
    var allPassed: Bool { finishedOnce && !running && compileError == nil && failure == nil && total > 0 && passedCount == total }

    func result(_ index: Int) -> TestResult? {
        results.indices.contains(index) ? results[index] : nil
    }

    var selectedResult: TestResult? { selectedTest.flatMap(result) }

    /// O resultado da última rodada numa frase, para o painel e para o VoiceOver.
    var resultText: String? {
        guard finishedOnce, !running else { return nil }
        if compileError != nil { return "O arquivo não compila." }
        if failure != nil { return "Os testes não rodaram." }
        if allPassed { return "Todos os \(total) testes passaram." }
        return "\(passedCount) de \(total) testes passaram."
    }

    // MARK: Ações da barra e do menu Checkpoint

    var nextCheckpoint: Checkpoint? { app.book.next(after: checkpoint.id) }
    var previousCheckpoint: Checkpoint? { app.book.previous(before: checkpoint.id) }

    func showNextCheckpoint() { nextCheckpoint.map(show) }
    func showPreviousCheckpoint() { previousCheckpoint.map(show) }

    private func show(_ other: Checkpoint) { app.route = .checkpoint(other.id) }

    /// Abre a Rede de bolso já com as peças do aluno no lugar das de referência.
    func openInNetwork() {
        app.lab.myPieces = true
        app.route = .network
    }

    var canReset: Bool { code != checkpoint.starter }
    var confirmingReset = false

    func requestReset() {
        if canReset { confirmingReset = true }
    }

    // MARK: Dicas e solução

    func showNextHint() {
        app.progress.update(checkpoint.id) { $0.hintsShown = min(checkpoint.hints.count, $0.hintsShown + 1) }
    }

    func hideHints() {
        app.progress.update(checkpoint.id) { $0.hintsShown = 0 }
    }

    /// A folha da solução, e a pergunta antes dela para quem ainda não terminou.
    var showingSolution = false
    var confirmingSolution = false

    /// Abre a solução; antes de resolver (e da primeira vez), pergunta.
    func requestSolution() {
        if progress.solved || progress.sawSolution { openSolution() } else { confirmingSolution = true }
    }

    func openSolution() {
        app.progress.update(checkpoint.id) { $0.sawSolution = true }
        showingSolution = true
    }

    func resetToStarter() { replaceCode(checkpoint.starter) }
    func loadSolution() { replaceCode(checkpoint.solution) }

    private func replaceCode(_ text: String) {
        code = text
        autoRun?.cancel()
    }

    // MARK: Testes

    /// Depois de uma rodada que passou em alguma coisa, editar testa de novo sozinho, com calma.
    private func scheduleAutoRun() {
        autoRun?.cancel()
        guard finishedOnce, compileError == nil, passedCount > 0 else { return }
        autoRun = Task {
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            runTests()
        }
    }

    func runTests() {
        autoRun?.cancel()
        let code = self.code
        if running, code == testedCode { return }
        runTask?.cancel()
        running = true
        testedCode = code
        let runner = app.runner
        let checkpoint = self.checkpoint
        runTask = Task {
            let outcome = await runner.test(checkpoint, code: code)
            guard !Task.isCancelled else { return }
            apply(outcome)
        }
    }

    private func apply(_ outcome: SuiteOutcome) {
        running = false
        finishedOnce = true
        compileError = nil
        failure = nil
        switch outcome {
        case .ran(let runs):
            results = runs
            if names.count != runs.count { names = runs.map(\.name) }
        case .compileFailed(let error):
            results = []
            compileError = error
        case .failed(let message):
            results = []
            failure = message
        }

        // Abre o primeiro teste que falhou; se o escolhido continua falhando, fica nele. Sem
        // falha e sem escolha, abre o primeiro, para o painel não parecer que nada rodou.
        let firstFailure = results.firstIndex { !$0.passed }
        if let selectedTest, let run = result(selectedTest), !run.passed {
            selectedStep = defaultStep(selectedTest)
        } else {
            selectedTest = firstFailure ?? selectedTest ?? results.indices.first
            selectedStep = selectedTest.flatMap(defaultStep)
        }

        let solved = allPassed
        app.progress.update(checkpoint.id) {
            $0.solved = $0.solved || solved
            $0.passed = passedCount
            $0.total = total
        }
    }

    /// O passo que a tela mostra ao abrir um teste: o que falhou, ou o último.
    private func defaultStep(_ test: Int) -> Int? {
        guard let run = result(test), !run.steps.isEmpty else { return nil }
        return run.steps.firstIndex { !$0.ok } ?? run.steps.count - 1
    }

    // MARK: Editor

    /// Marcas no editor: o erro de sintaxe, ou a linha que lançou a exceção no passo escolhido,
    /// enquanto o código tiver as mesmas linhas da rodada que as produziu.
    var marks: [LineMark] {
        guard let tested = testedCode, Self.lineCount(tested) == Self.lineCount(code) else { return [] }
        if let error = compileError, let line = error.line {
            return [LineMark(line: line, message: error.message)]
        }
        if let line = errorLine, let message = errorStep?.error {
            return [LineMark(line: line, message: message)]
        }
        return []
    }

    /// O passo com exceção que importa agora: o escolhido, ou o primeiro do teste aberto.
    var errorStep: TestStep? {
        guard let run = selectedResult else { return nil }
        if let i = selectedStep, run.steps.indices.contains(i), run.steps[i].error != nil { return run.steps[i] }
        return run.steps.first { $0.error != nil }
    }

    var errorLine: Int? {
        guard let at = errorStep?.at, at.file == checkpoint.id else { return nil }
        return at.line
    }

    private static func lineCount(_ text: String) -> Int { text.reduce(1) { $1 == "\n" ? $0 + 1 : $0 } }
}
