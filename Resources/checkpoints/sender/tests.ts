// Testes do TCPSender. A aplicação escreve em input; cada push ou tick confere o que saiu.
// Nos rótulos e nas descrições, os números de sequência são absolutos: o SYN é 0.

interface Conn {
  P: TestPieces;
  input: ByteStream;
  s: TCPSender;
  isn: number;
}

function open(t: TestContext, P: TestPieces, isn: number, rto = 100): Conn {
  const c = { P, isn } as Conn;
  t.do(`new TCPSender(input, ${isn}, ${rto})`, () => {
    c.input = new P.ByteStream(4000);
    c.s = new P.TCPSender(c.input, isn, rto);
  });
  return c;
}

/* "SYN 0", "seq 1 'abc'", "seq 4 FIN": legível numa lista. */
function describe(c: Conn, m: TCPSenderMessage): string {
  const parts = [(m.SYN ? 'SYN ' : 'seq ') + c.P.unwrap(m.seqno, c.isn, 0)];
  if (m.payload.length > 10) parts.push(`'${m.payload.slice(0, 4)}…' (${m.payload.length} bytes)`);
  else if (m.payload) parts.push(`'${m.payload}'`);
  if (m.FIN) parts.push('FIN');
  if (m.RST) parts.push('RST');
  return parts.join(' ');
}

function sends(t: TestContext, c: Conn, label: string, action: (tx: (m: TCPSenderMessage) => void) => void, expected: string[]): TCPSenderMessage[] {
  const sent: TCPSenderMessage[] = [];
  t.do(label, () => action(m => sent.push({ ...m })));
  t.expect('segmentos enviados', () => sent.map(m => describe(c, m)), expected);
  return sent;
}

function push(t: TestContext, c: Conn, expected: string[]): TCPSenderMessage[] {
  return sends(t, c, 'push()', tx => c.s.push(tx), expected);
}

function tick(t: TestContext, c: Conn, ms: number, expected: string[]): TCPSenderMessage[] {
  return sends(t, c, `tick(${ms})`, tx => c.s.tick(ms, tx), expected);
}

function write(t: TestContext, c: Conn, data: string, close = false): void {
  t.do(`input.push(${JSON.stringify(data.length > 10 ? data.slice(0, 4) + '…' : data)})`, () => c.input.push(data));
  if (close) t.do('input.close()', () => c.input.close());
}

function receive(t: TestContext, c: Conn, ackno: number | null, windowSize: number): void {
  t.do(`receive(ackno=${ackno}, windowSize=${windowSize})`, () =>
    c.s.receive({ ackno: ackno === null ? null : c.P.wrap(ackno, c.isn), windowSize, RST: false }));
}

function inFlight(t: TestContext, c: Conn, n: number): void {
  t.expect('sequenceNumbersInFlight()', () => c.s.sequenceNumbersInFlight(), n);
}

function retransmissions(t: TestContext, c: Conn, n: number): void {
  t.expect('consecutiveRetransmissions()', () => c.s.consecutiveRetransmissions(), n);
}

/* SYN enviado e reconhecido com esta janela. */
function connect(t: TestContext, c: Conn, windowSize: number): void {
  push(t, c, ['SYN 0']);
  receive(t, c, 1, windowSize);
}

test('O primeiro push manda só o SYN', (t, P) => {
  const c = open(t, P, 7000);
  write(t, c, 'hello');
  const [syn] = push(t, c, ['SYN 0']);
  t.expect('seqno do SYN', () => syn.seqno, 7000);
  t.expect('payload do SYN', () => syn.payload, '');
  inFlight(t, c, 1);
  push(t, c, []);
});

test('O ack do SYN abre a janela', (t, P) => {
  const c = open(t, P, 7000);
  write(t, c, 'hello');
  push(t, c, ['SYN 0']);
  receive(t, c, 1, 1000);
  inFlight(t, c, 0);
  const [data] = push(t, c, ["seq 1 'hello'"]);
  t.expect('seqno', () => data.seqno, 7001);
  inFlight(t, c, 5);
  write(t, c, 'world');
  push(t, c, ["seq 6 'world'"]);
  inFlight(t, c, 10);
});

test('makeEmptyMessage', (t, P) => {
  const c = open(t, P, 500);
  const empty = (seqno: number) => ({ seqno, SYN: false, payload: '', FIN: false, RST: false });
  t.expect('makeEmptyMessage()', () => c.s.makeEmptyMessage(), empty(500));
  connect(t, c, 100);
  t.expect('makeEmptyMessage()', () => c.s.makeEmptyMessage(), empty(501));
  write(t, c, 'abc');
  push(t, c, ["seq 1 'abc'"]);
  t.expect('makeEmptyMessage()', () => c.s.makeEmptyMessage(), empty(504));
  inFlight(t, c, 3);
  tick(t, c, 100, ["seq 1 'abc'"]);
});

