// Reassembler tests. Each test connects a Reassembler to a small ByteStream, inserts substrings,
// and checks the output. In some tests the application reads mid-stream: free space grows and
// the window of acceptable indices slides forward.

type Insert = (first: number, data: string, last?: boolean) => void;

interface Tape {
  out: ByteStream;
  r: Reassembler;
  insert: Insert;
  /* The application reads n bytes from the output stream. */
  read: (n: number) => void;
}

type Expected = { pending?: number; peek?: string; closed?: boolean };

function open(t: TestContext, P: TestPieces, capacity: number): Tape {
  let out!: ByteStream;
  let r!: Reassembler;
  let consumed = '';
  t.do(`new Reassembler(new ByteStream(${capacity}))`, () => {
    out = new P.ByteStream(capacity);
    r = new P.Reassembler(out);
  });
  /* Each insert snapshot drives the tape view. Buffered cells are only visible on the reference
     (its private `pending` map); on the student's piece they are null. The tape shows everything
     written so far, read or unread, and `capacity` is the first index that does not fit: it
     advances with every byte the application reads. */
  const insert: Insert = (first, data, last = false) => {
    t.do(
      `insert(${first}, ${JSON.stringify(data)}${last ? ', last' : ''})`,
      () => r.insert(first, data, last),
      () => ({
        first,
        data,
        last,
        written: consumed + out.peek(),
        pending: r.bytesPending(),
        closed: out.isClosed(),
        capacity: out.bytesPopped() + capacity,
        cells: P.Reassembler === Reassembler
          ? [...((r as any).pending as Map<number, string>).keys()].sort((a, b) => a - b)
          : null,
      }),
    );
  };
  const read = (n: number) => {
    t.do(`pop(${n})`, () => {
      consumed += out.peek().slice(0, n);
      out.pop(n);
    });
  };
  return { out, r, insert, read };
}

function check(t: TestContext, tape: Tape, expected: Expected): void {
  if (expected.peek !== undefined) t.expect('peek()', () => tape.out.peek(), expected.peek);
  if (expected.pending !== undefined) t.expect('bytesPending()', () => tape.r.bytesPending(), expected.pending);
  if (expected.closed !== undefined) t.expect('isClosed()', () => tape.out.isClosed(), expected.closed);
}

test('Single piece at start', (t, P) => {
  const tape = open(t, P, 8);
  check(t, tape, { peek: '', pending: 0, closed: false });
  tape.insert(0, 'abcd');
  check(t, tape, { peek: 'abcd', pending: 0, closed: false });
});

test('In order, through the last piece', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(0, 'abc');
  check(t, tape, { peek: 'abc', pending: 0 });
  tape.insert(3, 'def');
  check(t, tape, { peek: 'abcdef', closed: false });
  tape.insert(6, 'gh', true);
  check(t, tape, { peek: 'abcdefgh', pending: 0, closed: true });
});

test('Out of order', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(4, 'efgh');
  check(t, tape, { peek: '', pending: 4 });
  tape.insert(0, 'abcd');
  check(t, tape, { peek: 'abcdefgh', pending: 0 });
});

test('Duplicate substring', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(4, 'efg');
  tape.insert(4, 'efg');
  check(t, tape, { peek: '', pending: 3 });
  tape.insert(0, 'abcd');
  check(t, tape, { peek: 'abcdefg', pending: 0 });
  tape.insert(0, 'abcd');
  tape.insert(4, 'efg');
  check(t, tape, { peek: 'abcdefg', pending: 0 });
});

test('Overlapping buffered bytes', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(4, 'efgh');
  tape.insert(6, 'ghij');
  check(t, tape, { peek: '', pending: 6 });
  tape.insert(2, 'cdef');
  check(t, tape, { peek: '', pending: 8 });
  tape.insert(0, 'ab');
  check(t, tape, { peek: 'abcdefghij', pending: 0 });
});

test('Overlapping already-written bytes', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(0, 'abcd');
  tape.insert(2, 'cdef');
  check(t, tape, { peek: 'abcdef', pending: 0 });
  tape.insert(1, 'bcdefgh');
  check(t, tape, { peek: 'abcdefgh', pending: 0 });
  tape.insert(10, 'kl');
  tape.insert(5, 'fghijk');
  check(t, tape, { peek: 'abcdefghijkl', pending: 0 });
});

test('Beyond capacity', (t, P) => {
  const tape = open(t, P, 8);
  tape.insert(9, 'j');
  check(t, tape, { peek: '', pending: 0 });
  tape.insert(6, 'ghijk');
  check(t, tape, { peek: '', pending: 2 });
  tape.insert(0, 'abcdef');
  check(t, tape, { peek: 'abcdefgh', pending: 0 });
  tape.insert(8, 'ijk');
  check(t, tape, { peek: 'abcdefgh', pending: 0 });
});

