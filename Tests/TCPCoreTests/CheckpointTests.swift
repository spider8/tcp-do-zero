import Foundation
import Testing
@testable import TCPCore

private let sources = try! StackSources.load(from: StackSources.resourceDirectory)
private let runner = NetworkRunner(sources: sources)
private let bookEN = try! CheckpointBook.load(from: StackSources.resourceDirectory, stack: sources.stack, language: .en)
private let bookPT = try! CheckpointBook.load(from: StackSources.resourceDirectory, stack: sources.stack, language: .pt)

private func book(for language: AppLanguage) -> CheckpointBook {
    language == .pt ? bookPT : bookEN
}

private func results(_ id: String, _ code: String, language: AppLanguage = .en) async throws -> [TestResult] {
    let checkpoint = try #require(book(for: language).checkpoint(id: id))
    let outcome = await runner.test(checkpoint, code: code, language: language)
    guard case .ran(let results) = outcome else {
        Issue.record("tests did not run (\(language.rawValue)): \(outcome)")
        return []
    }
    return results
}

@Test(arguments: AppLanguage.allCases)
func checkpointsLoadInOrder(language: AppLanguage) {
    let book = book(for: language)
    #expect(book.checkpoints.count == 6)
    #expect(book.checkpoints.first?.id == "bytestream")
    #expect(book.checkpoints.map(\.number) == book.checkpoints.map(\.number).sorted())
    for checkpoint in book.checkpoints {
        #expect(!checkpoint.solution.isEmpty)
        #expect(!checkpoint.solution.contains("---------- Checkpoint"))
    }
}

@Test(arguments: bookEN.checkpoints.map(\.id))
func solutionPassesEveryTestInBothLanguages(id: String) async throws {
    for language in AppLanguage.allCases {
        let checkpoint = try #require(book(for: language).checkpoint(id: id))
        let runs = try await results(checkpoint.id, checkpoint.solution, language: language)
        #expect(runs.count >= 9)
        for run in runs where !run.passed {
            Issue.record("\(checkpoint.id) [\(language.rawValue)]: \(run.name) failed with reference: \(String(describing: run.firstFailure))")
        }
    }
}

/// Starter code loads and fails on an assertion (with expected & actual), not an exception
/// or timeout, in both English and Portuguese.
@Test(arguments: bookEN.checkpoints.map(\.id))
func starterFailsOnAnExpectationInBothLanguages(id: String) async throws {
    for language in AppLanguage.allCases {
        let checkpoint = try #require(book(for: language).checkpoint(id: id))
        let runs = try await results(checkpoint.id, checkpoint.starter, language: language)
        let failed = runs.filter { !$0.passed }
        #expect(failed.count >= runs.count - 1)
        for run in failed {
            #expect(run.outcome == .failed, "\(checkpoint.id) [\(language.rawValue)]: \(run.name)")
            let step = try #require(run.firstFailure)
            #expect(step.kind == .check)
            #expect(step.error == nil, "\(checkpoint.id) [\(language.rawValue)]: \(run.name) threw \(step.error ?? "")")
        }
    }
}

@Test func namesAreListedBeforeRunningInBothLanguages() async throws {
    let cpEN = try #require(bookEN.checkpoint(id: "bytestream"))
    let namesEN = await runner.testNames(cpEN, language: .en)
    #expect(namesEN.first == "Freshly created")
    #expect(namesEN.count == (try await results("bytestream", cpEN.solution, language: .en)).count)

    let cpPT = try #require(bookPT.checkpoint(id: "bytestream"))
    let namesPT = await runner.testNames(cpPT, language: .pt)
    #expect(namesPT.first == "Recém-criada")
    #expect(namesPT.count == (try await results("bytestream", cpPT.solution, language: .pt)).count)
}

@Test func exceptionMarksTheStepAndLine() async throws {
    let checkpoint = try #require(bookEN.checkpoint(id: "bytestream"))
    let broken = checkpoint.solution.replacingOccurrences(
        of: "  pop(len: number): void {\n",
        with: "  pop(len: number): void {\n    throw new Error('not yet');\n"
    )
    #expect(broken != checkpoint.solution)
    let runs = try await results("bytestream", broken, language: .en)
    let run = try #require(runs.first { $0.name == "Write and read all" })
    let step = try #require(run.firstFailure)
    #expect(step.label == "pop(3)")
    #expect(step.error == "Error: not yet")
    let line = broken.components(separatedBy: "\n").firstIndex { $0.contains("not yet") }.map { $0 + 1 }
    #expect(step.at?.line == line)
}

