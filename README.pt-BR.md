<p align="center"><img src="docs/icon.png" width="160" alt="Ícone do TCP do zero"></p>

<h1 align="center">TCP do zero</h1>

<p align="center"><em>do byte ao roteador, numa rede de bolso</em></p>

<p align="center"><a href="README.md">English</a> · <strong>Português</strong></p>

<p align="center">
Um app nativo para macOS em que você escreve, peça por peça, a pilha TCP/IP de dois computadores<br>
e a vê rodando numa rede simulada: ARP, roteador, perdas, janela e retransmissão, passo a passo.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26%2B-black?logo=apple" alt="macOS 26+">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/SwiftUI-Liquid%20Glass-0A84FF" alt="SwiftUI">
  <img src="https://img.shields.io/badge/TypeScript-JavaScriptCore-3178C6?logo=typescript&logoColor=white" alt="TypeScript no JavaScriptCore">
</p>

![Boas-vindas com o mapa da pilha](docs/screenshots/pt-BR/welcome.png)

## O que tem dentro

- **6 checkpoints** com 91 testes. Cada um é uma peça da pilha: a fila de bytes, o reassembler, o receptor, o emissor, a interface de rede com ARP e o roteador. Você as escreve em TypeScript no próprio app.
- **A rede de bolso:** dois computadores na mesma LAN (`ana` e `bia`), um roteador (`r1`), um servidor (`web`) e um provedor sem resposta. O motor roda tudo num relógio virtual, quadro a quadro.
- **Minhas peças:** um seletor troca as peças de referência pelas suas. A rede roda com o seu código, e se ele quebrar, o app aponta a peça e a linha.
- **Emissor e retransmissão:** a conexão vista por quem manda os dados, com diagrama de sequência, gráfico tempo × sequência no estilo do tcptrace e a janela do emissor.
- **Fundamentos:** cinco capítulos para ler antes ou no meio dos checkpoints, com exemplos tirados de execuções reais da rede.
- **4 desafios:** a pilha inteira sob perdas pesadas, um leitor lento e duas conexões ao mesmo tempo, com prazo no relógio virtual.
- **Português e inglês:** interface, capítulos, checkpoints, dicas e mensagens dos testes existem nos dois idiomas. O app abre em português quando ele é o primeiro idioma nos Ajustes do macOS, e em inglês nos outros casos; o menu **Idioma** (ou o seletor nas Boas-vindas) troca na hora e guarda a escolha. Em inglês o app se chama *Build Your TCP*, que é também o nome do pacote.

## Construa sua pilha

Cada checkpoint traz uma leitura (o porquê da peça e as regras de ouro), o enunciado com o contrato, um editor com destaque de TypeScript e uma lista de testes. **⌘↩** roda os testes. Cada um é uma sequência de passos ("faz isto, confere aquilo"), e quando um passo falha o app mostra o valor esperado, o obtido e a linha do seu arquivo.

![Checkpoint do Reassembler, com a fita de bytes](docs/screenshots/pt-BR/checkpoint.png)

No Reassembler, a fita mostra byte a byte o que a sua peça guardou ao lado do que a referência guardaria. Dicas abrem uma de cada vez, e a solução fica a um clique, com confirmação.

| # | Peça | O que ensina |
| --- | --- | --- |
| 0 | `ByteStream` | uma fila de bytes com capacidade |
| 1 | `Reassembler` | pedaços fora de ordem viram um fluxo |
| 2 | `TCPReceiver` | número de sequência de 32 bits, ack e janela |
| 3 | `TCPSender` | janela, temporizador e retransmissão |
| 5 | `NetworkInterface` | ARP, do endereço IP ao endereço MAC |
| 6 | `Router` | prefixo mais longo e TTL |

