import Foundation
import Observation

/// O que fica salvo de cada checkpoint.
struct CheckpointProgress: Codable, Equatable {
    /// O código do aluno; sem ele, vale o código inicial.
    var code: String?
    var solved = false
    var passed = 0
    var total = 0
    var hintsShown = 0
    var sawSolution = false

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decodeIfPresent(String.self, forKey: .code)
        solved = try c.decodeIfPresent(Bool.self, forKey: .solved) ?? false
        passed = try c.decodeIfPresent(Int.self, forKey: .passed) ?? 0
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
        hintsShown = try c.decodeIfPresent(Int.self, forKey: .hintsShown) ?? 0
        sawSolution = try c.decodeIfPresent(Bool.self, forKey: .sawSolution) ?? false
    }
}

struct SavedState: Codable {
    var checkpoints: [String: CheckpointProgress] = [:]
    var lastRoute: String?
    /// A Rede de bolso roda com as peças do aluno em vez das de referência.
    var myPieces = false
    /// Os desafios vencidos com ao menos uma peça do aluno.
    var challenges: Set<String> = []
    /// Os capítulos dos Fundamentos lidos até o fim.
    var readings: Set<String> = []

    init() {}

    /// Campo que falta no arquivo fica com o valor padrão: o progresso de uma versão anterior
    /// do app continua valendo quando o estado ganha campos novos.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        checkpoints = try c.decodeIfPresent([String: CheckpointProgress].self, forKey: .checkpoints) ?? [:]
        lastRoute = try c.decodeIfPresent(String.self, forKey: .lastRoute)
        myPieces = try c.decodeIfPresent(Bool.self, forKey: .myPieces) ?? false
        challenges = try c.decodeIfPresent(Set<String>.self, forKey: .challenges) ?? []
        readings = try c.decodeIfPresent(Set<String>.self, forKey: .readings) ?? []
    }
}

/// Progresso em ~/Library/Application Support/TCPdoZero/progresso.json.
@MainActor
@Observable
final class ProgressStore {
    private(set) var state: SavedState
    private let url: URL
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(url: URL = ProgressStore.defaultURL) {
        self.url = url
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(SavedState.self, from: data) {
            state = saved
        } else {
            state = SavedState()
        }
    }

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("TCPdoZero/progresso.json")
    }

    func progress(_ id: String) -> CheckpointProgress { state.checkpoints[id] ?? CheckpointProgress() }

    func update(_ id: String, _ change: (inout CheckpointProgress) -> Void) {
        var p = progress(id)
        change(&p)
        guard p != state.checkpoints[id] else { return }
        state.checkpoints[id] = p
        scheduleSave()
    }

    var lastRoute: String? {
        get { state.lastRoute }
        set {
            guard newValue != state.lastRoute else { return }
            state.lastRoute = newValue
            scheduleSave()
        }
    }

    var myPieces: Bool {
        get { state.myPieces }
        set {
            guard newValue != state.myPieces else { return }
            state.myPieces = newValue
            scheduleSave()
        }
    }

    func setChallenge(_ id: String, won: Bool) {
        let before = state.challenges
        if won { state.challenges.insert(id) } else { state.challenges.remove(id) }
        if state.challenges != before { scheduleSave() }
    }

    func isRead(_ reading: String) -> Bool { state.readings.contains(reading) }

    func markRead(_ reading: String) {
        guard state.readings.insert(reading).inserted else { return }
        scheduleSave()
    }

    func resetAll() {
        state = SavedState()
        scheduleSave()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [state, url] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(state) { try? data.write(to: url, options: .atomic) }
        }
    }
}
