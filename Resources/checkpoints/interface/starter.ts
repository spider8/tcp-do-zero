// A interface de rede: liga o IP ao Ethernet, descobrindo endereços MAC com o ARP.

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
