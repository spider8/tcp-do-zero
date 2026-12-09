## O que ficou de fora

A pilha que você escreve entrega bytes íntegros e em ordem, e isso é o coração do TCP. O TCP do seu computador faz bem mais, quase sempre para não afogar a rede ou não perder tempo à toa. Este capítulo compara cada peça que falta com o que a rede de bolso faz.

## Controle de congestionamento

A janela do receptor protege a fila de quem recebe. Nada nela protege a rede do meio: um roteador com a fila cheia descarta datagramas, e o emissor não tem como saber quanto cabe no caminho. Por isso o emissor de verdade guarda uma segunda janela, a de **congestionamento**, e respeita sempre a menor das duas.

Ela começa pequena, com poucos segmentos (o Linux usa 10), e cresce no **slow start**: cada ack de um segmento inteiro soma um segmento à janela, então ela dobra a cada ida e volta. Passado um limite, o crescimento fica linear, um segmento por ida e volta. Quando aparece sinal de perda, a janela cai pela metade. Subir devagar e descer rápido se chama **AIMD** (*additive increase, multiplicative decrease*), e é o que deixa várias conexões dividirem um enlace sem que uma engula as outras.

O sinal de perda mais rápido é a **retransmissão rápida** (*fast retransmit*). Três acks repetidos seguidos querem dizer que três segmentos chegaram depois de um buraco, e o emissor retransmite o que falta na hora, sem esperar o RTO. Se mesmo assim o temporizador vence, a situação é pior: a janela de congestionamento volta a um segmento e o slow start recomeça.

## Checksum

O TCP calcula um **checksum** de 16 bits sobre o cabeçalho, os dados e um pseudocabeçalho com os endereços IP de origem e destino. Quem recebe refaz a conta e descarta o segmento se ela não bate; para o emissor, é como se ele tivesse se perdido. O IP e o Ethernet têm os seus, cada um para o próprio envelope. Na rede de bolso os cabeçalhos são objetos e o fio nunca troca um bit: ele só perde quadros inteiros.

## MSS e Nagle

O **MSS** é o maior pedaço de dados que cabe num segmento. Cada lado anuncia o seu no SYN, e numa rede Ethernet ele costuma ser 1.460 bytes. Aqui ele é fixo: `MAX_PAYLOAD_SIZE`, 1.000.

O algoritmo de **Nagle** cuida do caso oposto: o programa que escreve aos poucos, um byte por tecla. Um segmento por byte gastaria 40 bytes de cabeçalho por byte de dados. Enquanto houver dados sem ack, o emissor segura os pedaços pequenos e junta tudo num segmento só, que sai quando o ack chega ou quando o acumulado completa um MSS. O emissor desta pilha manda o que tiver a cada `push`: no teste “O ack do SYN abre a janela”, o `world` sai sozinho, com o `hello` ainda no ar. Jogos e outros programas que precisam de resposta imediata desligam o Nagle com `TCP_NODELAY`.

## Medir a ida e volta

Um TCP de verdade não usa um RTO fixo: ele mede quanto tempo cada segmento leva até o ack voltar, a amostra *R*, e a RFC 6298 diz como transformar essas amostras num RTO. Ela guarda duas médias: o **SRTT**, a ida e volta suavizada, e o **RTTVAR**, o quanto ela costuma variar.

```
primeira amostra    SRTT   = R
                    RTTVAR = R / 2
cada amostra nova   RTTVAR = 3/4 · RTTVAR + 1/4 · |SRTT − R|
                    SRTT   = 7/8 · SRTT   + 1/8 · R
depois de cada uma  RTO    = SRTT + 4 · RTTVAR
```

Com os 42 ms de ida e volta entre ana e web, a primeira amostra dá um RTO de 126 ms. A RFC recomenda arredondar para 1 s qualquer valor abaixo disso, mas cada sistema escolhe o seu mínimo: o Linux usa 200 ms. A amostra de um segmento retransmitido fica fora da conta, porque não dá para saber se o ack respondeu à primeira cópia ou à segunda; é o algoritmo de Karn.

A mesma RFC reinicia o temporizador a cada ack que reconhece dados novos, mesmo que cubra só parte de um segmento; o emissor desta pilha, como o do CS 144, só o reinicia quando o ack cobre um segmento inteiro.

## TIME_WAIT

Quem fecha primeiro não esquece a conexão depois do último ack: fica em **TIME_WAIT** por duas vezes o tempo máximo de vida de um segmento na rede; no Linux, 60 s ao todo. Há dois motivos. Se o último ack se perder, o outro lado retransmite o FIN, e alguém precisa estar lá para responder de novo. E os segmentos atrasados desta conexão precisam morrer antes que uma conexão nova, com os mesmos endereços e portas, os confunda com os seus.

No Handshake, ana fecha primeiro: depois do `ack 2`, ela ficaria um minuto em TIME_WAIT. A rede de bolso pula essa etapa.

## Opções do cabeçalho

O cabeçalho TCP tem espaço para até 40 bytes de opções, quase todas combinadas no SYN. O MSS é uma delas; outras três fazem diferença.

- **Window scaling**: o campo da janela tem 16 bits e anuncia no máximo 65.535 bytes. Num caminho rápido e longo isso é pouco: a 1 Gbit/s com 100 ms de ida e volta, cabem 12,5 MB no ar. A opção multiplica a janela por uma potência de 2, até 2¹⁴, e leva o limite a cerca de 1 GiB.
- **Timestamps**: cada segmento leva o horário de quem mandou, e o ack o devolve. Assim dá para medir a ida e volta em todo ack, até no de uma retransmissão. Os horários também ajudam a descartar segmentos velhos quando o número de sequência dá a volta, o que a 10 Gbit/s acontece em menos de 4 s.
- **SACK**: o ack cumulativo só diz onde começa o primeiro buraco. Com SACK, o receptor também lista os blocos que chegaram depois dele. Na Perda no meio, web diria “falta o 1001, mas já tenho de 2001 a 3000”, e ana saberia que basta retransmitir um segmento.

## Para ver

Abra a Rede de bolso no cenário Perda no meio e veja onde um TCP de verdade agiria diferente: o segundo de espera, que com o RTO medido cairia para uma fração disso, e o ack repetido, que com SACK já diria que o 2001 chegou.
