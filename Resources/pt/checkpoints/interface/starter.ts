// A interface de rede: liga o IP ao Ethernet, descobrindo endereços MAC com o ARP.
//
// Já existem na pilha, prontos para usar (MAC e IP são strings: '02:00:00:00:00:02', '10.0.0.2'):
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
    // Põe um quadro no fio.
    private readonly transmit: (frame: EthernetFrame) => void,
  ) {}

  // Manda o datagrama para nextHop, ou pergunta o MAC dele por ARP e guarda o datagrama.
  sendDatagram(dgram: IPv4Datagram, nextHop: string): void {
    // TODO
  }

  // Um quadro chegou do fio: datagrama para a fila, ARP para o cache (e talvez uma resposta).
  recvFrame(frame: EthernetFrame): void {
    // TODO
  }

  // Passaram ms milissegundos: envelhece o cache e os pedidos pendentes.
  tick(ms: number): void {
    // TODO
  }

  // A fila dos datagramas recebidos. Quem lê esvazia este mesmo array.
  datagramsReceived(): IPv4Datagram[] {
    return []; // TODO
  }
}
