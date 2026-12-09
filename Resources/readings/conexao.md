## Dois fluxos, uma conexão

Uma conexão TCP são dois fluxos de bytes independentes, um em cada sentido. ana numera os bytes que manda para web; web numera os que manda para ana. Cada lado tem seu próprio ponto de partida, e o ack que um manda sempre se refere aos números do outro.

Cada segmento leva duas metades: a do emissor (meus bytes, a partir deste número) e a do receptor (do seu fluxo, já tenho tudo até aqui e cabem mais tantos bytes). Por isso o `TCPSender` e o `TCPReceiver` são peças separadas, e a conexão junta as duas no mesmo segmento.

## O começo: SYN

Antes dos dados, cada lado diz ao outro de onde começa a contar: o segmento com **SYN** carrega o número inicial, o **ISN**. No cenário Handshake, com números relativos (contados a partir do ISN de quem manda), a conversa inteira fica assim:

```
ana → web   SYN              seq 0
web → ana   SYN+ACK          seq 0    ack 1    janela 32000
ana → web   ACK+FIN          seq 1    ack 1    24 bytes
web → ana   ACK              seq 1    ack 26   janela 31976
web → ana   ACK+FIN          seq 1    ack 26
ana → web   ACK              seq 26   ack 2
```

O SYN ocupa um número de sequência, o 0, mesmo sem dados. Assim ele é reconhecido como qualquer byte: o `ack 1` de web quer dizer "recebi o seu 0, espero o 1". Se o SYN se perdesse, ana não veria esse ack e mandaria de novo.

O handshake costuma ser descrito com um terceiro segmento só de ack. Aqui ele vem junto com dados: o programa de ana escreveu os 24 bytes e fechou antes do handshake terminar, então o terceiro segmento leva o ack do SYN de web, os 24 bytes e o FIN, tudo de uma vez.

## Acks cumulativos

O ack diz o número do **primeiro byte que ainda falta**. Tudo antes dele chegou; nada é dito sobre o que vem depois. Por isso se chama cumulativo.

No Handshake, os 24 bytes de ana ocupam os números 1 a 24 e o FIN ocupa o 25. Quando tudo chega, web responde `ack 26`. O último segmento de ana, `ack 2`, reconhece o SYN de web (0) e o FIN de web (1).

Se um ack se perde, o seguinte cobre tudo o que ele cobria. O problema aparece quando um segmento do meio some. No cenário Perda no meio, web recebe os bytes 1 a 1000, perde os 1001 a 2000 e recebe os 2001 a 3000. Os dois acks que ela manda dizem `1001`: o segundo não consegue contar que os bytes de 2001 em diante já estão lá. Quando a retransmissão chega, o ack pula direto para `3002`.

## Números no fio: o ISN e a volta em 2³²

No cabeçalho, o número de sequência tem 32 bits. Ele começa no ISN, soma 1 para cada byte, e quando passa de 2³² − 1 volta para 0. Começar sempre do zero seria perigoso: um segmento atrasado de uma conexão antiga, com as mesmas portas, poderia ser aceito por uma conexão nova, e um atacante que adivinha o número esperado consegue forjar segmentos. Um ISN aleatório dificulta as duas coisas.

A rede de bolso precisa dar o mesmo resultado em toda execução, então os ISNs são fixos: na primeira conexão de cada cenário, ana começa em 4294966796, bia em 3000000000 e web em 1204555300. O de ana está a 500 de 2³² de propósito, para a volta aparecer logo:

```
absoluto   seqno no fio
0          4294966796     SYN
1          4294966797     primeiro byte de dados
499        4294967295     último antes da volta
500        0
1001       501
2001       1501
```

No cenário Perda no meio, o segmento que se perde é o do absoluto 1001, e no fio ele sai com `seqno 501`. Ele sai logo depois de um segmento com `seqno 4294966797`, quatro bilhões acima.

Dentro da pilha, é muito mais fácil trabalhar com o número **absoluto**: começa em 0 no SYN e nunca dá a volta. `wrap` leva o absoluto para o fio; `unwrap` faz o caminho contrário. O `seqno 501` pode ser o absoluto 1001, ou 1001 mais 2³², ou mais duas voltas. A resposta certa é a mais perto de onde a conversa está, e o `unwrap` recebe esse ponto de referência como argumento. Uma volta inteira são 4 GiB; a 1 Gbit/s, isso leva uns 34 s, então a referência nunca está longe da resposta.

## O fim: FIN

O **FIN** fecha um sentido só. Quando ana manda o FIN, ela diz "não mando mais nada", mas continua recebendo o que web tiver para mandar. Como o SYN, o FIN ocupa um número de sequência para poder ser reconhecido e retransmitido.

A conexão termina quando os dois lados mandaram FIN e os dois FINs foram reconhecidos. No Handshake, web lê os 24 bytes, vê que o fluxo de entrada terminou, fecha o seu lado e manda o próprio FIN. O `ack 2` de ana fecha a conta. No caminho, o app mostra os estados: FIN_WAIT para quem fechou primeiro, CLOSE_WAIT para quem ainda não fechou, LAST_ACK quando falta o último ack, e CLOSED. A rede de bolso simplifica o fim: não há TIME_WAIT.

Existe ainda o jeito brusco: o **RST**. Quem recebe marca erro nos dois fluxos da conexão, sem esperar nada.

## Para ver

Abra a Rede de bolso no cenário Handshake e siga os seis segmentos acima. Depois, em Perda no meio, procure o `seqno 501`.
