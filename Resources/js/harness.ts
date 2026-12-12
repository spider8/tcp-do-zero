/* Testes das peças no formato do CS 144: cada teste é uma lista de passos, uma ação ou uma
   verificação, e para na primeira verificação que falha. Roda depois de stack.ts; os testes de
   cada checkpoint chegam por test(), e a peça do aluno por __tests.run.

   Cada teste roda duas vezes: com a peça do aluno e, à sombra, com a de referência. Os passos
   que observam o estado (o terceiro argumento de t.do) ganham as duas fotos, e a tela compara. */

interface StepAt { file: string; line: number; column: number }

interface TestStep {
  kind: 'do' | 'expect';
  label: string;
  ok: boolean;
  expected?: string;
  actual?: string;
  /* A exceção que a peça lançou neste passo. */
  error?: string;
  at?: StepAt | null;
  snap?: unknown;
  ref?: unknown;
}

interface TestRun {
  name: string;
  passed: boolean;
  steps: TestStep[];
  logs: string[];
}

type TestPieces = {
  ByteStream: typeof ByteStream;
  Reassembler: typeof Reassembler;
  wrap: typeof wrap;
  unwrap: typeof unwrap;
  TCPReceiver: typeof TCPReceiver;
  TCPSender: typeof TCPSender;
  NetworkInterface: typeof NetworkInterface;
  Router: typeof Router;
};

type TestBody = (t: TestContext, P: TestPieces) => void;

/* Lançado para encerrar o teste na primeira verificação que falha. */
class TestStop {}

class TestContext {
  readonly steps: TestStep[] = [];
  current: TestStep | null = null;

  constructor(private readonly shadow: boolean) {}

  /* Uma ação na peça. `observe` fotografa o estado depois dela, para a tela comparar. */
  do(label: string, action: () => void, observe?: () => unknown): void {
    const step: TestStep = { kind: 'do', label, ok: true };
    this.steps.push(step);
    this.current = step;
    action();
    if (observe) step.snap = __tests.plain(observe());
    this.current = null;
  }

  expect(label: string, actual: () => unknown, expected: unknown): void {
    const step: TestStep = { kind: 'expect', label, ok: true, expected: __tests.show(expected) };
    this.steps.push(step);
    this.current = step;
    const value = actual();
    this.current = null;
    step.actual = __tests.show(value);
    step.ok = __tests.same(value, expected);
    if (!step.ok && !this.shadow) throw new TestStop();
  }
}

