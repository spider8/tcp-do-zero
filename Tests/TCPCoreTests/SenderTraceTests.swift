import Foundation
import Testing
@testable import TCPCore

private let runner = NetworkRunner(sources: try! StackSources.load(from: StackSources.resourceDirectory))

private func trace(_ scenario: String, client: String = "ana", language: AppLanguage = .en) async throws -> (SenderTrace, Simulation) {
    guard case .finished(let sim) = await runner.run(scenario: scenario, language: language) else {
        Issue.record("\(scenario) did not run")
        throw CancellationError()
    }
    return (try #require(SenderTrace(sim, client: client)), sim)
}

@Test func lostSegmentIsRetransmittedAndEverythingIsAcked() async throws {
    let (trace, sim) = try await trace("perda")
    #expect(trace.sender == "ana")
    #expect(trace.receiver == "web")
    #expect(trace.span == 3002)

    let lost = trace.messages.filter { $0.fate == .lost }
    #expect(lost.count == 1)
    #expect(lost.first?.seq == 1001)
    #expect(lost.first?.outbound == true)

    let again = trace.messages.filter { $0.outbound && $0.retransmit }
    #expect(again.map(\.seq) == [1001])
    #expect(again.first?.fate == .arrived)

    let end = trace.moment(atStep: sim.events.count - 1)
    #expect(end.acked == 3002)
    #expect(end.outstanding.isEmpty)
}

@Test func handshakeMessagesGoBothWaysInOrder() async throws {
    let (trace, _) = try await trace("handshake")
    let first = try #require(trace.messages.first)
    #expect(first.outbound)
    #expect(first.tcp.flags.contains("SYN"))
    #expect(first.length == 1)
    let reply = try #require(trace.messages.dropFirst().first)
    #expect(!reply.outbound)
    #expect(reply.tcp.kind == .synack)
    #expect(trace.messages.allSatisfy { $0.fate == .arrived })
    #expect(trace.messages.allSatisfy { $0.endAt > $0.sentAt })
}

@Test func outstandingHoldsTheLostSegmentUntilTheRetransmissionIsAcked() async throws {
    let (trace, sim) = try await trace("perda")
    let lost = try #require(trace.messages.first { $0.fate == .lost })
    let during = trace.moment(atStep: lost.endStep)
    #expect(during.outstanding.contains { $0.seq == 1001 })
    #expect(during.next > 1001)
    #expect(during.acked <= 1001)
    #expect(during.window != nil)

    let retx = try #require(trace.messages.first { $0.outbound && $0.retransmit })
    let after = try #require(trace.messages.first { !$0.outbound && $0.sentStep > retx.sentStep && $0.fate == .arrived })
    #expect(trace.moment(atStep: after.endStep).outstanding.allSatisfy { $0.seq != 1001 })
    #expect(trace.moment(atStep: sim.events.count - 1).retransmissions == 0)
}

@Test func unreachableDestinationNeverArrives() async throws {
    let (traceEN, simEN) = try await trace("roteamento", client: "ana", language: .en)
    #expect(traceEN.receiver == "isp")
    #expect(traceEN.messages.allSatisfy { $0.outbound })
    #expect(traceEN.messages.allSatisfy { $0.fate != .arrived })
    #expect(SenderTrace.clients(in: simEN) == ["bia", "ana"])

    let (tracePT, _) = try await trace("roteamento", client: "ana", language: .pt)
    #expect(tracePT.receiver == "provedor")
}
