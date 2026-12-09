// Testes do Reassembler. Cada teste liga um Reassembler a um ByteStream pequeno, insere pedaços
// e confere o que foi escrito. Os testes nunca leem da saída: peek() é tudo o que foi escrito.

type Insert = (first: number, data: string, last?: boolean) => void;

interface Tape {
  out: ByteStream;
  r: Reassembler;
  insert: Insert;
}

type Expected = { pending?: number; written?: string; closed?: boolean };

function open(t: TestContext, P: TestPieces, capacity: number): Tape {
  let out!: ByteStream;
  let r!: Reassembler;
  t.do(`new Reassembler(new ByteStream(${capacity}))`, () => {
    out = new P.ByteStream(capacity);
    r = new P.Reassembler(out);
  });
  /* A foto de cada insert desenha a fita na tela. As células guardadas só dá para ver na
     referência (o campo privado `pending`); na peça do aluno ficam null. */
  const insert: Insert = (first, data, last = false) => {
    t.do(
      `insert(${first}, ${JSON.stringify(data)}${last ? ', último' : ''})`,
      () => r.insert(first, data, last),
      () => ({
        first,
        data,
        last,
        written: out.peek(),
        pending: r.bytesPending(),
        closed: out.isClosed(),
        capacity,
        cells: P.Reassembler === Reassembler
          ? [...((r as any).pending as Map<number, string>).keys()].sort((a, b) => a - b)
          : null,
      }),
    );
  };
  return { out, r, insert };
}

function check(t: TestContext, tape: Tape, expected: Expected): void {
  if (expected.written !== undefined) t.expect('peek()', () => tape.out.peek(), expected.written);
  if (expected.pending !== undefined) t.expect('bytesPending()', () => tape.r.bytesPending(), expected.pending);
  if (expected.closed !== undefined) t.expect('isClosed()', () => tape.out.isClosed(), expected.closed);
}

test('Um pedaço no começo', (t, P) => {
  const tape = open(t, P, 8);
  check(t, tape, { written: '', pending: 0, closed: false });
  tape.insert(0, 'abcd');
  check(t, tape, { written: 'abcd', pending: 0, closed: false });
});

test('Em ordem, até o último', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(0, 'abc');
  check(t, tape, { written: 'abc', pending: 0 });
  tape.insert(3, 'def');
  check(t, tape, { written: 'abcdef', closed: false });
  tape.insert(6, 'gh', true);
  check(t, tape, { written: 'abcdefgh', pending: 0, closed: true });
});

test('Fora de ordem', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(4, 'efgh');
  check(t, tape, { written: '', pending: 4 });
  tape.insert(0, 'abcd');
  check(t, tape, { written: 'abcdefgh', pending: 0 });
});

test('Pedaço repetido', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(4, 'efg');
  tape.insert(4, 'efg');
  check(t, tape, { written: '', pending: 3 });
  tape.insert(0, 'abcd');
  check(t, tape, { written: 'abcdefg', pending: 0 });
  tape.insert(0, 'abcd');
  tape.insert(4, 'efg');
  check(t, tape, { written: 'abcdefg', pending: 0 });
});

test('Sobreposto ao que está guardado', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(4, 'efgh');
  tape.insert(6, 'ghij');
  check(t, tape, { written: '', pending: 6 });
  tape.insert(2, 'cdef');
  check(t, tape, { written: '', pending: 8 });
  tape.insert(0, 'ab');
  check(t, tape, { written: 'abcdefghij', pending: 0 });
});

test('Sobreposto ao que já foi escrito', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(0, 'abcd');
  tape.insert(2, 'cdef');
  check(t, tape, { written: 'abcdef', pending: 0 });
  tape.insert(1, 'bcdefgh');
  check(t, tape, { written: 'abcdefgh', pending: 0 });
  tape.insert(10, 'kl');
  tape.insert(5, 'fghijk');
  check(t, tape, { written: 'abcdefghijkl', pending: 0 });
});

test('Além da capacidade', (t, P) => {
  const tape = open(t, P, 8);
  tape.insert(9, 'j');
  check(t, tape, { written: '', pending: 0 });
  tape.insert(6, 'ghijk');
  check(t, tape, { written: '', pending: 2 });
  tape.insert(0, 'abcdef');
  check(t, tape, { written: 'abcdefgh', pending: 0 });
  tape.insert(8, 'ijk');
  check(t, tape, { written: 'abcdefgh', pending: 0 });
});

test('A capacidade conta o que já foi escrito', (t, P) => {
  const tape = open(t, P, 6);
  tape.insert(0, 'abc');
  check(t, tape, { written: 'abc', pending: 0 });
  tape.insert(4, 'efghij');
  check(t, tape, { written: 'abc', pending: 2 });
  tape.insert(3, 'defghi');
  check(t, tape, { written: 'abcdef', pending: 0 });
});

test('Buraco que fecha aos poucos', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(10, 'klm');
  tape.insert(2, 'cd');
  tape.insert(6, 'gh');
  check(t, tape, { written: '', pending: 7 });
  tape.insert(0, 'ab');
  check(t, tape, { written: 'abcd', pending: 5 });
  tape.insert(4, 'ef');
  check(t, tape, { written: 'abcdefgh', pending: 3 });
  tape.insert(8, 'ij');
  check(t, tape, { written: 'abcdefghijklm', pending: 0 });
});

test('O último chega primeiro', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(6, 'gh', true);
  check(t, tape, { written: '', pending: 2, closed: false });
  tape.insert(0, 'abc');
  check(t, tape, { written: 'abc', pending: 2, closed: false });
  tape.insert(3, 'def');
  check(t, tape, { written: 'abcdefgh', pending: 0, closed: true });
});

test('Último pedaço vazio', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(0, 'abc');
  tape.insert(3, '', true);
  check(t, tape, { written: 'abc', pending: 0, closed: true });

  const late = open(t, P, 16);
  late.insert(5, '', true);
  check(t, late, { written: '', pending: 0, closed: false });
  late.insert(0, 'abc');
  check(t, late, { written: 'abc', closed: false });
  late.insert(3, 'de');
  check(t, late, { written: 'abcde', pending: 0, closed: true });
});

test('Pedaço vazio comum', (t, P) => {
  const tape = open(t, P, 16);
  tape.insert(0, '');
  check(t, tape, { written: '', pending: 0, closed: false });
  tape.insert(0, 'ab');
  tape.insert(2, '');
  tape.insert(7, '');
  check(t, tape, { written: 'ab', pending: 0, closed: false });
});

test('O último pedaço que não coube', (t, P) => {
  const tape = open(t, P, 4);
  tape.insert(0, 'abcdef', true);
  check(t, tape, { written: 'abcd', pending: 0, closed: false });
});

test('Muitos pedaços', (t, P) => {
  const text = 'abcdefghijklmnop';
  const tape = open(t, P, 16);
  /* Um modelo simples ao lado da peça, com números fixos: o mesmo teste sempre. */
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
    check(t, tape, { written, pending: stored.size, closed: written.length === end });
  }
  check(t, tape, { written: text, closed: true });
});
