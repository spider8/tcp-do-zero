// Números de sequência de 32 bits e o lado que recebe da conexão.
//
// Já existem na pilha, prontos para usar:
//   type Wrap32 = number
//   const TWO_32 = 2 ** 32
//   interface TCPSenderMessage { seqno: Wrap32; SYN: boolean; payload: string; FIN: boolean; RST: boolean }
//   interface TCPReceiverMessage { ackno: Wrap32 | null; windowSize: number; RST: boolean }
//   Reassembler e ByteStream, os dos checkpoints anteriores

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
