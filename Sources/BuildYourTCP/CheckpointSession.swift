import Foundation
import Observation
import TCPCore

/// An open checkpoint: code, last test run, and selected step within it.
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

    /// Test names so the list renders before the first run.
    private(set) var names: [String] = []
    /// Result of each test from the last run, in `names` order.
    private(set) var results: [TestResult] = []
    private(set) var compileError: CompileError?
    /// App defect rather than student code error.
    private(set) var failure: String?
    private(set) var running = false
    private(set) var finishedOnce = false
    /// Code from the last run, so editor marks stay valid only while line count matches.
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
        names = await app.runner.testNames(checkpoint, language: app.language)
    }

    /// Stops any pending work that could write to progress after a reset or language switch.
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

    /// One-sentence summary of the last run, for the panel and VoiceOver.
    var resultText: String? {
        guard finishedOnce, !running else { return nil }
        if compileError != nil { return app.t("The file does not compile.", "O arquivo não compila.") }
        if failure != nil { return app.t("Tests could not run.", "Os testes não rodaram.") }
        if allPassed { return app.t("All \(total) tests passed.", "Todos os \(total) testes passaram.") }
        return app.t("\(passedCount) of \(total) tests passed.", "\(passedCount) de \(total) testes passaram.")
    }

    // MARK: Toolbar & Checkpoint menu actions

    var nextCheckpoint: Checkpoint? { app.book.next(after: checkpoint.id) }
    var previousCheckpoint: Checkpoint? { app.book.previous(before: checkpoint.id) }

    func showNextCheckpoint() { nextCheckpoint.map(show) }
    func showPreviousCheckpoint() { previousCheckpoint.map(show) }

    private func show(_ other: Checkpoint) { app.route = .checkpoint(other.id) }

    /// Opens the Pocket Network with student pieces turned on.
    func openInNetwork() {
        app.lab.myPieces = true
        app.route = .network
    }

    var canReset: Bool { code != checkpoint.starter }
    var confirmingReset = false

    func requestReset() {
        if canReset { confirmingReset = true }
    }

    // MARK: Hints & solution

    func showNextHint() {
        app.progress.update(checkpoint.id) { $0.hintsShown = min(checkpoint.hints.count, $0.hintsShown + 1) }
    }

    func hideHints() {
        app.progress.update(checkpoint.id) { $0.hintsShown = 0 }
    }

    /// Reference solution sheet and confirmation prompt before viewing it unsolved.
    var showingSolution = false
    var confirmingSolution = false

    /// Opens the solution; asks first if unsolved and not yet viewed.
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

    // MARK: Tests

    /// After a run with at least one passing test, edits gently re-run tests automatically.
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
        let language = app.language
        runTask = Task {
            let outcome = await runner.test(checkpoint, code: code, language: language)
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

        // Open the first failing test; if the selected one still fails, keep it.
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

    /// Default step when opening a test: the first failing step, or the last step.
    private func defaultStep(_ test: Int) -> Int? {
        guard let run = result(test), !run.steps.isEmpty else { return nil }
        return run.steps.firstIndex { !$0.ok } ?? run.steps.count - 1
    }

    // MARK: Editor

    /// Line marks in the editor: syntax error, or exception line of the selected step.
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

    /// Relevant exception step: the selected step, or the first with an error in the open test.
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
