import Foundation
import Testing
@testable import TCPCore

private let runner = NetworkRunner(sources: try! StackSources.load(from: StackSources.resourceDirectory))

private func playback(_ scenario: String) async throws -> Playback {
    guard case .finished(let sim) = await runner.run(scenario: scenario) else {
        throw CancellationError()
    }
    return Playback(sim)
}

@Test func topologyMatchesThePocketNetwork() async throws {
    let p = try await playback("handshake")
    let t = p.simulation.topology
    #expect(t.nodes.map(\.name) == ["ana", "bia", "web", "r1"])
    #expect(t.nodes(on: "lan").map(\.name) == ["ana", "bia", "r1"])
    #expect(t.owner(ofMAC: "02:00:00:00:00:11")?.name == "r1")
    #expect(t.routes.count == 4)
}

@Test func broadcastBecomesOneFlightPerReceiver() async throws {
    let p = try await playback("handshake")
    let arpRequest = p.flights.filter { $0.frame == 0 }
    #expect(Set(arpRequest.compactMap(\.to)) == ["bia", "r1"])
    #expect(arpRequest.allSatisfy { $0.link == "lan" && $0.endAt - $0.sentAt == 1 })
}

@Test func packetsMoveWithTheClockAndDisappearAfterArriving() async throws {
    let p = try await playback("perda")
    // O SYN atravessa o enlace de 20 ms entre r1 e web.
    let syn = try #require(p.flights.first { $0.link == "wan" && p.simulation.frames[$0.frame].tcp?.kind == .syn })
    let atSend = p.packets(atStep: syn.sentStep).first { $0.flight == syn }
    let atArrival = p.packets(atStep: syn.endStep).first { $0.flight == syn }
    #expect(atSend?.progress == 0)
    #expect(atArrival?.progress == 1)
    #expect(!p.packets(atStep: syn.endStep + 1).contains { $0.flight == syn })

    // Um passo no meio do voo dá uma posição no meio do caminho.
    let middle = (syn.sentStep...syn.endStep).first { p.time(ofStep: $0) > syn.sentAt && p.time(ofStep: $0) < syn.endAt }
    if let middle {
        let packet = p.packets(atStep: middle).first { $0.flight == syn }
        #expect(packet.map { $0.progress > 0 && $0.progress < 1 } == true)
    }
}

@Test func lostSegmentStopsHalfway() async throws {
    let p = try await playback("perda")
    let lost = try #require(p.flights.first { $0.lost })
    #expect(lost.to == "web")
    let packet = try #require(p.packets(atStep: lost.endStep).first { $0.flight == lost })
    #expect(packet.progress == 0.5)
    #expect(packet.vanishing)
}

@Test func eventTextReadsLikeTheNarration() async throws {
    let p = try await playback("perda")
    let sim = p.simulation
    let texts = sim.events.map(sim.text(for:))

    #expect(texts.first { $0.title.hasPrefix("ana pergunta") }?.route == "ana → todos da LAN")
    #expect(texts.contains { $0.title == "r1 responde: 10.0.0.1 está em 02:00:00:00:00:01" })
    // O pedido é para todos; a resposta passa pelo hub mas é só para ana.
    #expect(!texts.contains { $0.title == "bia ignora ARP ?" })
    #expect(texts.contains { $0.title == "bia ignora ARP" })
    #expect(texts.contains { $0.title == "DATA 1001 se perde" })
    #expect(texts.contains { $0.title == "ana reenvia DATA 1001 ↻" })
    #expect(texts.contains { $0.detail.hasPrefix("A rota mais específica é 192.168.7.0/24: sai pela eth1") })
    #expect(texts.contains { $0.route == "ana → r1" && $0.title == "ana envia SYN" })
}

@Test func labelsAndTags() async throws {
    let p = try await playback("perda")
    let labels = Set(p.simulation.frames.map(\.label))
    #expect(labels.isSuperset(of: ["ARP ?", "ARP", "SYN", "SYN+ACK", "DATA 1", "DATA 2001 + FIN", "ACK 1001", "FIN"]))
    #expect(p.simulation.frames.first { $0.label == "DATA 1" }?.tag == .data)
    #expect(p.simulation.frames.first { $0.label == "SYN+ACK" }?.tag == .syn)
}
