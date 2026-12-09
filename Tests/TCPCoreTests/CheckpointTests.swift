import Foundation
import Testing
@testable import TCPCore

private let sources = try! StackSources.load(from: StackSources.resourceDirectory)
private let runner = NetworkRunner(sources: sources)
private let book = try! CheckpointBook.load(from: StackSources.resourceDirectory, stack: sources.stack)

private func results(_ id: String, _ code: String) async throws -> [TestResult] {
    let checkpoint = try #require(book.checkpoint(id: id))
    let outcome = await runner.test(checkpoint, code: code)
    guard case .ran(let results) = outcome else {
        Issue.record("os testes não rodaram: \(outcome)")
        return []
    }
    return results
}

@Test func checkpointsLoadInOrder() {
    #expect(book.checkpoints.first?.id == "bytestream")
    #expect(book.checkpoints.map(\.number) == book.checkpoints.map(\.number).sorted())
    for checkpoint in book.checkpoints {
        #expect(!checkpoint.solution.isEmpty)
        #expect(!checkpoint.solution.contains("---------- Checkpoint"))
    }
}

@Test(arguments: book.checkpoints.map(\.id))
func solutionPassesEveryTest(id: String) async throws {
    let checkpoint = try #require(book.checkpoint(id: id))
    let runs = try await results(checkpoint.id, checkpoint.solution)
    #expect(runs.count >= 9)
    for run in runs where !run.passed {
        Issue.record("\(checkpoint.id): \(run.name) falha com a referência: \(String(describing: run.firstFailure))")
    }
}

/// O código inicial carrega e falha numa conferência, com esperado e obtido, e não numa exceção
/// nem no prazo: o primeiro erro que o aluno vê já diz o que falta.
@Test(arguments: book.checkpoints.map(\.id))
func starterFailsOnAnExpectation(id: String) async throws {
    let checkpoint = try #require(book.checkpoint(id: id))
    let runs = try await results(checkpoint.id, checkpoint.starter)
    let failed = runs.filter { !$0.passed }
    #expect(failed.count >= runs.count - 1)
    for run in failed {
        #expect(run.outcome == .failed, "\(checkpoint.id): \(run.name)")
        let step = try #require(run.firstFailure)
        #expect(step.kind == .check)
        #expect(step.error == nil, "\(checkpoint.id): \(run.name) lança \(step.error ?? "")")
    }
}

@Test func namesAreListedBeforeRunning() async throws {
    let checkpoint = try #require(book.checkpoint(id: "bytestream"))
    let names = await runner.testNames(checkpoint)
    #expect(names.first == "Recém-criada")
    #expect(names.count == (try await results("bytestream", checkpoint.solution)).count)
}

@Test func exceptionMarksTheStepAndLine() async throws {
    let checkpoint = try #require(book.checkpoint(id: "bytestream"))
    let broken = checkpoint.solution.replacingOccurrences(
        of: "  pop(len: number): void {\n",
        with: "  pop(len: number): void {\n    throw new Error('ainda não');\n"
    )
    #expect(broken != checkpoint.solution)
    let runs = try await results("bytestream", broken)
    let run = try #require(runs.first { $0.name == "Escrever e ler tudo" })
    let step = try #require(run.firstFailure)
    #expect(step.label == "pop(3)")
    #expect(step.error == "Error: ainda não")
    let line = broken.components(separatedBy: "\n").firstIndex { $0.contains("ainda não") }.map { $0 + 1 }
    #expect(step.at?.line == line)
}

@Test func infiniteLoopTimesOutOneTestOnly() async throws {
    let checkpoint = try #require(book.checkpoint(id: "bytestream"))
    let looping = checkpoint.solution.replacingOccurrences(
        of: "  pop(len: number): void {\n",
        with: "  pop(len: number): void {\n    while (len > 0) {}\n"
    )
    let runs = try await results("bytestream", looping)
    #expect(runs.first { $0.name == "Escrever e ler tudo" }?.outcome == .timedOut)
    // Os testes que não chamam pop continuam passando, mesmo depois do laço.
    #expect(runs.first { $0.name == "Erro" }?.outcome == .passed)
    #expect(runs.first { $0.name == "Escrever depois de fechar" }?.outcome == .passed)
}

