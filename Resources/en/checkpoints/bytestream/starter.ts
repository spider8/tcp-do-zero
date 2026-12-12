// The byte queue for each direction of a connection. One string character counts as one byte.

class ByteStream {
  constructor(private readonly capacity: number) {}

  // Accepts only what fits in the remaining capacity; discards the rest.
  push(data: string): void {
    // TODO
  }

  // Signals that the writer is done. Afterward push accepts nothing more.
  close(): void {
    // TODO
  }

  isClosed(): boolean {
    return false; // TODO
  }

  // How many bytes can still fit right now.
  availableCapacity(): number {
    return 0; // TODO
  }

  // Total bytes accepted since creation.
  bytesPushed(): number {
    return 0; // TODO
  }

  // Buffered bytes, without removing anything.
  peek(): string {
    return ''; // TODO
  }

  // Removes up to len bytes from the front.
  pop(len: number): void {
    // TODO
  }

  // Closed and empty.
  isFinished(): boolean {
    return false; // TODO
  }

  bytesBuffered(): number {
    return 0; // TODO
  }

  // Total bytes removed since creation.
  bytesPopped(): number {
    return 0; // TODO
  }

  // The connection broke (for example, an RST arrived).
  setError(): void {
    // TODO
  }

  hasError(): boolean {
    return false; // TODO
  }
}
