// A fila de bytes de cada sentido da conexão. Um caractere da string conta como um byte.

class ByteStream {
  constructor(private readonly capacity: number) {}

  // Aceita só o que cabe na capacidade; o resto é descartado.
  push(data: string): void {
    // TODO
  }

  // Quem escreve avisa que acabou. Depois disso push não aceita mais nada.
  close(): void {
    // TODO
  }

  isClosed(): boolean {
    return false; // TODO
  }

  // Quantos bytes ainda cabem agora.
  availableCapacity(): number {
    return 0; // TODO
  }

  // Total aceito desde o começo.
  bytesPushed(): number {
    return 0; // TODO
  }

  // O que está guardado, sem tirar nada.
  peek(): string {
    return ''; // TODO
  }

  // Tira até len bytes do começo.
  pop(len: number): void {
    // TODO
  }

  // Fechada e vazia.
  isFinished(): boolean {
    return false; // TODO
  }

  bytesBuffered(): number {
    return 0; // TODO
  }

  // Total tirado desde o começo.
  bytesPopped(): number {
    return 0; // TODO
  }

  // A conexão quebrou (um RST, por exemplo).
  setError(): void {
    // TODO
  }

  hasError(): boolean {
    return false; // TODO
  }
}
