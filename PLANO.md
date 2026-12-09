# TCP do zero: plano

App nativo para macOS 26, no mesmo molde do Parsers e do SQL a fundo: SwiftUI, Liquid Glass,
exercícios em TypeScript rodando no JavaScriptCore. Protótipo validado:
https://claude.ai/artifact/R2AyzvLAsNTXJAobDKVACz

## A ideia

O app traz uma pilha TCP/IP de referência completa rodando numa rede de bolso:

```
ana 10.0.0.2 ─┐                        ┌─ eth1 192.168.7.1 ── web 192.168.7.10
              ├─ LAN (hub, 1 ms) ─ r1 ─┤
bia 10.0.0.3 ─┘          eth0 10.0.0.1 └─ eth2 172.16.0.1 ── provedor (ninguém responde)
```

Cada checkpoint troca uma peça da referência pela do aluno. A rede continua funcionando,
então quando alguma coisa quebra dá para ver onde. As peças seguem a ordem do CS 144:

| Checkpoint | Peça | Contrato |
| --- | --- | --- |
| 0 | `ByteStream` | fila de bytes com capacidade |
| 1 | `Reassembler` | junta pedaços fora de ordem e escreve no `ByteStream` |
| 2 | `wrap`/`unwrap` e `TCPReceiver` | número de sequência de 32 bits, ack e janela |
| 3 | `TCPSender` | janela, temporizador, retransmissão com recuo exponencial |
| 5 | `NetworkInterface` | ARP, cache de 30 s, fila à espera da resposta |
| 6 | `Router` | prefixo mais longo, TTL |

A cola entre as peças (o `TCPPeer`, os hosts, os enlaces e o relógio) é do app e não muda.

## Arquitetura

- **Motor da rede em TypeScript** (`Resources/js/net.ts`), rodando inteiro dentro de um
  `JSContext`. Relógio virtual em milissegundos, perdas definidas pelo cenário: a mesma
  execução sempre dá o mesmo resultado. O código do aluno roda no mesmo contexto, sem ida e
  volta ao Swift a cada segmento.
- **Peças de referência** (`Resources/js/stack.ts`): a solução, também em TypeScript, que o
  aluno pode ler depois de passar.
- **Ponte Swift** (`TCPCore`): tira os tipos com o sucrase, monta o programa, roda com o
  watchdog do Parsers e decodifica o registro da simulação.
- **O registro** é a fonte única da interface: quadros enviados, entregues e perdidos, decisões
  do roteador, eventos das aplicações e o estado de cada conexão depois de cada evento. A tela
  da rede, o diagrama de sequência e o gráfico tempo × sequência são leituras do mesmo
  registro.

## Fases

Cada fase termina compilando, com testes passando, e espera aprovação antes da próxima.

1. **Núcleo, sem interface.** Projeto Swift, motor da rede, peças de referência, ponte Swift e
   testes dos quatro cenários (handshake, perda no meio, janela cheia, roteamento), mais peça
   do aluno com erro e laço infinito.
2. **Casca do app e Rede de bolso.** Janela com barra lateral e inspetor no estilo do Parsers,
   tema, `build.sh`, e a tela da rede: topologia, pacotes animados, barra de reprodução,
   lista de eventos e cabeçalhos no inspetor.
3. **Exercícios.** Editor (o do SQL), testes por peça no formato do CS 144, a fita de bytes do
   Reassembler, alternância entre referência e "minha peça" na rede, progresso salvo.
4. **Emissor e Boas-vindas.** Diagrama de sequência, tempo × sequência, janela do emissor e
   mapa da pilha.
5. **Leituras e acabamento.** Textos de cada checkpoint, desafios, README e gotchas.
