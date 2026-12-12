// O lado que envia: lê o input, corta em segmentos dentro da janela e retransmite o que se perder.
//
// Já existem na pilha, prontos para usar:
//   interface TCPSenderMessage { seqno: Wrap32; SYN: boolean; payload: string; FIN: boolean; RST: boolean }
//   interface TCPReceiverMessage { ackno: Wrap32 | null; windowSize: number; RST: boolean }
//   wrap(n, zeroPoint) e unwrap(w, zeroPoint, checkpoint)   os do checkpoint 2
//   sequenceLength(m: TCPSenderMessage): number            SYN + bytes do payload + FIN
//   const MAX_PAYLOAD_SIZE = 1000                          bytes de dados por segmento, no máximo
//   ByteStream                                             o do checkpoint 0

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
