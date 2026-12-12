// ByteStream tests. Each test creates a stream, exercises it, and checks its counters.

type Counters = Partial<Record<'bytesPushed' | 'bytesPopped' | 'bytesBuffered' | 'availableCapacity' | 'isClosed' | 'isFinished' | 'peek' | 'hasError', unknown>>;

function open(t: TestContext, P: TestPieces, capacity: number): ByteStream {
  let s!: ByteStream;
  t.do(`new ByteStream(${capacity})`, () => { s = new P.ByteStream(capacity); });
  return s;
}

function check(t: TestContext, s: ByteStream, expected: Counters): void {
  for (const [name, value] of Object.entries(expected)) {
    t.expect(name + '()', () => (s as any)[name](), value);
  }
}

function push(t: TestContext, s: ByteStream, data: string): void {
  t.do(`push(${JSON.stringify(data)})`, () => s.push(data));
}

function pop(t: TestContext, s: ByteStream, n: number): void {
  t.do(`pop(${n})`, () => s.pop(n));
}

test('Freshly created', (t, P) => {
  const s = open(t, P, 15);
  check(t, s, { isClosed: false, isFinished: false, bytesPushed: 0, bytesPopped: 0, availableCapacity: 15, bytesBuffered: 0, peek: '' });
});

test('Close without writing', (t, P) => {
  const s = open(t, P, 15);
  t.do('close()', () => s.close());
  check(t, s, { isClosed: true, isFinished: true, bytesPushed: 0, bytesBuffered: 0 });
});

test('Single write', (t, P) => {
  const s = open(t, P, 15);
  push(t, s, 'cat');
  check(t, s, { bytesPushed: 3, bytesBuffered: 3, availableCapacity: 12, peek: 'cat', isFinished: false });
});

test('Write and read all', (t, P) => {
  const s = open(t, P, 15);
  push(t, s, 'cat');
  pop(t, s, 3);
  check(t, s, { bytesPushed: 3, bytesPopped: 3, bytesBuffered: 0, availableCapacity: 15, peek: '' });
});

test('Two writes in a row', (t, P) => {
  const s = open(t, P, 15);
  push(t, s, 'cat');
  push(t, s, 'tac');
  check(t, s, { bytesPushed: 6, bytesBuffered: 6, availableCapacity: 9, peek: 'cattac' });
});

test('Read in chunks', (t, P) => {
  const s = open(t, P, 15);
  push(t, s, 'abcdef');
  pop(t, s, 2);
  check(t, s, { peek: 'cdef', bytesPopped: 2, bytesBuffered: 4, availableCapacity: 11 });
  pop(t, s, 3);
  check(t, s, { peek: 'f', bytesPopped: 5 });
});

test('Pop more than buffered', (t, P) => {
  const s = open(t, P, 15);
  push(t, s, 'abc');
  pop(t, s, 10);
  check(t, s, { bytesPopped: 3, bytesBuffered: 0, peek: '' });
});

test('Full capacity', (t, P) => {
  const s = open(t, P, 2);
  push(t, s, 'cat');
  check(t, s, { bytesPushed: 2, bytesBuffered: 2, availableCapacity: 0, peek: 'ca' });
  push(t, s, 't');
  check(t, s, { bytesPushed: 2, peek: 'ca' });
  pop(t, s, 1);
  check(t, s, { availableCapacity: 1, peek: 'a' });
  push(t, s, 'tac');
  check(t, s, { bytesPushed: 3, peek: 'at', availableCapacity: 0 });
});

test('Capacity counts buffered bytes, not total', (t, P) => {
  const s = open(t, P, 4);
  for (const chunk of ['abcd', 'efgh', 'ijkl']) {
    push(t, s, chunk);
    pop(t, s, 4);
  }
  check(t, s, { bytesPushed: 12, bytesPopped: 12, availableCapacity: 4 });
});

test('Close with buffered bytes', (t, P) => {
  const s = open(t, P, 15);
  push(t, s, 'ab');
  t.do('close()', () => s.close());
  check(t, s, { isClosed: true, isFinished: false, peek: 'ab' });
  pop(t, s, 2);
  check(t, s, { isFinished: true });
});

test('Write after close', (t, P) => {
  const s = open(t, P, 15);
  t.do('close()', () => s.close());
  push(t, s, 'x');
  check(t, s, { bytesPushed: 0, bytesBuffered: 0, peek: '' });
});

test('Error flag', (t, P) => {
  const s = open(t, P, 15);
  check(t, s, { hasError: false });
  push(t, s, 'ab');
  t.do('setError()', () => s.setError());
  /* Error is just a flag: the stream stays open and buffered bytes remain. */
  check(t, s, { hasError: true, isClosed: false, peek: 'ab' });
});

test('Many writes and reads', (t, P) => {
  const s = open(t, P, 20);
  /* A simple model alongside the piece, using deterministic numbers: always the same test. */
  let pushed = 0, popped = 0, buffer = '';
  for (let i = 0; i < 40; i++) {
    const data = 'xyzw'.repeat(3).slice(0, (i * 7) % 11);
    push(t, s, data);
    const accepted = data.slice(0, 20 - buffer.length);
    buffer += accepted;
    pushed += accepted.length;
    const n = (i * 5) % 9;
    pop(t, s, n);
    const taken = Math.min(n, buffer.length);
    buffer = buffer.slice(taken);
    popped += taken;
    check(t, s, { bytesPushed: pushed, bytesPopped: popped, bytesBuffered: buffer.length, peek: buffer });
  }
});
