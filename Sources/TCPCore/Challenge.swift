import Foundation

/// A challenge: a tougher scenario than the Pocket Network lessons, which the stack must complete
/// within a virtual-clock deadline.
public struct Challenge: Hashable, Sendable, Identifiable {
    /// Scenario ID in the JS engine.
    public let id: String
    public let title: String
    public let summary: String
    /// What this challenge stresses most.
    public let stresses: String
    /// Deadline in virtual-clock ms. The reference stack finishes with room to spare.
    public let deadline: Int

    public static var all: [Challenge] { all(language: .en) }

    public static func all(language: AppLanguage) -> [Challenge] {
        [
            Challenge(
                id: "desafio-rajada",
                title: language.t("Burst", "Rajada"),
                summary: language.t(
                    "ana sends 10,000 bytes and the link drops five segments in a row, only the first time they pass.",
                    "ana manda 10.000 bytes e o enlace derruba cinco segmentos seguidos, só na primeira vez que passam."
                ),
                stresses: language.t(
                    "Reassembler and the sender timer",
                    "Reassembler e o temporizador do emissor"
                ),
                deadline: 8000
            ),
            Challenge(
                id: "desafio-leitor",
                title: language.t("Slow reader", "Leitor lento"),
                summary: language.t(
                    "web accepts 800 bytes at a time and reads 100 every 100 ms. ana has 12,000 bytes to send.",
                    "web aceita 800 bytes de cada vez e lê 100 a cada 100 ms. ana tem 12.000 bytes para mandar."
                ),
                stresses: language.t(
                    "the receiver window and zero-window probing",
                    "a janela do receptor e a sondagem com janela zero"
                ),
                deadline: 20000
            ),
            Challenge(
                id: "desafio-rush",
                title: language.t("Rush hour", "Hora do rush"),
                summary: language.t(
                    "ana and bia each send 20,000 bytes to the same port on web at the same time, with 15% loss on the link.",
                    "ana e bia mandam 20.000 bytes cada uma para a mesma porta de web, ao mesmo tempo, com 15% de perda no caminho."
                ),
                stresses: language.t(
                    "ARP on the hub, two connections, and loss in both directions",
                    "ARP no hub, duas conexões e perdas nos dois sentidos"
                ),
                deadline: 4000
            ),
            Challenge(
                id: "desafio-perdas",
                title: language.t("Lossy link", "Link ruim"),
                summary: language.t(
                    "64 KB over a link that drops one in five segments, both data and acks.",
                    "64 KB por um enlace que perde um em cada cinco segmentos, dados e acks."
                ),
                stresses: language.t(
                    "RTO doubling and resetting to initial on each new ack",
                    "o RTO dobrando e voltando ao inicial a cada ack novo"
                ),
                deadline: 100_000
            ),
        ]
    }

    public struct Verdict: Hashable, Sendable {
        public let passed: Bool
        /// When the run stopped, in ms.
        public let endedAt: Int
        public let delivered: Int
        public let total: Int
        public let retransmissions: Int
        /// One-sentence explanation of the result.
        public let reason: String
    }

    public func verdict(_ simulation: Simulation, language: AppLanguage = .en) -> Verdict {
        let delivered = simulation.flows.reduce(0) { $0 + $1.delivered }
        let total = simulation.flows.reduce(0) { $0 + $1.bytes }
        let retransmissions = simulation.frames.filter { $0.tcp?.retransmit == true }.count
        let passed: Bool
        let reason: String
        if let crash = simulation.crash {
            passed = false
            reason = language.t(
                "A piece crashed: \(crash.message)",
                "Uma peça quebrou: \(crash.message)"
            )
        } else if simulation.status != .ok {
            passed = false
            if simulation.flows.contains(where: \.aborted) {
                reason = language.t(
                    "A connection gave up after too many retransmissions.",
                    "Uma conexão desistiu depois de retransmissões demais."
                )
            } else {
                let d = Self.bytes(delivered, language: language)
                let tot = Self.bytes(total, language: language)
                let end = Self.seconds(simulation.endedAt, language: language)
                reason = language.t(
                    "Only \(d) of \(tot) arrived intact before \(end).",
                    "Só \(d) de \(tot) chegaram íntegros antes de \(end)."
                )
            }
        } else if simulation.endedAt > deadline {
            passed = false
            let end = Self.seconds(simulation.endedAt, language: language)
            let dl = Self.seconds(deadline, language: language)
            reason = language.t(
                "Everything arrived, but in \(end), past the \(dl) deadline.",
                "Tudo chegou, mas em \(end), depois do prazo de \(dl)."
            )
        } else {
            passed = true
            let end = Self.seconds(simulation.endedAt, language: language)
            let dl = Self.seconds(deadline, language: language)
            reason = language.t(
                "Everything arrived intact in \(end), within the \(dl) deadline.",
                "Tudo chegou íntegro em \(end), dentro do prazo de \(dl)."
            )
        }
        return Verdict(passed: passed, endedAt: simulation.endedAt, delivered: delivered, total: total,
                       retransmissions: retransmissions, reason: reason)
    }

    public static func seconds(_ ms: Int, language: AppLanguage = .en) -> String {
        let s = Double(ms) / 1000
        return s.formatted(.number.precision(.fractionLength(s < 10 ? 1 : 0)).locale(language.locale)) + " s"
    }

    static func bytes(_ n: Int, language: AppLanguage = .en) -> String {
        n.formatted(.number.locale(language.locale)) + " B"
    }
}
