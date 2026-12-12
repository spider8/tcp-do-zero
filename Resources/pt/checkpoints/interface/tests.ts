// Testes da NetworkInterface. Cada teste liga uma interface a uma lista que guarda os quadros
// transmitidos e confere essa lista numa descrição legível; os campos exatos, quando importam.

const ME_MAC = '02:00:00:00:00:02';
const ME_IP = '10.0.0.2';
const GW_MAC = '02:00:00:00:00:01';
const GW_IP = '10.0.0.1';
const PEER_MAC = '02:00:00:00:00:03';
const PEER_IP = '10.0.0.3';
const OTHER_MAC = '02:00:00:00:00:99';
const ZERO_MAC = '00:00:00:00:00:00';

interface Wire {
  nic: NetworkInterface;
  sent: EthernetFrame[];
}

function datagram(src: string, dst: string, ttl = 64): IPv4Datagram {
  return {
    src,
    dst,
    ttl,
    payload: {
      srcPort: 40000,
      dstPort: 80,
      sender: { seqno: 0, SYN: true, payload: '', FIN: false, RST: false },
      receiver: { ackno: null, windowSize: 1000, RST: false },
    },
  };
}

function arpRequest(fromMac: string, fromIp: string, targetIp: string, dst = BROADCAST): EthernetFrame {
  return { src: fromMac, dst, type: 'arp', payload: { op: 'request', senderMac: fromMac, senderIp: fromIp, targetMac: ZERO_MAC, targetIp } };
}

function arpReply(fromMac: string, fromIp: string, toMac = ME_MAC, toIp = ME_IP): EthernetFrame {
  return { src: fromMac, dst: toMac, type: 'arp', payload: { op: 'reply', senderMac: fromMac, senderIp: fromIp, targetMac: toMac, targetIp: toIp } };
}

function ipv4(dstMac: string, dgram: IPv4Datagram): EthernetFrame {
  return { src: GW_MAC, dst: dstMac, type: 'ipv4', payload: dgram };
}

function dgramText(d: any): string {
  return `${d?.src}→${d?.dst} ttl=${d?.ttl}`;
}

/* Um quadro em uma linha. Aceita qualquer coisa: o aluno pode transmitir um quadro malformado. */
function frameText(f: any): string {
  const p = f?.payload;
  if (f?.type === 'arp' && p?.op === 'request') return `ARP pedido de ${p.senderIp}: quem tem ${p.targetIp}? → ${f.dst}`;
  if (f?.type === 'arp' && p?.op === 'reply') return `ARP resposta: ${p.senderIp} está em ${p.senderMac} → ${f.dst}`;
  if (f?.type === 'ipv4' && p) return `IPv4 ${dgramText(p)} → ${f.dst}`;
  return 'quadro estranho ' + JSON.stringify(f);
}

function open(t: TestContext, P: TestPieces): Wire {
  const w = { sent: [] } as unknown as Wire;
  t.do(`new NetworkInterface("eth0", "${ME_MAC}", "${ME_IP}", transmit)`, () => {
    w.nic = new P.NetworkInterface('eth0', ME_MAC, ME_IP, frame => w.sent.push(frame));
  });
  return w;
}

function send(t: TestContext, w: Wire, dgram: IPv4Datagram, nextHop: string): void {
  t.do(`sendDatagram(${dgram.src}→${dgram.dst}, "${nextHop}")`, () => w.nic.sendDatagram(dgram, nextHop));
}

function recv(t: TestContext, w: Wire, frame: EthernetFrame): void {
  t.do(`recvFrame(${frameText(frame)})`, () => w.nic.recvFrame(frame));
}

function tick(t: TestContext, w: Wire, ms: number): void {
  t.do(`tick(${ms})`, () => w.nic.tick(ms));
}

/* A fila de recebidos como texto; se não for um array, aparece como veio. */
function received(t: TestContext, w: Wire, expected: string[]): void {
  t.expect('datagramsReceived()', () => {
    const queue = w.nic.datagramsReceived();
    return Array.isArray(queue) ? queue.map(dgramText) : queue;
  }, expected);
}

/* Confere os quadros transmitidos desde a última conferência e esvazia a lista. */
function sent(t: TestContext, w: Wire, expected: string[]): void {
  t.expect('quadros transmitidos', () => w.sent.splice(0).map(frameText), expected);
}

