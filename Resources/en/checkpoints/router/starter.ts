// The router: chooses the longest-prefix route and outgoing interface for each datagram.
//
// Already defined in the stack, ready to use:
//   ipToNumber(ip: string): number   '10.0.0.2' becomes 167772162, the address as a 32-bit number
//   interface IPv4Datagram { src: string; dst: string; ttl: number; payload: TCPSegment }
//   NetworkInterface, from checkpoint 5: sendDatagram(dgram, nextHop) and datagramsReceived()

class Router {
  constructor(private readonly interfaces: NetworkInterface[]) {}

  // Destinations whose top prefixLength bits match prefix leave through interfaceNum.
  // nextHop null means the network is directly attached: the next hop is the destination itself.
  addRoute(prefix: string, prefixLength: number, nextHop: string | null, interfaceNum: number): void {
    // TODO
  }

  // Drain datagramsReceived() on every interface and forward (or drop) each datagram.
  route(): void {
    // TODO
  }
}
