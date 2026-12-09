import Foundation

/// O registro de uma execução da rede de bolso, como o `net.ts` produz.
///
/// É a fonte única da interface: a tela da rede, o diagrama de sequência e o gráfico
/// tempo × sequência são leituras deste registro.
public struct Simulation: Decodable, Hashable, Sendable {
    public enum Status: String, Decodable, Sendable {
        /// Todos os fluxos chegaram íntegros e as conexões fecharam.
        case ok
        /// O tempo do cenário acabou antes disso.
        case incomplete
        /// Uma peça lançou exceção ou quebrou o contrato.
        case crash
    }

    public let scenario: String
    public let status: Status
    /// Milissegundo do relógio virtual em que a execução parou.
    public let endedAt: Int
    public let events: [NetEvent]
    /// Cada quadro posto no fio; `NetEvent.frame` é o índice aqui.
    public let frames: [Frame]
    /// O estado das conexões, guardado só quando muda; `NetEvent.state` aponta para cá.
    public let states: [StateSnapshot]
    public let flows: [FlowSummary]
    public let crash: Crash?
    /// O que o código do aluno escreveu com `console.log`.
    public let logs: [String]
    public let topology: Topology

    /// O estado das conexões depois do passo que produziu o evento.
    public func connections(after event: NetEvent) -> [ConnectionState] {
        states.indices.contains(event.state) ? states[event.state].conns : []
    }
}

/// A rede que rodou: nós, interfaces, enlaces e a tabela do roteador.
public struct Topology: Decodable, Hashable, Sendable {
    public struct Node: Decodable, Hashable, Sendable {
        public let name: String
        /// "host" ou "router".
        public let kind: String
        public let ifaces: [Interface]
    }

    public struct Interface: Decodable, Hashable, Sendable {
        public let name: String
        public let ip: String
        public let mac: String
        public let link: String
    }

    public struct Link: Decodable, Hashable, Sendable {
        public let name: String
        /// Atraso de uma ponta à outra, em ms.
        public let latency: Int
    }

    public struct Route: Decodable, Hashable, Sendable {
        public let prefix: String
        public let length: Int
        public let nextHop: String?
        public let iface: Int
    }

    public let nodes: [Node]
    public let links: [Link]
    public let routes: [Route]

    public func node(_ name: String) -> Node? {
        nodes.first { $0.name == name }
    }

    /// A interface número `index` de um nó, na ordem em que o motor as criou.
    public func iface(_ index: Int, of node: String) -> Interface? {
        guard let ifaces = self.node(node)?.ifaces, ifaces.indices.contains(index) else { return nil }
        return ifaces[index]
    }

    /// Quem tem este endereço Ethernet.
    public func owner(ofMAC mac: String) -> Node? {
        nodes.first { $0.ifaces.contains { $0.mac == mac } }
    }

    /// Os nós ligados a um enlace.
    public func nodes(on link: String) -> [Node] {
        nodes.filter { $0.ifaces.contains { $0.link == link } }
    }
}

public struct NetEvent: Decodable, Hashable, Sendable {
    public enum Kind: String, Decodable, Sendable {
        /// Uma aplicação abriu, escreveu, leu ou fechou.
        case app
        /// Um quadro saiu de uma interface.
        case send
        /// Um quadro chegou a uma interface (`ignored` quando não era para ela).
        case arrive
        /// Um quadro se perdeu no enlace.
        case drop
        /// A execução parou numa exceção; os detalhes estão em `Simulation.crash`.
        case crash
    }

    public let t: Int
    public let kind: Kind
    /// Índice em `Simulation.states`; −1 antes de existir alguma conexão.
    public let state: Int
    public let node: String?
    public let iface: Int?
    public let link: String?
    public let frame: Int?
    public let text: String?
    public let reason: String?
    public let ignored: Bool?
    /// No roteador: a rota que a tabela manda usar, para comparar com o que a peça fez.
    public let expectedRoute: ExpectedRoute?
}

