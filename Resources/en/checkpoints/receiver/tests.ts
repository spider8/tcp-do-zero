// Tests for wrap, unwrap, and TCPReceiver. Each test's receiver writes into a reference
// ByteStream through a reference Reassembler.

/* Large numbers formatted the way you think about them: 3·2³² − 1 instead of 12884901887. */
function big(n: number): string {
  const turns = Math.round(n / TWO_32);
  if (turns === 0) return String(n);
  const base = turns === 1 ? '2³²' : `${turns}·2³²`;
  const rest = n - turns * TWO_32;
  if (rest === 0) return base;
  return rest > 0 ? `${base} + ${rest}` : `${base} − ${-rest}`;
}

function checkWrap(t: TestContext, P: TestPieces, n: number, isn: number, expected: number): void {
  t.expect(`wrap(${big(n)}, ${big(isn)})`, () => P.wrap(n, isn), expected);
}

function checkUnwrap(t: TestContext, P: TestPieces, w: number, isn: number, checkpoint: number, expected: number): void {
  t.expect(`unwrap(${big(w)}, ${big(isn)}, ${big(checkpoint)})`, () => P.unwrap(w, isn, checkpoint), expected);
}

type Fields = Partial<TCPSenderMessage> & { seqno: number };

function seg(fields: Fields): TCPSenderMessage {
  return { SYN: false, payload: '', FIN: false, RST: false, ...fields };
}

/* receive(SYN seqno=4294967290 "abc" FIN) */
function label(m: TCPSenderMessage): string {
  const parts = [m.RST ? 'RST' : '', m.SYN ? 'SYN' : '', 'seqno=' + m.seqno, m.payload ? JSON.stringify(m.payload) : '', m.FIN ? 'FIN' : ''];
  return 'receive(' + parts.filter(Boolean).join(' ') + ')';
}

interface Conn { r: TCPReceiver; out: ByteStream }

function open(t: TestContext, P: TestPieces, capacity: number): Conn {
  const c = {} as Conn;
  t.do(`out = new ByteStream(${capacity})`, () => { c.out = new P.ByteStream(capacity); });
  t.do('new TCPReceiver(new Reassembler(out), out)', () => { c.r = new P.TCPReceiver(new P.Reassembler(c.out), c.out); });
  return c;
}

function receive(t: TestContext, c: Conn, fields: Fields): void {
  const m = seg(fields);
  t.do(label(m), () => c.r.receive(m));
}

function send(t: TestContext, c: Conn, ackno: number | null, windowSize: number, RST = false): void {
  t.expect('send()', () => c.r.send(), { ackno, windowSize, RST });
}

function pop(t: TestContext, c: Conn, n: number): void {
  t.do(`out.pop(${n})`, () => c.out.pop(n));
}

function stream(t: TestContext, c: Conn, expected: Partial<Record<'peek' | 'bytesPushed' | 'isClosed' | 'hasError', unknown>>): void {
  for (const [name, value] of Object.entries(expected)) {
    t.expect(`out.${name}()`, () => (c.out as any)[name](), value);
  }
}

test('wrap: adds and wraps around', (t, P) => {
  checkWrap(t, P, 3, 0, 3);
  checkWrap(t, P, 17, 15, 32);
  checkWrap(t, P, TWO_32, 0, 0);
  checkWrap(t, P, 3 * TWO_32 + 17, 15, 32);
  checkWrap(t, P, 7 * TWO_32 - 2, 15, 13);
  checkWrap(t, P, 5, TWO_32 - 2, 3);
  checkWrap(t, P, 0, TWO_32 - 1, TWO_32 - 1);
});

test('unwrap with checkpoint 0', (t, P) => {
  checkUnwrap(t, P, 1, 0, 0, 1);
  checkUnwrap(t, P, 17, 15, 0, 2);
  checkUnwrap(t, P, 3, TWO_32 - 2, 0, 5);
  checkUnwrap(t, P, 15, 15, 0, 0);
  checkUnwrap(t, P, TWO_32 - 1, 0, 0, TWO_32 - 1);
});

