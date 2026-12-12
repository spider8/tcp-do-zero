// Reassembles out-of-order stream substrings and writes bytes in order to the output stream.
//
// ByteStream already exists (from the previous checkpoint). On output, you will need:
//   output.bytesPushed()        index of the first byte not yet written
//   output.availableCapacity()  how many more bytes can fit
//   output.push(data)           append to the output stream
//   output.close()              signal end of stream

class Reassembler {
  constructor(private readonly output: ByteStream) {}

  // data[k] is the byte at stream index firstIndex + k. Push everything now ready to
  // output, buffer bytes that arrived early, and discard anything that does not fit.
  // isLastSubstring indicates the stream ends right after this substring.
  insert(firstIndex: number, data: string, isLastSubstring: boolean): void {
    // TODO
  }

  // How many bytes are buffered waiting for earlier bytes, without counting duplicates.
  bytesPending(): number {
    return 0; // TODO
  }
}
