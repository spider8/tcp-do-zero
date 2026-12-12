## Three addresses, three questions

A segment traveling from ana to web carries three kinds of address, and each answers a different question.

- **MAC**: which network card on this link. It is 48 bits long, written like `02:00:00:00:00:02`. It only has meaning between neighbors sharing the same wire.
- **IP**: which machine anywhere on the network. It is 32 bits long, written like `10.0.0.2`. It rides inside the datagram from start to finish.
- **Port**: which conversation inside that machine. web listens on port 80; ana's connection leaves from 50000. A connection is identified by all four numbers together: IP and port on each side.

Here are the addresses in the pocket network:

```
node  interface   IP              MAC
ana   eth0        10.0.0.2        02:00:00:00:00:02
bia   eth0        10.0.0.3        02:00:00:00:00:03
r1    eth0        10.0.0.1        02:00:00:00:00:01
r1    eth1        192.168.7.1     02:00:00:00:00:11
r1    eth2        172.16.0.1      02:00:00:00:00:21
web   eth0        192.168.7.10    02:00:00:00:00:10
```

Notice that r1 has three IP addresses and three MACs — one pair per interface. A router does not have "an" address: it has one on each network it connects.

## On my network or not?

An IP address has two parts. The top bits identify the network; the rest identify a host within it. The number of network bits is the **prefix length**, written after a slash. Hosts in the pocket network use /24: in `10.0.0.2/24`, the first 24 bits (`10.0.0`) are the network and `.2` is ana.

Before sending any datagram, a host compares the destination prefix against its own.

- ana to bia: `10.0.0.3` is on the same network. The next hop is bia itself.
- ana to web: `192.168.7.10` is on another network. The next hop is the gateway, `10.0.0.1`, which is r1.

Here is the point that trips people up most at first: **ana needs r1's MAC, not web's.** The datagram stays addressed to 192.168.7.10, while the Ethernet frame carrying it goes to 02:00:00:00:00:01. web is not on the LAN; a frame carrying web's MAC would sit on a wire where nobody owns that address. r1 is the one that delivers the datagram to web, inside a fresh frame on the wan.

## ARP: from IP to MAC

ana knows the next hop's IP, but Ethernet delivers only by MAC. ARP bridges the gap with a broadcast question and a direct answer. In the Handshake scenario, the conversation starts like this:

```
0 ms    ana → all (lan)     ARP: who has 10.0.0.1? tell 10.0.0.2
1 ms    r1  → ana           ARP: 10.0.0.1 is at 02:00:00:00:00:01
2 ms    ana → r1            ipv4: SYN to 192.168.7.10, TTL 64
3 ms    r1  → all (wan)     ARP: who has 192.168.7.10?
23 ms   web → r1            ARP: 192.168.7.10 is at 02:00:00:00:00:10
43 ms   r1  → web           ipv4: same SYN, TTL 63
```

While waiting for the reply, the datagram sits in an interface queue. Afterward, the IP–MAC pair stays cached for 30 s, so subsequent frames leave immediately: ana's later segments take 21 ms to reach web, compared to 63 ms for the initial SYN.

The pocket network's LAN is a **hub**: every frame reaches everyone plugged into it. bia receives ana's request and learns ana's MAC for free, because our interface learns from every ARP frame it hears. (RFC 826 is stricter: non-target hosts only update entries they already had rather than inserting new ones; this stack follows CS 144 and caches all of them.) Frames addressed to another MAC reach bia and are ignored. Meanwhile r1's reply goes unicast to ana, so bia does not learn r1's MAC from it: in the Routing scenario, ana still has to ask for 10.0.0.1 even after bia already asked.

An unanswered request lives for 5 s. After that, the interface gives up, drops the waiting datagrams, and asks again on the next send.

## The router and longest-prefix match

r1 decides using its routing table. Each entry says: destinations matching this prefix leave via this interface toward this next hop. When next hop is empty, the network is directly attached and the next hop is the destination itself.

```
destination       iface   next hop
0.0.0.0/0         eth2    172.16.0.2
192.168.0.0/16    eth2    172.16.0.2
10.0.0.0/24       eth0    direct
192.168.7.0/24    eth1    direct
```

Destination 192.168.7.10 matches three entries: /0 (which matches everything), /16, and /24. The **longest prefix** wins — /24 — because it is the most specific: /16 describes a broad block, while /24 describes this exact subnet. Insertion order does not matter, and r1's table is intentionally out of order. A router that stops at the first matching entry sends web's traffic out eth2 to the ISP.

By contrast, 8.8.8.8 matches only /0. r1 sends it out eth2, and ARP asks for the MAC of 172.16.0.2 (the next hop), not 8.8.8.8. Nobody replies, so ana's SYN waits in r1's queue until the ARP request expires.

At every hop, the router subtracts 1 from TTL. A datagram arriving with TTL 1 is dropped rather than forwarded with 0. Without that rule, a misconfigured table looping packets in a circle would flood the network forever.

## Try it

Open the Pocket Network on the Routing scenario. bia reaches web through the /24 route while ana tries 8.8.8.8 through the default route: r1's ARP request leaves eth2 and is lost because no one is on the other side.
