// NetworkInterface tests. Each test wires an interface to a list capturing transmitted frames
// and checks a readable summary of them, plus exact fields when they matter.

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

/* One-line frame summary. Accepts anything, since student code may emit malformed frames. */
function frameText(f: any): string {
  const p = f?.payload;
  if (f?.type === 'arp' && p?.op === 'request') return `ARP request from ${p.senderIp}: who has ${p.targetIp}? → ${f.dst}`;
  if (f?.type === 'arp' && p?.op === 'reply') return `ARP reply: ${p.senderIp} is at ${p.senderMac} → ${f.dst}`;
  if (f?.type === 'ipv4' && p) return `IPv4 ${dgramText(p)} → ${f.dst}`;
  return 'unexpected frame ' + JSON.stringify(f);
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

/* Received queue as text; if not an array, shown as returned. */
function received(t: TestContext, w: Wire, expected: string[]): void {
  t.expect('datagramsReceived()', () => {
    const queue = w.nic.datagramsReceived();
    return Array.isArray(queue) ? queue.map(dgramText) : queue;
  }, expected);
}

/* Check frames transmitted since the last check and clear the list. */
function sent(t: TestContext, w: Wire, expected: string[]): void {
  t.expect('frames transmitted', () => w.sent.splice(0).map(frameText), expected);
}

const ASK_GW = `ARP request from ${ME_IP}: who has ${GW_IP}? → ${BROADCAST}`;

test('Unknown MAC: sends ARP request', (t, P) => {
  const w = open(t, P);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  sent(t, w, [ASK_GW]);
});

test('ARP request fields', (t, P) => {
  const w = open(t, P);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  t.expect('frames transmitted', () => w.sent, [
    { src: ME_MAC, dst: BROADCAST, type: 'arp', payload: { op: 'request', senderMac: ME_MAC, senderIp: ME_IP, targetMac: ZERO_MAC, targetIp: GW_IP } },
  ]);
});

test('ARP reply releases queued datagram', (t, P) => {
  const w = open(t, P);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  sent(t, w, [ASK_GW]);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  t.expect('frames transmitted', () => w.sent, [
    { src: ME_MAC, dst: GW_MAC, type: 'ipv4', payload: datagram(ME_IP, '192.168.7.10') },
  ]);
});

test('Known MAC: sends immediately', (t, P) => {
  const w = open(t, P);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  sent(t, w, []);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  sent(t, w, [`IPv4 ${ME_IP}→192.168.7.10 ttl=64 → ${GW_MAC}`]);
  send(t, w, datagram(ME_IP, '8.8.8.8', 30), GW_IP);
  sent(t, w, [`IPv4 ${ME_IP}→8.8.8.8 ttl=30 → ${GW_MAC}`]);
});

test('Multiple datagrams, single ARP request', (t, P) => {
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

test('Separate queue per next hop', (t, P) => {
  const w = open(t, P);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  send(t, w, datagram(ME_IP, PEER_IP), PEER_IP);
  send(t, w, datagram(ME_IP, '192.168.7.11'), GW_IP);
  sent(t, w, [ASK_GW, `ARP request from ${ME_IP}: who has ${PEER_IP}? → ${BROADCAST}`]);
  recv(t, w, arpReply(PEER_MAC, PEER_IP));
  sent(t, w, [`IPv4 ${ME_IP}→${PEER_IP} ttl=64 → ${PEER_MAC}`]);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  sent(t, w, [`IPv4 ${ME_IP}→192.168.7.10 ttl=64 → ${GW_MAC}`, `IPv4 ${ME_IP}→192.168.7.11 ttl=64 → ${GW_MAC}`]);
});

test('Retries ARP only after 5 s', (t, P) => {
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

test('Drops waiting datagrams when request expires', (t, P) => {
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

test('Cache entries expire after 30 s', (t, P) => {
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

test('Re-learning refreshes cache entry', (t, P) => {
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

test('New MAC replaces old one', (t, P) => {
  const w = open(t, P);
  recv(t, w, arpReply(GW_MAC, GW_IP));
  /* Gateway NIC was replaced: the same IP now answers from a different MAC. */
  recv(t, w, arpReply(OTHER_MAC, GW_IP));
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  sent(t, w, [`IPv4 ${ME_IP}→192.168.7.10 ttl=64 → ${OTHER_MAC}`]);
});

test('Learns from requests, even for another IP', (t, P) => {
  const w = open(t, P);
  send(t, w, datagram(ME_IP, PEER_IP), PEER_IP);
  sent(t, w, [`ARP request from ${ME_IP}: who has ${PEER_IP}? → ${BROADCAST}`]);
  recv(t, w, arpRequest(PEER_MAC, PEER_IP, '10.0.0.9'));
  sent(t, w, [`IPv4 ${ME_IP}→${PEER_IP} ttl=64 → ${PEER_MAC}`]);
  send(t, w, datagram(ME_IP, PEER_IP, 10), PEER_IP);
  sent(t, w, [`IPv4 ${ME_IP}→${PEER_IP} ttl=10 → ${PEER_MAC}`]);
});

test('Replies to ARP request for own IP', (t, P) => {
  const w = open(t, P);
  recv(t, w, arpRequest(PEER_MAC, PEER_IP, ME_IP));
  t.expect('frames transmitted', () => w.sent.splice(0), [
    { src: ME_MAC, dst: PEER_MAC, type: 'arp', payload: { op: 'reply', senderMac: ME_MAC, senderIp: ME_IP, targetMac: PEER_MAC, targetIp: PEER_IP } },
  ]);
  send(t, w, datagram(ME_IP, PEER_IP), PEER_IP);
  sent(t, w, [`IPv4 ${ME_IP}→${PEER_IP} ttl=64 → ${PEER_MAC}`]);
});

test('Ignores frames for another MAC', (t, P) => {
  const w = open(t, P);
  recv(t, w, ipv4(OTHER_MAC, datagram('8.8.8.8', '10.0.0.99')));
  received(t, w, []);
  recv(t, w, arpReply(GW_MAC, GW_IP, OTHER_MAC, '10.0.0.99'));
  recv(t, w, arpRequest(PEER_MAC, PEER_IP, ME_IP, OTHER_MAC));
  sent(t, w, []);
  send(t, w, datagram(ME_IP, '192.168.7.10'), GW_IP);
  sent(t, w, [ASK_GW]);
});

test('Received datagram goes to queue', (t, P) => {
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
