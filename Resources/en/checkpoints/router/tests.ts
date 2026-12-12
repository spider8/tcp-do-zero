// Router tests. The student's router receives reference interfaces; each records its outgoing
// frames prefixed with its name. To isolate routing, neighbor MACs are preloaded via ARP replies.

const IFACES = [
  { name: 'eth0', mac: '02:00:00:00:01:00', ip: '10.0.0.1' },
  { name: 'eth1', mac: '02:00:00:00:01:01', ip: '172.16.0.1' },
  { name: 'eth2', mac: '02:00:00:00:01:02', ip: '192.168.1.1' },
  { name: 'eth3', mac: '02:00:00:00:01:03', ip: '203.0.113.1' },
];

interface Lab {
  nics: NetworkInterface[];
  router: Router;
  sent: string[];
}

/* Derive a neighbor's MAC from its IP: 172.16.3.4 lives at 02:00:ac:10:03:04. */
function macOf(ip: string): string {
  return '02:00:' + ip.split('.').map(n => Number(n).toString(16).padStart(2, '0')).join(':');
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

function frameText(f: any): string {
  const p = f?.payload;
  if (f?.type === 'arp' && p?.op === 'request') return `ARP request from ${p.senderIp}: who has ${p.targetIp}? → ${f.dst}`;
  if (f?.type === 'arp' && p?.op === 'reply') return `ARP reply: ${p.senderIp} is at ${p.senderMac} → ${f.dst}`;
  if (f?.type === 'ipv4' && p) return `IPv4 ${p.src}→${p.dst} ttl=${p.ttl} → ${f.dst}`;
  return 'unexpected frame ' + JSON.stringify(f);
}

function open(t: TestContext, P: TestPieces, count = 4): Lab {
  const lab = { sent: [] } as unknown as Lab;
  lab.nics = IFACES.slice(0, count).map(f =>
    new P.NetworkInterface(f.name, f.mac, f.ip, frame => lab.sent.push(`${f.name}: ${frameText(frame)}`)),
  );
  const names = IFACES.slice(0, count).map(f => f.name).join(', ');
  t.do(`new Router([${names}])`, () => { lab.router = new P.Router(lab.nics); });
  return lab;
}

function addRoute(t: TestContext, lab: Lab, prefix: string, length: number, nextHop: string | null, iface: number): void {
  t.do(`addRoute("${prefix}", ${length}, ${nextHop === null ? 'null' : `"${nextHop}"`}, ${iface})`, () =>
    lab.router.addRoute(prefix, length, nextHop, iface),
  );
}

/* Deliver a neighbor's ARP reply to the interface so it knows its MAC from then on. */
function neighbor(t: TestContext, lab: Lab, iface: number, ip: string): void {
  const me = IFACES[iface];
  const frame: EthernetFrame = {
    src: macOf(ip),
    dst: me.mac,
    type: 'arp',
    payload: { op: 'reply', senderMac: macOf(ip), senderIp: ip, targetMac: me.mac, targetIp: me.ip },
  };
  t.do(`${me.name}.recvFrame(${frameText(frame)})`, () => lab.nics[iface].recvFrame(frame));
}

/* A datagram arrives on interface iface in a frame addressed to its MAC. */
function arrive(t: TestContext, lab: Lab, iface: number, dgram: IPv4Datagram): void {
  const me = IFACES[iface];
  const frame: EthernetFrame = { src: macOf(dgram.src), dst: me.mac, type: 'ipv4', payload: dgram };
  t.do(`${me.name}.recvFrame(IPv4 ${dgram.src}→${dgram.dst} ttl=${dgram.ttl})`, () => lab.nics[iface].recvFrame(frame));
}

function route(t: TestContext, lab: Lab): void {
  t.do('route()', () => lab.router.route());
}

/* Check frames transmitted since the last check and clear the list. */
function sent(t: TestContext, lab: Lab, expected: string[]): void {
  t.expect('frames transmitted', () => lab.sent.splice(0), expected);
}

function queuesEmpty(t: TestContext, lab: Lab): void {
  t.expect('datagramsReceived() on each interface', () => lab.nics.map(n => n.datagramsReceived().length), lab.nics.map(() => 0));
}


test('Direct route: next hop is the destination', (t, P) => {
  const lab = open(t, P, 2);
  addRoute(t, lab, '172.16.0.0', 16, null, 1);
  arrive(t, lab, 0, datagram('10.0.0.5', '172.16.3.4'));
  route(t, lab);
  sent(t, lab, [`eth1: ARP request from 172.16.0.1: who has 172.16.3.4? → ${BROADCAST}`]);
  neighbor(t, lab, 1, '172.16.3.4');
  sent(t, lab, [`eth1: IPv4 10.0.0.5→172.16.3.4 ttl=63 → ${macOf('172.16.3.4')}`]);
});

test('Route with next hop', (t, P) => {
  const lab = open(t, P, 2);
  addRoute(t, lab, '10.20.0.0', 16, '172.16.0.9', 1);
  arrive(t, lab, 0, datagram('10.0.0.5', '10.20.5.5'));
  route(t, lab);
  sent(t, lab, [`eth1: ARP request from 172.16.0.1: who has 172.16.0.9? → ${BROADCAST}`]);
  neighbor(t, lab, 1, '172.16.0.9');
  sent(t, lab, [`eth1: IPv4 10.0.0.5→10.20.5.5 ttl=63 → ${macOf('172.16.0.9')}`]);
});

/* Three nested routes — /8 containing /16 containing /24 — each on a different interface. */
function nested(t: TestContext, P: TestPieces, longestFirst: boolean): void {
  const lab = open(t, P);
  neighbor(t, lab, 1, '172.16.0.9');
  neighbor(t, lab, 2, '192.168.1.254');
  neighbor(t, lab, 3, '203.0.113.9');
  const routes: [string, number, string, number][] = [
    ['50.0.0.0', 8, '172.16.0.9', 1],
    ['50.20.0.0', 16, '192.168.1.254', 2],
    ['50.20.30.0', 24, '203.0.113.9', 3],
  ];
  if (longestFirst) routes.reverse();
  for (const [prefix, length, nextHop, iface] of routes) addRoute(t, lab, prefix, length, nextHop, iface);
  arrive(t, lab, 0, datagram('10.0.0.5', '50.20.30.40'));
  arrive(t, lab, 0, datagram('10.0.0.5', '50.20.99.1'));
  arrive(t, lab, 0, datagram('10.0.0.5', '50.99.30.40'));
  route(t, lab);
  sent(t, lab, [
    `eth3: IPv4 10.0.0.5→50.20.30.40 ttl=63 → ${macOf('203.0.113.9')}`,
    `eth2: IPv4 10.0.0.5→50.20.99.1 ttl=63 → ${macOf('192.168.1.254')}`,
    `eth1: IPv4 10.0.0.5→50.99.30.40 ttl=63 → ${macOf('172.16.0.9')}`,
  ]);
}

test('Longest prefix added last', (t, P) => nested(t, P, false));

test('Longest prefix added first', (t, P) => nested(t, P, true));

test('Non-byte-aligned prefix', (t, P) => {
  const lab = open(t, P, 2);
  addRoute(t, lab, '172.16.0.0', 12, null, 1);
  neighbor(t, lab, 1, '172.31.255.254');
  neighbor(t, lab, 1, '172.16.0.7');
  arrive(t, lab, 0, datagram('10.0.0.5', '172.31.255.254'));
  arrive(t, lab, 0, datagram('10.0.0.5', '172.32.0.1'));
  arrive(t, lab, 0, datagram('10.0.0.5', '172.15.255.255'));
  arrive(t, lab, 0, datagram('10.0.0.5', '172.16.0.7'));
  route(t, lab);
  sent(t, lab, [
    `eth1: IPv4 10.0.0.5→172.31.255.254 ttl=63 → ${macOf('172.31.255.254')}`,
    `eth1: IPv4 10.0.0.5→172.16.0.7 ttl=63 → ${macOf('172.16.0.7')}`,
  ]);
});

test('Default route (/0)', (t, P) => {
  const lab = open(t, P, 3);
  addRoute(t, lab, '0.0.0.0', 0, '192.168.1.254', 2);
  addRoute(t, lab, '172.16.0.0', 16, null, 1);
  neighbor(t, lab, 2, '192.168.1.254');
  neighbor(t, lab, 1, '172.16.3.4');
  arrive(t, lab, 0, datagram('10.0.0.5', '8.8.8.8'));
  arrive(t, lab, 0, datagram('10.0.0.5', '172.16.3.4'));
  arrive(t, lab, 0, datagram('10.0.0.5', '255.255.255.254'));
  route(t, lab);
  sent(t, lab, [
    `eth2: IPv4 10.0.0.5→8.8.8.8 ttl=63 → ${macOf('192.168.1.254')}`,
    `eth1: IPv4 10.0.0.5→172.16.3.4 ttl=63 → ${macOf('172.16.3.4')}`,
    `eth2: IPv4 10.0.0.5→255.255.255.254 ttl=63 → ${macOf('192.168.1.254')}`,
  ]);
});

test('Host route (/32)', (t, P) => {
  const lab = open(t, P);
  addRoute(t, lab, '172.16.0.9', 32, '203.0.113.9', 3);
  addRoute(t, lab, '172.16.0.0', 16, null, 1);
  neighbor(t, lab, 3, '203.0.113.9');
  neighbor(t, lab, 1, '172.16.0.8');
  neighbor(t, lab, 1, '172.16.0.10');
  for (const dst of ['172.16.0.8', '172.16.0.9', '172.16.0.10']) arrive(t, lab, 0, datagram('10.0.0.5', dst));
  route(t, lab);
  sent(t, lab, [
    `eth1: IPv4 10.0.0.5→172.16.0.8 ttl=63 → ${macOf('172.16.0.8')}`,
    `eth3: IPv4 10.0.0.5→172.16.0.9 ttl=63 → ${macOf('203.0.113.9')}`,
    `eth1: IPv4 10.0.0.5→172.16.0.10 ttl=63 → ${macOf('172.16.0.10')}`,
  ]);
});

test('No matching route: drop', (t, P) => {
  const lab = open(t, P, 2);
  addRoute(t, lab, '172.16.0.0', 16, null, 1);
  neighbor(t, lab, 1, '172.16.3.4');
  arrive(t, lab, 0, datagram('10.0.0.5', '8.8.8.8'));
  arrive(t, lab, 0, datagram('10.0.0.5', '172.17.3.4'));
  route(t, lab);
  sent(t, lab, []);
  queuesEmpty(t, lab);
});

test('TTL decrements by one', (t, P) => {
  const lab = open(t, P, 2);
  addRoute(t, lab, '172.16.0.0', 16, null, 1);
  neighbor(t, lab, 1, '172.16.3.4');
  for (const ttl of [64, 255, 2]) arrive(t, lab, 0, datagram('10.0.0.5', '172.16.3.4', ttl));
  route(t, lab);
  sent(t, lab, [
    `eth1: IPv4 10.0.0.5→172.16.3.4 ttl=63 → ${macOf('172.16.3.4')}`,
    `eth1: IPv4 10.0.0.5→172.16.3.4 ttl=254 → ${macOf('172.16.3.4')}`,
    `eth1: IPv4 10.0.0.5→172.16.3.4 ttl=1 → ${macOf('172.16.3.4')}`,
  ]);
});

test('TTL 1 or 0: drop', (t, P) => {
  const lab = open(t, P, 2);
  addRoute(t, lab, '172.16.0.0', 16, null, 1);
  neighbor(t, lab, 1, '172.16.3.4');
  for (const ttl of [1, 0, 3]) arrive(t, lab, 0, datagram('10.0.0.5', '172.16.3.4', ttl));
  route(t, lab);
  sent(t, lab, [`eth1: IPv4 10.0.0.5→172.16.3.4 ttl=2 → ${macOf('172.16.3.4')}`]);
  queuesEmpty(t, lab);
});

test('Multiple datagrams across interfaces', (t, P) => {
  const lab = open(t, P);
  addRoute(t, lab, '0.0.0.0', 0, '192.168.1.254', 2);
  addRoute(t, lab, '10.0.0.0', 24, null, 0);
  addRoute(t, lab, '172.16.0.0', 16, null, 1);
  addRoute(t, lab, '203.0.113.0', 24, null, 3);
  neighbor(t, lab, 0, '10.0.0.5');
  neighbor(t, lab, 0, '10.0.0.6');
  neighbor(t, lab, 1, '172.16.3.4');
  neighbor(t, lab, 1, '172.16.3.5');
  neighbor(t, lab, 2, '192.168.1.254');
  neighbor(t, lab, 3, '203.0.113.9');
  arrive(t, lab, 0, datagram('10.0.0.5', '172.16.3.4', 10));
  arrive(t, lab, 0, datagram('10.0.0.5', '8.8.8.8', 20));
  arrive(t, lab, 1, datagram('172.16.3.4', '10.0.0.5', 30));
  arrive(t, lab, 2, datagram('8.8.8.8', '203.0.113.9', 40));
  arrive(t, lab, 2, datagram('8.8.4.4', '10.0.0.6', 50));
  arrive(t, lab, 3, datagram('203.0.113.9', '172.16.3.5', 60));
  route(t, lab);
  /* Ordering across input interfaces is not part of the contract: sort alphabetically. */
  t.expect('frames transmitted, sorted alphabetically', () => lab.sent.splice(0).sort(), [
    `eth0: IPv4 172.16.3.4→10.0.0.5 ttl=29 → ${macOf('10.0.0.5')}`,
    `eth0: IPv4 8.8.4.4→10.0.0.6 ttl=49 → ${macOf('10.0.0.6')}`,
    `eth1: IPv4 10.0.0.5→172.16.3.4 ttl=9 → ${macOf('172.16.3.4')}`,
    `eth1: IPv4 203.0.113.9→172.16.3.5 ttl=59 → ${macOf('172.16.3.5')}`,
    `eth2: IPv4 10.0.0.5→8.8.8.8 ttl=19 → ${macOf('192.168.1.254')}`,
    `eth3: IPv4 8.8.8.8→203.0.113.9 ttl=39 → ${macOf('203.0.113.9')}`,
  ]);
  queuesEmpty(t, lab);
  route(t, lab);
  sent(t, lab, []);
});
