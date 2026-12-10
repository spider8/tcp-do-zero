import Foundation
import Observation
import TCPCore

/// As telas do app.
enum Route: Hashable {
    case welcome
    case network
    case sender
    case challenges
    case checkpoint(String)
    case reading(String)

    /// Como a tela fica salva no progresso.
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

/// O que o app inteiro compartilha: o motor, os checkpoints, o progresso e a tela aberta.
@MainActor
@Observable
final class AppModel {
    let runner: NetworkRunner
    let book: CheckpointBook
    let readings: [Reading]
    let progress: ProgressStore
    let lab: NetworkLab
    let challenges: ChallengeBoard

    var route: Route {
        didSet { progress.lastRoute = route.key }
    }

    /// A peça escolhida no mapa das Boas-vindas, pelo id do checkpoint.
    var mapPiece = "bytestream"

    /// O título escolhido no painel de um capítulo; a leitura rola até ele.
    var readingJump: String?

    enum PieceStatus {
        /// Passou em todos os testes.
        case mine
        /// O aluno começou, mas ainda não passou em tudo.
        case building
        case reference
    }

    func status(_ checkpoint: Checkpoint) -> PieceStatus {
        let saved = progress.progress(checkpoint.id)
        if saved.solved { return .mine }
        if let code = saved.code, code != checkpoint.starter { return .building }
        return .reference
    }

    /// A próxima peça a fazer: a primeira que ainda não passou em tudo.
    var nextCheckpoint: Checkpoint? {
        book.checkpoints.first { !progress.progress($0.id).solved }
    }

    /// Uma sessão por checkpoint, para o resultado dos testes sobreviver à troca de tela.
    @ObservationIgnored private var sessions: [String: CheckpointSession] = [:]

    /// Pedido de confirmação para zerar o progresso, vindo do menu do app.
    var confirmingReset = false

    /// Volta o app ao estado de primeira abertura: código dos checkpoints, testes, dicas,
    /// capítulos lidos, desafios vencidos e a escolha de usar as próprias peças na rede. As
    /// sessões abertas saem junto, senão o código que elas guardam em memória seria salvo de novo.
    func resetProgress() {
        sessions.values.forEach { $0.cancelPending() }
        sessions.removeAll()
        route = .welcome
        progress.resetAll()
        challenges.forgetMine()
    }

    init(resources: URL = StackSources.resourceDirectory) {
        let sources: StackSources
        let book: CheckpointBook
        do {
            sources = try StackSources.load(from: resources)
            book = try CheckpointBook.load(from: resources, stack: sources.stack)
            readings = try Reading.loadAll(from: resources)
        } catch {
            fatalError("Recursos do app faltando em \(resources.path): \(error)")
        }
        // Com `-test`, o progresso vai para um arquivo temporário: a conferência não mexe no do aluno.
        let launchTest = UserDefaults.standard.string(forKey: "test")
        let progress = launchTest == nil
            ? ProgressStore()
            : ProgressStore(url: FileManager.default.temporaryDirectory.appendingPathComponent("tcp-do-zero-\(UUID().uuidString).json"))
        runner = NetworkRunner(sources: sources)
        self.book = book
        self.progress = progress
        lab = NetworkLab(runner: runner, book: book, progress: progress)
        challenges = ChallengeBoard(runner: runner, lab: lab, progress: progress)
        // `-route network` na linha de comando abre direto numa tela; senão, a última aberta.
        let saved = (UserDefaults.standard.string(forKey: "route") ?? progress.lastRoute).flatMap(Route.init(key:))
        switch saved {
        case .checkpoint(let id) where book.checkpoint(id: id) == nil: route = .welcome
        case .reading(let id) where !readings.contains(where: { $0.id == id }): route = .welcome
        default: route = saved ?? .welcome
        }
        if let launchTest { runAtLaunch(launchTest) }
    }

    /// `-test starter`, `-test solution` ou `-test <arquivo.ts>` na linha de comando: num checkpoint,
    /// roda os testes com aquele código; no laboratório e nos desafios, `solution` põe as soluções
    /// como peças do aluno. Serve para conferir o painel de testes e os desafios sem clicar.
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