test('Capacity counts already-written bytes', (t, P) => {
  const tape = open(t, P, 6);
  tape.insert(0, 'abc');
  check(t, tape, { peek: 'abc', pending: 0 });
  tape.insert(4, 'efghij');
  check(t, tape, { peek: 'abc', pending: 2 });
  tape.insert(3, 'defghi');
  check(t, tape, { peek: 'abcdef', pending: 0 });
});

test('Gap filled gradually', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(10, 'klm');
  tape.insert(2, 'cd');
  tape.insert(6, 'gh');
  check(t, tape, { peek: '', pending: 7 });
  tape.insert(0, 'ab');
  check(t, tape, { peek: 'abcd', pending: 5 });
  tape.insert(4, 'ef');
  check(t, tape, { peek: 'abcdefgh', pending: 3 });
  tape.insert(8, 'ij');
  check(t, tape, { peek: 'abcdefghijklm', pending: 0 });
});

test('Last piece arrives first', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(6, 'gh', true);
  check(t, tape, { peek: '', pending: 2, closed: false });
  tape.insert(0, 'abc');
  check(t, tape, { peek: 'abc', pending: 2, closed: false });
  tape.insert(3, 'def');
  check(t, tape, { peek: 'abcdefgh', pending: 0, closed: true });
});

test('Empty last substring', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(0, 'abc');
  tape.insert(3, '', true);
  check(t, tape, { peek: 'abc', pending: 0, closed: true });

  const late = open(t, P, 16);
  late.insert(5, '', true);
  check(t, late, { peek: '', pending: 0, closed: false });
  late.insert(0, 'abc');
  check(t, late, { peek: 'abc', closed: false });
  late.insert(3, 'de');
  check(t, late, { peek: 'abcde', pending: 0, closed: true });
});

test('Ordinary empty substring', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(0, '');
  check(t, tape, { peek: '', pending: 0, closed: false });
  tape.insert(0, 'ab');
  tape.insert(2, '');
  tape.insert(7, '');
  check(t, tape, { peek: 'ab', pending: 0, closed: false });
});

test('Last substring that did not fully fit', (t, P) => {
  const tape = open(t, P, 4);
  tape.insert(0, 'abcdef', true);
  check(t, tape, { peek: 'abcd', pending: 0, closed: false });
  /* End of stream is already known: the remaining two bytes arrive without the last flag,
     and the output closes once the second one arrives. */
  tape.read(4);
  tape.insert(4, 'e');
  check(t, tape, { peek: 'e', pending: 0, closed: false });
  tape.insert(5, 'f');
  check(t, tape, { peek: 'ef', pending: 0, closed: true });
});

test('Many substrings', (t, P) => {
  const text = 'abcdefghijklmnop';
  const tape = open(t, P, 16);
  /* A simple model alongside the piece, using deterministic numbers: always the same test. */
  const stored = new Set<number>();
  let written = '';
  let end: number | null = null;
  for (let i = 0; i < 16; i++) {
    const first = (i * 11 + 5) % 16;
    const data = text.slice(first, first + 1 + (i * 5) % 4);
    const last = first + data.length === text.length;
    tape.insert(first, data, last);
    if (last) end = text.length;
    for (let k = Math.max(first, written.length); k < first + data.length; k++) stored.add(k);
    while (stored.delete(written.length)) written += text[written.length];
    check(t, tape, { peek: written, pending: stored.size, closed: written.length === end });
  }
  check(t, tape, { peek: text, closed: true });
});

test('Window slides as application reads', (t, P) => {
  const tape = open(t, P, 4);
  tape.insert(0, 'abcdef');
  check(t, tape, { peek: 'abcd', pending: 0 });
  tape.insert(4, 'ef');
  check(t, tape, { peek: 'abcd', pending: 0 });
  /* After reading two bytes, indices 4 and 5 fit; 6 and 7 still do not. */
  tape.read(2);
  check(t, tape, { peek: 'cd' });
  tape.insert(4, 'efgh');
  check(t, tape, { peek: 'cdef', pending: 0 });
  tape.read(4);
  check(t, tape, { peek: '' });
  tape.insert(8, 'ij');
  check(t, tape, { peek: '', pending: 2 });
  tape.insert(6, 'gh');
  check(t, tape, { peek: 'ghij', pending: 0 });
});

test('End closes output only when all bytes are written', (t, P) => {
  const tape = open(t, P, 4);
  tape.insert(0, 'abcd');
  /* The last piece arrives while the output is full: none of it fits. */
  tape.insert(4, 'efgh', true);
  check(t, tape, { peek: 'abcd', pending: 0, closed: false });
  tape.read(4);
  tape.insert(6, 'gh', true);
  check(t, tape, { peek: '', pending: 2, closed: false });
  tape.insert(4, 'ef');
  check(t, tape, { peek: 'efgh', pending: 0, closed: true });
});