test('A janela limita o que sai', (t, P) => {
  const c = open(t, P, 90);
  connect(t, c, 4);
  write(t, c, 'abcdefghij');
  push(t, c, ["seq 1 'abcd'"]);
  push(t, c, []);
  inFlight(t, c, 4);
  receive(t, c, 5, 2);
  push(t, c, ["seq 5 'ef'"]);
  push(t, c, []);
  receive(t, c, 7, 10);
  push(t, c, ["seq 7 'ghij'"]);
  inFlight(t, c, 4);
});

test('No máximo MAX_PAYLOAD_SIZE bytes por segmento', (t, P) => {
  const c = open(t, P, 40000);
  connect(t, c, 2500);
  const data = 'a'.repeat(1000) + 'b'.repeat(1000) + 'c'.repeat(1000) + 'd'.repeat(500);
  write(t, c, data);
  const sent = push(t, c, [
    "seq 1 'aaaa…' (1000 bytes)",
    "seq 1001 'bbbb…' (1000 bytes)",
    "seq 2001 'cccc…' (500 bytes)",
  ]);
  t.expect('os payloads juntos são o começo do input', () => sent.map(m => m.payload).join('') === data.slice(0, 2500), true);
  inFlight(t, c, 2500);
  receive(t, c, 2501, 2500);
  push(t, c, ["seq 2501 'cccc…' (1000 bytes)"]);
});

test('O FIN vai junto com os dados, uma vez só', (t, P) => {
  const c = open(t, P, 1234);
  connect(t, c, 10);
  write(t, c, 'abc', true);
  push(t, c, ["seq 1 'abc' FIN"]);
  inFlight(t, c, 4);
  push(t, c, []);
  tick(t, c, 100, ["seq 1 'abc' FIN"]);
  push(t, c, []);
  receive(t, c, 5, 10);
  inFlight(t, c, 0);
  push(t, c, []);
});

test('O FIN sozinho quando não cabe', (t, P) => {
  const c = open(t, P, 3333);
  connect(t, c, 3);
  write(t, c, 'abc', true);
  push(t, c, ["seq 1 'abc'"]);
  push(t, c, []);
  receive(t, c, 4, 3);
  push(t, c, ['seq 4 FIN']);
  push(t, c, []);
  receive(t, c, 5, 3);
  inFlight(t, c, 0);

  const d = open(t, P, 3333);
  connect(t, d, 10);
  write(t, d, 'abc');
  push(t, d, ["seq 1 'abc'"]);
  t.do('input.close()', () => d.input.close());
  push(t, d, ['seq 4 FIN']);
  push(t, d, []);
  inFlight(t, d, 4);
});

test('SYN e FIN no mesmo segmento', (t, P) => {
  /* Com a janela inicial de 1, só o SYN cabe; o FIN espera o ack. */
  const c = open(t, P, 1500);
  t.do('input.close()', () => c.input.close());
  push(t, c, ['SYN 0']);
  inFlight(t, c, 1);
  receive(t, c, 1, 10);
  push(t, c, ['seq 1 FIN']);
  receive(t, c, 2, 10);
  inFlight(t, c, 0);

  /* Quem ouve primeiro o SYN do outro lado já sabe a janela antes de mandar o seu. */
  const d = open(t, P, 1500);
  t.do('input.close()', () => d.input.close());
  receive(t, d, null, 10);
  push(t, d, ['SYN 0 FIN']);
  inFlight(t, d, 2);
  push(t, d, []);
  receive(t, d, 2, 10);
  inFlight(t, d, 0);
});

test('FIN com janela zero vai como sonda', (t, P) => {
  const c = open(t, P, 2222);
  connect(t, c, 3);
  write(t, c, 'abc', true);
  push(t, c, ["seq 1 'abc'"]);
  /* A janela fechou e não sobrou byte de dados: o FIN é a sonda. */
  receive(t, c, 4, 0);
  push(t, c, ['seq 4 FIN']);
  push(t, c, []);
  tick(t, c, 100, ['seq 4 FIN']);
  retransmissions(t, c, 0);
  tick(t, c, 100, ['seq 4 FIN']);
  receive(t, c, 5, 0);
  inFlight(t, c, 0);
  push(t, c, []);
});

