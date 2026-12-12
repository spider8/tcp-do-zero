import SwiftUI
import TCPCore

/// Right inspector in Pocket Network: current frame layer by layer, r1's routing table when
/// making a forwarding decision, and each connection's state.
struct NetworkInspector: View {
    @Environment(NetworkLab.self) private var lab
    @Environment(\.appLanguage) private var lang

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let frame = lab.frame {
                    FrameSection(frame: frame)
                } else if lab.event != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        LabelText(lang.t("Frame", "Quadro"))
                        Text(lang.t("This step puts nothing on the wire.", "Este passo não põe nada no fio."))
                            .font(.callout)
                            .foregroundStyle(Theme.secondary)
                    }
                }
                if let expected = lab.event?.expectedRoute, let topology = lab.simulation?.topology {
                    RouteTable(topology: topology, chosen: expected.route)
                }
                ConnectionsSection()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }
}

private struct FrameSection: View {
    @Environment(NetworkLab.self) private var lab
    @Environment(\.appLanguage) private var lang
    let frame: Frame

    var body: some View {
        @Bindable var lab = lab
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                LabelText(lang.t("Frame", "Quadro"))
                Spacer()
                if lab.pickedFrame != nil {
                    Button(lang.t("Back to step", "Voltar ao passo")) { lab.pickedFrame = nil }
                        .controlSize(.small)
                }
            }
            FrameChip(text: frame.label, color: SegmentPalette.color(for: frame), fontSize: 15)
                .accessibilityLabel(frame.tcp?.retransmit == true
                    ? lang.t("\(frame.label), retransmission", "\(frame.label), retransmissão")
                    : frame.label)

            Layers(frame: frame)

