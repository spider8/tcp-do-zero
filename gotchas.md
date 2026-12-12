# Gotchas

Coisas que custaram tempo neste projeto e a regra que evita repetir.

## JavaScriptCore

- **`const` e `let` no topo de um script não viram propriedade do objeto global.** O
  `context.objectForKeyedSubscript("__net")` devolvia `undefined` e toda simulação falhava com
  "undefined is not an object", embora o Node (`vm.runInContext`) achasse o nome. Regra: o que
  o Swift lê pelo objeto global é declarado com `var`.
- **O formato da pilha de exceção muda entre motores.** O JavaScriptCore escreve
  `route@user/router.ts:6:27`; o V8 escreve `at Router.route (user/router.ts:6:27)`. O
  `describeCrash` aceita os dois, porque o motor também roda no Node para testes rápidos.

## TCP e IP

- **`x >>> 32` em JavaScript não zera o número**: o deslocamento é tomado módulo 32. A rota
  `/0` precisa de caso à parte, tanto no roteador de referência quanto no do motor.
- **Quem escreve tudo e fecha antes do handshake manda o FIN junto com o último segmento.** No
  cenário de perda, ana já está em FIN_WAIT quando retransmite o 1001. Não é defeito.
- **O receptor do CS 144 não manda atualização de janela quando a aplicação lê.** Com a janela
  em zero, quem descobre que ela abriu é a sondagem de 1 byte do emissor, a cada RTO e sem
  recuo exponencial. O cenário "Janela cheia" mostra isso de propósito.

## SwiftUI

- **Uma tela que não rola define a altura mínima da janela, e o SwiftUI mede essa altura na
  largura mínima da coluna.** Na Rede de bolso, o subtítulo do cabeçalho tinha `fixedSize`
  vertical. A 560 pt, com o seletor de cenário ao lado, ele quebrava em muitas linhas, a altura
  mínima passava da janela, e a janela inteira era centralizada: a barra lateral e o inspetor
  subiam para baixo da barra de ferramentas junto com a tela. Para achar a causa, troque a tela
  do meio por um `Color` e veja se as outras colunas voltam ao lugar. Texto em tela fixa leva
  `lineLimit`, nunca `fixedSize` vertical.

### Atalho repetido entre o menu e a barra de ferramentas
O menu do app recebe o atalho antes da janela: um item de `CommandMenu` com ⌘↩ engole o ⌘↩ do botão Testar e do editor em qualquer tela. Para o mesmo atalho valer em telas diferentes, desligue os itens do menu (`.disabled(...)`) fora da tela deles. Item desligado deixa o atalho passar.

### `scrollTo` não enxerga `.offset`
O `ScrollViewReader.scrollTo` rola até a posição de layout da view com o id. `.offset` só desenha
a view em outro lugar, sem mudar o layout: um marcador "agora" posicionado com `offset` deixava
o diagrama de sequência sempre no topo. Para marcar um ponto dentro de um conteúdo rolável, use
um espaçador de verdade (`Color.clear.frame(height:)`) antes do marcador.

### Legendas com `fixedSize` alargam a tela inteira
Quatro rótulos com `fixedSize()` numa `HStack` passaram da largura da coluna, e a tela do
Emissor ficou mais larga que a janela, com o título cortado à esquerda. Legenda com mais de
dois itens vai numa `Grid` de duas colunas.

### `toolbarBackgroundVisibility(.hidden)` desliga o efeito de borda da rolagem
No macOS 26 o "fundo" da barra de ferramentas é o próprio efeito de borda. Escondido, o texto
de qualquer tela que rola passa por baixo do caminho na barra, sem desfoque nenhum. O painel
da direita continua de altura total e translúcido sem esse modificador: basta o `.inspector`
no `NavigationSplitView`. Nas telas de leitura, `.scrollEdgeEffectStyle(.hard, for: .top)`.

### `WindowGroup` sem `id` abre o app sem janela depois de uma atualização
Sem `id`, o identificador que o macOS guarda para restaurar a janela vem do tipo da view, com
todos os modificadores da cena. Um modificador novo muda o tipo; no lançamento seguinte o macOS
"restaura" uma janela com o nome velho, o SwiftUI não a reconhece, e nenhuma janela abre (o
registro mostra `has no restoredWindow, skipping ordering`). Regra: `WindowGroup(..., id:)`
sempre. O estado velho só some num Encerrar normal (⌘Q), não com `pkill`.

### A margem de números do editor precisa ser opaca
Com rolagem horizontal, o texto do `NSTextView` é desenhado também à esquerda da área visível,
por baixo do `NSRulerView`. A margem transparente deixava o código aparecer por cima dos
números. Ela pinta `Theme.panel` em `drawHashMarksAndLabels`, e o editor usa o mesmo fundo
opaco, para os dois terem a mesma cor nas duas aparências.

### Subtítulo sem limite de linhas empurra telas que não rolam
A Rede de bolso e o Emissor ocupam a janela inteira sem rolagem. Um `fixedSize` vertical no
subtítulo fez a tela crescer para cima da barra. O `ScreenHeader` usa `lineLimit(3)` e mostra o
texto inteiro na dica.

