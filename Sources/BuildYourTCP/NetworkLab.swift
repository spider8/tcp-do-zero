import Observation
import SwiftUI
import TCPCore

/// State for the Pocket Network: selected scenario, simulation playback, and current step.
@MainActor
@Observable
final class NetworkLab {
    enum Scenario: String, CaseIterable, Identifiable {
        case handshake, perda, janela, roteamento
        case rajada = "desafio-rajada"
        case leitor = "desafio-leitor"
        case rush = "desafio-rush"
        case linkRuim = "desafio-perdas"

        /// Lesson scenarios shown in the Pocket Network picker. Others are challenges.
        static let lessons: [Scenario] = [.handshake, .perda, .janela, .roteamento]

        var id: String { rawValue }

        func challenge(language: AppLanguage = .en) -> Challenge? {
            Challenge.all(language: language).first { $0.id == rawValue }
        }

        var isChallenge: Bool {
            !Self.lessons.contains(self)
        }

        func title(language: AppLanguage = .en) -> String {
            switch self {
            case .handshake: "Handshake"
            case .perda: language.t("Mid-stream loss", "Perda no meio")
            case .janela: language.t("Full window", "Janela cheia")
            case .roteamento: language.t("Routing", "Roteamento")
            default: challenge(language: language)?.title ?? rawValue
            }
        }

        func summary(language: AppLanguage = .en) -> String {
            switch self {
            case .handshake:
                language.t(
                    "ana opens a connection to web, sends 24 bytes, and closes. ARP before SYN; the router in the middle.",
                    "ana abre uma conexão com web, manda 24 bytes e fecha. Antes do SYN, ARP; no caminho, o roteador."
                )
            case .perda:
                language.t(
                    "ana sends 3,000 bytes and the link drops segment 1001. Watch the duplicate acks and the timer.",
                    "ana manda 3.000 bytes e o enlace derruba o segmento 1001. Acompanhe os acks repetidos e o temporizador."
                )
            case .janela:
                language.t(
                    "web accepts only 2,000 bytes at a time and reads slowly. The window hits zero and ana starts probing.",
                    "web só aceita 2.000 bytes de cada vez e lê devagar. A janela chega a zero e ana passa a sondar."
                )
            case .roteamento:
                language.t(
                    "bia talks to web while ana tries 8.8.8.8. r1's table decides who gets through and who is dropped.",
                    "bia fala com web enquanto ana tenta 8.8.8.8. A tabela de r1 decide quem chega e quem se perde."
                )
            default:
                language.t("Challenge: ", "Desafio: ") + (challenge(language: language)?.summary ?? "")
            }
        }
    }

    enum Speed: Double, CaseIterable, Identifiable {
        case slow = 0.5, normal = 1, fast = 2, faster = 4

        var id: Double { rawValue }
        func label(language: AppLanguage = .en) -> String {
            rawValue == 0.5 ? language.t("0.5×", "0,5×") : "\(Int(rawValue))×"
        }
    }

    /// Duration of one step during playback, in seconds, at 1× speed.
    static let stepDuration = 0.8

    private let runner: NetworkRunner
    private var book: CheckpointBook
    private let progress: ProgressStore
    private(set) var language: AppLanguage
    private(set) var scenario: Scenario = .perda
    private(set) var playback: Playback?
    /// What prevented the simulation from running (infinite loop, compile error, engine failure).
    private(set) var problem: String?
    private(set) var step = 0
    private(set) var playing = false
    var speed: Speed = .normal
    /// Show wire sequence numbers instead of ISN-relative numbers.
    var absoluteSeq = false
    /// Frame clicked on the stage; when nil, the inspector shows the current step's frame.
    var pickedFrame: Int?
    /// Connection followed on the Sender screen, by client name.
    var traceClient: String?
    /// Sender view of each client connection, computed once per simulation.
    private(set) var traces: [String: SenderTrace] = [:]
    private var playTask: Task<Void, Never>?

    /// Cache key of the last completed simulation.
    private var loadedKey: String?
    /// Cache key of the simulation currently running.
    private var pendingKey: String?
    /// Step requested via CLI, applied on the first run.
    private var launchStep: Int?

    /// `-scenario roteamento -step 40` opens the lab on that scenario and 1-based step.
    init(runner: NetworkRunner, book: CheckpointBook, progress: ProgressStore, language: AppLanguage = .en) {
        self.runner = runner
        self.book = book
        self.progress = progress
        self.language = language
        let arguments = UserDefaults.standard
        if let scenario = arguments.string(forKey: "scenario").flatMap(Scenario.init(rawValue:)) {
            self.scenario = scenario
        }
        if arguments.object(forKey: "step") != nil {
            launchStep = arguments.integer(forKey: "step") - 1
        }
    }

    /// Updates language and checkpoint definitions after a live language switch.
    func reload(book: CheckpointBook, language: AppLanguage) {
        let currentStep = step
        let hadSimulation = playback != nil || problem != nil
        self.book = book
        self.language = language
        loadedKey = nil
        pendingKey = nil
        if hadSimulation {
            launchStep = currentStep
            Task { await loadIfStale() }
        }
    }

    // MARK: Pieces