            FieldGroup(title: "Ethernet", rows: [
                (lang.t("source", "origem"), frame.src),
                (lang.t("destination", "destino"), frame.isBroadcast
                    ? lang.t("\(frame.dst) (broadcast)", "\(frame.dst) (todos)")
                    : frame.dst),
                (lang.t("type", "tipo"), frame.arp != nil ? "0x0806 ARP" : "0x0800 IPv4"),
            ])
            if let arp = frame.arp {
                FieldGroup(title: "ARP", rows: [
                    (lang.t("operation", "operação"), arp.isRequest
                        ? lang.t("request (1)", "pedido (1)")
                        : lang.t("reply (2)", "resposta (2)")),
                    (lang.t("sender MAC", "MAC de quem manda"), arp.senderMac),
                    (lang.t("sender IP", "IP de quem manda"), arp.senderIp),
                    (lang.t("target MAC", "MAC procurado"), arp.targetMac),
                    (lang.t("target IP", "IP procurado"), arp.targetIp),
                ])
            }
            if let ip = frame.ip, let tcp = frame.tcp {
                FieldGroup(title: "IPv4", rows: [
                    (lang.t("source", "origem"), ip.src),
                    (lang.t("destination", "destino"), ip.dst),
                    ("TTL", "\(ip.ttl)"),
                    (lang.t("protocol", "protocolo"), "6 (TCP)"),
                    (lang.t("length", "tamanho"), "\(Numbers.integer(20 + 20 + tcp.len, language: lang)) B"),
                ])
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        LabelText("TCP")
                        Spacer()
                        Picker(lang.t("Sequence numbers", "Números de sequência"), selection: $lab.absoluteSeq) {
                            Text(lang.t("Relative", "Relativos")).tag(false)
                            Text(lang.t("On wire", "No fio")).tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .controlSize(.small)
                        .fixedSize()
                        .help(lang.t(
                            "Relative to each side's ISN, or raw values as they appear on the wire",
                            "Relativos ao ISN de cada lado, ou como estão no cabeçalho"
                        ))
                    }
                    FieldRows(rows: [
                        (lang.t("ports", "portas"), "\(tcp.srcPort) → \(tcp.dstPort)"),
                        ("seq", number(relative: tcp.relSeq, raw: tcp.seq)),
                        ("ack", tcp.ack.map { number(relative: tcp.relAck, raw: $0) } ?? "—"),
                        (lang.t("window", "janela"), Numbers.integer(tcp.window, language: lang)),
                        (lang.t("data", "dados"), tcp.len == 0
                            ? lang.t("none", "nenhum")
                            : "\(Numbers.integer(tcp.len, language: lang)) B"),
                    ])
                    HStack(spacing: 6) {
                        ForEach(["SYN", "ACK", "FIN", "RST"], id: \.self) { flag in
                            let on = tcp.flags.contains(flag)
                            Text(flag)
                                .font(.caption.bold().monospaced())
                                .foregroundStyle(on ? Theme.text : Theme.secondary)
                                .padding(.horizontal, 7)
                                .frame(height: 20)
                                .background(on ? Theme.selection : .clear, in: Capsule())
                                .overlay(Capsule().strokeBorder(Theme.hairline))
                                .accessibilityLabel("\(flag) \(on ? lang.t("on", "ligada") : lang.t("off", "desligada"))")
                        }
                    }
                    if tcp.retransmit {
                        Label(
                            lang.t(
                                "Retransmission: this sequence range was sent before.",
                                "Retransmissão: o mesmo trecho já tinha saído antes."
                            ),
                            systemImage: "arrow.clockwise"
                        )
                            .font(.callout)
                            .foregroundStyle(SegmentPalette.retransmit)
                    }
                    if !tcp.preview.isEmpty {
                        Text("“\(tcp.preview)…”")
                            .font(.subheadline.monospaced())
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    private func number(relative: Int?, raw: UInt32) -> String {
        if !lab.absoluteSeq, let relative { return Numbers.integer(relative, language: lang) }
        return Numbers.integer(Int(raw), language: lang)
    }
}

/// Encapsulation strip: what rides inside what.
private struct Layers: View {
    @Environment(\.appLanguage) private var lang
    let frame: Frame

    var body: some View {
        HStack(spacing: 4) {
            layer("Ethernet", 14)
            if frame.arp != nil {
                layer("ARP", 28)
            } else if let tcp = frame.tcp {
                layer("IPv4", 20)
                layer("TCP", 20)
                if tcp.len > 0 { layer(lang.t("data", "dados"), tcp.len) }
            }
        }
    }

    private func layer(_ name: String, _ bytes: Int) -> some View {
        VStack(spacing: 2) {
            Text(name).font(.subheadline.weight(.semibold))
            Text("\(Numbers.integer(bytes, language: lang)) B").font(.caption.monospaced()).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 38)
        .card(radius: Theme.rowRadius)
        .accessibilityElement(children: .combine)
    }
}

private struct FieldGroup: View {
    let title: String
    let rows: [(String, String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabelText(title)
            FieldRows(rows: rows)
        }
    }
}

private struct FieldRows: View {
    let rows: [(String, String)]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
            ForEach(rows, id: \.0) { name, value in
                GridRow {
                    Text(name).font(.callout).foregroundStyle(Theme.secondary)
                        .frame(minWidth: 62, alignment: .leading)
                    Text(value).font(.subheadline.monospaced()).textSelection(.enabled)
                }
            }
        }
    }
}