/* var, e não const: o Swift lê __tests como propriedade do objeto global. */
var __tests = (() => {
  const REF: TestPieces = { ByteStream, Reassembler, wrap, unwrap, TCPReceiver, TCPSender, NetworkInterface, Router };
  const tests: { name: string; body: TestBody }[] = [];

  let lang: 'en' | 'pt' = 'en';
  const t = (en: string, pt: string) => (lang === 'pt' ? pt : en);
  function setLang(l: string): void {
    lang = l === 'pt' ? 'pt' : 'en';
  }

  let logs: string[] = [];
  const console = (() => {
    const out = (prefix: () => string) => (...args: any[]) => {
      if (logs.length >= 200) return;
      const text = args.map(a => (typeof a === 'string' ? a : show(a))).join(' ');
      logs.push(prefix() + (text.length > 600 ? text.slice(0, 600) + '…' : text));
    };
    return {
      log: out(() => ''),
      info: out(() => ''),
      debug: out(() => ''),
      warn: out(() => t('warning: ', 'aviso: ')),
      error: out(() => t('error: ', 'erro: ')),
    };
  })();

  function test(name: string, body: TestBody): void {
    tests.push({ name, body });
  }

  /* Igualdade de valor: objetos com as mesmas chaves e valores, em qualquer ordem. */
  function same(a: unknown, b: unknown): boolean {
    return canonical(a) === canonical(b);
  }

  function canonical(v: unknown): string {
    if (v === undefined) return 'undefined';
    if (typeof v === 'number' && !Number.isFinite(v)) return String(v);
    if (Array.isArray(v)) return '[' + v.map(canonical).join(',') + ']';
    if (v && typeof v === 'object') {
      const o = v as Record<string, unknown>;
      return '{' + Object.keys(o).filter(k => o[k] !== undefined).sort().map(k => JSON.stringify(k) + ':' + canonical(o[k])).join(',') + '}';
    }
    return JSON.stringify(v) ?? String(v);
  }

  /* Como o valor aparece na tela: texto entre aspas, objetos com espaço depois da vírgula. */
  function show(v: unknown): string {
    if (v === undefined) return 'undefined';
    if (typeof v === 'string') return JSON.stringify(v.length > 120 ? v.slice(0, 120) + '…' : v);
    if (typeof v === 'number' && !Number.isFinite(v)) return String(v);
    if (typeof v === 'function') return t('a function', 'uma função');
    if (Array.isArray(v)) return '[' + v.map(show).join(', ') + ']';
    if (v && typeof v === 'object') {
      const o = v as Record<string, unknown>;
      return '{ ' + Object.keys(o).filter(k => o[k] !== undefined).map(k => k + ': ' + show(o[k])).join(', ') + ' }';
    }
    return String(v);
  }

  /* As fotos viajam como JSON; o que não for dado simples vira texto. */
  function plain(v: unknown): unknown {
    try {
      return JSON.parse(JSON.stringify(v) ?? 'null');
    } catch {
      return show(v);
    }
  }

  /* Onde a exceção nasceu no arquivo do aluno: "fn@user/x.ts:3:9" no JavaScriptCore,
     "at fn (user/x.ts:3:9)" no V8. */
  function locate(e: any): StepAt | null {
    for (const line of String(e?.stack ?? '').split('\n')) {
      const m = /user\/([^:)\s]+)\.ts:(\d+):(\d+)/.exec(line);
      if (m) return { file: m[1], line: Number(m[2]), column: Number(m[3]) };
    }
    return null;
  }

  function describe(e: any): string {
    if (e instanceof RangeError && /call stack/i.test(String(e.message))) {
      return t(
        'RangeError: infinite recursion (call stack overflow)',
        'RangeError: recursão sem fim (a pilha de chamadas estourou)',
      );
    }
    return String(e?.name ?? 'Error') + ': ' + String(e?.message ?? e);
  }

  /* As peças do checkpoint vêm do aluno; as outras, da referência. Uma peça que o arquivo não
     define não cai na referência: vira um erro que diz o que falta. */
  function piecesFor(exports: Record<string, any>[], own: string[]): TestPieces {
    const P: Record<string, any> = { ...REF };
    for (const name of own) {
      const mine = exports.map(e => e[name]).find(v => typeof v === 'function' && v !== (REF as any)[name]);
      P[name] = mine ?? missing(name);
    }
    return P as TestPieces;
  }

  function missing(name: string) {
    return function () {
      throw new ReferenceError(t('your file does not define ', 'o seu arquivo não define ') + name);
    };
  }

  function run(index: number, exports: Record<string, any>[], own: string[], language?: string): string {
    if (language) setLang(language);
    const { name, body } = tests[index];
    logs = [];
    const tCtx = new TestContext(false);
    let passed = true;
    try {
      body(tCtx, piecesFor(exports, own));
    } catch (e) {
      passed = false;
      if (!(e instanceof TestStop)) {
        const step = tCtx.current ?? { kind: 'do' as const, label: t('error outside a step', 'erro fora de um passo'), ok: false };
        if (!tCtx.current) tCtx.steps.push(step);
        step.ok = false;
        step.error = describe(e);
        step.at = locate(e);
      }
    }

    const shadow = new TestContext(true);
    try {
      body(shadow, REF);
    } catch {
      /* A referência passa em todos os testes; os testes do app garantem isso. */
    }
    const refSnaps = shadow.steps.filter(s => s.snap !== undefined).map(s => s.snap);
    let k = 0;
    for (const step of tCtx.steps) {
      if (step.snap !== undefined) step.ref = refSnaps[k++];
    }

    const result: TestRun = { name, passed: passed && tCtx.steps.every(s => s.ok), steps: tCtx.steps, logs };
    return JSON.stringify(result);
  }

  return { test, run, setLang, same, show, plain, console, count: () => tests.length, names: () => JSON.stringify(tests.map(t => t.name)) };
})();

var test = __tests.test;
