/* Motor da rede de bolso: relógio virtual, enlaces, hosts, roteador e o registro que a
   interface lê. Roda depois de stack.ts; as peças do aluno chegam por __net.run. */

interface Pieces {
  ByteStream: typeof ByteStream;
  Reassembler: typeof Reassembler;
  TCPReceiver: typeof TCPReceiver;
  TCPSender: typeof TCPSender;
  NetworkInterface: typeof NetworkInterface;
  Router: typeof Router;
}

interface Flow {
  client: string;
  server: string;
  dstIp?: string;
  port: number;
  bytes: number;
  at: number;
  /* O servidor lê no máximo readChunk bytes a cada readEvery ms. Sem isso, lê tudo na hora. */
  readChunk?: number;
  readEvery?: number;
  capacity?: number;
  expectFailure?: boolean;
}

interface LossContext { link: string; from: string }

interface Scenario {
  title: string;
  limit: number;
  flows: Flow[];
  lose?: (v: FrameView, ctx: LossContext) => boolean;
}

interface TCPView {
  srcPort: number;
  dstPort: number;
  seq: number;
  ack: number | null;
  window: number;
  flags: string[];
  kind: string;
  len: number;
  preview: string;
  relSeq: number | null;
  relAck: number | null;
  retransmit: boolean;
}

interface FrameView {
  id: number;
  src: string;
  dst: string;
  type: string;
  arp?: ARPMessage;
  ip?: { src: string; dst: string; ttl: number };
  tcp?: TCPView;
}