test('unwrap: closest wrap to checkpoint', (t, P) => {
  checkUnwrap(t, P, 1, 0, TWO_32, TWO_32 + 1);
  checkUnwrap(t, P, 17, 15, 3 * TWO_32, 3 * TWO_32 + 2);
  checkUnwrap(t, P, 7, 7, 2 ** 45 + 1000, 2 ** 45);
  checkUnwrap(t, P, TWO_32 - 1, 0, 3 * TWO_32, 3 * TWO_32 - 1);
  checkUnwrap(t, P, 10, 20, TWO_32 + 5, TWO_32 - 10);
  checkUnwrap(t, P, 0, 0, 2 ** 31 - 1, 0);
  checkUnwrap(t, P, 0, 0, 2 ** 31 + 1, TWO_32);
});

test('unwrap(wrap(n)) returns n', (t, P) => {
  const numbers = [0, 1, 2 ** 31, TWO_32 - 1, TWO_32, 5 * TWO_32 + 7, 2 ** 40 + 12345, 2 ** 50 + 3];
  const isns = [0, 1, 2 ** 31, TWO_32 - 1];
  const deltas = [0, -(2 ** 31) + 1, 2 ** 31 - 1];
  for (const n of numbers) {
    for (const isn of isns) {
      for (const delta of deltas) {
        const checkpoint = Math.max(0, n + delta);
        t.expect(`unwrap(wrap(${big(n)}, ${big(isn)}), ${big(isn)}, ${big(checkpoint)})`, () => P.unwrap(P.wrap(n, isn), isn, checkpoint), n);
      }
    }
  }
});

test('Before SYN', (t, P) => {
  const c = open(t, P, 4000);
  send(t, c, null, 4000);
  receive(t, c, { seqno: 1, payload: 'hello' });
  receive(t, c, { seqno: 0, payload: 'abc', FIN: true });
  send(t, c, null, 4000);
  stream(t, c, { bytesPushed: 0, isClosed: false });
});

test('SYN without data', (t, P) => {
  const c = open(t, P, 4000);
  receive(t, c, { seqno: 0, SYN: true });
  send(t, c, 1, 4000);
  const d = open(t, P, 4000);
  receive(t, d, { seqno: 89347598, SYN: true });
  send(t, d, 89347599, 4000);
  stream(t, d, { bytesPushed: 0 });
});

test('SYN with data', (t, P) => {
  const c = open(t, P, 4000);
  receive(t, c, { seqno: 1000, SYN: true, payload: 'abc' });
  send(t, c, 1004, 3997);
  stream(t, c, { peek: 'abc' });
});

test('In-order data', (t, P) => {
  const c = open(t, P, 4000);
  receive(t, c, { seqno: 5, SYN: true });
  receive(t, c, { seqno: 6, payload: 'abc' });
  send(t, c, 9, 3997);
  receive(t, c, { seqno: 9, payload: 'de' });
  send(t, c, 11, 3995);
  receive(t, c, { seqno: 6, payload: 'abc' });
  send(t, c, 11, 3995);
  stream(t, c, { peek: 'abcde' });
  pop(t, c, 5);
  receive(t, c, { seqno: 11, payload: 'fgh' });
  send(t, c, 14, 3997);
  stream(t, c, { peek: 'fgh', bytesPushed: 8 });
});

test('Out-of-order data', (t, P) => {
  const c = open(t, P, 4000);
  receive(t, c, { seqno: 100, SYN: true });
  receive(t, c, { seqno: 105, payload: 'efg' });
  send(t, c, 101, 4000);
  stream(t, c, { bytesPushed: 0 });
  receive(t, c, { seqno: 101, payload: 'abcd' });
  send(t, c, 108, 3993);
  stream(t, c, { peek: 'abcdefg' });
});

test('seqno equal to ISN without SYN', (t, P) => {
  const c = open(t, P, 4000);
  receive(t, c, { seqno: 100, SYN: true });
  receive(t, c, { seqno: 100, payload: 'xyz' });
  send(t, c, 101, 4000);
  stream(t, c, { bytesPushed: 0 });
  receive(t, c, { seqno: 101, payload: 'abc' });
  send(t, c, 104, 3997);
  stream(t, c, { peek: 'abc' });
});

