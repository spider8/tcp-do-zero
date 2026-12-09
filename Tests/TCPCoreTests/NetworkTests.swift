import Foundation
import Testing
@testable import TCPCore

private let runner = NetworkRunner(sources: try! StackSources.load(from: StackSources.resourceDirectory))

private func simulate(_ scenario: String, _ files: SourceFile...) async -> Simulation? {
    guard case .finished(let sim) = await runner.run(scenario: scenario, files: files) else { return nil }
    return sim
}

private extension Simulation {
    /// Quadros postos no fio por um nó, na ordem.
    func sent(by node: String) -> [Frame] {
        events.filter { $0.kind == .send && $0.node == node }.compactMap { $0.frame.map { frames[$0] } }
    }

    func sendEvent(by node: String, where match: (TCPHeader) -> Bool) -> NetEvent? {
        events.first { e in
            guard e.kind == .send, e.node == node, let id = e.frame, let tcp = frames[id].tcp else { return false }
            return match(tcp)
        }
    }
}

@Test func watchdogIsAvailable() {
    #expect(Watchdog.isAvailable)
}

@Test(arguments: ["handshake", "perda", "janela", "roteamento"])
func referenceStackCompletesEveryScenario(scenario: String) async throws {
    let sim = try #require(await simulate(scenario))
    #expect(sim.status == .ok, "\(scenario): \(sim.flows)")
    #expect(sim.crash == nil)
    for flow in sim.flows where !flow.expectFailure {
        #expect(flow.intact && flow.closed)
    }
}

@Test func handshakeStartsWithARPAndThreeWayHandshake() async throws {
    let sim = try #require(await simulate("handshake"))
    let first = try #require(sim.sent(by: "ana").first?.arp)
    #expect(first.op == "request" && first.targetIp == "10.0.0.1")
    #expect(sim.events.contains { $0.kind == .arrive && $0.node == "bia" && $0.ignored == false })

    let kinds = sim.sent(by: "ana").compactMap(\.tcp?.kind) + sim.sent(by: "web").compactMap(\.tcp?.kind)
    #expect(kinds.first == .syn)
    #expect(sim.sent(by: "web").compactMap(\.tcp).first?.kind == .synack)

    let syn = try #require(sim.sent(by: "r1").first { $0.tcp?.kind == .syn })
    #expect(syn.ip?.ttl == 63)
}

@Test func lostSegmentIsRetransmittedWhenTheTimerExpires() async throws {
    let sim = try #require(await simulate("perda"))

    let drops = sim.events.filter { $0.kind == .drop }
    #expect(drops.count == 1)
    #expect(drops.first.flatMap { $0.frame.map { sim.frames[$0].tcp?.relSeq } } == 1001)

    // O ISN de ana fica a 500 do fim do espaço de 32 bits: o seq 1001 dá a volta.
    let lost = try #require(sim.sent(by: "ana").compactMap(\.tcp).first { $0.relSeq == 1001 })
    #expect(lost.seq == 501)

    let dupAcks = sim.events.filter { e in
        e.kind == .arrive && e.node == "ana" && e.frame.map { sim.frames[$0].tcp?.relAck == 1001 } == true
    }
    #expect(dupAcks.count == 2)

    let lastNewAck = try #require(dupAcks.first)
    let retransmission = try #require(sim.sendEvent(by: "ana") { $0.retransmit && $0.relSeq == 1001 })
    #expect(retransmission.t - lastNewAck.t == 1000)

    let state = try #require(sim.connections(after: retransmission).first { $0.node == "ana" })
    #expect(state.sender.retransmissions == 1)
    #expect(state.sender.timer?.rto == 2000)
    // ana escreveu tudo e fechou antes do SYN, então o FIN foi junto com o segmento 2001.
    #expect(state.state == "FIN_WAIT")
}

@Test func fullWindowIsProbedWithoutBackoff() async throws {
    let sim = try #require(await simulate("janela"))
    #expect(sim.sent(by: "web").contains { $0.tcp?.window == 0 })

    let probes = sim.events.filter { e in
        e.kind == .send && e.node == "ana" && e.frame.map { sim.frames[$0].tcp?.len == 1 && sim.frames[$0].tcp?.retransmit == true } == true
    }
    #expect(probes.count >= 2)
    let gaps = zip(probes.dropFirst(), probes).map { $0.t - $1.t }
    #expect(gaps.allSatisfy { $0 >= 1000 && $0 < 2000 }, "\(gaps)")
}

@Test func routerSendsUnknownDestinationsToTheDefaultRoute() async throws {
    let sim = try #require(await simulate("roteamento"))
    let toInternet = try #require(sim.events.first { e in
        e.kind == .arrive && e.node == "r1" && e.frame.map { sim.frames[$0].ip?.dst == "8.8.8.8" } == true
    })
    #expect(toInternet.expectedRoute?.route == "0.0.0.0/0")
    #expect(toInternet.expectedRoute?.iface == 2)
    #expect(sim.events.contains { $0.kind == .drop && $0.link == "isp" })

    let unreachable = try #require(sim.flows.first { $0.expectFailure })
    #expect(unreachable.delivered == 0)
}

@Test func runsAreDeterministic() async throws {
    let a = try #require(await simulate("perda"))
    let b = try #require(await simulate("perda"))
    #expect(a == b)
}

// MARK: Peças do aluno

