import SwiftUI
import TCPCore

/// O painel da direita: o quadro do passo (camada por camada), a tabela de r1 quando ele
/// decide uma rota, e o estado de cada conexão.
struct NetworkInspector: View {
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let frame = lab.frame {
                    FrameSection(frame: frame)
                } else if lab.event != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        LabelText("Quadro")
                        Text("Este passo não põe nada no fio.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                if let expected = lab.event?.expectedRoute, let topology = lab.simulation?.topology {
                    RouteTable(topology: topology, chosen: expected.route)
                }
                ConnectionsSection()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct FrameSection: View {
    @Environment(NetworkLab.self) private var lab
    let frame: Frame

    var body: some View {
        @Bindable var lab = lab
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                LabelText("Quadro")
                Spacer()
                if lab.pickedFrame != nil {
                    Button("Voltar ao passo") { lab.pickedFrame = nil }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
            }
            Text(frame.label)
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundStyle(Color(hex: 0x0C1020))
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(SegmentPalette.color(frame.tag), in: Capsule())

            Layers(frame: frame)

            FieldGroup(title: "Ethernet", rows: [
                ("origem", frame.src),
                ("destino", frame.dst == "ff:ff:ff:ff:ff:ff" ? "ff:ff:ff:ff:ff:ff (todos)" : frame.dst),
                ("tipo", frame.arp != nil ? "0x0806 ARP" : "0x0800 IPv4"),
            ])
            if let arp = frame.arp {
                FieldGroup(title: "ARP", rows: [
                    ("operação", arp.op == "request" ? "pedido (1)" : "resposta (2)"),
                    ("MAC de quem manda", arp.senderMac),
                    ("IP de quem manda", arp.senderIp),
                    ("MAC procurado", arp.targetMac),
                    ("IP procurado", arp.targetIp),
                ])
            }
            if let ip = frame.ip, let tcp = frame.tcp {
                FieldGroup(title: "IPv4", rows: [
                    ("origem", ip.src),
                    ("destino", ip.dst),
                    ("TTL", "\(ip.ttl)"),
                    ("protocolo", "6 (TCP)"),
                    ("tamanho", "\(20 + 20 + tcp.len) B"),
                ])
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        LabelText("TCP")
                        Spacer()
                        Picker("Números de sequência", selection: $lab.absoluteSeq) {
                            Text("Relativos").tag(false)
                            Text("No fio").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .controlSize(.small)
                        .fixedSize()
                        .help("Relativos ao ISN de cada lado, ou como estão no cabeçalho")
                    }
                    FieldRows(rows: [
                        ("portas", "\(tcp.srcPort) → \(tcp.dstPort)"),
                        ("seq", number(relative: tcp.relSeq, raw: tcp.seq)),
                        ("ack", tcp.ack == nil ? "—" : number(relative: tcp.relAck, raw: tcp.ack!)),
                        ("janela", Numbers.integer(tcp.window)),
                        ("dados", tcp.len == 0 ? "nenhum" : "\(Numbers.integer(tcp.len)) B"),
                    ])
                    HStack(spacing: 6) {
                        ForEach(["SYN", "ACK", "FIN", "RST"], id: \.self) { flag in
                            let on = tcp.flags.contains(flag)
                            Text(flag)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(on ? Theme.text : Theme.tertiary)
                                .padding(.horizontal, 7)
                                .frame(height: 20)
                                .background(on ? Theme.selection : .clear, in: Capsule())
                                .overlay(Capsule().strokeBorder(Theme.hairline))
                        }
                    }
                    if tcp.retransmit {
                        Label("Retransmissão: o mesmo trecho já tinha saído antes.", systemImage: "arrow.clockwise")
                            .font(.system(size: 11.5))
                            .foregroundStyle(SegmentPalette.retransmit)
                    }
                    if !tcp.preview.isEmpty {
                        Text("“\(tcp.preview)…”")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    /// Com o ISN de ana a 500 do fim, o seq relativo 1001 aparece como 501 no fio.
    private func number(relative: Int?, raw: UInt32) -> String {
        if lab.absoluteSeq || relative == nil { return Numbers.integer(Int(raw)) }
        return Numbers.integer(relative!)
    }
}

/// A faixa de encapsulamento: o que vai dentro do quê.
private struct Layers: View {
    let frame: Frame

    var body: some View {
        HStack(spacing: 4) {
            layer("Ethernet", 14)
            if frame.arp != nil {
                layer("ARP", 28)
            } else if let tcp = frame.tcp {
                layer("IPv4", 20)
                layer("TCP", 20)
                if tcp.len > 0 { layer("dados", tcp.len) }
            }
        }
    }

    private func layer(_ name: String, _ bytes: Int) -> some View {
        VStack(spacing: 2) {
            Text(name).font(.system(size: 11, weight: .semibold))
            Text("\(Numbers.integer(bytes)) B").font(.system(size: 9.5, design: .monospaced)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 38)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.hairline))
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
                    Text(name).font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                    Text(value).font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled)
                }
            }
        }
    }
}

