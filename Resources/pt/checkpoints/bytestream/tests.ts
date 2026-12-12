// Testes do ByteStream. Cada teste cria uma fila, mexe nela e confere os contadores.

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

test('Recém-criada', (t, P) => {
  const s = open(t, P, 15);
  check(t, s, { isClosed: false, isFinished: false, bytesPushed: 0, bytesPopped: 0, availableCapacity: 15, bytesBuffered: 0, peek: '' });
});

test('Fechar sem escrever nada', (t, P) => {
  const s = open(t, P, 15);
  t.do('close()', () => s.close());
  check(t, s, { isClosed: true, isFinished: true, bytesPushed: 0, bytesBuffered: 0 });
});

test('Uma escrita', (t, P) => {
  const s = open(t, P, 15);
  push(t, s, 'cat');
  check(t, s, { bytesPushed: 3, bytesBuffered: 3, availableCapacity: 12, peek: 'cat', isFinished: false });
});

test('Escrever e ler tudo', (t, P) => {
  const s = open(t, P, 15);
  push(t, s, 'cat');
  pop(t, s, 3);
  check(t, s, { bytesPushed: 3, bytesPopped: 3, bytesBuffered: 0, availableCapacity: 15, peek: '' });
});

test('Duas escritas seguidas', (t, P) => {
  const s = open(t, P, 15);
  push(t, s, 'cat');
  push(t, s, 'tac');
  check(t, s, { bytesPushed: 6, bytesBuffered: 6, availableCapacity: 9, peek: 'cattac' });
});

test('Ler aos pedaços', (t, P) => {
  const s = open(t, P, 15);
  push(t, s, 'abcdef');
  pop(t, s, 2);
  check(t, s, { peek: 'cdef', bytesPopped: 2, bytesBuffered: 4, availableCapacity: 11 });
  pop(t, s, 3);
  check(t, s, { peek: 'f', bytesPopped: 5 });
});

test('Pedir mais do que há', (t, P) => {
  const s = open(t, P, 15);
  push(t, s, 'abc');
  pop(t, s, 10);
  check(t, s, { bytesPopped: 3, bytesBuffered: 0, peek: '' });
});

test('Capacidade cheia', (t, P) => {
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

test('A capacidade conta o guardado, não o total', (t, P) => {
  const s = open(t, P, 4);
  for (const chunk of ['abcd', 'efgh', 'ijkl']) {
    push(t, s, chunk);
    pop(t, s, 4);
  }
  check(t, s, { bytesPushed: 12, bytesPopped: 12, availableCapacity: 4 });
});

test('Fechar com bytes guardados', (t, P) => {
  const s = open(t, P, 15);
  push(t, s, 'ab');
  t.do('close()', () => s.close());
  check(t, s, { isClosed: true, isFinished: false, peek: 'ab' });
  pop(t, s, 2);
  check(t, s, { isFinished: true });
});

test('Escrever depois de fechar', (t, P) => {
  const s = open(t, P, 15);
  t.do('close()', () => s.close());
  push(t, s, 'x');
  check(t, s, { bytesPushed: 0, bytesBuffered: 0, peek: '' });
});

test('Erro', (t, P) => {
  const s = open(t, P, 15);
  check(t, s, { hasError: false });
  push(t, s, 'ab');
  t.do('setError()', () => s.setError());
  /* O erro é só uma marca: a fila não fecha e o que estava guardado continua lá. */
  check(t, s, { hasError: true, isClosed: false, peek: 'ab' });
});

test('Muitas escritas e leituras', (t, P) => {
  const s = open(t, P, 20);
  /* Um modelo simples ao lado da peça, com números fixos: o mesmo teste sempre. */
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