/* var, e não const: o Swift lê __net como propriedade do objeto global. */
var __net = (() => {
  const REF: Pieces = { ByteStream, Reassembler, TCPReceiver, TCPSender, NetworkInterface, Router };
  const ownUnwrap = unwrap;
  const seqLen = sequenceLength;
  const ipNum = ipToNumber;

  let lang: 'en' | 'pt' = 'en';
  const t = (en: string, pt: string) => (lang === 'pt' ? pt : en);

  const INITIAL_RTO = 1000;
  const CAPACITY = 32000;
  const MAX_RETX = 8;
  const TEXT_EN = 'Anyone who wants to learn TCP sends bytes across a real network and checks every one that arrives. ';
  const TEXT_PT = 'Quem quer aprender TCP manda bytes por uma rede de verdade e confere cada um que chega. ';

  const ISN: Record<string, number> = { ana: 4294966796, bia: 3000000000, web: 1204555300 };

  /* Quem tem a culpa quando a peça do aluno devolve algo fora do contrato. */
  class ContractError extends Error {
    constructor(readonly piece: string, message: string) {
      super(message);
      this.name = 'ContractError';
    }
  }

  function contract(ok: boolean, piece: string, message: string): void {
    if (!ok) throw new ContractError(piece, message);
  }

  /* 3000 bytes formatted for the active language: "3,000 B" (en) or "3.000 B" (pt). */
  function bytes(n: number): string {
    return String(n).replace(/\B(?=(\d{3})+$)/g, t(',', '.')) + ' B';
  }

  function clone<T>(x: T): T {
    return JSON.parse(JSON.stringify(x));
  }

  function prefixOf(ip: string, length: number): string {
    const n = length === 0 ? 0 : (ipNum(ip) >>> (32 - length)) * 2 ** (32 - length);
    return [24, 16, 8, 0].map(s => Math.floor(n / 2 ** s) % 256).join('.');
  }

  function sameSubnet(a: string, b: string, length: number): boolean {
    return prefixOf(a, length) === prefixOf(b, length);
  }

  function makeScenarios(): Record<string, Scenario> {
    return {
      handshake: {
        title: 'Handshake',
        limit: 3000,
        flows: [{ client: 'ana', server: 'web', port: 80, bytes: 24, at: 0 }],
      },
      perda: {
        title: t('Mid-stream loss', 'Perda no meio'),
        limit: 8000,
        flows: [{ client: 'ana', server: 'web', port: 80, bytes: 3000, at: 0 }],
        lose: (v, ctx) =>
          ctx.link === 'wan' && ctx.from === 'r1' && v.tcp?.relSeq === 1001 && v.tcp.len > 0 && !v.tcp.retransmit,
      },
      janela: {
        title: t('Full window', 'Janela cheia'),
        limit: 20000,
        flows: [{ client: 'ana', server: 'web', port: 80, bytes: 6000, at: 0, capacity: 2000, readChunk: 500, readEvery: 250 }],
      },
      roteamento: {
        title: t('Routing', 'Roteamento'),
        limit: 6000,
        flows: [
          { client: 'bia', server: 'web', port: 80, bytes: 2000, at: 0 },
          { client: 'ana', server: t('isp', 'provedor'), dstIp: '8.8.8.8', port: 80, bytes: 100, at: 50, expectFailure: true },
        ],
      },

      /* Challenges: the full stack under harsher conditions than unit tests. */
      'desafio-perdas': {
        title: t('Lossy link', 'Link ruim'),
        limit: 120000,
        flows: [{ client: 'ana', server: 'web', port: 80, bytes: 65536, at: 0 }],
        lose: (v, ctx) => ctx.link === 'wan' && !!v.tcp && chance(v.id) < 0.2,
      },
      'desafio-leitor': {
        title: t('Slow reader', 'Leitor lento'),
        limit: 60000,
        flows: [{ client: 'ana', server: 'web', port: 80, bytes: 12000, at: 0, capacity: 800, readChunk: 100, readEvery: 100 }],
      },
      'desafio-rush': {
        title: t('Rush hour', 'Hora do rush'),
        limit: 60000,
        flows: [
          { client: 'ana', server: 'web', port: 80, bytes: 20000, at: 0 },
          { client: 'bia', server: 'web', port: 80, bytes: 20000, at: 0 },
        ],
        lose: (v, ctx) => ctx.link === 'wan' && !!v.tcp && chance(v.id) < 0.15,
      },
      'desafio-rajada': {
        title: t('Burst', 'Rajada'),
        limit: 60000,
        flows: [{ client: 'ana', server: 'web', port: 80, bytes: 10000, at: 0 }],
        lose: (v, ctx) =>
          ctx.link === 'wan' && ctx.from === 'r1' && !!v.tcp && v.tcp.len > 0 && !v.tcp.retransmit &&
          v.tcp.relSeq! >= 2001 && v.tcp.relSeq! < 7001,
      },
    };
  }

  /* Um sorteio que não muda entre execuções: o mesmo quadro tem sempre o mesmo destino. */
  function chance(n: number): number {
    let x = Math.imul(n + 1, 2654435761) >>> 0;
    x = Math.imul(x ^ (x >>> 15), 2246822519) >>> 0;
    x = (x ^ (x >>> 13)) >>> 0;
    return (x % 10000) / 10000;
  }

  const logs: string[] = [];
  const console = (() => {
    const out = (prefix: () => string) => (...args: any[]) => {
      if (logs.length >= 300) return;
      const text = args.map(a => (typeof a === 'string' ? a : JSON.stringify(a))).join(' ');
      logs.push(prefix() + (text.length > 800 ? text.slice(0, 800) + '…' : text));
    };
    return {
      log: out(() => ''),
      info: out(() => ''),
      debug: out(() => ''),
      warn: out(() => t('warning: ', 'aviso: ')),
      error: out(() => t('error: ', 'erro: ')),
    };
  })();

  /* Cada arquivo do aluno devolve tudo o que está no escopo dele; só conta o que ele definiu. */
  function merge(exports: Record<string, any>[]): Partial<Pieces> {
    const out: Record<string, any> = {};
    for (const e of exports) {
      for (const [name, value] of Object.entries(e)) {
        if (typeof value === 'function' && value !== (REF as any)[name]) out[name] = value;
      }
    }
    return out;
  }

  function run(scenarioName: string, exports: Record<string, any>[], language?: string): string {
    lang = language === 'pt' ? 'pt' : 'en';
    const scenario = makeScenarios()[scenarioName];
    if (!scenario) throw new Error(t('Unknown scenario: ', 'Cenário desconhecido: ') + scenarioName);
    const P: Pieces = { ...REF, ...merge(exports) };
    return JSON.stringify({ ...new Simulation(scenario, P).run(), logs });
  }

  class Simulation {
    now = 0;
    log: any[] = [];
    frames: FrameView[] = [];
    states: any[] = [];
    links: Record<string, Link> = {};
    hosts: Record<string, Host> = {};
    router!: RouterNode;
    flows: FlowRun[] = [];
    private queue: { at: number; fn: () => void }[] = [];
    private lastState = '';
    private stamped = 0;
    /* Para numerar retransmissões e números relativos sem confiar nas peças do aluno. */
    isnOf = new Map<string, number>();
    highest = new Map<string, number>();
    originRetransmit = new Map<string, boolean>();

    constructor(readonly scenario: Scenario, readonly P: Pieces) {}

    /* Monta a topologia. Fica fora do construtor porque já chama as peças do aluno. */
    private build(): void {
      this.links.lan = new Link('lan', 1);
      this.links.wan = new Link('wan', 20);
      this.links.isp = new Link('isp', 20);
      this.hosts.ana = new Host(this, 'ana', '10.0.0.2', '02:00:00:00:00:02', '10.0.0.1', 24, this.links.lan);
      this.hosts.bia = new Host(this, 'bia', '10.0.0.3', '02:00:00:00:00:03', '10.0.0.1', 24, this.links.lan);
      this.hosts.web = new Host(this, 'web', '192.168.7.10', '02:00:00:00:00:10', '192.168.7.1', 24, this.links.wan);
      this.router = new RouterNode(this, 'r1', [
        { name: 'eth0', mac: '02:00:00:00:00:01', ip: '10.0.0.1', link: this.links.lan },
        { name: 'eth1', mac: '02:00:00:00:00:11', ip: '192.168.7.1', link: this.links.wan },
        { name: 'eth2', mac: '02:00:00:00:00:21', ip: '172.16.0.1', link: this.links.isp },
      ], [
        /* Fora de ordem de propósito: quem fica com a primeira rota que casa erra o caminho. */
        ['0.0.0.0', 0, '172.16.0.2', 2],
        ['192.168.0.0', 16, '172.16.0.2', 2],
        ['10.0.0.0', 24, null, 0],
        ['192.168.7.0', 24, null, 1],
      ]);
      this.flows = this.scenario.flows.map((f, i) => new FlowRun(this, f, i));
    }

    run() {
      let crash = null;
      let flows = [];
      try {
        this.build();
        for (this.now = 0; this.now <= this.scenario.limit; this.now++) {
          if (this.now > 0) {
            this.tick();
            this.snapshot();
          }
          this.drain();
          for (const f of this.flows) f.step();
          this.snapshot();
          if (this.queue.length === 0 && this.flows.every(f => f.settled())) break;
        }
        flows = this.flows.map(f => f.summary(f.settled()));
      } catch (e) {
        crash = describeCrash(e);
        this.log.push({ t: this.now, kind: 'crash', ...crash });
        this.stamp();
        /* Depois de uma exceção, não chama mais as peças do aluno. */
        flows = this.flows.map(f => f.summary(false));
      }
      const ok = !crash && flows.every(f => f.expectFailure || (f.intact && f.closed));
      return {
        scenario: this.scenario.title,
        status: crash ? 'crash' : ok ? 'ok' : 'incomplete',
        endedAt: Math.min(this.now, this.scenario.limit),
        events: this.log,
        frames: this.frames,
        states: this.states,
        flows,
        crash,
        topology: this.topology(),
      };
    }

    /* Nós, interfaces e a tabela do roteador, para a tela desenhar a mesma rede que rodou. */
    private topology() {
      const iface = (name: string, ip: string, mac: string, link: Link) => ({ name, ip, mac, link: link.name });
      const hosts = Object.values(this.hosts).map(h => ({ name: h.name, kind: 'host', ifaces: [iface('eth0', h.ip, h.mac, h.link)] }));
      const router = this.router
        ? [{ name: this.router.name, kind: 'router', ifaces: this.router.ifaces.map(f => iface(f.name, f.ip, f.mac, f.link)) }]
        : [];
      return {
        nodes: [...hosts, ...router],
        links: Object.values(this.links).map(l => ({ name: l.name, latency: l.latency })),
        routes: this.router?.routes ?? [],
      };
    }

    /* Mantém a fila em ordem de tempo; no mesmo milissegundo, na ordem em que entrou. */
    schedule(at: number, fn: () => void): void {
      let i = this.queue.length;
      while (i > 0 && this.queue[i - 1].at > at) i--;
      this.queue.splice(i, 0, { at, fn });
    }

    private drain(): void {
      while (this.queue.length && this.queue[0].at <= this.now) {
        this.queue.shift()!.fn();
        this.snapshot();
      }
    }

    private tick(): void {
      for (const h of Object.values(this.hosts)) h.tick(1);
      this.router.tick(1);
    }

    /* Põe um quadro no fio: registra, decide se ele se perde e agenda a chegada nas outras pontas. */
    wire(node: string, iface: number, link: Link, frame: EthernetFrame, piece: string): void {
      checkFrame(frame, piece);
      checkPayload(frame, this.hosts[node] ? piece : 'Router');
      const copy = clone(frame);
      const view = this.describe(copy, node);
      this.frames.push(view);
      this.log.push({ t: this.now, kind: 'send', node, iface, link: link.name, frame: view.id });

      const lostAt = this.now + Math.max(1, Math.floor(link.latency / 2));
      const others = link.ends.filter(e => !(e.node === node && e.iface === iface));
      if (others.length === 0) {
        this.schedule(lostAt, () => this.log.push({ t: this.now, kind: 'drop', frame: view.id, link: link.name, reason: t('no one on the other side', 'ninguém do outro lado') }));
        return;
      }
      if (this.scenario.lose?.(view, { link: link.name, from: node })) {
        this.schedule(lostAt, () => this.log.push({ t: this.now, kind: 'drop', frame: view.id, link: link.name, reason: t('link loss', 'perda no enlace') }));
        return;
      }
      for (const end of others) {
        this.schedule(this.now + link.latency, () => end.receive(clone(copy), view.id));
      }
    }

    describe(frame: EthernetFrame, node: string): FrameView {
      const view: FrameView = { id: this.frames.length, src: frame.src, dst: frame.dst, type: frame.type };
      if (frame.type === 'arp') {
        view.arp = frame.payload as ARPMessage;
        return view;
      }
      const dgram = frame.payload as IPv4Datagram;
      view.ip = { src: dgram.src, dst: dgram.dst, ttl: dgram.ttl };
      const seg = dgram.payload;
      const s = seg.sender, r = seg.receiver;
      const from = dgram.src + ':' + seg.srcPort;
      const to = dgram.dst + ':' + seg.dstPort;
      const isn = this.isnOf.get(from);
      const peerIsn = this.isnOf.get(to);
      const len = seqLen(s);
      const relSeq = isn === undefined ? null : ownUnwrap(s.seqno, isn, this.highest.get(from) ?? 0);
      const relAck = r.ackno === null || peerIsn === undefined ? null : ownUnwrap(r.ackno, peerIsn, this.highest.get(to) ?? 0);

      let retransmit = false;
      if (relSeq !== null && len > 0) {
        const key = from + '#' + relSeq + '#' + len;
        if (this.hosts[node]?.ip === dgram.src) {
          const top = this.highest.get(from) ?? 0;
          retransmit = relSeq < top;
          this.highest.set(from, Math.max(top, relSeq + len));
          this.originRetransmit.set(key, retransmit);
        } else {
          retransmit = this.originRetransmit.get(key) ?? false;
        }
      }

      const flags = [s.SYN && 'SYN', r.ackno !== null && 'ACK', s.FIN && 'FIN', (s.RST || r.RST) && 'RST'].filter(Boolean) as string[];
      const kind = s.RST || r.RST ? 'rst'
        : s.SYN ? (r.ackno !== null ? 'synack' : 'syn')
        : s.payload.length ? 'data'
        : s.FIN ? 'fin'
        : 'ack';
      view.tcp = {
        srcPort: seg.srcPort, dstPort: seg.dstPort, seq: s.seqno, ack: r.ackno, window: r.windowSize,
        flags, kind, len: s.payload.length, preview: s.payload.slice(0, 32), relSeq, relAck, retransmit,
      };
      return view;
    }

    /* O estado das conexões depois de cada passo, guardado só quando muda. Cada evento
       aponta para o estado em que o passo dele deixou a rede. */
    private snapshot(): void {
      const conns = this.flows.flatMap(f => f.states());
      const text = JSON.stringify(conns);
      if (text !== this.lastState) {
        this.lastState = text;
        this.states.push({ t: this.now, conns });
      }
      this.stamp();
    }

    private stamp(): void {
      for (; this.stamped < this.log.length; this.stamped++) this.log[this.stamped].state = this.states.length - 1;
    }
  }

  /* Contagens que vão para a tela precisam ser inteiros, ou o registro não decodifica. */
  function count(value: unknown, method: string): number {
    const piece = method.split('.')[0];
    contract(
      Number.isInteger(value) && (value as number) >= 0,
      piece,
      method + '() ' + t('returned ', 'devolveu ') + String(value) + t('; expected an integer ≥ 0.', '; precisa ser um inteiro ≥ 0.'),
    );
    return value as number;
  }

  function checkFrame(frame: EthernetFrame, piece: string): void {
    contract(!!frame && typeof frame === 'object', piece, piece + t(' sent a frame that is not an object.', ' mandou um quadro que não é um objeto.'));
    contract(typeof frame.src === 'string' && typeof frame.dst === 'string', piece, piece + t(' sent a frame missing src or dst.', ' mandou um quadro sem src ou dst.'));
    contract(
      frame.type === 'ipv4' || frame.type === 'arp',
      piece,
      piece + t(" sent a frame with type '", " mandou um quadro com type '") + frame.type + t("'; use 'ipv4' or 'arp'.", "'; use 'ipv4' ou 'arp'."),
    );
    contract(!!frame.payload && typeof frame.payload === 'object', piece, piece + t(' sent a frame without payload.', ' mandou um quadro sem payload.'));
  }

  const isU32 = (n: unknown) => Number.isInteger(n) && (n as number) >= 0 && (n as number) < TWO_32;

  function checkSenderMessage(m: TCPSenderMessage, piece = 'TCPSender', who = t('TCPSender transmitted', 'TCPSender transmitiu')): void {
    contract(!!m && typeof m === 'object', piece, who + t(' something that is not a sender message.', ' algo que não é uma mensagem do emissor.'));
    contract(isU32(m.seqno), piece, who + ' seqno ' + m.seqno + t(': must be an integer from 0 to 2³² − 1.', ': precisa ser um inteiro de 0 a 2³² − 1.'));
    contract(typeof m.payload === 'string', piece, who + t(' a payload that is not a string.', ' um payload que não é texto.'));
    contract(
      m.payload.length <= MAX_PAYLOAD_SIZE,
      piece,
      who + ' ' + m.payload.length + t(' bytes in one segment; maximum is ', ' bytes num segmento; o máximo é ') + MAX_PAYLOAD_SIZE + '.',
    );
    for (const flag of ['SYN', 'FIN', 'RST'] as const) {
      contract(typeof m[flag] === 'boolean', piece, who + ' ' + flag + ' = ' + m[flag] + t('; flags must be true or false.', '; os flags são true ou false.'));
    }
  }

  function checkReceiverMessage(m: TCPReceiverMessage, piece = 'TCPReceiver', who = t('TCPReceiver.send() returned', 'TCPReceiver.send() devolveu')): void {
    contract(!!m && typeof m === 'object', piece, who + t(' something other than { ackno, windowSize, RST }.', ' algo diferente de { ackno, windowSize, RST }.'));
    contract(
      m.ackno === null || isU32(m.ackno),
      piece,
      who + ' ackno ' + m.ackno + t(': use null before SYN or an integer from 0 to 2³² − 1.', ': use null antes do SYN ou um inteiro de 0 a 2³² − 1.'),
    );
    contract(
      Number.isInteger(m.windowSize) && m.windowSize >= 0 && m.windowSize <= 65535,
      piece,
      who + ' windowSize ' + m.windowSize + t(': the field is 16 bits.', ': o campo tem 16 bits.'),
    );
    contract(typeof m.RST === 'boolean', piece, who + ' RST = ' + m.RST + t('; flags must be true or false.', '; os flags são true ou false.'));
  }

  /* O que passou pela interface e pelo roteador do aluno ainda precisa ser um quadro válido. */
  function checkPayload(frame: EthernetFrame, piece: string): void {
    const who = piece + t(' sent a frame with', ' mandou um quadro com');
    if (frame.type === 'arp') {
      const a = frame.payload as ARPMessage;
      contract(
        a.op === 'request' || a.op === 'reply',
        piece,
        who + t(" ARP op '", " ARP de op '") + a.op + t("'; use 'request' or 'reply'.", "'; use 'request' ou 'reply'."),
      );
      for (const k of ['senderMac', 'senderIp', 'targetMac', 'targetIp'] as const) {
        contract(typeof a[k] === 'string', piece, who + t(' ARP missing ', ' ARP sem ') + k + '.');
      }
      return;
    }
    const d = frame.payload as IPv4Datagram;
    contract(typeof d.src === 'string' && typeof d.dst === 'string', piece, who + t(' a datagram missing src or dst.', ' um datagrama sem src ou dst.'));
    contract(Number.isInteger(d.ttl) && d.ttl >= 0 && d.ttl <= 255, piece, who + ' TTL ' + d.ttl + t('; the field is 8 bits.', '; o campo tem 8 bits.'));
    const seg = d.payload;
    contract(
      !!seg && typeof seg === 'object' && Number.isInteger(seg.srcPort) && Number.isInteger(seg.dstPort),
      piece,
      who + t(' a datagram without a TCP segment inside.', ' um datagrama sem o segmento TCP dentro.'),
    );
    checkSenderMessage(seg.sender, piece, who + t(' a segment with', ' um segmento com'));
    checkReceiverMessage(seg.receiver, piece, who + t(' a segment with', ' um segmento com'));
  }

  function describeCrash(e: any) {
    const stack = String(e?.stack ?? '');
    let at = null;
    for (const line of stack.split('\n')) {
      /* JavaScriptCore escreve "fn@user/x.ts:3:9"; o V8, "at fn (user/x.ts:3:9)". */
      const m = /user\/([^:)\s]+)\.ts:(\d+):(\d+)/.exec(line);
      if (m) {
        const fn = /^\s*(?:at\s+)?([\w$.<>]+)(?:@|\s+\()/.exec(line);
        at = { function: fn ? fn[1] : null, file: m[1], line: Number(m[2]), column: Number(m[3]) };
        break;
      }
    }
    return {
      name: String(e?.name ?? 'Error'),
      message: String(e?.message ?? e),
      piece: e instanceof ContractError ? e.piece : null,
      at,
    };
  }

  interface LinkEnd { node: string; iface: number; receive: (frame: EthernetFrame, id: number) => void }

  class Link {
    ends: LinkEnd[] = [];
    constructor(readonly name: string, readonly latency: number) {}
  }

  class Host {
    readonly nic: NetworkInterface;
    conns = new Map<string, Conn>();
    /* Vários fluxos podem esperar na mesma porta, cada um pelo seu cliente. */
    listeners = new Map<number, FlowRun[]>();

    constructor(
      readonly sim: Simulation,
      readonly name: string,
      readonly ip: string,
      readonly mac: string,
      readonly gateway: string,
      readonly prefixLength: number,
      readonly link: Link,
    ) {
      this.nic = new sim.P.NetworkInterface('eth0', mac, ip, frame => sim.wire(name, 0, link, frame, 'NetworkInterface'));
      link.ends.push({ node: name, iface: 0, receive: (frame, id) => this.receive(frame, id) });
    }

    sendSegment(dst: string, seg: TCPSegment): void {
      const nextHop = sameSubnet(dst, this.ip, this.prefixLength) ? dst : this.gateway;
      this.nic.sendDatagram({ src: this.ip, dst, ttl: 64, payload: seg }, nextHop);
    }

    receive(frame: EthernetFrame, id: number): void {
      const ignored = frame.dst !== this.mac && frame.dst !== BROADCAST;
      this.sim.log.push({ t: this.sim.now, kind: 'arrive', node: this.name, iface: 0, frame: id, ignored });
      this.nic.recvFrame(frame);
      const queue = this.nic.datagramsReceived();
      contract(Array.isArray(queue), 'NetworkInterface', t('datagramsReceived() must return the queue (an array) of received datagrams.', 'datagramsReceived() precisa devolver a fila (um array) de datagramas recebidos.'));
      for (const dgram of queue.splice(0)) {
        contract(!!dgram && typeof dgram === 'object' && !!dgram.payload?.sender, 'NetworkInterface', t('datagramsReceived() contained something that is not a datagram with a TCP segment.', 'datagramsReceived() trouxe algo que não é um datagrama com um segmento TCP.'));
        if (dgram.dst !== this.ip) continue;
        const seg = dgram.payload;
        const key = dgram.src + ':' + seg.srcPort + '>' + seg.dstPort;
        let conn = this.conns.get(key);
        const listener = this.listeners.get(seg.dstPort)?.find(f => f.awaits(dgram.src, seg.srcPort));
        if (!conn && listener && seg.sender.SYN) {
          conn = listener.accept(dgram.src, seg.srcPort);
          this.conns.set(key, conn);
        }
        conn?.receive(seg);
      }
    }

    tick(ms: number): void {
      this.nic.tick(ms);
      for (const c of this.conns.values()) c.tick(ms);
    }
  }

  class RouterNode {
    readonly nics: NetworkInterface[];
    readonly router: Router;
    readonly routes: { prefix: string; length: number; nextHop: string | null; iface: number }[] = [];

    constructor(
      readonly sim: Simulation,
      readonly name: string,
      readonly ifaces: { name: string; mac: string; ip: string; link: Link }[],
      routes: [string, number, string | null, number][],
    ) {
      this.nics = ifaces.map((f, i) => {
        f.link.ends.push({ node: name, iface: i, receive: (frame, id) => this.receive(i, f.mac, frame, id) });
        return new sim.P.NetworkInterface(f.name, f.mac, f.ip, frame => sim.wire(name, i, f.link, frame, 'NetworkInterface'));
      });
      this.router = new sim.P.Router(this.nics);
      for (const [prefix, length, nextHop, iface] of routes) {
        this.router.addRoute(prefix, length, nextHop, iface);
        this.routes.push({ prefix, length, nextHop, iface });
      }
    }

    receive(iface: number, mac: string, frame: EthernetFrame, id: number): void {
      const ignored = frame.dst !== mac && frame.dst !== BROADCAST;
      const entry: any = { t: this.sim.now, kind: 'arrive', node: this.name, iface, frame: id, ignored };
      if (!ignored && frame.type === 'ipv4') entry.expectedRoute = this.expected(frame.payload as IPv4Datagram);
      this.sim.log.push(entry);
      this.nics[iface].recvFrame(frame);
      this.router.route();
    }

    /* A rota certa pela tabela, para a tela comparar com o que o roteador do aluno fez. */
    private expected(dgram: IPv4Datagram) {
      let best = null;
      for (const r of this.routes) {
        if (!sameSubnet(dgram.dst, r.prefix, r.length)) continue;
        if (!best || r.length > best.length) best = r;
      }
      if (!best) return { route: null, iface: null, drop: t('no route', 'sem rota') };
      if (dgram.ttl <= 1) return { route: best.prefix + '/' + best.length, iface: null, drop: t('TTL expired', 'TTL esgotado') };
      return { route: best.prefix + '/' + best.length, iface: best.iface, nextHop: best.nextHop ?? dgram.dst, drop: null };
    }

    tick(ms: number): void {
      for (const nic of this.nics) nic.tick(ms);
    }
  }

  /* A cola entre emissor e receptor, como o TCPPeer do CS 144. Não é peça do aluno. */
  class Conn {
    readonly outbound: ByteStream;
    readonly inbound: ByteStream;
    readonly reassembler: Reassembler;
    readonly receiver: TCPReceiver;
    readonly sender: TCPSender;
    sentSYN = false;
    sentFIN = false;
    synAcked = false;
    aborted = false;
    private transmitted = false;

    constructor(
      readonly sim: Simulation,
      readonly host: Host,
      readonly localPort: number,
      readonly remoteIp: string,
      readonly remotePort: number,
      readonly isn: number,
      readonly isServer: boolean,
      capacity: number,
    ) {
      const P = sim.P;
      this.outbound = new P.ByteStream(CAPACITY);
      this.inbound = new P.ByteStream(capacity);
      this.reassembler = new P.Reassembler(this.inbound);
      this.receiver = new P.TCPReceiver(this.reassembler, this.inbound);
      this.sender = new P.TCPSender(this.outbound, isn, INITIAL_RTO);
      sim.isnOf.set(host.ip + ':' + localPort, isn);
    }

    private transmit = (msg: TCPSenderMessage): void => {
      checkSenderMessage(msg);
      const ack = this.receiver.send();
      checkReceiverMessage(ack);
      if (msg.SYN) this.sentSYN = true;
      if (msg.FIN) this.sentFIN = true;
      this.transmitted = true;
      this.host.sendSegment(this.remoteIp, { srcPort: this.localPort, dstPort: this.remotePort, sender: msg, receiver: ack });
    };

    push(): void {
      if (!this.aborted) this.sender.push(this.transmit);
    }

    receive(seg: TCPSegment): void {
      if (this.aborted) return;
      const needsAck = seqLen(seg.sender) > 0;
      if (seg.receiver.ackno !== null && ownUnwrap(seg.receiver.ackno, this.isn, 0) >= 1) this.synAcked = true;
      this.receiver.receive(seg.sender);
      this.sender.receive(seg.receiver);
      this.transmitted = false;
      this.sender.push(this.transmit);
      if (needsAck && !this.transmitted) this.transmit(this.sender.makeEmptyMessage());
    }

    tick(ms: number): void {
      if (this.aborted) return;
      this.sender.tick(ms, this.transmit);
      if (this.sender.consecutiveRetransmissions() > MAX_RETX) {
        this.aborted = true;
        const n = this.sender.consecutiveRetransmissions();
        this.sim.log.push({
          t: this.sim.now,
          kind: 'app',
          node: this.host.name,
          text: t('gave up after ' + n + ' consecutive retransmissions', 'desistiu depois de ' + n + ' retransmissões seguidas'),
        });
      }
    }

    done(): boolean {
      return this.sentFIN && this.sender.sequenceNumbersInFlight() === 0 && this.inbound.isFinished();
    }

    state(): string {
      if (this.aborted) return t('ABORTED', 'ABORTADA');
      if (this.done()) return 'CLOSED';
      if (!this.sentSYN) return this.isServer ? 'LISTEN' : 'CLOSED';
      const gotSYN = this.receiver.send().ackno !== null;
      if (!gotSYN) return 'SYN_SENT';
      if (!this.synAcked) return 'SYN_RCVD';
      const gotFIN = this.inbound.isClosed();
      if (this.sentFIN && gotFIN) return 'LAST_ACK';
      if (this.sentFIN) return 'FIN_WAIT';
      if (gotFIN) return 'CLOSE_WAIT';
      return 'ESTABLISHED';
    }

    view() {
      const r = this.receiver.send();
      checkReceiverMessage(r);
      const peerIsn = this.sim.isnOf.get(this.remoteIp + ':' + this.remotePort);
      const inspect = typeof (this.sender as any).inspect === 'function' ? (this.sender as any).inspect() : null;
      const timer = inspect && Number.isFinite(inspect.rto) && Number.isFinite(inspect.timerElapsed)
        ? { rto: inspect.rto, deadline: inspect.timerRunning ? this.sim.now - inspect.timerElapsed + inspect.rto : null }
        : null;
      return {
        node: this.host.name,
        role: this.isServer ? 'server' : 'client',
        local: this.host.ip + ':' + this.localPort,
        remote: this.remoteIp + ':' + this.remotePort,
        state: this.state(),
        sender: {
          inFlight: count(this.sender.sequenceNumbersInFlight(), 'TCPSender.sequenceNumbersInFlight'),
          retransmissions: count(this.sender.consecutiveRetransmissions(), 'TCPSender.consecutiveRetransmissions'),
          buffered: count(this.outbound.bytesBuffered(), 'ByteStream.bytesBuffered'),
          timer,
        },
        receiver: {
          ackno: r.ackno === null || peerIsn === undefined ? null : ownUnwrap(r.ackno, peerIsn, this.inbound.bytesPushed()),
          window: r.windowSize,
          pending: count(this.reassembler.bytesPending(), 'Reassembler.bytesPending'),
          pushed: count(this.inbound.bytesPushed(), 'ByteStream.bytesPushed'),
          popped: count(this.inbound.bytesPopped(), 'ByteStream.bytesPopped'),
        },
      };
    }
  }

  /* Uma aplicação cliente e a servidora correspondente. */
  class FlowRun {
    client: Host;
    server: Host | null;
    conn: Conn | null = null;
    serverConn: Conn | null = null;
    data: string;
    written = 0;
    received = '';
    private serverClosed = false;
    private lastRead = -Infinity;
    private reported = false;

    constructor(readonly sim: Simulation, readonly flow: Flow, readonly index: number) {
      this.client = sim.hosts[flow.client];
      this.server = sim.hosts[flow.server] ?? null;
      const sample = t(TEXT_EN, TEXT_PT);
      this.data = sample.repeat(Math.ceil(flow.bytes / sample.length)).slice(0, flow.bytes);
      this.server?.listeners.set(flow.port, [...(this.server.listeners.get(flow.port) ?? []), this]);
    }

    get clientPort(): number {
      return 50000 + this.index;
    }

    awaits(remoteIp: string, remotePort: number): boolean {
      return !this.serverConn && remoteIp === this.client.ip && remotePort === this.clientPort;
    }

    get dstIp(): string {
      return this.flow.dstIp ?? this.server!.ip;
    }

    accept(remoteIp: string, remotePort: number): Conn {
      const server = this.server!;
      const isn = (ISN[server.name] + this.index * 1_000_003) % TWO_32;
      this.serverConn = new Conn(this.sim, server, this.flow.port, remoteIp, remotePort, isn, true, this.flow.capacity ?? CAPACITY);
      this.app(server.name, t('accepted connection from ', 'aceitou a conexão de ') + remoteIp + ':' + remotePort);
      return this.serverConn;
    }

    step(): void {
      const now = this.sim.now;
      if (!this.conn && now >= this.flow.at) {
        const port = this.clientPort;
        const isn = (ISN[this.client.name] + this.index * 1_000_003) % TWO_32;
        this.conn = new Conn(this.sim, this.client, port, this.dstIp, this.flow.port, isn, false, CAPACITY);
        this.client.conns.set(this.dstIp + ':' + this.flow.port + '>' + port, this.conn);
        this.app(this.client.name, t('opens connection to ', 'abre conexão com ') + this.dstIp + ':' + this.flow.port);
      }
      if (this.conn) this.clientStep();
      if (this.serverConn) this.serverStep(now);
    }

    private clientStep(): void {
      const c = this.conn!;
      if (this.written < this.data.length) {
        const before = c.outbound.bytesPushed();
        c.outbound.push(this.data.slice(this.written, this.written + c.outbound.availableCapacity()));
        this.written += c.outbound.bytesPushed() - before;
        if (this.written === this.data.length) {
          c.outbound.close();
          this.app(this.client.name, t('wrote ', 'escreveu ') + bytes(this.written) + t(' and closed sending', ' e fechou o envio'));
        }
      }
      c.push();
      if (c.inbound.bytesBuffered()) c.inbound.pop(c.inbound.bytesBuffered());
    }

    private serverStep(now: number): void {
      const s = this.serverConn!;
      const every = this.flow.readEvery ?? 0;
      if (s.inbound.bytesBuffered() && now - this.lastRead >= every) {
        const chunk = s.inbound.peek().slice(0, this.flow.readChunk ?? Infinity);
        s.inbound.pop(chunk.length);
        this.received += chunk;
        this.lastRead = now;
        if (this.flow.readChunk) this.app(this.server!.name, t('read ', 'leu ') + bytes(chunk.length));
      }
      if (!this.serverClosed && s.inbound.isFinished()) {
        this.serverClosed = true;
        s.outbound.close();
        const status = this.received === this.data ? t('intact', 'íntegros') : t('corrupted', 'diferentes do enviado');
        this.app(this.server!.name, t('received ', 'recebeu ') + bytes(this.received.length) + ' ' + status + t(' and closed', ' e fechou'));
      }
      s.push();
      if (!this.reported && this.settled() && !this.flow.expectFailure) {
        this.reported = true;
        this.app(this.client.name, t('connection closed', 'conexão encerrada'));
      }
    }

    private app(node: string, text: string): void {
      this.sim.log.push({ t: this.sim.now, kind: 'app', node, text });
    }

    settled(): boolean {
      if (this.conn?.aborted || this.serverConn?.aborted) return true;
      return !!this.conn?.done() && !!this.serverConn?.done();
    }

    states() {
      return [this.conn, this.serverConn].filter((c): c is Conn => c !== null).map(c => c.view());
    }

    summary(settled: boolean) {
      const aborted = !!(this.conn?.aborted || this.serverConn?.aborted);
      return {
        client: this.flow.client,
        server: this.flow.server,
        dst: this.dstIp + ':' + this.flow.port,
        bytes: this.data.length,
        delivered: this.received.length,
        intact: this.received === this.data,
        closed: settled && !aborted,
        aborted,
        expectFailure: !!this.flow.expectFailure,
      };
    }
  }

  return {
    run,
    console,
    scenarios: () => {
      const all = makeScenarios();
      return Object.keys(all).map(id => ({ id, title: all[id].title }));
    },
  };
})();