/// A tabela de r1, com a rota mais específica para o destino marcada.
private struct RouteTable: View {
    let topology: Topology
    let chosen: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabelText("Tabela de r1")
            VStack(spacing: 2) {
                ForEach(topology.routes, id: \.self) { route in
                    let name = "\(route.prefix)/\(route.length)"
                    let iface = topology.iface(route.iface, of: "r1")?.name ?? "?"
                    HStack {
                        Text(name).frame(width: 118, alignment: .leading)
                        Text(iface).frame(width: 40, alignment: .leading)
                        Text(route.nextHop ?? "direto").foregroundStyle(Theme.secondary)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(name == chosen ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(alignment: .leading) {
                        if name == chosen { Capsule().fill(Theme.link).frame(width: 3, height: 12).offset(x: -1) }
                    }
                }
            }
            Text("Na ordem em que foram cadastradas. Ganha o prefixo mais longo, não a primeira que casa.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ConnectionsSection: View {
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabelText("Conexões")
            if lab.connections.isEmpty {
                Text("Nenhuma conexão aberta ainda.").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            ForEach(lab.connections, id: \.local) { conn in
                ConnectionCard(conn: conn, clock: lab.clock, senderMine: lab.isMine("TCPSender"), receiverMine: lab.isMine("TCPReceiver"))
            }
        }
    }
}

private struct ConnectionCard: View {
    let conn: ConnectionState
    let clock: Int
    /// Quem roda cada lado: a peça do aluno ou a de referência.
    let senderMine: Bool
    let receiverMine: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(conn.node).font(.system(size: 13, weight: .bold))
                Text(conn.role == "client" ? "cliente" : "servidor").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                Spacer()
                Text(conn.state)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(stateColor)
                    .padding(.horizontal, 7)
                    .frame(height: 18)
                    .glassEffect(.regular.tint(stateColor.opacity(0.18)), in: .capsule)
            }
            Text("\(conn.local) ↔ \(conn.remote)")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.tertiary)
            HStack(alignment: .top, spacing: 16) {
                column("Emissor", mine: senderMine, [
                    ("em voo", Numbers.integer(conn.sender.inFlight)),
                    ("retransm.", "\(conn.sender.retransmissions)"),
                    ("RTO", conn.sender.timer.map { Numbers.ms(Int($0.rto)) } ?? "—"),
                    ("timer", timerText),
                ])
                column("Receptor", mine: receiverMine, [
                    ("ack", conn.receiver.ackno.map(Numbers.integer) ?? "—"),
                    ("janela", Numbers.integer(conn.receiver.window)),
                    ("pendente", "\(Numbers.integer(conn.receiver.pending)) B"),
                    ("entregue", "\(Numbers.integer(conn.receiver.pushed)) B"),
                ])
            }
        }
        .padding(12)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous).strokeBorder(Theme.hairline))
    }

    private func column(_ title: String, mine: Bool, _ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                LabelText(title, color: Theme.tertiary)
                Text(mine ? "sua" : "referência")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(mine ? Theme.link : Theme.tertiary)
                    .help(mine ? "Roda a sua peça" : "Roda a peça de referência")
            }
            ForEach(rows, id: \.0) { name, value in
                HStack(spacing: 6) {
                    Text(name).foregroundStyle(Theme.secondary)
                    Spacer(minLength: 4)
                    Text(value).font(.system(size: 11, design: .monospaced)).lineLimit(1).fixedSize()
                }
                .font(.system(size: 11))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Quanto falta para o temporizador de retransmissão vencer.
    private var timerText: String {
        guard let timer = conn.sender.timer else { return "—" }
        guard let deadline = timer.deadline else { return "parado" }
        return Numbers.ms(max(0, Int(deadline) - clock))
    }

    private var stateColor: Color {
        switch conn.state {
        case "ESTABLISHED": Theme.pass
        case "CLOSED": Theme.secondary
        case "ABORTADA": Theme.fail
        default: Theme.warn
        }
    }
}
