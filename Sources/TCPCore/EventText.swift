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

extension ARPHeader {
    public var isRequest: Bool { op == "request" }
}

extension Frame {
    public static let broadcastMAC = "ff:ff:ff:ff:ff:ff"

    public var isBroadcast: Bool { dst == Self.broadcastMAC }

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
        if let arp { return arp.isRequest ? "ARP ?" : "ARP" }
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

    /// Como o quadro aparece numa frase: "pedido ARP chega a bia", e não "ARP ? chega a bia".
    public var phraseName: String {
        if let arp { return arp.isRequest ? "pedido ARP" : "resposta ARP" }
        return label
    }

    /// O tipo do quadro em uma palavra, para a lista de eventos: "ARP", "SYN+ACK", "dados".
    /// Um segmento de dados também leva a flag ACK, mas o que importa nele são os dados.
    public var kindName: String {
        if arp != nil { return "ARP" }
        guard let tcp else { return type }
        switch tcp.kind {
        case .syn: return "SYN"
        case .synack: return "SYN+ACK"
        case .data: return tcp.flags.contains("FIN") ? "dados+FIN" : "dados"
        case .ack: return "ACK"
        case .fin: return "FIN"
        case .rst: return "RST"
        }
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
            return EventText(route: "no enlace \(event.link ?? "")", title: "\(frame.phraseName) se perde", detail: reason)
        }
        return EventText(route: node, title: event.kind.rawValue, detail: "")
    }

    /// Quem recebe um broadcast: "todos da LAN" no enlace compartilhado; num enlace ponto a
    /// ponto, como o de r1 até web, o nome do enlace.
    private func everyone(on link: String?) -> String {
        guard let link else { return "todos do enlace" }
        return topology.nodes(on: link).count > 2 ? "todos da \(link.uppercased())" : "todos do enlace \(link)"
    }

    private func sendRoute(_ event: NetEvent, _ frame: Frame) -> String {
        let from = event.node ?? ""
        if frame.isBroadcast { return "\(from) → \(everyone(on: event.link))" }
        return "\(from) → \(topology.owner(ofMAC: frame.dst)?.name ?? event.link ?? "?")"
    }

    private func sendTitle(_ node: String, _ frame: Frame) -> String {
        if let arp = frame.arp {
            return arp.isRequest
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
            return arp.isRequest
                ? "Pedido ARP para \(everyone(on: event.link)). O datagrama espera na fila da interface até a resposta chegar."
                : "A resposta vai direto para \(arp.targetIp). Quem perguntou guarda o par IP e MAC por 30 s."
        }
        guard let tcp = frame.tcp, let ip = frame.ip else { return "" }
        if topology.node(node)?.kind == "router" {
            let iface = event.iface.flatMap { topology.iface($0, of: node)?.name } ?? "?"
            return "Sai pela \(iface) com TTL \(ip.ttl)."
        }
        let seq = "seq \(tcp.relSeq.map(String.init) ?? "?")"
        let ack = tcp.relAck.map { "ack \($0)" }
        let window = "janela \(Self.integer(tcp.window))"
        // Num segmento de dados o ack vai de carona: vem por último.
        let parts = tcp.kind == .data
            ? ["dados \(Self.integer(tcp.len)) bytes", seq, window, ack]
            : [seq, ack, window]
        let summary = parts.compactMap(\.self).joined(separator: " · ")
        return tcp.retransmit
            ? "O temporizador venceu antes de chegar um ack que cobrisse este segmento. " + summary
            : summary
    }

    private func arriveText(_ event: NetEvent, _ frame: Frame) -> EventText {
        let node = event.node ?? ""
        let route = "em \(node)"
        if event.ignored == true {
            return EventText(route: route, title: "\(node) ignora \(frame.phraseName)",
                             detail: "O quadro é para \(frame.dst), não para a interface de \(node).")
        }
        guard let expected = event.expectedRoute else {
            return EventText(route: route, title: "\(frame.phraseName) chega a \(node)", detail: "")
        }
        let detail: String
        if let drop = expected.drop {
            detail = "Pela tabela, o certo é descartar: \(drop)."
        } else {
            let iface = expected.iface.flatMap { topology.iface($0, of: node)?.name } ?? "?"
            detail = "A rota mais específica é \(expected.route ?? "?"): sai pela \(iface), próximo salto \(expected.nextHop ?? "?")."
        }
        return EventText(route: route, title: "\(frame.phraseName) chega a \(node)", detail: detail)
    }

    /// Número em pt-BR: 64.000.
    private static func integer(_ n: Int) -> String {
        n.formatted(.number.locale(Locale(identifier: "pt_BR")))
    }
}