test('Ack parcial não reinicia o temporizador', (t, P) => {
  const c = open(t, P, 60);
  connect(t, c, 100);
  for (const data of ['ab', 'cd', 'ef']) {
    write(t, c, data);
    push(t, c, [`seq ${1 + 'abcdef'.indexOf(data)} '${data}'`]);
  }
  inFlight(t, c, 6);
  tick(t, c, 60, []);
  receive(t, c, 3, 100);
  inFlight(t, c, 4);
  /* O ack 3 cobre o segmento 'ab' inteiro: o temporizador recomeça do zero. */
  tick(t, c, 60, []);
  /* O ack 4 cobre só metade de 'cd': conta para os números em voo, mas 'cd' continua
     pendente e o temporizador segue contando. Os 60 ms de antes valem, e ele vence aos 100. */
  receive(t, c, 4, 100);
  inFlight(t, c, 3);
  tick(t, c, 40, ["seq 3 'cd'"]);
});

test('Acks impossíveis ou velhos são ignorados', (t, P) => {
  const c = open(t, P, 2000);
  push(t, c, ['SYN 0']);
  receive(t, c, 2, 1000);
  inFlight(t, c, 1);
  tick(t, c, 100, ['SYN 0']);
  receive(t, c, 1, 1000);
  inFlight(t, c, 0);
  write(t, c, 'abc');
  push(t, c, ["seq 1 'abc'"]);
  receive(t, c, 9, 1000);
  inFlight(t, c, 3);
  /* Um ack que não reconhece nada novo não mexe no temporizador. */
  tick(t, c, 60, []);
  receive(t, c, 1, 1000);
  tick(t, c, 40, ["seq 1 'abc'"]);
  retransmissions(t, c, 1);
  receive(t, c, 1, 1000);
  retransmissions(t, c, 1);
  inFlight(t, c, 3);
});

test('Ack antigo não volta atrás nem mexe no temporizador', (t, P) => {
  const c = open(t, P, 6060);
  connect(t, c, 100);
  write(t, c, 'ab');
  push(t, c, ["seq 1 'ab'"]);
  write(t, c, 'cd');
  push(t, c, ["seq 3 'cd'"]);
  receive(t, c, 3, 100);
  inFlight(t, c, 2);
  tick(t, c, 60, []);
  /* O ack 1 é de antes do ack 3: nada volta para a lista e o temporizador segue. */
  receive(t, c, 1, 100);
  inFlight(t, c, 2);
  tick(t, c, 40, ["seq 3 'cd'"]);
  retransmissions(t, c, 1);
  /* Repetir o ack 3 não zera o contador nem o RTO, que agora é 200. */
  receive(t, c, 3, 100);
  retransmissions(t, c, 1);
  inFlight(t, c, 2);
  tick(t, c, 199, []);
  tick(t, c, 1, ["seq 3 'cd'"]);
  retransmissions(t, c, 2);
});

test('Ack impossível não muda a janela; ack repetido muda', (t, P) => {
  const c = open(t, P, 3000);
  push(t, c, ['SYN 0']);
  receive(t, c, 1, 2);
  write(t, c, 'abcdef');
  push(t, c, ["seq 1 'ab'"]);
  /* Um ack do que nunca saiu é lixo: a janela de 1000 que veio com ele não vale. */
  receive(t, c, 9, 1000);
  push(t, c, []);
  /* O mesmo ack de antes, com a janela maior: é assim que o receptor avisa que abriu espaço. */
  receive(t, c, 1, 4);
  push(t, c, ["seq 3 'cd'"]);
  inFlight(t, c, 4);
});

test('Retransmite só o mais antigo, com recuo exponencial', (t, P) => {
  const c = open(t, P, 800);
  connect(t, c, 100);
  write(t, c, 'ab');
  push(t, c, ["seq 1 'ab'"]);
  write(t, c, 'cd');
  push(t, c, ["seq 3 'cd'"]);
  retransmissions(t, c, 0);
  tick(t, c, 99, []);
  tick(t, c, 1, ["seq 1 'ab'"]);
  retransmissions(t, c, 1);
  tick(t, c, 199, []);
  tick(t, c, 1, ["seq 1 'ab'"]);
  retransmissions(t, c, 2);
  tick(t, c, 399, []);
  tick(t, c, 1, ["seq 1 'ab'"]);
  retransmissions(t, c, 3);
  inFlight(t, c, 4);
});

test('Depois de retransmitir, o temporizador recomeça do zero', (t, P) => {
  const c = open(t, P, 640);
  connect(t, c, 100);
  write(t, c, 'ab');
  push(t, c, ["seq 1 'ab'"]);
  /* O tick passou 50 ms do RTO. O que sobrou não entra na conta seguinte: o novo RTO, de
     200 ms, começa a contar agora. */
  tick(t, c, 150, ["seq 1 'ab'"]);
  tick(t, c, 199, []);
  tick(t, c, 1, ["seq 1 'ab'"]);
  retransmissions(t, c, 2);
});

