// The network interface: bridges IP to Ethernet by discovering MAC addresses with ARP.
//
// Already defined in the stack, ready to use (MAC and IP are strings: '02:00:00:00:00:02', '10.0.0.2'):
//   interface EthernetFrame { src: string; dst: string; type: 'ipv4' | 'arp'; payload: IPv4Datagram | ARPMessage }
//   interface ARPMessage { op: 'request' | 'reply'; senderMac: string; senderIp: string; targetMac: string; targetIp: string }
//   interface IPv4Datagram { src: string; dst: string; ttl: number; payload: TCPSegment }
//   const BROADCAST = 'ff:ff:ff:ff:ff:ff'

const ARP_ENTRY_TTL = 30_000;
const ARP_REQUEST_TTL = 5_000;

class NetworkInterface {
  constructor(
    readonly name: string,
    readonly mac: string,
    readonly ip: string,
    // Puts a frame onto the wire.
    private readonly transmit: (frame: EthernetFrame) => void,
  ) {}

  // Send the datagram to nextHop, or ask for its MAC via ARP and queue the datagram.
  sendDatagram(dgram: IPv4Datagram, nextHop: string): void {
    // TODO
  }

  // A frame arrived from the wire: queue IPv4 datagrams, update cache from ARP (and reply if asked).
  recvFrame(frame: EthernetFrame): void {
    // TODO
  }

  // ms milliseconds have elapsed: expire stale cache entries and pending requests.
  tick(ms: number): void {
    // TODO
  }

  // Queue of received datagrams. Callers drain this same array.
  datagramsReceived(): IPv4Datagram[] {
    return []; // TODO
  }
}