/// r1's routing table, highlighting the longest matching route for the destination.
private struct RouteTable: View {
    @Environment(\.appLanguage) private var lang
    let topology: Topology
    let chosen: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabelText(lang.t("r1 routing table", "Tabela de r1"))
            VStack(spacing: 2) {
                ForEach(topology.routes, id: \.self) { route in
                    let name = "\(route.prefix)/\(route.length)"
                    let iface = topology.iface(route.iface, of: "r1")?.name ?? "?"
                    HStack {
                        Text(name).frame(width: 118, alignment: .leading)
                        Text(iface).frame(width: 40, alignment: .leading)
                        Text(route.nextHop ?? lang.t("direct", "direto")).foregroundStyle(Theme.secondary)
                        Spacer(minLength: 0)
                    }
                    .font(.subheadline.monospaced())
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(name == chosen ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous))
                    .overlay(alignment: .leading) {
                        if name == chosen { Capsule().fill(Theme.link).frame(width: 3, height: 12).offset(x: -1) }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(name == chosen ? .isSelected : [])
                }
            }
            Text(lang.t(
                "In insertion order. Longest prefix wins, not the first matching entry.",
                "Na ordem em que foram cadastradas. Ganha o prefixo mais longo, não a primeira que casa."
            ))
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ConnectionsSection: View {
    @Environment(NetworkLab.self) private var lab
    @Environment(\.appLanguage) private var lang

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabelText(lang.t("Connections", "Conexões"))
            if lab.connections.isEmpty {
                Text(lang.t("No open connections yet.", "Nenhuma conexão aberta ainda."))
                    .font(.callout)
                    .foregroundStyle(Theme.secondary)
            }
            ForEach(lab.connections, id: \.local) { conn in
                ConnectionCard(conn: conn, clock: lab.clock, senderMine: lab.isMine("TCPSender"), receiverMine: lab.isMine("TCPReceiver"))
            }
        }
    }
}

private struct ConnectionCard: View {
    @Environment(\.appLanguage) private var lang
    let conn: ConnectionState
    let clock: Int
    let senderMine: Bool
    let receiverMine: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(conn.node).font(.headline)
                Text(conn.role == "client" ? lang.t("client", "cliente") : lang.t("server", "servidor"))
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                Spacer()
                Pill(text: conn.state, color: stateColor)
            }
            Text("\(conn.local) ↔ \(conn.remote)")
                .font(.caption.monospaced())
                .foregroundStyle(Theme.secondary)
            HStack(alignment: .top, spacing: 16) {
                column(lang.t("Sender", "Emissor"), mine: senderMine, [
                    (lang.t("in flight", "em voo"), Numbers.integer(conn.sender.inFlight, language: lang)),
                    (lang.t("retx", "retransm."), "\(conn.sender.retransmissions)"),
                    ("RTO", conn.sender.timer.map { Numbers.ms(Int($0.rto), language: lang) } ?? "—"),
                    ("timer", Numbers.timer(conn.sender.timer, at: clock, language: lang)),
                ])
                column(lang.t("Receiver", "Receptor"), mine: receiverMine, [
                    ("ack", conn.receiver.ackno.map { Numbers.integer($0, language: lang) } ?? "—"),
                    (lang.t("window", "janela"), Numbers.integer(conn.receiver.window, language: lang)),
                    (lang.t("pending", "pendente"), "\(Numbers.integer(conn.receiver.pending, language: lang)) B"),
                    (lang.t("delivered", "entregue"), "\(Numbers.integer(conn.receiver.pushed, language: lang)) B"),
                ])
            }
        }
        .padding(12)
        .card(radius: Theme.innerRadius)
    }

    private func column(_ title: String, mine: Bool, _ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                LabelText(title)
                Text(mine ? lang.t("yours", "sua") : lang.t("reference", "referência"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(mine ? Theme.link : Theme.secondary)
                    .help(mine ? lang.t("Running your piece", "Roda a sua peça") : lang.t("Running reference piece", "Roda a peça de referência"))
            }
            ForEach(rows, id: \.0) { name, value in
                HStack(spacing: 6) {
                    Text(name).foregroundStyle(Theme.secondary)
                    Spacer(minLength: 4)
                    Text(value).font(.subheadline.monospaced()).lineLimit(1).fixedSize()
                }
                .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var stateColor: Color {
        switch conn.state {
        case "ESTABLISHED": Theme.pass
        case "CLOSED": Theme.secondary
        case "ABORTED", "ABORTADA": Theme.fail
        default: Theme.warn
        }
    }
}