@Test func syntaxErrorStopsBeforeTheTests() async throws {
    let checkpoint = try #require(book.checkpoint(id: "bytestream"))
    let outcome = await runner.test(checkpoint, code: "class ByteStream {\n  push(data: string) {\n")
    guard case .compileFailed(let error) = outcome else {
        Issue.record("esperava erro de compilação, veio \(outcome)")
        return
    }
    #expect(error.line != nil)
}

@Test func missingPieceDoesNotFallBackToTheReference() async throws {
    let runs = try await results("bytestream", "// nada aqui ainda\n")
    #expect(runs.allSatisfy { !$0.passed })
    #expect(runs.first?.firstFailure?.error == "ReferenceError: o seu arquivo não define ByteStream")
}

@Test func reassemblerStepsCarryTheTape() async throws {
    let checkpoint = try #require(book.checkpoint(id: "reassembler"))
    #expect(checkpoint.view == .tape)
    let runs = try await results("reassembler", checkpoint.solution)
    let taped = runs.flatMap(\.steps).filter { $0.snap != nil }
    #expect(!taped.isEmpty)
    for step in taped {
        #expect(step.ref != nil)
        // A solução, rodando como peça do aluno, não deixa ver as células guardadas.
        #expect(step.snap?.cells == nil)
        #expect(step.ref?.cells != nil)
        #expect(step.snap?.written == step.ref?.written)
    }
}

/// O "Minhas peças" da rede: cada solução entra como arquivo do aluno, e a rede segue inteira.
@Test(arguments: ["handshake", "perda", "janela", "roteamento"] + Challenge.all.map(\.id))
func networkRunsWithEverySolutionAsStudentFiles(scenario: String) async throws {
    let files = book.checkpoints.map { SourceFile(name: $0.id, code: $0.solution) }
    guard case .finished(let sim) = await runner.run(scenario: scenario, files: files) else {
        Issue.record("\(scenario) não terminou com as peças como arquivos do aluno")
        return
    }
    #expect(sim.status == .ok)
    #expect(sim.crash == nil)
}

@Test func everyCheckpointAndChapterHasItsReading() throws {
    for checkpoint in book.checkpoints {
        let reading = try #require(checkpoint.reading, "\(checkpoint.id) sem leitura")
        #expect(!reading.text.isEmpty)
        #expect(!reading.rules.isEmpty)
    }
    let chapters = try Reading.loadAll(from: StackSources.resourceDirectory)
    #expect(chapters.map(\.id) == ["camadas", "enderecos", "conexao", "perda", "real"])
    for chapter in chapters {
        #expect(chapter.text.contains("## "))
    }
}

@Test(arguments: Challenge.all.map(\.id))
func referencePassesEveryChallenge(id: String) async throws {
    let challenge = try #require(Challenge.all.first { $0.id == id })
    guard case .finished(let sim) = await runner.run(scenario: challenge.id) else {
        Issue.record("\(challenge.id) não terminou")
        return
    }
    let verdict = challenge.verdict(sim)
    #expect(verdict.passed, "\(verdict.reason)")
    #expect(verdict.delivered == verdict.total)
}

/// Um emissor que nunca volta o RTO ao inicial completa a transferência, mas estoura o prazo.
@Test func slowRecoveryMissesTheLinkDeadline() async throws {
    let sender = try #require(book.checkpoint(id: "sender"))
    let lazy = sender.solution.replacingOccurrences(of: "this.rto = this.initialRTO;", with: "")
    try #require(lazy != sender.solution, "a solução mudou: ajuste o teste")
    let files = [SourceFile(name: "sender", code: lazy)]
    let challenge = try #require(Challenge.all.first { $0.id == "desafio-perdas" })
    guard case .finished(let sim) = await runner.run(scenario: challenge.id, files: files) else {
        Issue.record("não terminou")
        return
    }
    #expect(!challenge.verdict(sim).passed)
}
