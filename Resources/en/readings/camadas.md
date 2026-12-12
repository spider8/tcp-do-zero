## A letter in three envelopes

In the Handshake scenario, the program on ana writes 24 bytes to web. Those bytes do not travel alone. Each layer of the stack wraps what it received from above in its own envelope, writes down what it needs to know on the outside, and hands it to the layer below. On the other side, each layer opens its envelope and passes the contents upward.

```
application  "Anyone who wants to lear"                        24 bytes
TCP          [50000 → 80, seq, ack, window, flags | 24 bytes]  segment
IP           [10.0.0.2 → 192.168.7.10, TTL 64 | segment]       datagram
Ethernet     [02:..:02 → 02:..:01, ipv4 | datagram]            frame
```

Each envelope has its own name. TCP builds **segments**, IP builds **datagrams**, Ethernet builds **frames**. When someone says a packet was lost, it helps to ask at which layer: in the pocket network, what disappears on the wire is always a frame, taking everything inside with it.

## Who opens each envelope

The three envelopes have different scopes, and that is what makes the separation worthwhile.

- An Ethernet frame exists only on a single link. ana's frame travels to r1 and ends there. To continue across the wan, r1 builds a brand-new frame with eth1's MAC as source and web's MAC as destination.
- An IP datagram travels end to end, from 10.0.0.2 to 192.168.7.10. r1 reads the destination address, subtracts 1 from TTL, and places the datagram inside the new frame. Nothing else changes.
- A TCP segment is opened only at the endpoints. r1 never looks at ports, sequence numbers, or window sizes: to r1, the segment is opaque payload.

This split explains why the router is simple and TCP is intricate. Nodes in the middle only need to know where to forward. Guaranteeing that bytes arrive intact and in order belongs to the two endpoints, the only ones that know what is being transmitted.

## The stack pieces, top to bottom

The stack you will build has six pieces. Each lives at one layer and talks only to its neighbors.

- `ByteStream`: the queue between the application and TCP. Every connection has two, one per direction.
- `Reassembler`: inside TCP on the receiving side. Puts out-of-order substrings back together and pushes them to `ByteStream` in order.
- `TCPReceiver`: turns arriving segments into substrings for `Reassembler` and replies with ack and window.
- `TCPSender`: reads the outbound `ByteStream`, slices it into segments, tracks what is in flight, and retransmits losses.
- `NetworkInterface`: the boundary between IP and Ethernet. Wraps datagrams in frames and uses ARP to discover the next hop's MAC address.
- `Router`: the IP layer, running only on r1. Decides which interface each datagram leaves through.

The diagram below shows where each piece runs when ana talks to web. Both endpoints have a sender and a receiver because a connection carries bytes in both directions.

```
ana                         r1                       web
application                                          application
2 x ByteStream                                       2 x ByteStream
TCPSender, TCPReceiver,                              TCPSender, TCPReceiver,
Reassembler                                          Reassembler
                            Router
NetworkInterface ── lan ── 3 x NetworkInterface ── wan ── NetworkInterface
```

The glue connecting the pieces belongs to the app and stays fixed: the connection pairing sender and receiver (CS 144's `TCPPeer`), hosts, links, and the virtual clock. Hosts have no router: they only check whether a destination is on their own subnet or goes to the gateway, and that glue is part of the app too.

## Why so many layers

Each layer stays oblivious to the others. `TCPSender` receives a `transmit` callback and never knows whether messages travel over Ethernet, radio, or carrier pigeon. `NetworkInterface` does not know there is a TCP segment inside the datagram. That isolation lets the app swap any single reference piece for yours while everything else keeps running: if the network breaks, you can see exactly which layer caused it.

The cost is overhead. On a real Ethernet link, a frame carries at most 1,500 bytes of datagram; subtracting 20 bytes for IP and 20 for TCP leaves 1,460 bytes for data. In the pocket network, headers are objects rather than raw bytes, and the per-segment payload limit is a round number: `MAX_PAYLOAD_SIZE`, 1,000 bytes. That is why the 3,000 bytes in Mid-stream loss travel as three segments.

## Try it

Open the Pocket Network on the Handshake scenario and follow the first SYN. It leaves ana inside a frame addressed to r1's MAC, arrives at r1, and leaves again via eth1 inside a new frame addressed to web's MAC. The datagram is identical at both ends except TTL drops from 64 to 63. The segment inside did not change a single bit.
