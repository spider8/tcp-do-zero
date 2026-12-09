import Foundation

/// Um desafio: um cenário mais duro que os da Rede de bolso, que a pilha precisa completar
/// dentro de um prazo do relógio virtual.
public struct Challenge: Hashable, Sendable, Identifiable {
    /// O nome do cenário no motor.
    public let id: String
    public let title: String
    public let summary: String
    /// O que mais pesa no resultado.
    public let stresses: String
    /// Prazo em ms do relógio virtual. A referência termina com folga.
    public let deadline: Int

    public static let all: [Challenge] = [
        Challenge(
            id: "desafio-rajada",
            title: "Rajada",
            summary: "ana manda 10.000 bytes e o enlace derruba cinco segmentos seguidos, só na primeira vez que passam.",
            stresses: "Reassembler e o temporizador do emissor",
            deadline: 8000
        ),
        Challenge(
            id: "desafio-leitor",
            title: "Leitor lento",
            summary: "web aceita 800 bytes de cada vez e lê 100 a cada 100 ms. ana tem 12.000 bytes para mandar.",
            stresses: "a janela do receptor e a sondagem com janela zero",
            deadline: 20000
        ),
        Challenge(
            id: "desafio-rush",
            title: "Hora do rush",
            summary: "ana e bia mandam 20.000 bytes cada uma para a mesma porta de web, ao mesmo tempo, com 15% de perda no caminho.",
            stresses: "ARP no hub, duas conexões e perdas nos dois sentidos",
            deadline: 4000
        ),
        Challenge(
            id: "desafio-perdas",
            title: "Link ruim",
            summary: "64 KB por um enlace que perde um em cada cinco segmentos, dados e acks.",
            stresses: "o RTO dobrando e voltando ao inicial a cada ack novo",
            deadline: 100_000
        ),
    ]

    public struct Verdict: Hashable, Sendable {
        public let passed: Bool
        /// Quando a execução parou, em ms.
        public let endedAt: Int
        public let delivered: Int
        public let total: Int
        public let retransmissions: Int
        /// Uma frase com o porquê do resultado.
        public let reason: String
    }

    public func verdict(_ simulation: Simulation) -> Verdict {
        let delivered = simulation.flows.reduce(0) { $0 + $1.delivered }
        let total = simulation.flows.reduce(0) { $0 + $1.bytes }
        let retransmissions = simulation.frames.filter { $0.tcp?.retransmit == true }.count
        let passed: Bool
        let reason: String
        if let crash = simulation.crash {
            passed = false
            reason = "Uma peça quebrou: \(crash.message)"
        } else if simulation.status != .ok {
            passed = false
            if simulation.flows.contains(where: \.aborted) {
                reason = "Uma conexão desistiu depois de retransmissões demais."
            } else {
                reason = "Só \(Self.bytes(delivered)) de \(Self.bytes(total)) chegaram íntegros antes de \(Self.seconds(simulation.endedAt))."
            }
        } else if simulation.endedAt > deadline {
            passed = false
            reason = "Tudo chegou, mas em \(Self.seconds(simulation.endedAt)), depois do prazo de \(Self.seconds(deadline))."
        } else {
            passed = true
            reason = "Tudo chegou íntegro em \(Self.seconds(simulation.endedAt)), dentro do prazo de \(Self.seconds(deadline))."
        }
        return Verdict(passed: passed, endedAt: simulation.endedAt, delivered: delivered, total: total,
                       retransmissions: retransmissions, reason: reason)
    }

    public static func seconds(_ ms: Int) -> String {
        let s = Double(ms) / 1000
        return s.formatted(.number.precision(.fractionLength(s < 10 ? 1 : 0)).locale(Locale(identifier: "pt_BR"))) + " s"
    }

    static func bytes(_ n: Int) -> String {
        n.formatted(.number.locale(Locale(identifier: "pt_BR"))) + " B"
    }
}
