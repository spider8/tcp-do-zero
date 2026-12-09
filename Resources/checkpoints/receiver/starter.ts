// Números de sequência de 32 bits e o lado que recebe da conexão.
// TWO_32 (2³²) e os tipos TCPSenderMessage e TCPReceiverMessage vêm da pilha.

// O número absoluto n como Wrap32, contado a partir do zeroPoint (o ISN).
function wrap(n: number, zeroPoint: Wrap32): Wrap32 {
  return 0; // TODO
}

// De todos os números absolutos que dão w, o mais perto do checkpoint. Nunca negativo.
function unwrap(w: Wrap32, zeroPoint: Wrap32, checkpoint: number): number {
  return 0; // TODO
}

class TCPReceiver {
  constructor(private readonly reassembler: Reassembler, private readonly stream: ByteStream) {}

  // Um segmento que chegou do outro lado: SYN, dados, FIN ou RST.
  receive(msg: TCPSenderMessage): void {
    // TODO
  }

  // O que mandar de volta: o próximo número esperado, a janela e se a conexão quebrou.
  send(): TCPReceiverMessage {
    return { ackno: null, windowSize: 0, RST: false }; // TODO
  }
}
