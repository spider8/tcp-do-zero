import Foundation
import Observation
import TCPCore

/// Screens of the app.
enum Route: Hashable {
    case welcome
    case network
    case sender
    case challenges
    case checkpoint(String)
    case reading(String)

    /// How the screen is persisted in progress.
    var key: String {
        switch self {
        case .welcome: "welcome"
        case .network: "network"
        case .sender: "sender"
        case .challenges: "challenges"
        case .checkpoint(let id): "checkpoint:" + id
        case .reading(let id): "reading:" + id
        }
    }

    init?(key: String) {
        switch key {
        case "welcome": self = .welcome
        case "network": self = .network
        case "sender": self = .sender
        case "challenges": self = .challenges
        default:
            if key.hasPrefix("checkpoint:") {
                self = .checkpoint(String(key.dropFirst("checkpoint:".count)))
            } else if key.hasPrefix("reading:") {
                self = .reading(String(key.dropFirst("reading:".count)))
            } else {
                return nil
            }
        }
    }
}

/// Shared application state: engine runner, checkpoints, readings, progress, language, and current route.
@MainActor
@Observable
final class AppModel {
    let runner: NetworkRunner
    private(set) var language: AppLanguage
    private(set) var book: CheckpointBook
    private(set) var readings: [Reading]
    let progress: ProgressStore
    let lab: NetworkLab
    let challenges: ChallengeBoard

    private let resources: URL
    private let stackSource: String
    private let isEphemeralProgress: Bool

    var route: Route {
        didSet { progress.lastRoute = route.key }
    }

    /// Selected piece in the Welcome stack map, by checkpoint id.
    var mapPiece = "bytestream"

    /// Heading selected in a chapter's inspector; ReadingView scrolls to it.
    var readingJump: String?

    enum PieceStatus {
        /// Passed every test.
        case mine
        /// Student started editing, but not all tests pass yet.
        case building
        case reference
    }

    func t(_ en: String, _ pt: String) -> String {
        language.t(en, pt)
    }

    func status(_ checkpoint: Checkpoint) -> PieceStatus {
        let saved = progress.progress(checkpoint.id)
        if saved.solved { return .mine }
        if let code = saved.code, code != checkpoint.starter { return .building }
        return .reference
    }

    /// Next piece to build: the first one that hasn't passed all tests yet.
    var nextCheckpoint: Checkpoint? {
        book.checkpoints.first { !progress.progress($0.id).solved }
    }

    /// One session per checkpoint so test results survive switching screens.
    @ObservationIgnored private var sessions: [String: CheckpointSession] = [:]

    /// Confirmation dialog for resetting progress, triggered from the app menu.
    var confirmingReset = false

    /// Switches display language live, reloading checkpoints, readings, progress file, lab, and challenges.
    func setLanguage(_ next: AppLanguage) {
        guard next != language else { return }
        let newBook: CheckpointBook
        let newReadings: [Reading]
        do {
            newBook = try CheckpointBook.load(from: resources, stack: stackSource, language: next)
            newReadings = try Reading.loadAll(from: resources, language: next)
        } catch {
            return
        }

        sessions.values.forEach { $0.cancelPending() }
        sessions.removeAll()

        language = next
        UserDefaults.standard.set(next.rawValue, forKey: AppLanguage.storageKey)
        book = newBook
        readings = newReadings

        if !isEphemeralProgress {
            progress.switchFile(to: ProgressStore.defaultURL(for: next))
            progress.lastRoute = route.key
        }

        lab.reload(book: newBook, language: next)
        challenges.reload(language: next)
    }

    /// Resets the app to first-launch state for the active language.
    func resetProgress() {
        sessions.values.forEach { $0.cancelPending() }
        sessions.removeAll()
        route = .welcome
        progress.resetAll()
        challenges.forgetMine()
    }

    init(resources: URL = StackSources.resourceDirectory) {
        let initialLanguage = AppLanguage.current
        let sources: StackSources
        let book: CheckpointBook
        let readings: [Reading]
        do {
            sources = try StackSources.load(from: resources)
            book = try CheckpointBook.load(from: resources, stack: sources.stack, language: initialLanguage)
            readings = try Reading.loadAll(from: resources, language: initialLanguage)
        } catch {
            fatalError("Missing app resources at \(resources.path): \(error)")
        }
        self.resources = resources
        self.stackSource = sources.stack
        self.language = initialLanguage

        // With `-test`, progress goes to a temporary file so verification never touches student progress.
        let launchTest = UserDefaults.standard.string(forKey: "test")
        self.isEphemeralProgress = launchTest != nil
        let progress = launchTest == nil
            ? ProgressStore(url: ProgressStore.defaultURL(for: initialLanguage))
            : ProgressStore(url: FileManager.default.temporaryDirectory.appendingPathComponent("build-your-tcp-\(UUID().uuidString).json"))

        runner = NetworkRunner(sources: sources)
        self.book = book
        self.readings = readings
        self.progress = progress
        lab = NetworkLab(runner: runner, book: book, progress: progress, language: initialLanguage)
        challenges = ChallengeBoard(runner: runner, lab: lab, progress: progress, language: initialLanguage)

        // `-route network` on the command line opens directly on a screen; otherwise the last visited one.
        let saved = (UserDefaults.standard.string(forKey: "route") ?? progress.lastRoute).flatMap(Route.init(key:))
        switch saved {
        case .checkpoint(let id) where book.checkpoint(id: id) == nil: route = .welcome
        case .reading(let id) where !readings.contains(where: { $0.id == id }): route = .welcome
        default: route = saved ?? .welcome
        }
        if let launchTest { runAtLaunch(launchTest) }
    }

    /// `-test starter`, `-test solution`, or `-test <file.ts>` on the command line.
    private func runAtLaunch(_ what: String) {
        switch route {
        case .checkpoint:
            guard let checkpoint = currentCheckpoint else { return }
            let session = session(checkpoint)
            switch what {
            case "starter": break
            case "solution": session.loadSolution()
            default: if let code = try? String(contentsOfFile: what, encoding: .utf8) { session.code = code }
            }
            session.runTests()
        case .network, .sender, .challenges:
            if what == "solution" {
                for checkpoint in book.checkpoints {
                    progress.update(checkpoint.id) { $0.code = checkpoint.solution }
                }
                lab.myPieces = true
            }
            if route == .challenges { Task { await challenges.runAll() } }
        case .welcome, .reading:
            break
        }
    }

    func session(_ checkpoint: Checkpoint) -> CheckpointSession {
        if let open = sessions[checkpoint.id] { return open }
        let session = CheckpointSession(checkpoint: checkpoint, app: self)
        sessions[checkpoint.id] = session
        return session
    }

    var currentReading: Reading? {
        guard case .reading(let id) = route else { return nil }
        return readings.first { $0.id == id }
    }

    var currentCheckpoint: Checkpoint? {
        guard case .checkpoint(let id) = route else { return nil }
        return book.checkpoint(id: id)
    }
}
