import Foundation

/// Frame family, which decides its color on screen.
public enum FrameTag: String, Hashable, Sendable {
    case arp, syn, ack, data, fin, rst
}

/// Localized text for an event, used in the event list, narration, and inspector.
public struct EventText: Hashable, Sendable {
    /// From whom to whom: "ana → r1", "ana → everyone on LAN", "at bia".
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

    /// How the frame appears in a sentence: "ARP request arrives at bia", rather than "ARP ? arrives at bia".
    public func phraseName(language: AppLanguage = .en) -> String {
        if let arp {
            return arp.isRequest
                ? language.t("ARP request", "pedido ARP")
                : language.t("ARP reply", "resposta ARP")
        }
        return label
    }

    public var phraseName: String { phraseName(language: .en) }

    /// Short frame type for the event list: "ARP", "SYN+ACK", "data" / "dados".
    /// A data segment also carries the ACK flag, but what matters in it is the data.
    public func kindName(language: AppLanguage = .en) -> String {
        if arp != nil { return "ARP" }
        guard let tcp else { return type }
        switch tcp.kind {
        case .syn: return "SYN"
        case .synack: return "SYN+ACK"
        case .data:
            return tcp.flags.contains("FIN")
                ? language.t("data+FIN", "dados+FIN")
                : language.t("data", "dados")
        case .ack: return "ACK"
        case .fin: return "FIN"
        case .rst: return "RST"
        }
    }

    public var kindName: String { kindName(language: .en) }
}

extension Simulation {
    public func text(for event: NetEvent, language: AppLanguage = .en) -> EventText {
        let node = event.node ?? ""
        let frame = event.frame.map { frames[$0] }
        switch event.kind {
        case .app:
            return EventText(route: node, title: "\(node) \(event.text ?? "")", detail: "")
        case .crash:
            let place = crash?.at.map {
                language.t(" (\($0.file).ts, line \($0.line))", " (\($0.file).ts, linha \($0.line))")
            } ?? ""
            return EventText(
                route: node,
                title: language.t("Simulation stopped", "A simulação parou") + place,
                detail: crash?.message ?? ""
            )
        case .send:
            guard let frame else { break }
            return EventText(
                route: sendRoute(event, frame, language: language),
                title: sendTitle(node, frame, language: language),
                detail: sendDetail(event, frame, language: language)
            )
        case .arrive:
            guard let frame else { break }
            return arriveText(event, frame, language: language)
        case .drop:
            guard let frame else { break }
            let isLinkLoss = event.reason == "link loss" || event.reason == "perda no enlace"
            let reason = isLinkLoss
                ? language.t(
                    "The scenario drops this frame. The sender receives no notice.",
                    "O cenário derruba este quadro. Quem mandou não recebe aviso nenhum."
                )
                : language.t(
                    "There is no one on the other side of link \(event.link ?? "") to receive it.",
                    "Não há ninguém do outro lado do enlace \(event.link ?? "") para receber."
                )
            return EventText(
                route: language.t("on link \(event.link ?? "")", "no enlace \(event.link ?? "")"),
                title: language.t(
                    "\(frame.phraseName(language: language)) is lost",
                    "\(frame.phraseName(language: language)) se perde"
                ),
                detail: reason
            )
        }
        return EventText(route: node, title: event.kind.rawValue, detail: "")
    }

    /// Who receives a broadcast: "everyone on LAN" on a shared link; on a point-to-point link,
    /// such as r1 to web, the link name.
    private func everyone(on link: String?, language: AppLanguage) -> String {
        guard let link else { return language.t("everyone on the link", "todos do enlace") }
        return topology.nodes(on: link).count > 2
            ? language.t("everyone on \(link.uppercased())", "todos da \(link.uppercased())")
            : language.t("everyone on link \(link)", "todos do enlace \(link)")
    }

    private func sendRoute(_ event: NetEvent, _ frame: Frame, language: AppLanguage) -> String {
        let from = event.node ?? ""
        if frame.isBroadcast { return "\(from) → \(everyone(on: event.link, language: language))" }
        return "\(from) → \(topology.owner(ofMAC: frame.dst)?.name ?? event.link ?? "?")"
    }