### Cores
Toda cor de texto sai do `Theme`, com versão clara, escura e de alto contraste
(`NSColor.adaptive`). Os pares foram medidos contra os fundos reais da janela (#2E2E2E) e dos
cartões (#3C3C3C) no escuro, e contra o branco no claro: 4,5:1 no mínimo. `Theme.tertiary` não
passa sobre cartões: texto que informa algo vai em `Theme.secondary`.

## Motor da rede

- **Um mapa de "quem ouve na porta" guarda uma lista, não um fluxo.** Com `listeners.set(port,
  this)`, o segundo fluxo para a porta 80 tomava o lugar do primeiro e os dois SYNs caíam no
  mesmo servidor; os dados de ana nunca chegavam. Só apareceu quando um cenário (Hora do rush)
  pôs dois clientes na mesma porta. Cada SYN vai para o fluxo do cliente que o mandou.
- **A conexão desiste quando passa de `MAX_RETX`, ou seja, depois da 9ª retransmissão.** A
  mensagem dizia "8 retransmissões"; agora ela conta as que de fato saíram.
- **Perda "aleatória" precisa ser a mesma em toda execução.** Os desafios sorteiam a perda por
  um hash do número do quadro, nunca por `Math.random`: assim o resultado do aluno e o da
  referência são comparáveis, e o teste de prazo não pisca.

## Testando o app por fora

- **Clicar numa linha da barra lateral com o app em segundo plano não a seleciona** (o
  AXPress cai na célula, e o `List` ignora). Para abrir uma tela num teste, use
  `./build.sh run -route sender` (ou `checkpoint:<id>`, `reading:<id>`, `challenges`).
- Para conferir uma aparência sem mexer nos Ajustes do Sistema, some `-appearance light`
  (ou `dark`, `light-hc`, `dark-hc`) aos argumentos. `-AppleInterfaceStyle` não funciona.
- O progresso fica em `~/Library/Application Support/TCPdoZero/`, um arquivo por idioma
  (`progresso.json` em português, o de sempre; `progress-en.json` em inglês), e é de quem usa
  o app: não apague nem escreva nele para testar. A pasta e o `CFBundleIdentifier`
  (`local.learn.tcp-do-zero`) continuam com o nome antigo de propósito, mesmo com o app
  chamado Build Your TCP: trocar qualquer um dos dois perde o progresso de quem já usa. `-test starter|solution|<arquivo.ts>` roda os
  testes do checkpoint aberto (ou os desafios, ou "Minhas peças" na rede) com o progresso num
  arquivo temporário. É o jeito de ver o painel de testes, a fita e os desafios vencidos sem
  clicar em nada.
- `-window LxA` abre a janela num tamanho, nunca abaixo do mínimo dela. Redimensionar por
  AppleScript pede permissão de acessibilidade, e `-"NSWindow Frame …"` não é lido. O tamanho
  é aplicado em `NSWindow.didUpdateNotification`: com `open -g` (app em segundo plano) a janela
  nunca vira a principal e `didBecomeMain` não chega.
- Uma captura feita enquanto o JavaScriptCore ainda roda (`-test` com espera curta) pode sair
  sem os ícones da barra lateral. Espere uns segundos a mais antes de fotografar.

## Janela mínima

- **Um `.frame(minWidth:minHeight:)` menor que o mínimo real do conteúdo não encolhe nada: o
  conteúdo fica do tamanho que precisa, centrado, e a janela corta os dois lados.** Era assim
  que o título da Rede de bolso ia para baixo da barra de ferramentas. Para descobrir o mínimo
  real, tire o `frame` e abra com `-window 100x100`: a janela para no mínimo que o SwiftUI
  calculou. A largura mínima hoje sai das três colunas (270 + 560 + 330).
- **`ViewThatFits` numa tela que não rola mede a altura mínima com uma variante e desenha
  outra.** O mesmo vale para `layoutPriority` com `frame(minHeight:idealHeight:)`: o vizinho
  é subestimado e a tela estoura. Nas telas fixas (Rede, Emissor) a altura do palco é uma
  conta sobre a altura da janela, lida num `GeometryReader` na raiz. Dentro de um `ScrollView`
  o `ViewThatFits` é seguro.
- **Para escolher entre duas arrumações pela largura, meça com `onGeometryChange` e compare com
  um número.** `ViewThatFits` decide pelo tamanho ideal, e um subtítulo longo ou outro
  `ViewThatFits` aninhado fazem o ideal passar de qualquer janela (cabeçalho das telas, mapa das
  Boas-vindas).
- **Um desenho com posições fixas não encolhe: abaixo da largura de projeto ele é reduzido
  inteiro** (`ShrinkToFit`), em vez de deixar os cartões saírem do palco.
- **Rodapé da barra lateral em `safeAreaInset` deixa a última linha da lista aparecer por baixo
  dele quando a janela é baixa.** Lista e rodapé num `VStack`, com um fio entre os dois.
- **`backgroundProminence` não chegava às linhas de um `List` com seleção, e no claro as cores
  das etiquetas ficavam ilegíveis sobre o azul do sistema.** A lista de eventos desenha a
  própria seleção com um véu (`Theme.selection`) em `listRowBackground`. Na barra lateral, os
  contadores usam `.secondary`, que o sistema clareia na linha selecionada.

## Verificando os exercícios

- **Solução que passa não prova que o teste presta.** `WrongAnswerTests` troca um trecho da
  solução por um erro plausível e exige que algum teste falhe. Ao mudar a solução, o teste
  avisa que o trecho sumiu; ao criar um teste novo no app, acrescente a resposta errada que ele
  pega.
- **`navigationSplitViewColumnWidth` só vale na raiz da coluna.** Estava na `List`, dentro de
  uma `VStack` com o rodapé, e era ignorado: numa primeira abertura a barra lateral saía com
  144 pt e os nomes cortados. Em máquina com estado salvo o defeito não aparece; foi visto na
  VM, com o app aberto pela primeira vez.
- **Zerar o progresso também esquece o que está em memória.** As sessões abertas e os
  resultados dos Desafios com as peças do aluno (`ChallengeBoard.forgetMine`), senão a tela
  continua mostrando o veredito de um código que não existe mais.
- As capturas do README são PNG de 1440 px de largura (`sips -Z 1440` sobre a foto Retina de
  2880 px, que passava de 1 MB). JPEG não serve: não tem transparência, e os cantos
  arredondados da janela saem com um fundo branco em volta. Elas saem da VM, com
  `~/polimento/build-your-tcp/shoot.sh <en|pt-BR>/<nome> -lang <en|pt> -appearance dark
  <argumentos>` (abre o app em 1440×900, fotografa a janela "Build Your TCP" e reduz com
  `sips`). A do checkpoint usa `-route checkpoint:reassembler -test` com
  `reassembler-partial.ts` (ou `reassembler-parcial.ts`), que falha em 5 de 16 testes; a do
  emissor `-route sender -scenario perda -step 64`; a da rede `-route network -scenario perda
  -step 30`; a dos desafios `-route challenges -test solution`; a do capítulo
  `-route reading:conexao`. Tire a pasta de progresso da VM do caminho antes, senão o
  português aparece com contadores que o inglês não tem.

- **Confira também com "Aumentar contraste" do sistema ligado**, não só com `-appearance
  light-hc`: o azul da seleção escurece e a borda suave de rolagem some. Ícones e selos com
  cor do app na barra lateral usam `rowTint`, que fica branco na linha selecionada
  (`backgroundProminence == .increased`). Um cabeçalho fixo acima da lista é `safeAreaBar` com
  borda dura: como `safeAreaInset`, a lista rolava por baixo dele e os textos se sobrepunham.

- **No escuro com "Aumentar contraste"**, o sistema deixa texto e ícone da linha selecionada num
  azul-claro apagado. Todo rótulo de linha da barra lateral leva `whiteWhenSelected()`, e o
  ícone também: ele não herda o estilo do `Label`, nem obedece a `.tint`. Fora da seleção o
  modificador não mexe em nada, para a cor do sistema continuar valendo. Só se vê com o
  sistema da VM no escuro; `-appearance dark` sozinho mostra o mesmo defeito.

## Dois idiomas

- **O idioma padrão sai de `Locale.preferredLanguages`, e dá para testar sem mexer nos Ajustes:**
  `-AppleLanguages '(pt-BR)'` nos argumentos muda os idiomas preferidos só daquele app. Sem
  `appLanguage` gravado e sem `-lang`, o app tem que abrir em português.
- **Os menus do sistema (File, Edit, View, Window, Help) seguem o idioma do macOS, não o do
  app.** Só os itens que o app cria trocam ao vivo ("Network"/"Rede", "Language"/"Idioma",
  Zerar o progresso). Não é defeito.
- **O mesmo texto em inglês é mais comprido e empurra a barra de ferramentas.** Na janela
  mínima, "Run Tests ⌘↩" ia para o menu de excesso (`»`); em português era o caminho
  "Construa sua pilha › …". Confira a janela mínima nos dois idiomas, e quando a coluna do
  meio tem menos de 640 pt o caminho mostra só o título. A barra de ferramentas guarda a
  largura que o item tinha: quando a janela cresce de novo, o caminho voltava cortado
  ("Cons… › 3 ·…"). O item leva `.fixedSize()` e `.id(narrowDetail)`, para ser medido de
  novo. Para ver, abra na janela mínima e depois sem `-window 100x100`, ou clique no botão
  verde.
- **`\b` do Regex do Swift usa limites de palavra do Unicode, e `app.t(` não tem limite entre o
  ponto e o `t`** (como em "e.g"). O teste que lê os pares `t("inglês", "português")` do
  código achava zero pares. Use uma classe explícita (`[.\s(]t\(`).
- **`Regex` não é `Sendable`:** uma `let` global com regex não compila nos testes em Swift 6.
  Use uma propriedade computada.
- **A solução vem de `stack.ts`, que é um só para os dois idiomas.** Os comentários dentro de
  um checkpoint vão em pares `// en:` e `// pt:`; `CheckpointBook.section` deixa só a linha
  do idioma. Comentário sem etiqueta aparece igual nos dois.