public struct ExpectedRoute: Decodable, Hashable, Sendable {
    public let route: String?
    public let iface: Int?
    public let nextHop: String?
    /// "sem rota" ou "TTL esgotado" quando o certo é descartar.
    public let drop: String?
}

public struct Frame: Decodable, Hashable, Sendable {
    public let id: Int
    public let src: String
    public let dst: String
    /// "ipv4" ou "arp".
    public let type: String
    public let arp: ARPHeader?
    public let ip: IPHeader?
    public let tcp: TCPHeader?
}

public struct ARPHeader: Decodable, Hashable, Sendable {
    public let op: String
    public let senderMac: String
    public let senderIp: String
    public let targetMac: String
    public let targetIp: String
}

public struct IPHeader: Decodable, Hashable, Sendable {
    public let src: String
    public let dst: String
    public let ttl: Int
}

public struct TCPHeader: Decodable, Hashable, Sendable {
    public enum Kind: String, Decodable, Sendable {
        case syn, synack, data, ack, fin, rst
    }

    public let srcPort: Int
    public let dstPort: Int
    public let seq: UInt32
    public let ack: UInt32?
    public let window: Int
    public let flags: [String]
    public let kind: Kind
    /// Bytes de dados, sem contar SYN e FIN.
    public let len: Int
    public let preview: String
    /// Número de sequência relativo ao ISN de quem mandou (o SYN é 0).
    public let relSeq: Int?
    public let relAck: Int?
    public let retransmit: Bool
}

public struct StateSnapshot: Decodable, Hashable, Sendable {
    public let t: Int
    public let conns: [ConnectionState]
}

public struct ConnectionState: Decodable, Hashable, Sendable {
    public let node: String
    /// "client" ou "server".
    public let role: String
    public let local: String
    public let remote: String
    /// LISTEN, SYN_SENT, ESTABLISHED, FIN_WAIT, CLOSED e afins, deduzido do que passou pelo fio.
    public let state: String
    public let sender: SenderState
    public let receiver: ReceiverState
}

public struct SenderState: Decodable, Hashable, Sendable {
    public let inFlight: Int
    public let retransmissions: Int
    public let buffered: Int
    /// Só quando o emissor tem `inspect()`, como o de referência.
    public let timer: RetransmissionTimer?
}

public struct RetransmissionTimer: Decodable, Hashable, Sendable {
    public let rto: Double
    /// Milissegundo em que o temporizador vence; nil quando está parado.
    public let deadline: Double?

    /// Quanto falta para vencer no instante `clock`; nil com o temporizador parado.
    public func remaining(at clock: Int) -> Int? {
        deadline.map { max(0, Int($0) - clock) }
    }
}

public struct ReceiverState: Decodable, Hashable, Sendable {
    /// Relativo ao ISN do outro lado; nil antes do SYN.
    public let ackno: Int?
    public let window: Int
    public let pending: Int
    public let pushed: Int
    public let popped: Int
}

public struct FlowSummary: Decodable, Hashable, Sendable {
    public let client: String
    public let server: String
    public let dst: String
    public let bytes: Int
    public let delivered: Int
    public let intact: Bool
    public let closed: Bool
    public let aborted: Bool
    /// O cenário espera que este fluxo não complete (destino inalcançável).
    public let expectFailure: Bool
}

public struct Crash: Decodable, Hashable, Sendable {
    public struct Location: Decodable, Hashable, Sendable {
        public let function: String?
        /// Nome do arquivo do aluno, sem `.ts`.
        public let file: String
        public let line: Int
        public let column: Int
    }

    public let name: String
    public let message: String
    /// A peça que quebrou o contrato, quando foi isso.
    public let piece: String?
    /// Onde no código do aluno; nil quando a exceção nasceu fora dele.
    public let at: Location?
}
