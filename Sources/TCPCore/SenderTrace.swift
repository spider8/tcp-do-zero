import Foundation

/// Uma conexão vista pelo emissor: os segmentos que passaram entre as duas pontas, com o
/// destino de cada um, e o que o emissor sabia em cada passo. É mais uma leitura do registro:
/// o diagrama de sequência, o gráfico tempo × sequência e a janela do emissor saem daqui.
public struct SenderTrace: Hashable, Sendable {
    /// Um segmento TCP de ponta a ponta. Cada salto no caminho é um quadro diferente no
    /// registro; aqui eles viram uma mensagem só, da saída numa ponta à chegada na outra.
    public struct Message: Hashable, Sendable, Identifiable {
        public enum Fate: Hashable, Sendable {
            case arrived
            case lost
            /// A execução acabou antes de ele chegar.
            case unknown
        }

        /// O quadro que saiu da ponta de origem.
        public let id: Int
        /// Do emissor para o receptor (dados), ou o contrário (acks).
        public let outbound: Bool
        public let sentStep: Int
        public let sentAt: Int
        public let fate: Fate
        /// Passo e tempo da chegada ou da perda; o fim da execução quando o destino é incerto.
        public let endStep: Int
        public let endAt: Int
        public let tcp: TCPHeader
        /// O mesmo trecho de sequência já tinha saído antes.
        public let retransmit: Bool

        /// Números de sequência que o segmento ocupa: os dados, mais 1 para SYN e para FIN.
        public var length: Int {
            tcp.len + (tcp.flags.contains("SYN") ? 1 : 0) + (tcp.flags.contains("FIN") ? 1 : 0)
        }

        public var seq: Int { tcp.relSeq ?? 0 }
    }

    /// O que o emissor sabia depois de um passo.
    public struct Moment: Hashable, Sendable {
        /// Tudo até aqui foi reconhecido (número de sequência relativo).
        public let acked: Int
        /// O próximo número de sequência a sair.
        public let next: Int
        /// A última janela anunciada pelo receptor; nil antes de ouvir o outro lado.
        public let window: Int?
        public let retransmissions: Int
        public let timer: RetransmissionTimer?
        /// Segmentos guardados, sem ack que os cubra, na ordem do fluxo.
        public let outstanding: [Message]
    }

    public let sender: String
    public let receiver: String
    public let messages: [Message]
    /// Números de sequência do fluxo inteiro: SYN, os bytes e FIN.
    public let span: Int
    /// O último instante com alguma coisa desta conexão.
    public let lastAt: Int

    private let simulation: Simulation
    private let local: Endpoint
    private let remote: Endpoint

    struct Endpoint: Hashable, Sendable {
        let ip: String
        let port: Int

        init?(_ text: String) {
            guard let colon = text.lastIndex(of: ":"), let port = Int(text[text.index(after: colon)...]) else { return nil }
            ip = String(text[..<colon])
            self.port = port
        }
    }

    /// As conexões que dá para acompanhar: o lado cliente de cada fluxo do cenário.
    public static func clients(in simulation: Simulation) -> [String] {
        var seen: [String] = []
        for flow in simulation.flows where !seen.contains(flow.client) { seen.append(flow.client) }
        return seen
    }

    public init?(_ simulation: Simulation, client: String) {
        guard let flow = simulation.flows.first(where: { $0.client == client }),
              let conn = simulation.states.lazy.flatMap(\.conns).first(where: { $0.node == client && $0.role == "client" }),
              let local = Endpoint(conn.local),
              let remote = Endpoint(conn.remote)
        else { return nil }

        self.simulation = simulation
        self.local = local
        self.remote = remote
        sender = client
        receiver = flow.server
        span = flow.bytes + 2

        let receiverNode = simulation.topology.nodes.first { $0.ifaces.contains { $0.ip == remote.ip } }?.name
        messages = Self.messages(in: simulation, sender: client, receiver: receiverNode, local: local, remote: remote)
        lastAt = messages.map { max($0.sentAt, $0.fate == .unknown ? $0.sentAt : $0.endAt) }.max() ?? 0
    }

