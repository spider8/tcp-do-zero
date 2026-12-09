// O roteador: escolhe, para cada datagrama, a rota de prefixo mais longo e a interface de saída.
//
// Já existem na pilha, prontos para usar:
//   ipToNumber(ip: string): number   '10.0.0.2' vira 167772162, o endereço como número de 32 bits
//   interface IPv4Datagram { src: string; dst: string; ttl: number; payload: TCPSegment }
//   NetworkInterface, a do checkpoint 5: sendDatagram(dgram, nextHop) e datagramsReceived()

class Router {
  constructor(private readonly interfaces: NetworkInterface[]) {}

  // Destinos com os primeiros prefixLength bits iguais aos de prefix saem pela interface
  // interfaceNum. nextHop null: a rede está ligada direto, o próximo salto é o próprio destino.
  addRoute(prefix: string, prefixLength: number, nextHop: string | null, interfaceNum: number): void {
    // TODO
  }

  // Esvazia datagramsReceived() de cada interface e encaminha cada datagrama (ou descarta).
  route(): void {
    // TODO
  }
}
