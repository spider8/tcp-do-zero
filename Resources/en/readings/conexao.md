## Two streams, one connection

A TCP connection is two independent byte streams, one in each direction. ana numbers the bytes it sends to web; web numbers the bytes it sends to ana. Each side picks its own starting point, and the ack one side sends always refers to the other side's sequence numbers.

Every segment carries two halves: the sender's half (my bytes starting at this number) and the receiver's half (from your stream, I have everything up to here and room for this many more bytes). That is why `TCPSender` and `TCPReceiver` are separate pieces, combined by the connection into a single segment.

## The start: SYN

Before sending data, each side tells the other where it starts counting: the **SYN** segment carries the initial sequence number, the **ISN**. In the Handshake scenario, using relative numbers (counted from each sender's ISN), the entire exchange looks like this:

```
ana → web   SYN              seq 0
web → ana   SYN+ACK          seq 0    ack 1    window 32000
ana → web   ACK+FIN          seq 1    ack 1    24 bytes
web → ana   ACK              seq 1    ack 26   window 31976
web → ana   ACK+FIN          seq 1    ack 26
ana → web   ACK              seq 26   ack 2
```

SYN occupies one sequence number, 0, even though it carries no data. That way it is acknowledged just like any byte: web's `ack 1` means "I received your 0, expecting 1 next." If SYN were lost, ana would never see that ack and would send it again.

The handshake is often drawn with a third segment carrying only an ack. Here it piggybacks on data: ana's application wrote all 24 bytes and closed before the handshake finished, so the third segment carries the ack for web's SYN, all 24 bytes, and FIN in one shot.

## Cumulative acks

An ack gives the sequence number of the **first byte still missing**. Everything before it has arrived; nothing is said about what arrived after it. That is why it is called cumulative.

In Handshake, ana's 24 bytes occupy 1 through 24 and FIN occupies 25. Once everything arrives, web replies `ack 26`. ana's final segment, `ack 2`, acknowledges web's SYN (0) and web's FIN (1).

If an ack is lost, the next one covers everything it covered. The limitation shows up when a middle segment goes missing. In Mid-stream loss, web receives bytes 1 through 1000, misses 1001 through 2000, and receives 2001 through 3000. Both acks it sends say `1001`: the second cannot tell ana that 2001 onward is already buffered. Once the retransmission arrives, the ack jumps straight to `3002`.

## Wire numbers: ISN and 2³² wraparound

In the TCP header, the sequence number is 32 bits wide. It starts at the ISN, adds 1 per byte, and wraps back to 0 after 2³² − 1. Always starting at zero would be risky: a delayed segment from an older connection on the same ports could be accepted by a new one, and an attacker who guesses the expected number could forge segments. A random ISN defends against both.

The pocket network needs every run to be deterministic, so its ISNs are fixed: on the first connection of each scenario, ana starts at 4294966796, bia at 3000000000, and web at 1204555300. ana's ISN sits just 500 below 2³² on purpose, so wraparound happens right away:

```
absolute   wire seqno
0          4294966796     SYN
1          4294966797     first data byte
499        4294967295     last before wrap
500        0
1001       501
2001       1501
```

In Mid-stream loss, the dropped segment is absolute 1001, which travels on the wire as `seqno 501`. It leaves right after a segment with `seqno 4294966797`, four billion higher.

Inside the stack, working with **absolute** sequence numbers is far cleaner: they start at 0 on SYN and never wrap. `wrap` maps absolute to wire; `unwrap` goes back. Wire `seqno 501` could be absolute 1001, or 1001 plus 2³², or two wraps further. The right choice is the one closest to where the conversation currently sits, passed into `unwrap` as the checkpoint. One full wrap is 4 GiB; at 1 Gbit/s that takes about 34 seconds, so the checkpoint is never far from the true answer.

## The end: FIN

**FIN** closes only one direction. When ana sends FIN, it says "I have nothing more to send," while continuing to receive whatever web sends. Like SYN, FIN consumes one sequence number so it can be acknowledged and retransmitted.

The connection ends when both sides have sent FIN and both FINs have been acknowledged. In Handshake, web reads the 24 bytes, sees its inbound stream finished, closes its outbound stream, and sends its own FIN. ana's `ack 2` settles the account. Along the way, the app shows the states: FIN_WAIT for the side that closed first, CLOSE_WAIT for the side that has not closed yet, LAST_ACK when only the final ack remains, and CLOSED. The pocket network simplifies teardown by omitting TIME_WAIT.

There is also the abrupt exit: **RST**. Receiving it marks an error on both streams immediately, without waiting.

## Try it

Open the Pocket Network on Handshake and step through the six segments above. Then switch to Mid-stream loss and look for `seqno 501`.
