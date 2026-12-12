/* Reference stack pieces, in CS 144 checkpoint order.
   The student swaps each one for their own; the engine (net.ts) uses only public methods.
   Comments inside a checkpoint are shown as the solution, so they come in pairs: the app
   keeps the `// en:` or `// pt:` line for the selected language and drops the other. */

type Wrap32 = number;

interface TCPSenderMessage {
  seqno: Wrap32;
  SYN: boolean;
  payload: string;
  FIN: boolean;
  RST: boolean;
}

interface TCPReceiverMessage {
  ackno: Wrap32 | null;
  windowSize: number;
  RST: boolean;
}

interface TCPSegment {
  srcPort: number;
  dstPort: number;
  sender: TCPSenderMessage;
  receiver: TCPReceiverMessage;
}

interface IPv4Datagram {
  src: string;
  dst: string;
  ttl: number;
  payload: TCPSegment;
}

interface ARPMessage {
  op: 'request' | 'reply';
  senderMac: string;
  senderIp: string;
  targetMac: string;
  targetIp: string;
}

interface EthernetFrame {
  src: string;
  dst: string;
  type: 'ipv4' | 'arp';
  payload: IPv4Datagram | ARPMessage;
}

const BROADCAST = 'ff:ff:ff:ff:ff:ff';
const MAX_PAYLOAD_SIZE = 1000;
const TWO_32 = 2 ** 32;

function sequenceLength(m: TCPSenderMessage): number {
  return (m.SYN ? 1 : 0) + m.payload.length + (m.FIN ? 1 : 0);
}

function ipToNumber(ip: string): number {
  return ip.split('.').reduce((n, part) => n * 256 + Number(part), 0);
}

/* ---------- Checkpoint 0 ---------- */

class ByteStream {
  private buffer = '';
  private pushed = 0;
  private popped = 0;
  private closed = false;
  private error = false;

  constructor(private readonly capacity: number) {}

  push(data: string): void {
    if (this.closed) return;
    const accepted = data.slice(0, this.availableCapacity());
    this.buffer += accepted;
    this.pushed += accepted.length;
  }

  close(): void { this.closed = true; }
  isClosed(): boolean { return this.closed; }
  availableCapacity(): number { return this.capacity - this.buffer.length; }
  bytesPushed(): number { return this.pushed; }

  peek(): string { return this.buffer; }

  pop(len: number): void {
    const n = Math.min(len, this.buffer.length);
    this.buffer = this.buffer.slice(n);
    this.popped += n;
  }

  isFinished(): boolean { return this.closed && this.buffer.length === 0; }
  bytesBuffered(): number { return this.buffer.length; }
  bytesPopped(): number { return this.popped; }

  setError(): void { this.error = true; }
  hasError(): boolean { return this.error; }
}

/* ---------- Checkpoint 1 ---------- */

class Reassembler {
  private pending = new Map<number, string>();
  private endIndex: number | null = null;

  constructor(private readonly output: ByteStream) {}

  insert(firstIndex: number, data: string, isLastSubstring: boolean): void {
    if (isLastSubstring) this.endIndex = firstIndex + data.length;

    const next = this.output.bytesPushed();
    const limit = next + this.output.availableCapacity();
    for (let i = Math.max(firstIndex, next); i < Math.min(firstIndex + data.length, limit); i++) {
      this.pending.set(i, data[i - firstIndex]);
    }

    let ready = '';
    for (let i = next; this.pending.has(i); i++) {
      ready += this.pending.get(i);
      this.pending.delete(i);
    }
    if (ready) this.output.push(ready);

    if (this.endIndex !== null && this.output.bytesPushed() === this.endIndex) this.output.close();
  }

  bytesPending(): number { return this.pending.size; }
}

/* ---------- Checkpoint 2 ---------- */

function wrap(n: number, zeroPoint: Wrap32): Wrap32 {
  return (zeroPoint + (n % TWO_32)) % TWO_32;
}

// en: Of all the absolute numbers that wrap to this Wrap32, the one closest to checkpoint.
// pt: De todos os números absolutos que dão este Wrap32, o mais perto do checkpoint.
function unwrap(w: Wrap32, zeroPoint: Wrap32, checkpoint: number): number {
  const offset = (w - zeroPoint + TWO_32) % TWO_32;
  const turns = Math.max(0, Math.round((checkpoint - offset) / TWO_32));
  return offset + turns * TWO_32;
}

class TCPReceiver {
  private isn: Wrap32 | null = null;

  constructor(private readonly reassembler: Reassembler, private readonly stream: ByteStream) {}

