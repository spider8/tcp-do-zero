import Foundation

/// A simulação vista passo a passo: cada evento do registro é um passo, e os quadros no fio
/// aparecem entre o passo em que saíram e o passo em que chegaram ou se perderam.
public struct Playback: Hashable, Sendable {
    /// Um quadro a caminho de um nó. Num enlace compartilhado, como a LAN, o mesmo quadro
    /// vira um voo para cada nó que o recebe.
    public struct Flight: Hashable, Sendable, Identifiable {
        public let id: Int
        public let frame: Int
        public let link: String
        public let from: String
        /// nil quando não havia ninguém do outro lado.
        public let to: String?
        public let sentStep: Int
        public let endStep: Int
        public let sentAt: Int
        public let endAt: Int
        /// Perdido no meio do enlace: o fim do voo é a metade do caminho.
        public let lost: Bool
    }

    public struct Packet: Hashable, Sendable, Identifiable {
        public let flight: Flight
        /// De 0 (saindo) a 1 (chegando). Um quadro perdido para em 0,5.
        public let progress: Double
        /// Este é o passo em que ele se perdeu.
        public let vanishing: Bool

        public var id: Int { flight.id }
    }

    public let simulation: Simulation
    public let flights: [Flight]

    public init(_ simulation: Simulation) {
        self.simulation = simulation
        var sends: [Int: (step: Int, event: NetEvent)] = [:]
        var flights: [Flight] = []
        let topology = simulation.topology
        for (i, e) in simulation.events.enumerated() {
            guard let frame = e.frame else { continue }
            switch e.kind {
            case .send:
                sends[frame] = (i, e)
            case .arrive, .drop:
                guard let (step, sent) = sends[frame], let from = sent.node, let link = sent.link else { continue }
                let to = e.kind == .arrive
                    ? e.node
                    : topology.nodes(on: link).first { $0.name != from }?.name
                flights.append(Flight(
                    id: flights.count, frame: frame, link: link, from: from, to: to,
                    sentStep: step, endStep: i, sentAt: sent.t, endAt: e.t, lost: e.kind == .drop
                ))
            case .app, .crash:
                continue
            }
        }
        self.flights = flights
    }

    public var stepCount: Int { simulation.events.count }

    public func time(ofStep step: Int) -> Int {
        simulation.events.indices.contains(step) ? simulation.events[step].t : 0
    }

    /// Os quadros no fio depois do passo, na posição que o relógio daquele passo dá.
    public func packets(atStep step: Int) -> [Packet] {
        let t = Double(time(ofStep: step))
        return flights.compactMap { f in
            guard f.sentStep <= step, step <= f.endStep else { return nil }
            let span = Double(f.endAt - f.sentAt)
            var fraction = span > 0 ? min(max((t - Double(f.sentAt)) / span, 0), 1) : (step == f.endStep ? 1 : 0)
            if f.lost { fraction *= 0.5 }
            return Packet(flight: f, progress: fraction, vanishing: f.lost && step == f.endStep)
        }
    }
}
