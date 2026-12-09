import Foundation

/// A família de um quadro, que decide a cor dele na tela.
public enum FrameTag: String, Hashable, Sendable {
    case arp, syn, ack, data, fin, rst
}

/// Texto de um evento em português, para a lista, a narração e o inspector.
public struct EventText: Hashable, Sendable {
    /// Quem para quem: "ana → r1", "ana → todos da LAN", "em bia".
    public let route: String
    public let title: String
    public let detail: String
}

extension Frame {
    public var tag: FrameTag {
        if arp != nil { return .arp }
        switch tcp?.kind {
        case .syn, .synack: return .syn
        case .data: return .data
        case .fin: return .fin
        case .rst: return .rst
        case .ack, nil: return .ack
        }
    }

    /// "ARP ?", "SYN+ACK", "DATA 1001 ↻", "ACK 3002".
    public var label: String {
        if let arp { return arp.op == "request" ? "ARP ?" : "ARP" }
        guard let tcp else { return type }
        let base: String
        switch tcp.kind {
        case .syn: base = "SYN"
        case .synack: base = "SYN+ACK"
        case .data: base = "DATA \(tcp.relSeq.map(String.init) ?? "?")" + (tcp.flags.contains("FIN") ? " + FIN" : "")
        case .ack: base = "ACK \(tcp.relAck.map(String.init) ?? "?")"
        case .fin: base = "FIN"
        case .rst: base = "RST"
        }
        return tcp.retransmit ? base + " ↻" : base
    }
}

extension Simulation {
    public func text(for event: NetEvent) -> EventText {
        let node = event.node ?? ""
        let frame = event.frame.map { frames[$0] }
        switch event.kind {
        case .app:
            return EventText(route: node, title: "\(node) \(event.text ?? "")", detail: "")
        case .crash:
            let place = crash?.at.map { " (\($0.file).ts, linha \($0.line))" } ?? ""
            return EventText(route: node, title: "A simulação parou" + place, detail: crash?.message ?? "")
        case .send:
            guard let frame else { break }
            return EventText(route: sendRoute(event, frame), title: sendTitle(node, frame), detail: sendDetail(event, frame))
        case .arrive:
            guard let frame else { break }
            return arriveText(event, frame)
        case .drop:
            guard let frame else { break }
            let reason = event.reason == "perda no enlace"
                ? "O cenário derruba este quadro. Quem mandou não recebe aviso nenhum."
                : "Não há ninguém do outro lado do enlace \(event.link ?? "") para receber."
            return EventText(route: "no enlace \(event.link ?? "")", title: "\(frame.label) se perde", detail: reason)
        }
        return EventText(route: node, title: event.kind.rawValue, detail: "")
    }

    private func sendRoute(_ event: NetEvent, _ frame: Frame) -> String {
        let from = event.node ?? ""
        if frame.dst == "ff:ff:ff:ff:ff:ff" { return "\(from) → todos da \(event.link?.uppercased() ?? "")" }
        return "\(from) → \(topology.owner(ofMAC: frame.dst)?.name ?? event.link ?? "?")"
    }

    private func sendTitle(_ node: String, _ frame: Frame) -> String {
        if let arp = frame.arp {
            return arp.op == "request"
                ? "\(node) pergunta quem é \(arp.targetIp)"
                : "\(node) responde: \(arp.senderIp) está em \(arp.senderMac)"
        }
        guard let tcp = frame.tcp, let ip = frame.ip else { return "\(node) envia \(frame.label)" }
        if topology.node(node)?.kind == "router" { return "\(node) encaminha \(frame.label) para \(ip.dst)" }
        return tcp.retransmit ? "\(node) reenvia \(frame.label)" : "\(node) envia \(frame.label)"
    }

    private func sendDetail(_ event: NetEvent, _ frame: Frame) -> String {
        let node = event.node ?? ""
        if let arp = frame.arp {
            return arp.op == "request"
                ? "Pedido ARP para toda a LAN. O datagrama espera na fila da interface até a resposta chegar."
                : "A resposta vai direto para \(arp.targetIp). Quem perguntou guarda o par IP e MAC por 30 s."
        }
        guard let tcp = frame.tcp, let ip = frame.ip else { return "" }
        if topology.node(node)?.kind == "router" {
            let iface = event.iface.flatMap { topology.iface($0, of: node)?.name } ?? "?"
            return "Sai pela \(iface) com TTL \(ip.ttl)."
        }
        var parts = ["seq \(tcp.relSeq.map(String.init) ?? "?")"]
        if let ack = tcp.relAck { parts.append("ack \(ack)") }
        parts.append("janela \(tcp.window.formatted(.number.locale(Locale(identifier: "pt_BR"))))")
        if tcp.len > 0 { parts.append("\(tcp.len) B") }
        let summary = parts.joined(separator: " · ")
        return tcp.retransmit
            ? "O temporizador venceu antes de chegar um ack que cobrisse este segmento. " + summary
            : summary
    }

    private func arriveText(_ event: NetEvent, _ frame: Frame) -> EventText {
        let node = event.node ?? ""
        let route = "em \(node)"
        if event.ignored == true {
            return EventText(route: route, title: "\(node) ignora \(frame.label)",
                             detail: "O quadro é para \(frame.dst), não para a interface de \(node).")
        }
        guard let expected = event.expectedRoute else {
            return EventText(route: route, title: "\(frame.label) chega a \(node)", detail: "")
        }
        let detail: String
        if let drop = expected.drop {
            detail = "Pela tabela, o certo é descartar: \(drop)."
        } else {
            let iface = expected.iface.flatMap { topology.iface($0, of: node)?.name } ?? "?"
            detail = "A rota mais específica é \(expected.route ?? "?"): sai pela \(iface), próximo salto \(expected.nextHop ?? "?")."
        }
        return EventText(route: route, title: "\(frame.label) chega a \(node)", detail: detail)
    }
}