  receive(msg: TCPSenderMessage): void {
    if (msg.RST) {
      this.stream.setError();
      return;
    }
    if (this.isn === null) {
      if (!msg.SYN) return;
      this.isn = msg.seqno;
    }
    const absolute = unwrap(msg.seqno, this.isn, this.stream.bytesPushed() + 1);
    if (absolute === 0 && !msg.SYN) return;
    const streamIndex = absolute + (msg.SYN ? 1 : 0) - 1;
    this.reassembler.insert(streamIndex, msg.payload, msg.FIN);
  }

  send(): TCPReceiverMessage {
    const ackno = this.isn === null
      ? null
      : wrap(this.stream.bytesPushed() + 1 + (this.stream.isClosed() ? 1 : 0), this.isn);
    return {
      ackno,
      windowSize: Math.min(this.stream.availableCapacity(), 65535),
      RST: this.stream.hasError(),
    };
  }
}

/* ---------- Checkpoint 3 ---------- */

class TCPSender {
  private next = 0;
  private acked = 0;
  private window = 1;
  private finSent = false;
  private outstanding: TCPSenderMessage[] = [];
  private rto: number;
  private timerRunning = false;
  private elapsed = 0;
  private retransmissions = 0;

  constructor(private readonly input: ByteStream, private readonly isn: Wrap32, private readonly initialRTO: number) {
    this.rto = initialRTO;
  }

  push(transmit: (m: TCPSenderMessage) => void): void {
    // en: Zero window counts as 1: a 1-byte probe finds out when it opens again.
    // pt: Janela zero vale 1: um byte de sondagem descobre quando ela abre de novo.
    const rightEdge = this.acked + Math.max(this.window, 1);
    while (this.next < rightEdge && !this.finSent) {
      const msg = this.makeEmptyMessage();
      msg.SYN = this.next === 0;
      const room = rightEdge - this.next - (msg.SYN ? 1 : 0);
      msg.payload = this.input.peek().slice(0, Math.min(MAX_PAYLOAD_SIZE, room));
      this.input.pop(msg.payload.length);
      if (this.input.isFinished() && room > msg.payload.length) {
        msg.FIN = true;
        this.finSent = true;
      }
      if (sequenceLength(msg) === 0) break;

      transmit(msg);
      this.outstanding.push(msg);
      this.next += sequenceLength(msg);
      if (!this.timerRunning) {
        this.timerRunning = true;
        this.elapsed = 0;
      }
    }
  }

  makeEmptyMessage(): TCPSenderMessage {
    return { seqno: wrap(this.next, this.isn), SYN: false, payload: '', FIN: false, RST: this.input.hasError() };
  }

  receive(msg: TCPReceiverMessage): void {
    if (msg.RST) {
      this.input.setError();
      return;
    }
    const ack = msg.ackno === null ? null : unwrap(msg.ackno, this.isn, this.next);
    // en: An ack for data never sent is garbage: ignore the whole message, window included.
    // pt: Um ack do que nunca foi enviado é lixo: a mensagem inteira é ignorada, janela inclusive.
    if (ack !== null && ack > this.next) return;
    // en: A duplicate ack still carries the current window; that is how a zero window reopens.
    // pt: Um ack repetido ainda traz a janela atual; é assim que uma janela zero volta a abrir.
    this.window = msg.windowSize;
    if (ack === null || ack <= this.acked) return;
    this.acked = ack;

    let newData = false;
    while (this.outstanding.length) {
      const first = this.outstanding[0];
      const end = unwrap(first.seqno, this.isn, this.next) + sequenceLength(first);
      if (end > ack) break;
      this.outstanding.shift();
      newData = true;
    }
    if (!newData) return;
    this.rto = this.initialRTO;
    this.retransmissions = 0;
    this.elapsed = 0;
    this.timerRunning = this.outstanding.length > 0;
  }

  tick(ms: number, transmit: (m: TCPSenderMessage) => void): void {
    if (!this.timerRunning) return;
    this.elapsed += ms;
    if (this.elapsed < this.rto || !this.outstanding.length) return;
    transmit(this.outstanding[0]);
    if (this.window > 0) {
      this.retransmissions++;
      this.rto *= 2;
    }
    this.elapsed = 0;
  }

  sequenceNumbersInFlight(): number { return this.next - this.acked; }
  consecutiveRetransmissions(): number { return this.retransmissions; }

  // en: Optional: what the Sender screen shows beyond the public interface.
  // pt: Opcional: o que a tela do emissor mostra além da interface pública.
  inspect() {
    return { rto: this.rto, timerRunning: this.timerRunning, timerElapsed: this.elapsed };
  }
}

