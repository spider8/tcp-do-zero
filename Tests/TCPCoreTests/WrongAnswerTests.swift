import Foundation
import Testing
@testable import TCPCore

private let sources = try! StackSources.load(from: StackSources.resourceDirectory)
private let runner = NetworkRunner(sources: sources)
private let books = Dictionary(uniqueKeysWithValues: AppLanguage.allCases.map {
    ($0, try! CheckpointBook.load(from: StackSources.resourceDirectory, stack: sources.stack, language: $0))
})

/// Uma resposta errada mas plausível: a solução de referência com um trecho trocado.
struct WrongAnswer: CustomTestStringConvertible, Sendable {
    let checkpoint: String
    let mistake: String
    let find: String
    let replace: String

    var testDescription: String { "\(checkpoint): \(mistake)" }

    init(_ checkpoint: String, _ mistake: String, _ find: String, _ replace: String) {
        self.checkpoint = checkpoint
        self.mistake = mistake
        self.find = find
        self.replace = replace
    }
}

private let wrongAnswers: [WrongAnswer] = [
    .init("bytestream", "escreve depois de fechar", "if (this.closed) return;", ""),
    .init("bytestream", "ignora a capacidade", "data.slice(0, this.availableCapacity())", "data"),
    .init("bytestream", "terminado sem esvaziar", "return this.closed && this.buffer.length === 0;", "return this.closed;"),
    .init("bytestream", "erro também fecha", "setError(): void { this.error = true; }", "setError(): void { this.error = true; this.closed = true; }"),
    .init("bytestream", "pop conta o pedido, não o lido", "this.popped += n;", "this.popped += len;"),

    .init("reassembler", "guarda além da capacidade", "Math.min(firstIndex + data.length, limit)", "firstIndex + data.length"),
    .init("reassembler", "fecha assim que o último chega", "if (this.endIndex !== null && this.output.bytesPushed() === this.endIndex)", "if (isLastSubstring)"),
    .init("reassembler", "guarda de novo o que já foi escrito", "Math.max(firstIndex, next)", "firstIndex"),
    .init("reassembler", "só anota o fim se o último pedaço cabe",
          "if (isLastSubstring) this.endIndex",
          "if (isLastSubstring && firstIndex + data.length <= this.output.bytesPushed() + this.output.availableCapacity()) this.endIndex"),

    .init("receiver", "unwrap sempre com checkpoint 0", "unwrap(msg.seqno, this.isn, this.stream.bytesPushed() + 1)", "unwrap(msg.seqno, this.isn, 0)"),
    .init("receiver", "o ack não conta o FIN", " + (this.stream.isClosed() ? 1 : 0)", ""),
    .init("receiver", "janela sem o teto de 65.535", "Math.min(this.stream.availableCapacity(), 65535)", "this.stream.availableCapacity()"),
    .init("receiver", "aceita dados antes do SYN", "if (!msg.SYN) return;", ""),
    .init("receiver", "wrap sem dar a volta", "return (zeroPoint + (n % TWO_32)) % TWO_32;", "return zeroPoint + n;"),
    .init("receiver", "ack sem contar o SYN", "wrap(this.stream.bytesPushed() + 1 + ", "wrap(this.stream.bytesPushed() + "),

    .init("sender", "janela zero trava o emissor", "this.acked + Math.max(this.window, 1)", "this.acked + this.window"),
    .init("sender", "dobra o RTO na sondagem de janela zero", "if (this.window > 0) {", "{"),
    .init("sender", "aceita ack do que nunca enviou", "if (ack !== null && ack > this.next) return;", ""),
    .init("sender", "retransmite tudo o que está pendente", "transmit(this.outstanding[0]);", "for (const m of this.outstanding) transmit(m);"),
    .init("sender", "ack parcial reinicia o temporizador", "if (!newData) return;", ""),
    .init("sender", "FIN sem espaço na janela", "this.input.isFinished() && room > msg.payload.length", "this.input.isFinished()"),
    .init("sender", "segmento maior que o máximo", "Math.min(MAX_PAYLOAD_SIZE, room)", "room"),
    .init("sender", "o RTO nunca volta ao inicial", "this.rto = this.initialRTO;", ""),

    .init("interface", "repete o pedido ARP a cada datagrama", "if (this.requested.has(nextHop)) return;", ""),
    .init("interface", "aceita quadro de outro destino", "if (frame.dst !== this.mac && frame.dst !== BROADCAST) return;", ""),
    .init("interface", "responde ARP que não é para ela", "arp.op === 'request' && arp.targetIp === this.ip", "arp.op === 'request'"),
    .init("interface", "a tabela ARP nunca expira", "if (entry.age >= ARP_ENTRY_TTL) this.arpCache.delete(ip);", ""),
    .init("interface", "só aprende com respostas",
          "this.arpCache.set(arp.senderIp, { mac: arp.senderMac, age: 0 });",
          "if (arp.op === 'reply') this.arpCache.set(arp.senderIp, { mac: arp.senderMac, age: 0 });"),
    .init("interface", "guarda para sempre o que ninguém respondeu", "this.waiting.delete(ip);", ""),

    .init("router", "a primeira rota que casa", "hit && (!best || r.length > best.length)", "hit && !best"),
    .init("router", "não desconta o TTL", "dgram.ttl -= 1;", ""),
    .init("router", "encaminha com TTL 1", "dgram.ttl <= 1", "dgram.ttl <= 0"),
    .init("router", "a rota padrão /0 não casa", "r.length === 0 || ", ""),
    .init("router", "ignora o próximo salto", "best.nextHop ?? dgram.dst", "dgram.dst"),
]

@Test func everyCheckpointHasWrongAnswers() {
    for checkpoint in books[.en]!.checkpoints {
        #expect(wrongAnswers.filter { $0.checkpoint == checkpoint.id }.count >= 4, "\(checkpoint.id)")
    }
}

/// Os testes de cada checkpoint recusam respostas erradas que um aluno escreveria, nos dois idiomas.
@Test(arguments: wrongAnswers, AppLanguage.allCases)
func wrongAnswerIsRejected(_ wrong: WrongAnswer, language: AppLanguage) async throws {
    let checkpoint = try #require(books[language]?.checkpoint(id: wrong.checkpoint))
    let code = checkpoint.solution.replacingOccurrences(of: wrong.find, with: wrong.replace)
    try #require(code != checkpoint.solution, "a solução mudou: ajuste o trecho de \"\(wrong.mistake)\"")
    switch await runner.test(checkpoint, code: code, language: language) {
    case .ran(let runs):
        #expect(runs.contains { !$0.passed }, "passou em todos os testes")
    case .compileFailed(let error):
        Issue.record("a variação não compila: \(error.message)")
    case .failed(let message):
        Issue.record("os testes não rodaram: \(message)")
    }
}
