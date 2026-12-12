import Foundation
import JavaScriptCore

/// Um passo de um teste: uma ação na peça ou uma verificação.
public struct TestStep: Hashable, Sendable, Decodable {
    public enum Kind: String, Sendable, Decodable {
        case action = "do"
        case check = "expect"
    }

    public let kind: Kind
    public let label: String
    public let ok: Bool
    public let expected: String?
    public let actual: String?
    /// A exceção que a peça lançou neste passo.
    public let error: String?
    public let at: Location?
    /// A fita depois do passo, com a peça do aluno e com a referência (só no Reassembler).
    public let snap: TapeSnapshot?
    public let ref: TapeSnapshot?

    public struct Location: Hashable, Sendable, Decodable {
        public let file: String
        public let line: Int
        public let column: Int
    }

    enum CodingKeys: String, CodingKey {
        case kind, label, ok, expected, actual, error, at, snap, ref
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(Kind.self, forKey: .kind)
        label = try c.decode(String.self, forKey: .label)
        ok = try c.decode(Bool.self, forKey: .ok)
        expected = try c.decodeIfPresent(String.self, forKey: .expected)
        actual = try c.decodeIfPresent(String.self, forKey: .actual)
        error = try c.decodeIfPresent(String.self, forKey: .error)
        at = try c.decodeIfPresent(Location.self, forKey: .at)
        // A foto é livre no harness; só a da fita tem forma conhecida.
        snap = try? c.decodeIfPresent(TapeSnapshot.self, forKey: .snap)
        ref = try? c.decodeIfPresent(TapeSnapshot.self, forKey: .ref)
    }
}

/// O Reassembler depois de um `insert`: a chamada e o que saiu dela.
public struct TapeSnapshot: Hashable, Sendable, Decodable {
    public let first: Int
    public let data: String
    public let last: Bool
    /// Tudo o que já foi escrito no ByteStream de saída.
    public let written: String
    public let pending: Int
    public let closed: Bool
    /// O primeiro índice que ainda não cabe: o que já foi lido mais a capacidade.
    public let capacity: Int
    /// Os índices guardados à espera. Só a referência deixa ver; a peça do aluno manda nil.
    public let cells: [Int]?
}

public struct TestResult: Hashable, Sendable, Identifiable {
    public enum Outcome: Hashable, Sendable {
        case passed, failed
        /// Passou do prazo: provável laço infinito.
        case timedOut
    }

    public let index: Int
    public let name: String
    public let outcome: Outcome
    public let steps: [TestStep]
    public let logs: [String]

    public var id: Int { index }
    public var passed: Bool { outcome == .passed }
    public var firstFailure: TestStep? { steps.first { !$0.ok } }
}

public enum SuiteOutcome: Hashable, Sendable {
    case ran([TestResult])
    case compileFailed(CompileError)
    /// O harness falhou fora de um teste. É defeito do app, não do aluno.
    case failed(String)
}

