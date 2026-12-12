// The sending side: reads input, slices into segments within the window, and retransmits losses.
//
// Already defined in the stack, ready to use:
//   interface TCPSenderMessage { seqno: Wrap32; SYN: boolean; payload: string; FIN: boolean; RST: boolean }
//   interface TCPReceiverMessage { ackno: Wrap32 | null; windowSize: number; RST: boolean }
//   wrap(n, zeroPoint) and unwrap(w, zeroPoint, checkpoint)   from checkpoint 2
//   sequenceLength(m: TCPSenderMessage): number               SYN + payload bytes + FIN
//   const MAX_PAYLOAD_SIZE = 1000                             maximum data bytes per segment
//   ByteStream                                                from checkpoint 0

class TCPSender {
  constructor(private readonly input: ByteStream, private readonly isn: Wrap32, private readonly initialRTO: number) {}

  // Send everything that fits in the window: SYN, data, and FIN.
  push(transmit: (m: TCPSenderMessage) => void): void {
    // TODO
  }

  // A dataless message with the next seqno. Occupies no sequence numbers.
  makeEmptyMessage(): TCPSenderMessage {
    return { seqno: 0, SYN: false, payload: '', FIN: false, RST: false }; // TODO
  }

  // Ack and window advertised by the receiver.
  receive(msg: TCPReceiverMessage): void {
    // TODO
  }

  // Time passed: retransmit the oldest outstanding segment if RTO has expired.
  tick(ms: number, transmit: (m: TCPSenderMessage) => void): void {
    // TODO
  }

  // Sequence numbers sent and not yet acknowledged.
  sequenceNumbersInFlight(): number {
    return 0; // TODO
  }

  // Consecutive retransmissions since the last new ack.
  consecutiveRetransmissions(): number {
    return 0; // TODO
  }
}