const ASK_GW = `ARP pedido de ${ME_IP}: quem tem ${GW_IP}? → ${BROADCAST}`;

test('MAC desconhecido: pergunta por ARP', (t, P) => {
  const w = open(t, P);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  sent(t, w, [ASK_GW]);
});

test('O pedido ARP, campo a campo', (t, P) => {
  const w = open(t, P);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  t.expect('quadros transmitidos', () => w.sent, [
    { src: ME_MAC, dst: BROADCAST, type: 'arp', payload: { op: 'request', senderMac: ME_MAC, senderIp: ME_IP, targetMac: ZERO_MAC, targetIp: GW_IP } },
  ]);
});

test('A resposta libera o datagrama', (t, P) => {
  const w = open(t, P);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  sent(t, w, [ASK_GW]);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  t.expect('quadros transmitidos', () => w.sent, [
    { src: ME_MAC, dst: GW_MAC, type: 'ipv4', payload: datagram(ME_IP, '192.168.7.10') },
  ]);
});

test('MAC conhecido: manda direto', (t, P) => {
  const w = open(t, P);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  sent(t, w, []);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  sent(t, w, [`IPv4 ${ME_IP}→192.168.7.10 ttl=64 → ${GW_MAC}`]);
  send(t, w, datagram(ME_IP, '8.8.8.8', 30), GW_IP);
  sent(t, w, [`IPv4 ${ME_IP}→8.8.8.8 ttl=30 → ${GW_MAC}`]);
});

test('Vários datagramas, um pedido só', (t, P) => {
  const w = open(t, P);
  for (const dst of ['192.168.7.10', '192.168.7.11', '192.168.7.12']) send(t, w, datagram(ME_IP, dst), GW_IP);
  sent(t, w, [ASK_GW]);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  sent(t, w, [
    `IPv4 ${ME_IP}→192.168.7.10 ttl=64 → ${GW_MAC}`,
    `IPv4 ${ME_IP}→192.168.7.11 ttl=64 → ${GW_MAC}`,
    `IPv4 ${ME_IP}→192.168.7.12 ttl=64 → ${GW_MAC}`,
  ]);
});

test('Cada próximo salto tem a sua fila', (t, P) => {
  const w = open(t, P);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  send(t, w, datagram(ME_IP, PEER_IP), PEER_IP);
  send(t, w, datagram(ME_IP, '192.168.7.11'), GW_IP);
  sent(t, w, [ASK_GW, `ARP pedido de ${ME_IP}: quem tem ${PEER_IP}? → ${BROADCAST}`]);
  recv(t, w, arpReply(PEER_MAC, PEER_IP));
  sent(t, w, [`IPv4 ${ME_IP}→${PEER_IP} ttl=64 → ${PEER_MAC}`]);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  sent(t, w, [`IPv4 ${ME_IP}→192.168.7.10 ttl=64 → ${GW_MAC}`, `IPv4 ${ME_IP}→192.168.7.11 ttl=64 → ${GW_MAC}`]);
});

test('Pergunta de novo só depois de 5 s', (t, P) => {
  const w = open(t, P);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  sent(t, w, [ASK_GW]);
  tick(t, w, 2000);
  send(t, w, datagram(ME_IP, '192.168.7.11'), GW_IP);
  sent(t, w, []);
  tick(t, w, 2999);
  send(t, w, datagram(ME_IP, '192.168.7.12'), GW_IP);
  sent(t, w, []);
  tick(t, w, 1);
  sent(t, w, []);
  send(t, w, datagram(ME_IP, '192.168.7.13'), GW_IP);
  sent(t, w, [ASK_GW]);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  sent(t, w, [`IPv4 ${ME_IP}→192.168.7.13 ttl=64 → ${GW_MAC}`]);
});

test('Desiste dos datagramas quando o pedido vence', (t, P) => {
  const w = open(t, P);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  send(t, w, datagram(ME_IP, '192.168.7.11'), GW_IP);
  sent(t, w, [ASK_GW]);
  tick(t, w, 5000);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  sent(t, w, []);
  send(t, w, datagram(ME_IP, '192.168.7.12'), GW_IP);
  sent(t, w, [`IPv4 ${ME_IP}→192.168.7.12 ttl=64 → ${GW_MAC}`]);
});

