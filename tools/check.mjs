// Roda os testes de um checkpoint no Node, sem o app: contra a solução (o trecho dele em
// stack.ts) e contra o código inicial. A solução precisa passar em tudo; o código inicial,
// falhar em quase tudo.
//
//   node tools/check.mjs reassembler            resumo
//   node tools/check.mjs reassembler -v         passos de cada teste
//   node tools/check.mjs reassembler arquivo.ts testa um arquivo qualquer no lugar do aluno

import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const read = (...p) => readFileSync(join(root, ...p), 'utf8');

const args = process.argv.slice(2);
const verbose = args.includes('-v');
const langIdx = args.indexOf('--lang');
const lang = langIdx >= 0 && args[langIdx + 1] ? args[langIdx + 1] : 'en';
const positional = args.filter((a, i) => a !== '-v' && i !== langIdx && (langIdx < 0 || i !== langIdx + 1));
const [id, custom] = positional;
if (!id) {
  console.error('usage: node tools/check.mjs <checkpoint> [-v] [--lang en|pt] [file.ts]');
  process.exit(2);
}

const compiler = vm.createContext({});
vm.runInContext('var self = this;', compiler);
vm.runInContext(read('Resources/js/sucrase.js'), compiler);
const strip = code => compiler.__tsStrip(code);

const meta = JSON.parse(read('Resources', lang, 'checkpoints', id, 'checkpoint.json'));
const stack = read('Resources/js/stack.ts');

/* O mesmo recorte que o app mostra como solução. */
function solution(number) {
  const marks = [...stack.matchAll(/\/\* -+ Checkpoint (\d+) -+ \*\/\n/g)];
  const i = marks.findIndex(m => Number(m[1]) === number);
  if (i < 0) throw new Error('stack.ts não tem o Checkpoint ' + number);
  const end = i + 1 < marks.length ? marks[i + 1].index : stack.length;
  return stack.slice(marks[i].index + marks[i][0].length, end).trim() + '\n';
}

const exported = ['ByteStream', 'Reassembler', 'wrap', 'unwrap', 'TCPReceiver', 'TCPSender', 'NetworkInterface', 'Router'];

/* Igual ao NetworkRunner.wrap do app: o cabeçalho fica na linha 1 do aluno. */
function wrapUser(js) {
  const exports = exported.map(n => `${n}:typeof ${n}==="undefined"?undefined:${n}`).join(',');
  return '__user.push((function(){"use strict";const console=__tests.console;' + js + '\n;return{' + exports + '};})());';
}

function suite(label, code) {
  const ctx = vm.createContext({});
  vm.runInContext(strip(stack), ctx, { filename: 'stack.ts' });
  vm.runInContext(strip(read('Resources/js/harness.ts')), ctx, { filename: 'harness.ts' });
  vm.runInContext('(function(){' + strip(read('Resources', lang, 'checkpoints', id, 'tests.ts')) + '\n})();', ctx, { filename: 'tests.ts' });
  vm.runInContext('var __user = [];', ctx);
  try {
    vm.runInContext(wrapUser(strip(code)), ctx, { filename: `user/${id}.ts`, timeout: 2000 });
  } catch (e) {
    console.log(`${label}: não carrega: ${e.message}`);
    return [];
  }
  const runs = [];
  for (let i = 0; i < ctx.__tests.count(); i++) {
    ctx.__index = i;
    ctx.__own = meta.pieces;
    try {
      runs.push(JSON.parse(vm.runInContext('__tests.run(__index, __user, __own)', ctx, { timeout: 2000 })));
    } catch (e) {
      runs.push({ name: JSON.parse(ctx.__tests.names())[i], passed: false, steps: [], logs: [], timeout: String(e.message) });
    }
  }
  const passed = runs.filter(r => r.passed).length;
  console.log(`${label}: ${passed} de ${runs.length} testes passam`);
  for (const r of runs) {
    const failed = r.steps.find(s => !s.ok);
    let why = '';
    if (r.timeout) why = '  (prazo: ' + r.timeout + ')';
    else if (failed) why = '  ' + failed.label + (failed.error ? ' → ' + failed.error + (failed.at ? ` [linha ${failed.at.line}]` : '') : ` → ${failed.actual}, esperado ${failed.expected}`);
    console.log(`  ${r.passed ? '✓' : '✗'} ${r.name}${r.passed ? '' : why}`);
    if (verbose) for (const s of r.steps) console.log(`      ${s.ok ? '·' : '✗'} ${s.kind === 'do' ? '' : 'confere '}${s.label}${s.kind === 'expect' ? ' = ' + s.actual : ''}${s.snap !== undefined ? '  foto ' + JSON.stringify(s.snap) + ' ref ' + JSON.stringify(s.ref) : ''}`);
  }
  return runs;
}

if (custom) {
  suite('arquivo', readFileSync(custom, 'utf8'));
} else {
  const ref = suite('solução', solution(meta.number));
  const starter = suite('código inicial', read('Resources', lang, 'checkpoints', id, 'starter.ts'));
  const bad = ref.filter(r => !r.passed).length;
  if (bad) {
    console.log(`\nERRO: a solução falha em ${bad} teste(s).`);
    process.exit(1);
  }
  if (starter.every(r => r.passed)) {
    console.log('\nERRO: o código inicial já passa em tudo.');
    process.exit(1);
  }
}