A numeração segue a do [CS 144 de Stanford](https://cs144.github.io/), de onde vem a ideia. O checkpoint 4, que mede a internet de verdade, não cabe numa rede de bolso.

## Rede de bolso

Quatro cenários, cada um com uma lição: **Handshake**, **Perda no meio**, **Janela cheia** e **Roteamento**. O player avança um evento por vez, e uma frase narra o que acabou de acontecer. Os quadros voam pelos fios, e clicar em um abre o envelope camada por camada: Ethernet, IPv4 e TCP. O painel mostra o estado de cada conexão, com o emissor e o receptor lado a lado.

![Rede de bolso no cenário Perda no meio](docs/screenshots/pt-BR/network.png)

Com **Minhas peças**, o motor usa o código que você escreveu no lugar da referência. Se uma peça lança exceção ou devolve algo fora do contrato, a simulação para ali e diz qual peça foi.

## Emissor e retransmissão

A mesma execução, vista do lado de quem manda os dados. À esquerda, o diagrama de sequência entre `ana` e `web`: a seta perdida para no meio do caminho com um ×, e o tempo parado esperando o temporizador vira uma quebra (`≈ 1,0 s sem novidade`). À direita, o gráfico tempo × sequência mostra os segmentos enviados, os retransmitidos, a escada do ack e o limite da janela.

![Emissor e retransmissão](docs/screenshots/pt-BR/sender.png)

Embaixo ficam a janela do emissor em números de sequência (confirmados, em voo, cabem na janela, perdidos), a fila do que está guardado e os números do temporizador: RTO, prazo, retransmissões seguidas e próximo seq.

## Fundamentos

Cinco capítulos curtos, em ordem: **Camadas e envelopes**, **MAC, IP e porta**, **Uma conexão inteira**, **Perda, janela e tempo** e **O que um TCP real tem a mais**. Os tempos e números citados saem das execuções reais dos cenários.

![Capítulo Uma conexão inteira](docs/screenshots/pt-BR/reading.png)

## Desafios

Os testes olham uma peça de cada vez. Os desafios olham a pilha inteira, com as peças que você começou e o resto da referência. Vence quem entrega todos os bytes íntegros e fecha as conexões dentro do prazo.

![Desafios](docs/screenshots/pt-BR/challenges.png)

| Desafio | O cenário | Prazo |
| --- | --- | --- |
| Rajada | cinco segmentos seguidos perdidos na primeira passagem | 8 s |
| Leitor lento | `web` aceita 800 bytes e lê 100 a cada 100 ms | 20 s |
| Hora do rush | `ana` e `bia` mandando 20 KB cada para a mesma porta, com 15% de perda | 4 s |
| Link ruim | 64 KB por um enlace que perde um em cada cinco segmentos | 100 s |

A perda é sorteada por um hash do número do quadro, então toda execução é igual e dá para comparar a sua com a da referência. Passar nos testes e perder o prazo costuma apontar para um emissor que espera mais do que precisa.

## Como rodar

Requisitos: macOS 26 ou mais novo e Xcode 26 (ou o toolchain do Swift 6.2). Não há dependências externas.

```bash
git clone https://github.com/spider8/build-your-tcp.git
```

```bash
cd build-your-tcp && ./build.sh run
```

O `build.sh` compila em release, compila o ícone e monta `build/Build Your TCP.app`. Com `run`, ele também abre o app. Dá para abrir direto numa tela, por exemplo `./build.sh run -route sender` ou `-route checkpoint:reassembler`. Os outros argumentos estão no cabeçalho do `build.sh`: `-lang en|pt` (força um idioma só naquela execução), `-appearance dark`, `-scenario perda -step 36`, `-window 1440x900` e `-test solution`, que roda os testes ou os desafios ao abrir sem gravar nada no progresso.

A janela precisa de pelo menos 1160 × 732 pt (680 de conteúdo mais a barra de ferramentas) com a barra lateral e o painel abertos.

O progresso (código de cada checkpoint, dicas abertas, capítulos lidos, desafios vencidos) fica separado por idioma, porque o código inicial e os comentários mudam: `~/Library/Application Support/TCPdoZero/progresso.json` para o português, o mesmo arquivo das versões anteriores, e `progress-en.json` para o inglês. **Build Your TCP › Zerar o progresso…** apaga o do idioma atual depois de confirmar.

### Testes

```bash
swift test
```

Os 52 testes (19 s) conferem, em português e em inglês, que:

- a solução de cada checkpoint passa em todos os testes e o código inicial não passa;
- 34 respostas erradas plausíveis, de quatro a oito por checkpoint, falham em pelo menos um teste nos dois idiomas;
- um laço infinito derruba só o teste em que está;
- os quatro cenários e os quatro desafios rodam com as soluções entrando como arquivos do aluno;
- a referência vence todos os desafios, e um emissor que nunca volta o RTO ao inicial perde o prazo;
- os dois idiomas têm os mesmos checkpoints, dicas, testes e seções de capítulo, o mesmo código inicial e a mesma solução fora dos comentários, nenhum português sobrando no texto em inglês e nenhum inglês na prosa em português.

Há também dois scripts em Node, que rodam a mesma pilha fora do app:

```bash
node tools/check.mjs sender -v
```

```bash
node tools/sim.mjs perda desafio-rush
```

O `check.mjs` roda os testes de um checkpoint com a solução e com o código inicial. O `sim.mjs` roda cenários e resume cada execução.

## Como é feito

- **SwiftUI** com a linguagem visual do macOS 26: `NavigationSplitView`, inspector translúcido de altura inteira, botões em vidro (`.glass`, `GlassEffectContainer`) e barra de ferramentas transparente. Os gráficos do Emissor são desenhados em `Canvas`.
- **AppKit** onde o SwiftUI não chega: o editor de código (`NSTextView` com régua de linhas e destaque de TypeScript).
- **JavaScriptCore** roda a pilha e o motor da rede. O TypeScript perde os tipos com o [Sucrase](https://github.com/alangpierce/sucrase) (MIT, empacotado em `Resources/js/sucrase.js`). Um watchdog (`JSContextGroupSetExecutionTimeLimit`) corta laços infinitos do código do aluno.
- **Ícone** no formato do Icon Composer (`Icon/AppIcon.icon`): um diagrama de sequência em vidro, com o SYN, o ack de volta e os dados cruzando entre as duas linhas de vida. O `build.sh` o compila com `actool`.
- **TCPCore** é a parte testável: a ponte com o JavaScriptCore, os checkpoints, a leitura da simulação e o traçado do emissor.

```
Sources/
  TCPCore/         ponte com o JavaScriptCore, checkpoints, simulação, desafios e idiomas
  BuildYourTCP/    o app: boas-vindas, checkpoints, rede de bolso, emissor, desafios
Resources/
  js/              stack.ts (a pilha de referência), net.ts (o motor), harness.ts (os testes)
  en/              checkpoints e capítulos de Fundamentos em inglês
  pt/              checkpoints e capítulos de Fundamentos em português
Tests/             testes do TCPCore
tools/             check.mjs e sim.mjs, para rodar a pilha no Node
Icon/              o ícone (.icon com as camadas em SVG) e os scripts que o geram e compilam
```

O `gotchas.md` registra as armadilhas encontradas no caminho, do JavaScriptCore ao SwiftUI.

## Licença

[MIT](LICENSE)