    /// Run the network with the student's pieces; untouched pieces remain the reference stack.
    var myPieces: Bool {
        get { progress.myPieces }
        set {
            progress.myPieces = newValue
            Task { await loadIfStale() }
        }
    }

    /// Checkpoints the student has edited (saved code differs from starter).
    var started: [Checkpoint] {
        book.checkpoints.filter { checkpoint in
            guard let code = progress.progress(checkpoint.id).code else { return false }
            return code != checkpoint.starter
        }
    }

    /// Student files passed into the network.
    var files: [SourceFile] {
        guard myPieces else { return [] }
        return started.map { SourceFile(name: $0.id, code: progress.progress($0.id).code ?? $0.starter) }
    }

    /// Whether the given piece running on the network is the student's.
    func isMine(_ piece: String) -> Bool {
        myPieces && started.contains { $0.pieces.contains(piece) }
    }

    private var currentKey: String {
        language.rawValue + "|" + scenario.rawValue + "|" + files.map { $0.name + ":" + String($0.code.hashValue) }.joined(separator: ",")
    }

    /// A run is currently in flight; what's on screen may be from the previous run.
    var loading: Bool { pendingKey != nil }

    /// Steps are available and belong to the current run.
    var ready: Bool { !loading && stepCount > 0 }

    /// Re-runs only if the scenario, language, or student code changed since the last run.
    func loadIfStale() async {
        let key = currentKey
        guard key != loadedKey, key != pendingKey else { return }
        await load()
    }

    private func load() async {
        stop()
        let key = currentKey
        let lang = language
        pendingKey = key
        let outcome = await runner.run(scenario: scenario.rawValue, files: files, language: lang)
        // Switching scenarios mid-run starts another; only the latest run updates the screen.
        guard pendingKey == key else { return }
        pendingKey = nil
        loadedKey = key
        switch outcome {
        case .finished(let simulation):
            playback = Playback(simulation)
            problem = nil
            traces = Dictionary(uniqueKeysWithValues: SenderTrace.clients(in: simulation).compactMap { client in
                SenderTrace(simulation, client: client).map { (client, $0) }
            })
        case .compileFailed(let error):
            playback = nil
            let place = error.line.map {
                lang.t("\(error.file).ts, line \($0)", "\(error.file).ts, linha \($0)")
            } ?? "\(error.file).ts"
            problem = "\(place): \(error.message)"
        case .timeout:
            playback = nil
            problem = lang.t(
                "Simulation exceeded \(Int(NetworkRunner.timeLimit)) s. Probable infinite loop in one of your pieces.",
                "A simulação passou de \(Int(NetworkRunner.timeLimit)) s. Provável laço infinito numa peça."
            )
        case .failed(let message):
            playback = nil
            problem = message
        }
        step = 0
        pickedFrame = nil
        if let launchStep {
            go(launchStep)
            self.launchStep = nil
        }
    }

    func choose(_ next: Scenario) {
        guard next != scenario else { return }
        scenario = next
        Task { await loadIfStale() }
    }

    // MARK: Steps

    var stepCount: Int { playback?.stepCount ?? 0 }
    var atEnd: Bool { step >= stepCount - 1 }

    /// Duration of one step at the chosen speed, in seconds.
    var stepInterval: Double { Self.stepDuration / speed.rawValue }

    /// Animation between steps: finishes before the next step at every speed.
    var stepAnimationDuration: Double { min(stepInterval, Self.stepDuration) * 0.55 }

    func go(_ target: Int) {
        guard stepCount > 0 else { return }
        step = min(max(target, 0), stepCount - 1)
        pickedFrame = nil
    }

    func togglePlay() {
        if playing {
            stop()
            return
        }
        guard ready else { return }
        if atEnd { go(0) }
        playing = true
        playTask = Task { [weak self] in
            while let self, self.playing, !self.atEnd {
                try? await Task.sleep(for: .seconds(self.stepInterval))
                guard !Task.isCancelled, self.playing else { return }
                self.go(self.step + 1)
            }
            self?.playing = false
        }
    }

    private func stop() {
        playing = false
        playTask?.cancel()
        playTask = nil
    }

    // MARK: Current step readings

    var simulation: Simulation? { playback?.simulation }

    var event: NetEvent? {
        guard let sim = simulation, sim.events.indices.contains(step) else { return nil }
        return sim.events[step]
    }

    var eventText: EventText? {
        guard let sim = simulation, let event else { return nil }
        return sim.text(for: event, language: language)
    }

    var clock: Int { event?.t ?? 0 }

    /// Frame displayed in the inspector.
    var frame: Frame? {
        guard let sim = simulation, let id = pickedFrame ?? event?.frame else { return nil }
        return sim.frames[id]
    }

    var connections: [ConnectionState] {
        guard let sim = simulation, let event else { return [] }
        return sim.connections(after: event)
    }

    /// Clients with a trackable connection, in scenario flow order.
    var traceClients: [String] {
        simulation.map(SenderTrace.clients(in:))?.filter { traces[$0] != nil } ?? []
    }

    var trace: SenderTrace? {
        if let traceClient, let trace = traces[traceClient] { return trace }
        return traceClients.first.flatMap { traces[$0] }
    }

    var packets: [Playback.Packet] {
        playback?.packets(atStep: step) ?? []
    }
}