test('FIN', (t, P) => {
  const c = open(t, P, 4000);
  receive(t, c, { seqno: 7, SYN: true, FIN: true });
  send(t, c, 9, 4000);
  stream(t, c, { isClosed: true });

  const d = open(t, P, 4000);
  receive(t, d, { seqno: 50, SYN: true });
  receive(t, d, { seqno: 51, payload: 'abc', FIN: true });
  send(t, d, 55, 3997);
  stream(t, d, { peek: 'abc', isClosed: true });

  const e = open(t, P, 4000);
  receive(t, e, { seqno: 50, SYN: true });
  receive(t, e, { seqno: 54, payload: 'def', FIN: true });
  send(t, e, 51, 4000);
  stream(t, e, { isClosed: false });
  receive(t, e, { seqno: 51, payload: 'abc' });
  send(t, e, 58, 3994);
  stream(t, e, { peek: 'abcdef', isClosed: true });
});

test('Window', (t, P) => {
  const c = open(t, P, 10);
  send(t, c, null, 10);
  receive(t, c, { seqno: 0, SYN: true });
  send(t, c, 1, 10);
  receive(t, c, { seqno: 1, payload: 'abcdefgh' });
  send(t, c, 9, 2);
  receive(t, c, { seqno: 9, payload: 'ijklmn' });
  send(t, c, 11, 0);
  stream(t, c, { peek: 'abcdefghij' });
  pop(t, c, 5);
  send(t, c, 11, 5);

  const wide = open(t, P, 100000);
  send(t, wide, null, 65535);
  receive(t, wide, { seqno: 0, SYN: true, payload: 'x'.repeat(40000) });
  send(t, wide, 40001, 60000);
});

test('RST', (t, P) => {
  const c = open(t, P, 4000);
  receive(t, c, { seqno: 3, SYN: true });
  send(t, c, 4, 4000);
  receive(t, c, { seqno: 4, RST: true });
  send(t, c, 4, 4000, true);
  stream(t, c, { hasError: true });

  const d = open(t, P, 4000);
  receive(t, d, { seqno: 0, RST: true });
  send(t, d, null, 4000, true);
});

test('Wraparound mid-connection', (t, P) => {
  const isn = TWO_32 - 5;
  const c = open(t, P, 4000);
  receive(t, c, { seqno: isn, SYN: true });
  send(t, c, isn + 1, 4000);
  const chunks = ['abc', 'def', 'ghi', 'jkl'];
  let sent = '';
  for (const chunk of chunks) {
    receive(t, c, { seqno: (isn + 1 + sent.length) % TWO_32, payload: chunk });
    sent += chunk;
    send(t, c, (isn + 1 + sent.length) % TWO_32, 4000 - sent.length);
  }
  /* Out of order after wraparound: "pqr" arrives before "mno". */
  receive(t, c, { seqno: 11, payload: 'pqr', FIN: true });
  send(t, c, 8, 3988);
  receive(t, c, { seqno: 8, payload: 'mno' });
  send(t, c, 15, 3982);
  stream(t, c, { peek: 'abcdefghijklmnopqr', isClosed: true });
});

test('unwrap checkpoint is the next expected byte', (t, P) => {
  /* A stream that has already received three wraps of 2³² bytes. The same seqno has passed
     three times, and only the right checkpoint finds the wrap the conversation is currently in. */
  class LongStream extends P.ByteStream {
    bytesPushed(): number { return super.bytesPushed() + 3 * TWO_32; }
  }
  const c = {} as Conn;
  t.do('out = a ByteStream(4000) where bytesPushed() is already past 3·2³²', () => { c.out = new LongStream(4000); });
  t.do('new TCPReceiver(new Reassembler(out), out)', () => { c.r = new P.TCPReceiver(new P.Reassembler(c.out), c.out); });
  receive(t, c, { seqno: 100, SYN: true });
  send(t, c, 101, 4000);
  receive(t, c, { seqno: 101, payload: 'abc' });
  send(t, c, 104, 3997);
  stream(t, c, { peek: 'abc' });
});