/* ---------- Checkpoint 5 ---------- */

const ARP_ENTRY_TTL = 30_000;
const ARP_REQUEST_TTL = 5_000;

class NetworkInterface {
  private arpCache = new Map<string, { mac: string; age: number }>();
  private requested = new Map<string, number>();
  private waiting = new Map<string, IPv4Datagram[]>();
  private received: IPv4Datagram[] = [];

  constructor(
    readonly name: string,
    readonly mac: string,
    readonly ip: string,
    private readonly transmit: (frame: EthernetFrame) => void,
  ) {}

  sendDatagram(dgram: IPv4Datagram, nextHop: string): void {
    const known = this.arpCache.get(nextHop);
    if (known) {
      this.transmit({ src: this.mac, dst: known.mac, type: 'ipv4', payload: dgram });
      return;
    }
    const queue = this.waiting.get(nextHop) ?? [];
    queue.push(dgram);
    this.waiting.set(nextHop, queue);
    if (this.requested.has(nextHop)) return;
    this.requested.set(nextHop, 0);
    this.transmit({
      src: this.mac,
      dst: BROADCAST,
      type: 'arp',
      payload: { op: 'request', senderMac: this.mac, senderIp: this.ip, targetMac: '00:00:00:00:00:00', targetIp: nextHop },
    });
  }

  recvFrame(frame: EthernetFrame): void {
    if (frame.dst !== this.mac && frame.dst !== BROADCAST) return;
    if (frame.type === 'ipv4') {
      this.received.push(frame.payload as IPv4Datagram);
      return;
    }

    const arp = frame.payload as ARPMessage;
    this.arpCache.set(arp.senderIp, { mac: arp.senderMac, age: 0 });
    this.requested.delete(arp.senderIp);
    for (const dgram of this.waiting.get(arp.senderIp) ?? []) {
      this.transmit({ src: this.mac, dst: arp.senderMac, type: 'ipv4', payload: dgram });
    }
    this.waiting.delete(arp.senderIp);

    if (arp.op === 'request' && arp.targetIp === this.ip) {
      this.transmit({
        src: this.mac,
        dst: arp.senderMac,
        type: 'arp',
        payload: { op: 'reply', senderMac: this.mac, senderIp: this.ip, targetMac: arp.senderMac, targetIp: arp.senderIp },
      });
    }
  }

  tick(ms: number): void {
    for (const [ip, entry] of this.arpCache) {
      entry.age += ms;
      if (entry.age >= ARP_ENTRY_TTL) this.arpCache.delete(ip);
    }
    for (const [ip, age] of this.requested) {
      if (age + ms < ARP_REQUEST_TTL) {
        this.requested.set(ip, age + ms);
        continue;
      }
      // en: Nobody answered: drop the waiting datagrams and allow asking again.
      // pt: Ninguém respondeu: desiste dos datagramas e deixa perguntar de novo.
      this.requested.delete(ip);
      this.waiting.delete(ip);
    }
  }

  datagramsReceived(): IPv4Datagram[] { return this.received; }
}

/* ---------- Checkpoint 6 ---------- */

interface Route {
  prefix: number;
  length: number;
  nextHop: string | null;
  interfaceNum: number;
}

class Router {
  private routes: Route[] = [];

  constructor(private readonly interfaces: NetworkInterface[]) {}

  addRoute(prefix: string, prefixLength: number, nextHop: string | null, interfaceNum: number): void {
    this.routes.push({ prefix: ipToNumber(prefix), length: prefixLength, nextHop, interfaceNum });
  }

  route(): void {
    for (const iface of this.interfaces) {
      const queue = iface.datagramsReceived();
      while (queue.length) {
        const dgram = queue.shift()!;
        const best = this.match(ipToNumber(dgram.dst));
        if (!best || dgram.ttl <= 1) continue;
        dgram.ttl -= 1;
        this.interfaces[best.interfaceNum].sendDatagram(dgram, best.nextHop ?? dgram.dst);
      }
    }
  }

  private match(dst: number): Route | null {
    let best: Route | null = null;
    for (const r of this.routes) {
      // en: Shifting by 32 bits in JavaScript does not zero the number: /0 matches everything, as its own case.
      // pt: Deslocar 32 bits em JavaScript não zera o número: o prefixo /0 casa com tudo à parte.
      const hit = r.length === 0 || (dst ^ r.prefix) >>> (32 - r.length) === 0;
      if (hit && (!best || r.length > best.length)) best = r;
    }
    return best;
  }
}
