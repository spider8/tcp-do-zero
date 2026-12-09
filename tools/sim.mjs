// Roda cenários da rede de bolso no Node, com a pilha de referência, e resume cada execução.
// Uso: node tools/sim.mjs perda desafio-perdas   (sem argumentos, roda todos)
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const root = new URL('..', import.meta.url).pathname;
const read = p => readFileSync(root + p, 'utf8');
const compiler = vm.createContext({});
vm.runInContext('var self = this;', compiler);
vm.runInContext(read('Resources/js/sucrase.js'), compiler);
const strip = c => compiler.__tsStrip(c);
const source = strip(read('Resources/js/stack.ts')) + '\n' + strip(read('Resources/js/net.ts'));

const fresh = () => {
  const ctx = vm.createContext({});
  vm.runInContext(source, ctx);
  return ctx;
};
const names = process.argv.slice(2);
const all = names.length ? names : vm.runInContext('__net.scenarios()', fresh()).map(s => s.id);

for (const name of all) {
  const out = JSON.parse(vm.runInContext(`__net.run(${JSON.stringify(name)}, [])`, fresh()));
  const retx = out.frames.filter(f => f.tcp?.retransmit).length;
  const drops = out.events.filter(e => e.kind === 'drop').length;
  console.log(`${name}: ${out.status} em ${out.endedAt} ms, ${out.events.length} eventos, ${retx} retransmissões, ${drops} perdas`);
  for (const f of out.flows) {
    console.log(`  ${f.client} → ${f.dst}: ${f.delivered}/${f.bytes} B${f.intact ? ', íntegros' : ''}${f.expectFailure ? ' (falha esperada)' : ''}`);
  }
  if (out.crash) console.log('  quebrou:', out.crash.message);
}