    private func sendTitle(_ node: String, _ frame: Frame, language: AppLanguage) -> String {
        if let arp = frame.arp {
            return arp.isRequest
                ? language.t("\(node) asks who has \(arp.targetIp)", "\(node) pergunta quem é \(arp.targetIp)")
                : language.t(
                    "\(node) replies: \(arp.senderIp) is at \(arp.senderMac)",
                    "\(node) responde: \(arp.senderIp) está em \(arp.senderMac)"
                )
        }
        guard let tcp = frame.tcp, let ip = frame.ip else {
            return language.t("\(node) sends \(frame.label)", "\(node) envia \(frame.label)")
        }
        if topology.node(node)?.kind == "router" {
            return language.t(
                "\(node) forwards \(frame.label) to \(ip.dst)",
                "\(node) encaminha \(frame.label) para \(ip.dst)"
            )
        }
        return tcp.retransmit
            ? language.t("\(node) retransmits \(frame.label)", "\(node) reenvia \(frame.label)")
            : language.t("\(node) sends \(frame.label)", "\(node) envia \(frame.label)")
    }

    private func sendDetail(_ event: NetEvent, _ frame: Frame, language: AppLanguage) -> String {
        let node = event.node ?? ""
        if let arp = frame.arp {
            let target = everyone(on: event.link, language: language)
            return arp.isRequest
                ? language.t(
                    "ARP request to \(target). The datagram waits in the interface queue until the reply arrives.",
                    "Pedido ARP para \(target). O datagrama espera na fila da interface até a resposta chegar."
                )
                : language.t(
                    "The reply goes straight to \(arp.targetIp). The requester caches the IP-to-MAC mapping for 30 s.",
                    "A resposta vai direto para \(arp.targetIp). Quem perguntou guarda o par IP e MAC por 30 s."
                )
        }
        guard let tcp = frame.tcp, let ip = frame.ip else { return "" }
        if topology.node(node)?.kind == "router" {
            let iface = event.iface.flatMap { topology.iface($0, of: node)?.name } ?? "?"
            return language.t("Exits via \(iface) with TTL \(ip.ttl).", "Sai pela \(iface) com TTL \(ip.ttl).")
        }
        let seq = "seq \(tcp.relSeq.map(String.init) ?? "?")"
        let ack = tcp.relAck.map { "ack \($0)" }
        let window = language.t(
            "window \(Self.integer(tcp.window, language: language))",
            "janela \(Self.integer(tcp.window, language: language))"
        )
        // On a data segment, ack piggybacks last.
        let dataLabel = language.t(
            "data \(Self.integer(tcp.len, language: language)) bytes",
            "dados \(Self.integer(tcp.len, language: language)) bytes"
        )
        let parts = tcp.kind == .data
            ? [dataLabel, seq, window, ack]
            : [seq, ack, window]
        let summary = parts.compactMap(\.self).joined(separator: " · ")
        return tcp.retransmit
            ? language.t(
                "The timer expired before an ack covering this segment arrived. ",
                "O temporizador venceu antes de chegar um ack que cobrisse este segmento. "
            ) + summary
            : summary
    }

    private func arriveText(_ event: NetEvent, _ frame: Frame, language: AppLanguage) -> EventText {
        let node = event.node ?? ""
        let route = language.t("at \(node)", "em \(node)")
        let name = frame.phraseName(language: language)
        if event.ignored == true {
            return EventText(
                route: route,
                title: language.t("\(node) ignores \(name)", "\(node) ignora \(name)"),
                detail: language.t(
                    "This frame is addressed to \(frame.dst), not \(node)'s interface.",
                    "O quadro é para \(frame.dst), não para a interface de \(node)."
                )
            )
        }
        let arrivedTitle = language.t("\(name) arrives at \(node)", "\(name) chega a \(node)")
        guard let expected = event.expectedRoute else {
            return EventText(route: route, title: arrivedTitle, detail: "")
        }
        let detail: String
        if let drop = expected.drop {
            detail = language.t(
                "By the routing table, the right action is to drop: \(drop).",
                "Pela tabela, o certo é descartar: \(drop)."
            )
        } else {
            let iface = expected.iface.flatMap { topology.iface($0, of: node)?.name } ?? "?"
            detail = language.t(
                "Longest matching route is \(expected.route ?? "?"): exits via \(iface), next hop \(expected.nextHop ?? "?").",
                "A rota mais específica é \(expected.route ?? "?"): sai pela \(iface), próximo salto \(expected.nextHop ?? "?")."
            )
        }
        return EventText(route: route, title: arrivedTitle, detail: detail)
    }

    private static func integer(_ n: Int, language: AppLanguage) -> String {
        n.formatted(.number.locale(language.locale))
    }
}
