import Foundation
import Observation
import TCPCore

/// Persisted progress for a single checkpoint.
struct CheckpointProgress: Codable, Equatable {
    /// The student's code; when nil, the starter code is used.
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
    /// Pocket Network runs with the student's pieces instead of the reference stack.
    var myPieces = false
    /// Challenges won with at least one student piece.
    var challenges: Set<String> = []
    /// Fundamentals chapters read to the end.
    var readings: Set<String> = []

    init() {}

    /// Missing fields fall back to defaults so progress from older versions stays valid.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        checkpoints = try c.decodeIfPresent([String: CheckpointProgress].self, forKey: .checkpoints) ?? [:]
        lastRoute = try c.decodeIfPresent(String.self, forKey: .lastRoute)
        myPieces = try c.decodeIfPresent(Bool.self, forKey: .myPieces) ?? false
        challenges = try c.decodeIfPresent(Set<String>.self, forKey: .challenges) ?? []
        readings = try c.decodeIfPresent(Set<String>.self, forKey: .readings) ?? []
    }
}

/// Per-language progress stored in ~/Library/Application Support/TCPdoZero/:
/// `progress-en.json` for English and `progresso.json` for Portuguese (preserving existing PT progress).
@MainActor
@Observable
final class ProgressStore {
    private(set) var state: SavedState
    private var url: URL
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(url: URL = ProgressStore.defaultURL(for: .en)) {
        self.url = url
        state = Self.load(from: url)
    }

    static func defaultURL(for language: AppLanguage) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let file = language == .pt ? "progresso.json" : "progress-en.json"
        return base.appendingPathComponent("TCPdoZero/\(file)")
    }

    private static func load(from url: URL) -> SavedState {
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(SavedState.self, from: data) {
            return saved
        }
        return SavedState()
    }

    /// Flushes any pending save to the current file, then switches to another progress file.
    func switchFile(to nextURL: URL) {
        if saveTask != nil {
            saveTask?.cancel()
            saveTask = nil
            writeNow(state, to: url)
        }
        url = nextURL
        state = Self.load(from: nextURL)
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

    private func writeNow(_ snapshot: SavedState, to target: URL) {
        try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: target, options: .atomic) }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = state
        let target = url
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self.writeNow(snapshot, to: target)
            self.saveTask = nil
        }
    }
}
