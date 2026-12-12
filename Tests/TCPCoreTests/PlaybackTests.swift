import Foundation
import Testing
@testable import TCPCore

private let runner = NetworkRunner(sources: try! StackSources.load(from: StackSources.resourceDirectory))

private func playback(_ scenario: String, language: AppLanguage = .en) async throws -> Playback {
    guard case .finished(let sim) = await runner.run(scenario: scenario, language: language) else {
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
    let syn = try #require(p.flights.first { $0.link == "wan" && p.simulation.frames[$0.frame].tcp?.kind == .syn })
    let atSend = p.packets(atStep: syn.sentStep).first { $0.flight == syn }
    let atArrival = p.packets(atStep: syn.endStep).first { $0.flight == syn }
    #expect(atSend?.progress == 0)
    #expect(atArrival?.progress == 1)
    #expect(!p.packets(atStep: syn.endStep + 1).contains { $0.flight == syn })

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

@Test func eventTextReadsLikeTheNarrationInEnglish() async throws {
    let p = try await playback("perda", language: .en)
    let sim = p.simulation
    let texts = sim.events.map { sim.text(for: $0, language: .en) }

    #expect(texts.first { $0.title.hasPrefix("ana asks") }?.route == "ana → everyone on LAN")
    #expect(texts.contains { $0.title == "r1 replies: 10.0.0.1 is at 02:00:00:00:00:01" })
    #expect(!texts.contains { $0.title == "bia ignores ARP request" })
    #expect(texts.contains { $0.title == "bia ignores ARP reply" })
    #expect(texts.contains { $0.title == "ARP request arrives at r1" })
    #expect(texts.contains { $0.title == "DATA 1001 is lost" })
    #expect(texts.contains { $0.title == "ana retransmits DATA 1001 ↻" })
    #expect(texts.contains { $0.detail.hasPrefix("Longest matching route is 192.168.7.0/24: exits via eth1") })
    #expect(texts.contains { $0.route == "ana → r1" && $0.title == "ana sends SYN" })
}

@Test func eventTextReadsLikeTheNarrationInPortuguese() async throws {
    let p = try await playback("perda", language: .pt)
    let sim = p.simulation
    let texts = sim.events.map { sim.text(for: $0, language: .pt) }

    #expect(texts.first { $0.title.hasPrefix("ana pergunta") }?.route == "ana → todos da LAN")
    #expect(texts.contains { $0.title == "r1 responde: 10.0.0.1 está em 02:00:00:00:00:01" })
    #expect(!texts.contains { $0.title == "bia ignora pedido ARP" })
    #expect(texts.contains { $0.title == "bia ignora resposta ARP" })
    #expect(texts.contains { $0.title == "pedido ARP chega a r1" })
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

@Test func dataSegmentsReadAsDataNotAsAckInBothLanguages() async throws {
    let simEN = try await playback("perda", language: .en).simulation
    let eventEN = try #require(simEN.events.first { e in
        e.kind == .send && e.node == "ana" && e.frame.map { simEN.frames[$0].tcp?.relSeq == 1001 } == true
    })
    let frameEN = try #require(eventEN.frame.map { simEN.frames[$0] })
    #expect(frameEN.tcp?.flags.contains("ACK") == true)
    #expect(frameEN.kindName(language: .en) == "data")
    #expect(simEN.text(for: eventEN, language: .en).detail == "data 1,000 bytes · seq 1001 · window 32,000 · ack 1")
    #expect(Set(simEN.frames.filter { $0.tag == .data }.map { $0.kindName(language: .en) }) == ["data", "data+FIN"])

    let simPT = try await playback("perda", language: .pt).simulation
    let eventPT = try #require(simPT.events.first { e in
        e.kind == .send && e.node == "ana" && e.frame.map { simPT.frames[$0].tcp?.relSeq == 1001 } == true
    })
    let framePT = try #require(eventPT.frame.map { simPT.frames[$0] })
    #expect(framePT.kindName(language: .pt) == "dados")
    #expect(simPT.text(for: eventPT, language: .pt).detail == "dados 1.000 bytes · seq 1001 · janela 32.000 · ack 1")
    #expect(Set(simPT.frames.filter { $0.tag == .data }.map { $0.kindName(language: .pt) }) == ["dados", "dados+FIN"])
    #expect(simPT.frames.first { $0.label == "ACK 1001" }?.kindName(language: .pt) == "ACK")
}

@Test func arpRequestNamesTheLinkItWasSentOnInBothLanguages() async throws {
    let simEN = try await playback("handshake", language: .en).simulation
    let reqsEN = simEN.events.filter { e in
        e.kind == .send && e.frame.map { simEN.frames[$0].arp?.isRequest == true } == true
    }
    let onLanEN = try #require(reqsEN.first { $0.link == "lan" }.map { simEN.text(for: $0, language: .en) })
    #expect(onLanEN.route == "ana → everyone on LAN")
    #expect(onLanEN.detail.hasPrefix("ARP request to everyone on LAN."))

    let onWanEN = try #require(reqsEN.first { $0.link == "wan" }.map { simEN.text(for: $0, language: .en) })
    #expect(onWanEN.route == "r1 → everyone on link wan")
    #expect(onWanEN.detail.hasPrefix("ARP request to everyone on link wan."))
    #expect(!onWanEN.detail.contains("LAN"))

    let simPT = try await playback("handshake", language: .pt).simulation
    let reqsPT = simPT.events.filter { e in
        e.kind == .send && e.frame.map { simPT.frames[$0].arp?.isRequest == true } == true
    }
    let onLanPT = try #require(reqsPT.first { $0.link == "lan" }.map { simPT.text(for: $0, language: .pt) })
    #expect(onLanPT.route == "ana → todos da LAN")
    #expect(onLanPT.detail.hasPrefix("Pedido ARP para todos da LAN."))

    let onWanPT = try #require(reqsPT.first { $0.link == "wan" }.map { simPT.text(for: $0, language: .pt) })
    #expect(onWanPT.route == "r1 → todos do enlace wan")
    #expect(onWanPT.detail.hasPrefix("Pedido ARP para todos do enlace wan."))
    #expect(!onWanPT.detail.contains("LAN"))
}
