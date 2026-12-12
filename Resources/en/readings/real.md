## What was left out

The stack you build delivers bytes intact and in order, which is the core of TCP. The TCP running on your computer does quite a bit more, mostly to avoid overwhelming the network or wasting time. This chapter compares each missing feature against what the pocket network does.

## Congestion control

The receiver's window protects the receiving host's buffer. Nothing in it protects the network in between: a router with a full queue drops datagrams, and the sender cannot directly see how much fits along the path. So real senders keep a second limit, the **congestion window**, and obey whichever of the two is smaller.

It starts small — just a handful of segments (Linux uses 10) — and grows during **slow start**: every ack for a full segment adds one segment to the window, doubling it every round trip. Past a threshold, growth turns linear, one segment per round trip. When loss appears, the window is cut in half. Climbing steadily and backing off sharply is called **AIMD** (*additive increase, multiplicative decrease*), and it lets competing flows share a link without one starving the rest.

The fastest loss signal is **fast retransmit**. Three duplicate acks in a row mean three segments arrived past a hole, so the sender retransmits the missing piece immediately without waiting for RTO. If the timer still expires, things are worse: the congestion window drops back to one segment and slow start begins again.

## Checksum

TCP computes a 16-bit **checksum** over the header, payload, and a pseudo-header containing source and destination IP addresses. The receiver recomputes it and silently drops the segment on mismatch; to the sender it looks like packet loss. IP and Ethernet carry their own checksums, each protecting its own envelope. In the pocket network headers are objects and wires never flip bits — they only drop whole frames.

## MSS and Nagle

The **MSS** is the largest chunk of data allowed in a single segment. Each endpoint announces its own in SYN; over Ethernet it is typically 1,460 bytes. Here it is fixed at `MAX_PAYLOAD_SIZE`, 1,000 bytes.

**Nagle's algorithm** handles the opposite case: an application writing tiny drips, one byte per keystroke. Sending a segment per byte would spend 40 bytes of header for 1 byte of data. While unacknowledged data is already in flight, the sender holds small writes and coalesces them into a single segment sent once the ack arrives or a full MSS accumulates. Our sender emits whatever is ready on every `push`: in the test "SYN ack opens the window", `world` leaves immediately while `hello` is still in flight. Games and interactive apps disable Nagle with `TCP_NODELAY`.

## Measuring round-trip time

Real TCP does not hardcode RTO: it times how long each segment takes until its ack returns — a sample *R* — and RFC 6298 turns those samples into an RTO. It maintains two running estimates: **SRTT** (smoothed round-trip time) and **RTTVAR** (round-trip time variation).

```
first sample        SRTT   = R
                    RTTVAR = R / 2
each new sample     RTTVAR = 3/4 · RTTVAR + 1/4 · |SRTT − R|
                    SRTT   = 7/8 · SRTT   + 1/8 · R
after each update   RTO    = SRTT + 4 · RTTVAR
```

With the 42 ms round trip between ana and web, the first sample yields an RTO of 126 ms. The RFC recommends rounding values below 1 s up to 1 s, though operating systems pick their own floor — Linux uses 200 ms. Samples from retransmitted segments are excluded because you cannot tell whether the ack answered the original or the retry; that is Karn's algorithm.

The same RFC restarts the timer on every ack acknowledging new data, even partway through a segment; our stack, like CS 144, restarts it only when an ack covers an entire segment.

## TIME_WAIT

The side that closes first does not immediately forget the connection after sending the final ack: it stays in **TIME_WAIT** for twice the maximum segment lifetime on the network (60 s total on Linux). There are two reasons. If that final ack is lost, the peer retransmits its FIN and someone must still be there to answer. And delayed segments from the old connection must die out before a new connection reusing the same addresses and ports mistakes them for its own.

In Handshake, ana closes first: after `ack 2`, it would spend a minute in TIME_WAIT. The pocket network skips that step.

## Header options

The TCP header has room for up to 40 bytes of options, mostly negotiated in SYN. MSS is one; three others make a huge difference in practice.

- **Window scaling**: the 16-bit window field caps out at 65,535 bytes. On a fast, long path that is tiny: 1 Gbit/s across a 100 ms round trip holds 12.5 MB in flight. Scaling shifts the window by a power of 2, up to 2¹⁴, raising the ceiling to roughly 1 GiB.
- **Timestamps**: each segment stamps when it was sent, and the ack echoes it back. That lets TCP measure RTT on every ack, even retransmissions, and helps reject stale segments after sequence wraparound — which at 10 Gbit/s takes under 4 seconds.
- **SACK**: a cumulative ack only marks the start of the first hole. With selective acknowledgments, the receiver also lists contiguous blocks received beyond it. In Mid-stream loss, web would say "missing 1001, already have 2001 to 3000," and ana would know to retransmit only the one missing segment.

## Try it

Open the Pocket Network on Mid-stream loss and spot where real TCP would behave differently: the full second of waiting, which measured RTO would slash to a fraction, and the duplicate ack, which with SACK would already report that 2001 arrived.
