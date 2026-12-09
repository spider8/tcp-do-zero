import Observation
import SwiftUI
import TCPCore

/// O estado da Rede de bolso: o cenário escolhido, o registro da execução e o passo na tela.
@MainActor
@Observable
final class NetworkLab {
    enum Scenario: String, CaseIterable, Identifiable {
        case handshake, perda, janela, roteamento
        case rajada = "desafio-rajada"
        case leitor = "desafio-leitor"
        case rush = "desafio-rush"
        case linkRuim = "desafio-perdas"

        /// Os cenários de aula, os do seletor da Rede de bolso. Os outros são desafios.
        static let lessons: [Scenario] = [.handshake, .perda, .janela, .roteamento]

        var id: String { rawValue }

        var challenge: Challenge? {
            Challenge.all.first { $0.id == rawValue }
        }

        var title: String {
            switch self {
            case .handshake: "Handshake"
            case .perda: "Perda no meio"
            case .janela: "Janela cheia"
            case .roteamento: "Roteamento"
            default: challenge?.title ?? rawValue
            }
        }

        var summary: String {
            switch self {
            case .handshake:
                "ana abre uma conexão com web, manda 24 bytes e fecha. Antes do SYN, ARP; no caminho, o roteador."
            case .perda:
                "ana manda 3.000 bytes e o enlace derruba o segmento 1001. Acompanhe os acks repetidos e o temporizador."
            case .janela:
                "web só aceita 2.000 bytes de cada vez e lê devagar. A janela chega a zero e ana passa a sondar."
            case .roteamento:
                "bia fala com web enquanto ana tenta 8.8.8.8. A tabela de r1 decide quem chega e quem se perde."
            default:
                "Desafio: " + (challenge?.summary ?? "")
            }
        }
    }

    enum Speed: Double, CaseIterable, Identifiable {
        case slow = 0.5, normal = 1, fast = 2, faster = 4

        var id: Double { rawValue }
        var label: String { rawValue == 0.5 ? "0,5×" : "\(Int(rawValue))×" }
    }

    /// Quanto dura um passo na reprodução, em segundos, na velocidade 1×.
    static let stepDuration = 0.8

    private let runner: NetworkRunner
    private let book: CheckpointBook
    private let progress: ProgressStore
    private(set) var scenario: Scenario = .perda
    private(set) var playback: Playback?
    /// O que impediu a simulação de rodar (laço infinito, erro de compilação, defeito do motor).
    private(set) var problem: String?
    private(set) var step = 0
    private(set) var playing = false
    var speed: Speed = .normal
    /// Números de sequência como estão no fio, em vez de relativos ao ISN.
    var absoluteSeq = false
    /// Um quadro escolhido na rede; sem isso, o inspector mostra o do passo atual.
    var pickedFrame: Int?
    /// A conexão que a tela do Emissor acompanha, pelo nome do cliente.
    var traceClient: String?
    /// A conexão de cada cliente vista pelo emissor, calculada uma vez por execução.
    private(set) var traces: [String: SenderTrace] = [:]
    private var playTask: Task<Void, Never>?

    /// O que a última execução usou, para saber se o código mudou desde então.
    private var loadedKey: String?
    /// O que a execução em andamento usa; nil quando nenhuma está rodando.
    private var pendingKey: String?
    /// O passo pedido na linha de comando, para a primeira execução.
    private var launchStep: Int?

    /// `-scenario roteamento -step 40` na linha de comando abre o laboratório naquele cenário e
    /// naquele passo, contado como na tela ("passo 40 de 95").
    init(runner: NetworkRunner, book: CheckpointBook, progress: ProgressStore) {
        self.runner = runner
        self.book = book
        self.progress = progress
        let arguments = UserDefaults.standard
        if let scenario = arguments.string(forKey: "scenario").flatMap(Scenario.init(rawValue:)) {
            self.scenario = scenario
        }
        if arguments.object(forKey: "step") != nil {
            launchStep = arguments.integer(forKey: "step") - 1
        }
    }

    // MARK: Peças

    /// A rede roda com as peças do aluno; as que ele não começou continuam as de referência.
    var myPieces: Bool {
        get { progress.myPieces }
        set {
            progress.myPieces = newValue
            Task { await loadIfStale() }
        }
    }

    /// Os checkpoints que o aluno já mexeu: o código salvo é diferente do inicial.
    var started: [Checkpoint] {
        book.checkpoints.filter { checkpoint in
            guard let code = progress.progress(checkpoint.id).code else { return false }
            return code != checkpoint.starter
        }
    }

    /// Os arquivos que entram na rede.
    var files: [SourceFile] {
        guard myPieces else { return [] }
        return started.map { SourceFile(name: $0.id, code: progress.progress($0.id).code ?? $0.starter) }
    }

    /// A peça que roda na rede é do aluno.
    func isMine(_ piece: String) -> Bool {
        myPieces && started.contains { $0.pieces.contains(piece) }
    }

    private var currentKey: String {
        scenario.rawValue + "|" + files.map { $0.name + ":" + String($0.code.hashValue) }.joined(separator: ",")
    }

    /// Uma execução está rodando; o que está na tela pode ser da anterior.
    var loading: Bool { pendingKey != nil }

    /// Há passos para reproduzir, e eles são da execução atual.
    var ready: Bool { !loading && stepCount > 0 }

    /// Roda de novo só se o cenário ou o código mudou desde a última execução, e se a mesma
    /// execução já não está rodando.
    func loadIfStale() async {
        let key = currentKey
        guard key != loadedKey, key != pendingKey else { return }
        await load()
    }

    private func load() async {
        stop()
        let key = currentKey
        pendingKey = key
        let outcome = await runner.run(scenario: scenario.rawValue, files: files)
        // Trocar de cenário no meio de uma execução dispara outra, e a mais antiga pode terminar
        // depois. Só a última a começar pode ocupar a tela.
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
            let place = error.line.map { "\(error.file).ts, linha \($0)" } ?? "\(error.file).ts"
            problem = "\(place): \(error.message)"
        case .timeout:
            playback = nil
            problem = "A simulação passou de \(Int(NetworkRunner.timeLimit)) s. Provável laço infinito numa peça."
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

    // MARK: Passos

    var stepCount: Int { playback?.stepCount ?? 0 }
    var atEnd: Bool { step >= stepCount - 1 }

    /// Quanto dura um passo na velocidade escolhida, em segundos.
    var stepInterval: Double { Self.stepDuration / speed.rawValue }

    /// A animação de um passo para o seguinte. Acaba antes do próximo passo em qualquer
    /// velocidade, e na câmera lenta não se arrasta mais que na 1×.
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

    // MARK: Leituras do passo atual

    var simulation: Simulation? { playback?.simulation }

    var event: NetEvent? {
        guard let sim = simulation, sim.events.indices.contains(step) else { return nil }
        return sim.events[step]
    }

    var eventText: EventText? {
        guard let sim = simulation, let event else { return nil }
        return sim.text(for: event)
    }

    var clock: Int { event?.t ?? 0 }

    /// O quadro que o inspector mostra.
    var frame: Frame? {
        guard let sim = simulation, let id = pickedFrame ?? event?.frame else { return nil }
        return sim.frames[id]
    }

    var connections: [ConnectionState] {
        guard let sim = simulation, let event else { return [] }
        return sim.connections(after: event)
    }

    /// Os clientes com conexão para acompanhar, na ordem dos fluxos do cenário.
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