test('O cache vale 30 s', (t, P) => {
  const w = open(t, P);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  tick(t, w, 10000);
  tick(t, w, 10000);
  tick(t, w, 9999);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  sent(t, w, [`IPv4 ${ME_IP}→192.168.7.10 ttl=64 → ${GW_MAC}`]);
  tick(t, w, 1);
  send(t, w, datagram(ME_IP, '192.168.7.11'), GW_IP);
  sent(t, w, [ASK_GW]);
});

test('Aprender de novo renova a entrada', (t, P) => {
  const w = open(t, P);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  tick(t, w, 20000);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  tick(t, w, 20000);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  sent(t, w, [`IPv4 ${ME_IP}→192.168.7.10 ttl=64 → ${GW_MAC}`]);
  tick(t, w, 10000);
  send(t, w, datagram(ME_IP, '192.168.7.11'), GW_IP);
  sent(t, w, [ASK_GW]);
});

test('Um MAC novo troca o antigo', (t, P) => {
  const w = open(t, P);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  /* A placa do gateway foi trocada: o mesmo IP agora responde de outro MAC. */
  recv(t, w, arpReply(OTHER_MAC, GW_IP));
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  sent(t, w, [`IPv4 ${ME_IP}→192.168.7.10 ttl=64 → ${OTHER_MAC}`]);
});

test('Aprende com um pedido, mesmo por outro IP', (t, P) => {
  const w = open(t, P);
  send(t, w, datagram(ME_IP, PEER_IP), PEER_IP);
  sent(t, w, [`ARP pedido de ${ME_IP}: quem tem ${PEER_IP}? → ${BROADCAST}`]);
  recv(t, w, arpRequest(PEER_MAC, PEER_IP, '10.0.0.9'));
  sent(t, w, [`IPv4 ${ME_IP}→${PEER_IP} ttl=64 → ${PEER_MAC}`]);
  send(t, w, datagram(ME_IP, PEER_IP, 10), PEER_IP);
  sent(t, w, [`IPv4 ${ME_IP}→${PEER_IP} ttl=10 → ${PEER_MAC}`]);
});

test('Responde a pedido pelo próprio IP', (t, P) => {
  const w = open(t, P);
  recv(t, w, arpRequest(PEER_MAC, PEER_IP, ME_IP));
  t.expect('quadros transmitidos', () => w.sent.splice(0), [
    { src: ME_MAC, dst: PEER_MAC, type: 'arp', payload: { op: 'reply', senderMac: ME_MAC, senderIp: ME_IP, targetMac: PEER_MAC, targetIp: PEER_IP } },
  ]);
  send(t, w, datagram(ME_IP, PEER_IP), PEER_IP);
  sent(t, w, [`IPv4 ${ME_IP}→${PEER_IP} ttl=64 → ${PEER_MAC}`]);
});

test('Ignora quadro para outro MAC', (t, P) => {
  const w = open(t, P);
  recv(t, w, ipv4(OTHER_MAC, datagram('8.8.8.8', '10.0.0.99')));
  received(t, w, []);
  recv(t, w, arpReply(GW_MAC, GW_IP, OTHER_MAC, '10.0.0.99'));
  recv(t, w, arpRequest(PEER_MAC, PEER_IP, ME_IP, OTHER_MAC));
  sent(t, w, []);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  sent(t, w, [ASK_GW]);
});

test('Datagrama recebido vai para a fila', (t, P) => {
  const w = open(t, P);
  recv(t, w, ipv4(ME_MAC, datagram('8.8.8.8', ME_IP, 50)));
  received(t, w, [`8.8.8.8→${ME_IP} ttl=50`]);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  received(t, w, [`8.8.8.8→${ME_IP} ttl=50`]);
  t.do('datagramsReceived().splice(0)', () => w.nic.datagramsReceived().splice(0));
  received(t, w, []);
  recv(t, w, ipv4(ME_MAC, datagram('1.1.1.1', ME_IP, 7)));
  recv(t, w, ipv4(ME_MAC, datagram('9.9.9.9', ME_IP, 8)));
  received(t, w, [`1.1.1.1→${ME_IP} ttl=7`, `9.9.9.9→${ME_IP} ttl=8`]);
  sent(t, w, []);
});
