## Uma carta em três envelopes

No cenário Handshake, o programa em ana escreve 24 bytes para web. Esses bytes não viajam sozinhos. Cada camada da pilha põe um envelope em volta do que recebeu da camada de cima, escreve nele o que ela precisa saber, e passa para a camada de baixo. Do outro lado, cada camada abre o seu envelope e entrega o conteúdo para cima.

```
aplicação   "Quem quer aprender TCP m"                        24 bytes
TCP         [50000 → 80, seq, ack, janela, flags | 24 bytes]   segmento
IP          [10.0.0.2 → 192.168.7.10, TTL 64 | segmento]       datagrama
Ethernet    [02:..:02 → 02:..:01, ipv4 | datagrama]            quadro
```

Cada envelope tem nome próprio. O TCP monta **segmentos**, o IP monta **datagramas**, o Ethernet monta **quadros**. Quando alguém diz que um pacote se perdeu, vale perguntar em qual camada: na rede de bolso, o que se perde no fio é sempre um quadro, e com ele vai tudo o que estava dentro.

## Quem abre cada envelope

Os três envelopes têm alcances diferentes, e é isso que faz a separação valer a pena.

- O quadro Ethernet só existe dentro de um enlace. O quadro de ana vai até r1 e acaba ali. Para seguir pela wan, r1 monta um quadro novo, com o MAC da eth1 como origem e o de web como destino.
- O datagrama IP vai de ponta a ponta, de 10.0.0.2 até 192.168.7.10. r1 lê o endereço de destino, tira 1 do TTL e põe o datagrama no quadro novo. Mais nada muda.
- O segmento TCP só é aberto nas pontas. r1 não olha porta, número de sequência nem janela: para ele, o segmento é carga.

Essa divisão explica por que o roteador é simples e o TCP é complicado. Quem está no meio só precisa saber para onde mandar. Garantir que os bytes chegam inteiros e em ordem fica para as duas pontas, que são as únicas que sabem o que está sendo transmitido.

## As peças da pilha, de cima para baixo

A pilha que você vai escrever tem seis peças. Cada uma mora numa camada e só conversa com as vizinhas.

- `ByteStream`: a fila entre a aplicação e o TCP. Cada conexão tem duas, uma em cada sentido.
- `Reassembler`: dentro do TCP, do lado que recebe. Junta pedaços que chegam fora de ordem e escreve no `ByteStream` na ordem certa.
- `TCPReceiver`: transforma segmentos que chegam em pedaços para o `Reassembler` e responde com o ack e a janela.
- `TCPSender`: lê o `ByteStream` de saída, corta em segmentos, guarda o que está no ar e retransmite o que se perde.
- `NetworkInterface`: a fronteira entre IP e Ethernet. Põe datagramas em quadros e usa o ARP para descobrir o MAC do próximo salto.
- `Router`: camada IP, só em r1. Decide por qual interface sai cada datagrama.

O desenho abaixo mostra onde cada peça roda quando ana fala com web. Cada ponta tem emissor e receptor, porque a conexão leva bytes nos dois sentidos.

```
ana                         r1                       web
aplicação                                            aplicação
2 x ByteStream                                       2 x ByteStream
TCPSender, TCPReceiver,                              TCPSender, TCPReceiver,
Reassembler                                          Reassembler
                            Router
NetworkInterface ── lan ── 3 x NetworkInterface ── wan ── NetworkInterface
```

O que liga as peças é do app e não muda: a conexão que junta emissor e receptor (o `TCPPeer` do CS 144), os hosts, os enlaces e o relógio. Os hosts não têm roteador: eles só decidem se o destino está na própria rede ou se vai para o gateway, e isso também é cola do app.

## Por que tanta camada

Cada camada ignora o que acontece nas outras. O `TCPSender` recebe uma função `transmit` e nunca sabe se a mensagem vai por Ethernet, por rádio ou por um pombo. A `NetworkInterface` não sabe que há um segmento TCP dentro do datagrama. É essa ignorância que permite ao app trocar uma peça de referência pela sua e deixar todo o resto funcionando: se a rede quebra, dá para ver em qual camada.

O preço é que cada envelope ocupa espaço. Numa rede Ethernet de verdade, um quadro carrega no máximo 1.500 bytes de datagrama; tirando 20 bytes do cabeçalho IP e 20 do TCP, sobram 1.460 para dados. Na rede de bolso, os cabeçalhos são objetos e não bytes, e o limite de dados por segmento é redondo: `MAX_PAYLOAD_SIZE`, 1.000 bytes. É por isso que os 3.000 bytes do cenário Perda no meio saem em três segmentos.

## Para ver

Abra a Rede de bolso no cenário Handshake e acompanhe o primeiro SYN. Ele sai de ana dentro de um quadro para o MAC de r1, chega a r1, e sai de novo pela eth1 dentro de outro quadro, para o MAC de web. O datagrama é o mesmo nas duas pontas, com o TTL caindo de 64 para 63. O segmento lá dentro não mudou um bit.