test('O SYN também dobra o RTO', (t, P) => {
  const c = open(t, P, 31);
  push(t, c, ['SYN 0']);
  tick(t, c, 99, []);
  tick(t, c, 1, ['SYN 0']);
  retransmissions(t, c, 1);
  tick(t, c, 199, []);
  tick(t, c, 1, ['SYN 0']);
  retransmissions(t, c, 2);
  receive(t, c, 1, 100);
  retransmissions(t, c, 0);
  inFlight(t, c, 0);
});

test('push não reinicia o temporizador que já corre', (t, P) => {
  const c = open(t, P, 5150);
  connect(t, c, 100);
  write(t, c, 'ab');
  push(t, c, ["seq 1 'ab'"]);
  tick(t, c, 60, []);
  write(t, c, 'cd');
  push(t, c, ["seq 3 'cd'"]);
  /* O temporizador começou com 'ab' e vence 100 ms depois dele, e não de 'cd'. */
  tick(t, c, 40, ["seq 1 'ab'"]);
});

test('Ack que cobre um segmento zera o RTO e o contador', (t, P) => {
  const c = open(t, P, 4500);
  connect(t, c, 100);
  write(t, c, 'ab');
  push(t, c, ["seq 1 'ab'"]);
  write(t, c, 'cd');
  push(t, c, ["seq 3 'cd'"]);
  tick(t, c, 100, ["seq 1 'ab'"]);
  tick(t, c, 200, ["seq 1 'ab'"]);
  retransmissions(t, c, 2);
  tick(t, c, 50, []);
  receive(t, c, 3, 100);
  retransmissions(t, c, 0);
  inFlight(t, c, 2);
  tick(t, c, 99, []);
  tick(t, c, 1, ["seq 3 'cd'"]);
  retransmissions(t, c, 1);
  tick(t, c, 70, []);
  receive(t, c, 5, 100);
  retransmissions(t, c, 0);
  inFlight(t, c, 0);
  /* Nada pendente: o temporizador para, e recomeça do zero com a próxima mensagem. */
  tick(t, c, 1000, []);
  write(t, c, 'ef');
  push(t, c, ["seq 5 'ef'"]);
  tick(t, c, 99, []);
  tick(t, c, 1, ["seq 5 'ef'"]);
});

test('Janela zero: sondagem sem recuo', (t, P) => {
  const c = open(t, P, 77);
  connect(t, c, 0);
  write(t, c, 'abc');
  push(t, c, ["seq 1 'a'"]);
  push(t, c, []);
  tick(t, c, 100, ["seq 1 'a'"]);
  retransmissions(t, c, 0);
  tick(t, c, 100, ["seq 1 'a'"]);
  retransmissions(t, c, 0);
  receive(t, c, 2, 0);
  push(t, c, ["seq 2 'b'"]);
  receive(t, c, 3, 10);
  push(t, c, ["seq 3 'c'"]);
  tick(t, c, 100, ["seq 3 'c'"]);
  retransmissions(t, c, 1);
  tick(t, c, 100, []);
});

test('O ISN dá a volta', (t, P) => {
  const isn = TWO_32 - 2;
  const c = open(t, P, isn);
  const [syn] = push(t, c, ['SYN 0']);
  t.expect('seqno do SYN', () => syn.seqno, 4294967294);
  receive(t, c, 1, 100);
  inFlight(t, c, 0);
  write(t, c, 'abc', true);
  const [data] = push(t, c, ["seq 1 'abc' FIN"]);
  t.expect('seqno', () => data.seqno, 4294967295);
  t.expect('makeEmptyMessage().seqno', () => c.s.makeEmptyMessage().seqno, 3);
  receive(t, c, 5, 100);
  inFlight(t, c, 0);
});

test('RST', (t, P) => {
  const c = open(t, P, 9);
  connect(t, c, 100);
  write(t, c, 'ab');
  push(t, c, ["seq 1 'ab'"]);
  t.expect('makeEmptyMessage().RST', () => c.s.makeEmptyMessage().RST, false);
  t.do('receive(RST)', () => c.s.receive({ ackno: null, windowSize: 0, RST: true }));
  t.expect('input.hasError()', () => c.input.hasError(), true);
  t.expect('makeEmptyMessage().RST', () => c.s.makeEmptyMessage().RST, true);
  write(t, c, 'cd');
  push(t, c, ["seq 3 'cd' RST"]);
});