private let reassemblerWithoutBuffer = SourceFile(name: "reassembler", code: """
class Reassembler {
  constructor(private output: ByteStream) {}

  insert(firstIndex: number, data: string, isLastSubstring: boolean): void {
    if (firstIndex === this.output.bytesPushed()) this.output.push(data);
    if (isLastSubstring && firstIndex + data.length === this.output.bytesPushed()) this.output.close();
  }

  bytesPending(): number { return 0; }
}
""")

@Test func reassemblerThatDropsOutOfOrderDataCostsAnotherRetransmission() async throws {
    let reference = try #require(await simulate("perda"))
    let sim = try #require(await simulate("perda", reassemblerWithoutBuffer))
    #expect(sim.status == .ok)
    #expect(sim.sendEvent(by: "ana") { $0.retransmit && $0.relSeq == 2001 } != nil)
    #expect(reference.sendEvent(by: "ana") { $0.retransmit && $0.relSeq == 2001 } == nil)
    #expect(sim.endedAt > reference.endedAt)
}

@Test func firstMatchRouterSendsTrafficTheWrongWay() async throws {
    let router = SourceFile(name: "router", code: """
    class Router {
      private routes: { prefix: number; length: number; nextHop: string | null; n: number }[] = [];

      constructor(private interfaces: NetworkInterface[]) {}

      addRoute(prefix: string, length: number, nextHop: string | null, n: number) {
        this.routes.push({ prefix: ipToNumber(prefix), length, nextHop, n });
      }

      route() {
        for (const iface of this.interfaces) {
          for (const d of iface.datagramsReceived().splice(0)) {
            const dst = ipToNumber(d.dst);
            const r = this.routes.find(r => r.length === 0 || (dst ^ r.prefix) >>> (32 - r.length) === 0);
            if (!r || d.ttl <= 1) continue;
            d.ttl--;
            this.interfaces[r.n].sendDatagram(d, r.nextHop ?? d.dst);
          }
        }
      }
    }
    """)
    let sim = try #require(await simulate("roteamento", router))
    #expect(sim.status == .incomplete)
    let toWeb = try #require(sim.events.first { e in
        e.kind == .arrive && e.node == "r1" && e.frame.map { sim.frames[$0].ip?.dst == "192.168.7.10" } == true
    })
    #expect(toWeb.expectedRoute?.iface == 1)
    // A rota padrão vem primeiro na tabela: r1 pergunta pelo provedor em vez de entregar a web.
    #expect(sim.events.contains { e in
        e.kind == .send && e.node == "r1" && e.link == "isp" && e.frame.map { sim.frames[$0].arp?.targetIp == "172.16.0.2" } == true
    })
    #expect(!sim.events.contains { $0.kind == .arrive && $0.node == "web" && $0.ignored == false && $0.frame.map { sim.frames[$0].ip != nil } == true })
}

@Test func exceptionInStudentCodePointsAtTheLine() async throws {
    let router = SourceFile(name: "router", code: """
    class Router {
      constructor(private interfaces: NetworkInterface[]) {}
      addRoute() {}
      route() {
        const best: any = undefined;
        this.interfaces[best.n].sendDatagram(null, '');
      }
    }
    """)
    let sim = try #require(await simulate("handshake", router))
    #expect(sim.status == .crash)
    let crash = try #require(sim.crash)
    #expect(crash.name == "TypeError")
    #expect(crash.at?.file == "router")
    #expect(crash.at?.line == 6)
    #expect(sim.events.last?.kind == .crash)
}

@Test func brokenContractNamesThePiece() async throws {
    let receiver = SourceFile(name: "receiver", code: """
    class TCPReceiver {
      constructor(private reassembler: Reassembler, private stream: ByteStream) {}
      receive(msg: TCPSenderMessage) {}
      send(): TCPReceiverMessage {
        return { ackno: null, windowSize: 70000, RST: false };
      }
    }
    """)
    let sim = try #require(await simulate("handshake", receiver))
    #expect(sim.status == .crash)
    #expect(sim.crash?.piece == "TCPReceiver")
    #expect(sim.crash?.message.contains("70000") == true)
}

@Test func consoleLogReachesTheLog() async throws {
    let reassembler = SourceFile(name: "reassembler", code: """
    console.log('carregou', 1 + 1);
    """)
    let sim = try #require(await simulate("handshake", reassembler))
    #expect(sim.logs == ["carregou 2"])
    #expect(sim.status == .ok)
}

@Test func syntaxErrorStopsBeforeRunning() async {
    let file = SourceFile(name: "reassembler", code: "class Reassembler {\n  insert( {\n}\n")
    guard case .compileFailed(let error) = await runner.run(scenario: "perda", files: [file]) else {
        Issue.record("esperava erro de compilação")
        return
    }
    #expect(error.file == "reassembler")
    #expect(error.message.hasPrefix("SyntaxError"))
    #expect(error.line != nil)
}

@Test func topLevelExceptionIsReportedWithItsLine() async {
    let file = SourceFile(name: "reassembler", code: "const a = 1;\nnaoExiste();\n")
    guard case .compileFailed(let error) = await runner.run(scenario: "perda", files: [file]) else {
        Issue.record("esperava erro ao carregar")
        return
    }
    #expect(error.message.hasPrefix("ReferenceError"))
    #expect(error.line == 2)
}

@Test func infiniteLoopTimesOut() async {
    let file = SourceFile(name: "reassembler", code: """
    class Reassembler {
      constructor(private output: ByteStream) {}
      insert(firstIndex: number, data: string, isLast: boolean) { while (true) {} }
      bytesPending() { return 0; }
    }
    """)
    let outcome = await runner.run(scenario: "handshake", files: [file])
    #expect(outcome == .timeout)
}
