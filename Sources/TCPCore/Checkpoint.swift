import Foundation

/// Um checkpoint: uma peça da pilha para o aluno escrever, com enunciado, código inicial e
/// testes. Cada um mora numa pasta de `Resources/checkpoints`.
public struct Checkpoint: Identifiable, Hashable, Sendable {
    /// O nome da pasta, que também nomeia o arquivo do aluno: `reassembler` → `reassembler.ts`.
    public let id: String
    /// O número do checkpoint no CS 144.
    public let number: Int
    public let title: String
    public let concept: String
    /// Os nomes que o arquivo do aluno define e que trocam a referência.
    public let pieces: [String]
    /// O enunciado em Markdown: parágrafos separados por linha em branco, só código e negrito.
    public let summary: String
    public let hints: [String]
    /// A leitura do painel: o porquê da peça, antes do contrato.
    public let reading: Reading?
    /// A tela de baixo: `.tape` desenha a fita de bytes do Reassembler.
    public let view: DetailView
    public let starter: String
    /// Os testes em TypeScript, no formato do harness.
    public let tests: String
    /// A peça de referência: o trecho do checkpoint em `stack.ts`.
    public let solution: String

    public enum DetailView: String, Sendable, Decodable {
        case steps, tape
    }

    public struct Reading: Hashable, Sendable, Decodable {
        public let title: String
        /// Markdown, como o enunciado.
        public let text: String
        /// As regras de ouro da peça, uma frase cada.
        public let rules: [String]
    }

    public var fileName: String { id + ".ts" }
}

public struct CheckpointBook: Sendable {
    public let checkpoints: [Checkpoint]

    public func checkpoint(id: String) -> Checkpoint? { checkpoints.first { $0.id == id } }

    public func next(after id: String) -> Checkpoint? {
        guard let i = checkpoints.firstIndex(where: { $0.id == id }), i + 1 < checkpoints.count else { return nil }
        return checkpoints[i + 1]
    }

    public func previous(before id: String) -> Checkpoint? {
        guard let i = checkpoints.firstIndex(where: { $0.id == id }), i > 0 else { return nil }
        return checkpoints[i - 1]
    }

    public static func load(from resources: URL, stack: String, language: AppLanguage = .en) throws -> CheckpointBook {
        let folder = language.resourceDirectory(base: resources).appendingPathComponent("checkpoints")
        let ids = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).appendingPathComponent("checkpoint.json").path) }
        let checkpoints = try ids.map { id in
            let dir = folder.appendingPathComponent(id)
            let meta = try JSONDecoder().decode(Meta.self, from: Data(contentsOf: dir.appendingPathComponent("checkpoint.json")))
            return Checkpoint(
                id: id,
                number: meta.number,
                title: meta.title,
                concept: meta.concept,
                pieces: meta.pieces,
                summary: meta.summary,
                hints: meta.hints,
                reading: meta.reading,
                view: meta.view ?? .steps,
                starter: try String(contentsOf: dir.appendingPathComponent("starter.ts"), encoding: .utf8),
                tests: try String(contentsOf: dir.appendingPathComponent("tests.ts"), encoding: .utf8),
                solution: try section(of: stack, checkpoint: meta.number, language: language)
            )
        }
        return CheckpointBook(checkpoints: checkpoints.sorted { $0.number < $1.number })
    }

    /// O trecho entre `/* ---------- Checkpoint N ---------- */` e o próximo marcador, com os
    /// comentários no idioma pedido: fica a linha `// en:` ou `// pt:`, sem a etiqueta.
    static func section(of stack: String, checkpoint number: Int, language: AppLanguage) throws -> String {
        let marker = /\/\* -+ Checkpoint (\d+) -+ \*\/\n/
        let marks = stack.matches(of: marker)
        guard let i = marks.firstIndex(where: { Int($0.output.1) == number }) else {
            throw LoadError.missingSection(number)
        }
        let end = i + 1 < marks.count ? marks[i + 1].range.lowerBound : stack.endIndex
        let tagged = /^(\s*)\/\/ (en|pt): (.*)$/
        let lines = stack[marks[i].range.upperBound..<end].split(separator: "\n", omittingEmptySubsequences: false).compactMap { line -> String? in
            guard let match = line.wholeMatch(of: tagged) else { return String(line) }
            return match.output.2 == language.rawValue ? "\(match.output.1)// \(match.output.3)" : nil
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    public enum LoadError: Error {
        case missingSection(Int)
    }

    private struct Meta: Decodable {
        let number: Int
        let title: String
        let concept: String
        let pieces: [String]
        let summary: String
        let hints: [String]
        let reading: Checkpoint.Reading?
        let view: Checkpoint.DetailView?
    }
}