    /// Junta os saltos de cada segmento: o quadro que sai de uma ponta e o que chega na outra
    /// (ou se perde no caminho) têm o mesmo cabeçalho TCP, e o caminho entrega na ordem.
    private static func messages(
        in sim: Simulation, sender: String, receiver: String?, local: Endpoint, remote: Endpoint
    ) -> [Message] {
        struct Key: Hashable {
            let outbound: Bool
            let seq: UInt32
            let ack: UInt32?
            let flags: [String]
            let len: Int
        }

        func key(_ frame: Frame) -> Key? {
            guard let ip = frame.ip, let tcp = frame.tcp else { return nil }
            if ip.src == local.ip, ip.dst == remote.ip, tcp.srcPort == local.port, tcp.dstPort == remote.port {
                return Key(outbound: true, seq: tcp.seq, ack: tcp.ack, flags: tcp.flags, len: tcp.len)
            }
            if ip.src == remote.ip, ip.dst == local.ip, tcp.srcPort == remote.port, tcp.dstPort == local.port {
                return Key(outbound: false, seq: tcp.seq, ack: tcp.ack, flags: tcp.flags, len: tcp.len)
            }
            return nil
        }

        struct Pending {
            let frame: Int
            let step: Int
            let at: Int
            var end: (Message.Fate, Int, Int)?
        }

        var order: [Pending] = []
        var waiting: [Key: [Int]] = [:]
        let lastStep = max(0, sim.events.count - 1)

        for (step, event) in sim.events.enumerated() {
            guard let id = event.frame, sim.frames.indices.contains(id), let k = key(sim.frames[id]) else { continue }
            let origin = k.outbound ? sender : receiver
            let target = k.outbound ? receiver : sender
            switch event.kind {
            case .send where event.node == origin:
                waiting[k, default: []].append(order.count)
                order.append(Pending(frame: id, step: step, at: event.t))
            case .arrive where event.node == target && event.ignored != true:
                if let i = waiting[k]?.first {
                    waiting[k]?.removeFirst()
                    order[i].end = (.arrived, step, event.t)
                }
            case .drop:
                if let i = waiting[k]?.first {
                    waiting[k]?.removeFirst()
                    order[i].end = (.lost, step, event.t)
                }
            default:
                break
            }
        }

        var sentBefore: [Bool: Set<Int>] = [:]
        return order.map { p in
            let tcp = sim.frames[p.frame].tcp!
            let outbound = key(sim.frames[p.frame])!.outbound
            let (fate, endStep, endAt) = p.end ?? (.unknown, lastStep, sim.endedAt)
            let occupies = tcp.len > 0 || tcp.flags.contains("SYN") || tcp.flags.contains("FIN")
            let seq = tcp.relSeq ?? 0
            let again = occupies && sentBefore[outbound, default: []].contains(seq)
            if occupies { sentBefore[outbound, default: []].insert(seq) }
            return Message(
                id: p.frame, outbound: outbound, sentStep: p.step, sentAt: p.at,
                fate: fate, endStep: endStep, endAt: endAt, tcp: tcp, retransmit: again || tcp.retransmit
            )
        }
    }

    /// O emissor depois do passo `step`.
    public func moment(atStep step: Int) -> Moment {
        let sent = messages.filter { $0.outbound && $0.sentStep <= step }
        let heard = messages.filter { !$0.outbound && $0.fate == .arrived && $0.endStep <= step }
        let acked = heard.compactMap(\.tcp.relAck).max() ?? 0
        let window = heard.last?.tcp.window

        let conn = state(atStep: step)
        let next = sent.map { $0.seq + $0.length }.max() ?? 0

        // O último envio de cada trecho ainda sem ack é o que está guardado.
        var latest: [Int: Message] = [:]
        for m in sent where m.length > 0 && m.seq + m.length > acked { latest[m.seq] = m }
        let outstanding = latest.values.sorted { $0.seq < $1.seq }

        return Moment(
            acked: acked,
            next: next,
            window: window,
            retransmissions: conn?.sender.retransmissions ?? 0,
            timer: conn?.sender.timer,
            outstanding: outstanding
        )
    }

    /// O estado da conexão do emissor no registro, depois do passo.
    public func state(atStep step: Int) -> ConnectionState? {
        guard simulation.events.indices.contains(step) else { return nil }
        return simulation.connections(after: simulation.events[step]).first { $0.node == sender && $0.role == "client" }
    }
}
