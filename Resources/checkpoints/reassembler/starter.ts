// Junta pedaços do fluxo que chegam fora de ordem e escreve os bytes, em ordem, na saída.
//
// O ByteStream já existe (é o do checkpoint anterior). Da saída, você vai precisar de:
//   output.bytesPushed()        o índice do primeiro byte ainda não escrito
//   output.availableCapacity()  quantos bytes ainda cabem
//   output.push(data)           escreve no fim
//   output.close()              o fluxo acabou

class Reassembler {
  constructor(private readonly output: ByteStream) {}

  // data[k] é o byte de índice firstIndex + k do fluxo. Escreve na saída tudo o que já
  // puder, guarda o que chegou antes da hora e descarta o que não cabe. isLastSubstring
  // diz que o fluxo termina no fim deste pedaço.
  insert(firstIndex: number, data: string, isLastSubstring: boolean): void {
    // TODO
  }

  // Quantos bytes estão guardados à espera, sem contar repetidos.
  bytesPending(): number {
    return 0; // TODO
  }
}