extension NetworkRunner {
    /// Runs a checkpoint's tests with the student's piece; all other pieces use the reference stack.
    public func test(_ checkpoint: Checkpoint, code: String, language: AppLanguage = .en) async -> SuiteOutcome {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: self.executeTests(checkpoint, code: code, language: language))
            }
        }
    }

    /// Test names, so the list renders before the first run.
    public func testNames(_ checkpoint: Checkpoint, language: AppLanguage = .en) async -> [String] {
        await withCheckedContinuation { continuation in
            queue.async {
                let names = (try? self.testContext(checkpoint, user: nil, language: language).context)
                    .flatMap { $0.evaluateScript("__tests.names()")?.toString() }
                    .flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) }
                continuation.resume(returning: names ?? [])
            }
        }
    }

    private struct LoadFailure: Error {
        let outcome: SuiteOutcome
    }

    /// A context with the reference stack, test harness, tests, and optionally the student's file.
    private func testContext(_ checkpoint: Checkpoint, user: String?, language: AppLanguage) throws -> (context: JSContext, watchdog: Watchdog) {
        let engine = engineSources()
        let tests: String
        switch strip(SourceFile(name: "tests-\(checkpoint.id)", code: checkpoint.tests), language: language) {
        case .success(let js): tests = js
        case .failure(let error):
            throw LoadFailure(outcome: .failed(language.t(
                "tests for \(checkpoint.id) failed to compile: \(error.message)",
                "os testes de \(checkpoint.id) não compilam: \(error.message)"
            )))
        }

        let context = JSContext(virtualMachine: JSVirtualMachine())!
        let watchdog = Watchdog(context: context)
        context.evaluateScript(engine.stack, withSourceURL: URL(string: "stack.ts"))
        context.evaluateScript(engine.harness, withSourceURL: URL(string: "harness.ts"))
        context.objectForKeyedSubscript("__tests")?.objectForKeyedSubscript("setLang")?.call(withArguments: [language.rawValue])
        context.evaluateScript("(function(){" + tests + "\n})();", withSourceURL: URL(string: "tests.ts"))
        if let e = context.exception {
            throw LoadFailure(outcome: .failed(language.t(
                "tests for \(checkpoint.id) failed to load: \(e)",
                "os testes de \(checkpoint.id) não carregaram: \(e)"
            )))
        }
        context.evaluateScript("var __user = [];")

        if let user {
            watchdog.arm(seconds: Self.testTimeLimit)
            context.evaluateScript(Self.wrap(user, console: "__tests.console"), withSourceURL: URL(string: "user/\(checkpoint.id).ts"))
            watchdog.disarm()
            if watchdog.fired {
                throw LoadFailure(outcome: .compileFailed(CompileError(
                    file: checkpoint.id,
                    message: language.t(
                        "The file did not finish loading: there is an infinite loop outside functions.",
                        "O arquivo não terminou de carregar: há um laço sem fim fora das funções."
                    ),
                    line: nil
                )))
            }
            if let e = context.exception {
                throw LoadFailure(outcome: .compileFailed(Self.compileError(e, file: checkpoint.id)))
            }
        }
        return (context, watchdog)
    }

    private func executeTests(_ checkpoint: Checkpoint, code: String, language: AppLanguage) -> SuiteOutcome {
        let user: String
        switch strip(SourceFile(name: checkpoint.id, code: code), language: language) {
        case .success(let js): user = js
        case .failure(let error): return .compileFailed(error)
        }

        var loaded: (context: JSContext, watchdog: Watchdog)
        do {
            loaded = try testContext(checkpoint, user: user, language: language)
        } catch let failure as LoadFailure {
            return failure.outcome
        } catch {
            return .failed("\(error)")
        }

        let names = loaded.context.evaluateScript("__tests.names()")?.toString()
            .flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []
        let own = checkpoint.pieces
        var results: [TestResult] = []

        for index in names.indices {
            let (context, watchdog) = loaded
            let run = context.objectForKeyedSubscript("__tests").objectForKeyedSubscript("run")!
            watchdog.arm(seconds: Self.testTimeLimit)
            let value = run.call(withArguments: [index, context.objectForKeyedSubscript("__user") as Any, own, language.rawValue])
            watchdog.disarm()

            if watchdog.fired {
                results.append(TestResult(index: index, name: names[index], outcome: .timedOut, steps: [], logs: []))
                // The interrupted context may be left half-updated; start the next test fresh.
                guard let fresh = try? testContext(checkpoint, user: user, language: language) else { break }
                loaded = fresh
                continue
            }
            if let e = context.exception {
                return .failed(language.t(
                    "the test harness failed on \(names[index]): \(e)",
                    "o harness falhou no teste \(names[index]): \(e)"
                ))
            }
            guard let text = value?.toString(), let run = try? JSONDecoder().decode(Run.self, from: Data(text.utf8)) else {
                return .failed(language.t(
                    "the test harness did not return a result for \(names[index])",
                    "o harness não devolveu o teste \(names[index])"
                ))
            }
            results.append(TestResult(index: index, name: run.name, outcome: run.passed ? .passed : .failed, steps: run.steps, logs: run.logs))
        }
        return .ran(results)
    }

    private struct Run: Decodable {
        let name: String
        let passed: Bool
        let steps: [TestStep]
        let logs: [String]
    }
}
