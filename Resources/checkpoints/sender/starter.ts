// O lado que envia: lê o input, corta em mensagens dentro da janela e retransmite o que se perder.

class TCPSender {
  constructor(private readonly input: ByteStream, private readonly isn: Wrap32, private readonly initialRTO: number) {}

  // Manda tudo o que cabe na janela: SYN, dados e FIN.
  push(transmit: (m: TCPSenderMessage) => void): void {
    // TODO
  }

  // Uma mensagem sem dados com o próximo seqno. Não ocupa número de sequência.
  makeEmptyMessage(): TCPSenderMessage {
    return { seqno: 0, SYN: false, payload: '', FIN: false, RST: false }; // TODO
  }

  // O ack e a janela do receptor.
  receive(msg: TCPReceiverMessage): void {
    // TODO
  }

  // O tempo passou: retransmite a mensagem pendente mais antiga se o RTO venceu.
  tick(ms: number, transmit: (m: TCPSenderMessage) => void): void {
    // TODO
  }

  // Números de sequência enviados e ainda não reconhecidos.
  sequenceNumbersInFlight(): number {
    return 0; // TODO
  }

  // Retransmissões seguidas desde o último ack novo.
  consecutiveRetransmissions(): number {
    return 0; // TODO
  }
}
