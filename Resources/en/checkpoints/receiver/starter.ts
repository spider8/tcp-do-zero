// 32-bit sequence numbers and the receiving side of a connection.
//
// Already defined in the stack, ready to use:
//   type Wrap32 = number
//   const TWO_32 = 2 ** 32
//   interface TCPSenderMessage { seqno: Wrap32; SYN: boolean; payload: string; FIN: boolean; RST: boolean }
//   interface TCPReceiverMessage { ackno: Wrap32 | null; windowSize: number; RST: boolean }
//   Reassembler and ByteStream, from previous checkpoints

// Absolute number n as a Wrap32, starting from zeroPoint (the ISN).
function wrap(n: number, zeroPoint: Wrap32): Wrap32 {
  return 0; // TODO
}

// Among all absolute numbers that wrap to w, return the one closest to checkpoint. Never negative.
function unwrap(w: Wrap32, zeroPoint: Wrap32, checkpoint: number): number {
  return 0; // TODO
}

class TCPReceiver {
  constructor(private readonly reassembler: Reassembler, private readonly stream: ByteStream) {}

  // A segment arrived from the peer: SYN, data, FIN, or RST.
  receive(msg: TCPSenderMessage): void {
    // TODO
  }

  // What to send back: next expected sequence number, window size, and whether the connection errored.
  send(): TCPReceiverMessage {
    return { ackno: null, windowSize: 0, RST: false }; // TODO
  }
}