@Test func infiniteLoopTimesOutOneTestOnly() async throws {
    let checkpoint = try #require(bookEN.checkpoint(id: "bytestream"))
    let looping = checkpoint.solution.replacingOccurrences(
        of: "  pop(len: number): void {\n",
        with: "  pop(len: number): void {\n    while (len > 0) {}\n"
    )
    let runs = try await results("bytestream", looping, language: .en)
    #expect(runs.first { $0.name == "Write and read all" }?.outcome == .timedOut)
    // Tests that never call pop keep passing, even after the timeout.
    #expect(runs.first { $0.name == "Error flag" }?.outcome == .passed)
    #expect(runs.first { $0.name == "Write after close" }?.outcome == .passed)
}

@Test func syntaxErrorStopsBeforeTheTests() async throws {
    let checkpoint = try #require(bookEN.checkpoint(id: "bytestream"))
    let outcome = await runner.test(checkpoint, code: "class ByteStream {\n  push(data: string) {\n", language: .en)
    guard case .compileFailed(let error) = outcome else {
        Issue.record("expected compile error, got \(outcome)")
        return
    }
    #expect(error.line != nil)
}

@Test func missingPieceDoesNotFallBackToTheReferenceInBothLanguages() async throws {
    let runsEN = try await results("bytestream", "// nothing here yet\n", language: .en)
    #expect(runsEN.allSatisfy { !$0.passed })
    #expect(runsEN.first?.firstFailure?.error == "ReferenceError: your file does not define ByteStream")

    let runsPT = try await results("bytestream", "// nada aqui ainda\n", language: .pt)
    #expect(runsPT.allSatisfy { !$0.passed })
    #expect(runsPT.first?.firstFailure?.error == "ReferenceError: o seu arquivo não define ByteStream")
}

@Test func reassemblerStepsCarryTheTape() async throws {
    let checkpoint = try #require(bookEN.checkpoint(id: "reassembler"))
    #expect(checkpoint.view == .tape)
    let runs = try await results("reassembler", checkpoint.solution, language: .en)
    let taped = runs.flatMap(\.steps).filter { $0.snap != nil }
    #expect(!taped.isEmpty)
    for step in taped {
        #expect(step.ref != nil)
        #expect(step.snap?.cells == nil)
        #expect(step.ref?.cells != nil)
        #expect(step.snap?.written == step.ref?.written)
    }
}

/// "My pieces" in Pocket Network: every solution enters as a student file in both languages.
@Test(arguments: ["handshake", "perda", "janela", "roteamento"] + Challenge.all.map(\.id))
func networkRunsWithEverySolutionAsStudentFiles(scenario: String) async throws {
    for language in AppLanguage.allCases {
        let files = book(for: language).checkpoints.map { SourceFile(name: $0.id, code: $0.solution) }
        guard case .finished(let sim) = await runner.run(scenario: scenario, files: files, language: language) else {
            Issue.record("\(scenario) [\(language.rawValue)] did not finish with solutions as student files")
            return
        }
        #expect(sim.status == .ok)
        #expect(sim.crash == nil)
    }
}

@Test(arguments: AppLanguage.allCases)
func everyCheckpointAndChapterHasItsReading(language: AppLanguage) throws {
    for checkpoint in book(for: language).checkpoints {
        let reading = try #require(checkpoint.reading, "\(checkpoint.id) [\(language.rawValue)] missing reading")
        #expect(!reading.text.isEmpty)
        #expect(!reading.rules.isEmpty)
    }
    let chapters = try Reading.loadAll(from: StackSources.resourceDirectory, language: language)
    #expect(chapters.map(\.id) == ["camadas", "enderecos", "conexao", "perda", "real"])
    for chapter in chapters {
        #expect(chapter.text.contains("## "))
    }
}

@Test(arguments: Challenge.all.map(\.id))
func referencePassesEveryChallengeInBothLanguages(id: String) async throws {
    for language in AppLanguage.allCases {
        let challenge = try #require(Challenge.all(language: language).first { $0.id == id })
        guard case .finished(let sim) = await runner.run(scenario: challenge.id, language: language) else {
            Issue.record("\(challenge.id) [\(language.rawValue)] did not finish")
            return
        }
        let verdict = challenge.verdict(sim, language: language)
        #expect(verdict.passed, "\(verdict.reason)")
        #expect(verdict.delivered == verdict.total)
    }
}

/// A sender that never resets RTO completes the transfer, but misses the deadline.
@Test func slowRecoveryMissesTheLinkDeadline() async throws {
    let sender = try #require(bookEN.checkpoint(id: "sender"))
    let lazy = sender.solution.replacingOccurrences(of: "this.rto = this.initialRTO;", with: "")
    try #require(lazy != sender.solution, "solution changed: update the test")
    let files = [SourceFile(name: "sender", code: lazy)]
    let challenge = try #require(Challenge.all(language: .en).first { $0.id == "desafio-perdas" })
    guard case .finished(let sim) = await runner.run(scenario: challenge.id, files: files, language: .en) else {
        Issue.record("did not finish")
        return
    }
    #expect(!challenge.verdict(sim, language: .en).passed)
}
