import SwiftUI
import TCPCore

/// O palco: os nós da rede de bolso, os enlaces e os quadros no fio no passo atual.
struct TopologyView: View {
    @Environment(NetworkLab.self) private var lab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ShrinkToFit(minWidth: StageLayout.minWidth) { stage }
        .overlay {
            if lab.loading { ProgressView("Rodando a simulação…") }
        }
        .stage()
    }

    private var stage: some View {
        GeometryReader { geo in
            let layout = StageLayout(size: geo.size)
            let topology = lab.simulation?.topology
            let labels = layout.wireLabels(topology)
            ZStack(alignment: .topLeading) {
                Wires(layout: layout, labels: labels)
                Internet(address: topology?.routes.first { $0.length == 0 }?.nextHop)
                    .position(layout.internet)
                ForEach(StageLayout.nodeNames, id: \.self) { name in
                    let node = topology?.node(name)
                    NodeCard(name: name, node: node, status: status(of: name, node: node), active: lab.event?.node == name)
                        .position(layout.point(name))
                }
                ForEach(placed(layout, labels: labels)) { item in
                    PacketChip(packet: item.packet, frame: item.frame, picked: lab.pickedFrame == item.packet.flight.frame) {
                        lab.pickedFrame = item.packet.flight.frame
                    }
                    .position(item.point)
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
            }
            .opacity(lab.loading ? 0.4 : 1)
            .animation(reduceMotion ? nil : .easeInOut(duration: lab.stepAnimationDuration), value: lab.step)
        }
    }

    /// O que aparece embaixo do endereço: o papel do roteador, ou o estado das conexões do nó.
    private func status(of name: String, node: Topology.Node?) -> String? {
        if let node, node.kind == "router" { return "roteador · \(node.ifaces.count) interfaces" }
        let states = lab.connections.filter { $0.node == name }.map(\.state)
        return states.isEmpty ? nil : states.joined(separator: " · ")
    }

    private struct Placed: Identifiable {
        let packet: Playback.Packet
        let frame: Frame?
        let point: CGPoint
        var id: Int { packet.id }
    }

    /// Cada quadro no fio, num lugar em que dá para ler: sem cobrir um cartão, o rótulo de um
    /// enlace ou outro quadro. As cópias de um quadro que o hub ainda não separou aparecem uma
    /// vez só.
    private func placed(_ layout: StageLayout, labels: [StageLayout.WireLabel]) -> [Placed] {
        var taken = layout.obstacles(labels: labels)
        var copies: [(frame: Int, at: CGPoint)] = []
        return lab.packets.compactMap { packet in
            let id = packet.flight.frame
            let origin = layout.position(of: packet.flight, at: packet.progress)
            if copies.contains(where: { $0.frame == id && hypot($0.at.x - origin.x, $0.at.y - origin.y) < 1 }) {
                return nil
            }
            copies.append((id, origin))
            let frame = lab.simulation?.frames[id]
            let size = FrameChip.size(text: frame?.label ?? "?", lost: packet.vanishing)
            let spot = layout.freeSpot(for: size, near: origin, avoiding: taken)
            taken.append(spot)
            return Placed(packet: packet, frame: frame, point: CGPoint(x: spot.midX, y: spot.midY))
        }
    }
}

/// Onde cada coisa fica no palco, em frações do tamanho, e o caminho de cada quadro.
struct StageLayout {
    static let nodeNames = ["ana", "bia", "r1", "web"]
    static let cardSize = CGSize(width: 164, height: 66)
    /// Abaixo desta largura os três cartões de uma linha não cabem com os fios entre eles.
    static let minWidth: CGFloat = 660
    static let internetSize = CGSize(width: 180, height: 52)
    static let wireLabelSize: CGFloat = 10
    /// A barra de reprodução flutua sobre esta faixa de baixo do palco.
    static let playerBarHeight: CGFloat = 60

    struct WireLabel: Identifiable {
        let link: String
        let text: String
        let point: CGPoint
        var id: String { link }
    }

    let size: CGSize

    private func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x * size.width, y: y * size.height)
    }

    func point(_ node: String) -> CGPoint {
        switch node {
        case "ana": CGPoint(x: leftColumn, y: 0.2 * size.height)
        case "bia": CGPoint(x: leftColumn, y: 0.66 * size.height)
        case "r1": at(0.5, 0.43)
        case "web": CGPoint(x: min(0.87 * size.width, size.width - Self.cardSize.width / 2 - Self.edge), y: 0.43 * size.height)
        default: internet
        }
    }

    /// Os cartões das pontas nunca encostam na borda do palco.
    private static let edge: CGFloat = 12
    private var leftColumn: CGFloat { max(0.12 * size.width, Self.cardSize.width / 2 + Self.edge) }

    /// O meio da LAN, onde os cabos de ana, bia e r1 se encontram.
    var hub: CGPoint { at(0.31, 0.43) }
    /// A ponta do enlace do provedor, onde ninguém responde.
    var internet: CGPoint { at(0.7, 0.72) }

    /// O nome e o atraso de cada enlace, ao lado do cabo.
    func wireLabels(_ topology: Topology?) -> [WireLabel] {
        let r1 = point("r1"), web = point("web")
        let spots = [
            ("lan", CGPoint(x: hub.x, y: hub.y + 18)),
            ("wan", CGPoint(x: (r1.x + web.x) / 2, y: web.y - 14)),
            ("isp", CGPoint(x: (r1.x + internet.x) / 2 + 34, y: (r1.y + internet.y) / 2)),
        ]
        return spots.map { link, point in
            let latency = topology?.links.first { $0.name == link }?.latency
            return WireLabel(link: link, text: latency.map { "\(link) · \($0) ms" } ?? link, point: point)
        }
    }

    /// O que um quadro não pode cobrir: os cartões, a nuvem do provedor e os rótulos dos enlaces.
    func obstacles(labels: [WireLabel]) -> [CGRect] {
        let cards = Self.nodeNames.map { CGRect(center: point($0), size: Self.cardSize) }
        let texts = labels.map { label in
            CGRect(center: label.point, size: CGSize(width: Self.textWidth(label.text, size: Self.wireLabelSize) + 4, height: 14))
        }
        return cards + [CGRect(center: internet, size: Self.internetSize)] + texts
    }

    /// O lugar livre mais perto de `origin` para um retângulo do tamanho dado, dentro do palco e
    /// acima da barra de reprodução. Sem nenhum livre, fica em `origin` mesmo.
    func freeSpot(for chip: CGSize, near origin: CGPoint, avoiding taken: [CGRect]) -> CGRect {
        let bounds = CGRect(origin: .zero, size: size)
            .insetBy(dx: 4, dy: 4)
            .divided(atDistance: Self.playerBarHeight, from: .maxYEdge).remainder
        let start = CGRect(center: origin, size: chip)
        for nudge in Self.nudges {
            let spot = start.offsetBy(dx: nudge.dx, dy: nudge.dy)
            if bounds.contains(spot), !taken.contains(where: { $0.insetBy(dx: -2, dy: -2).intersects(spot) }) {
                return spot
            }
        }
        return start
    }

    /// Os deslocamentos que `freeSpot` tenta, do mais curto ao mais longo. Um rótulo é largo e
    /// baixo, então quase sempre o mais curto é para cima ou para baixo: eles se empilham.
    private static let nudges: [CGVector] = {
        let all = stride(from: -120, through: 120, by: 6).flatMap { dx in
            stride(from: -72, through: 72, by: 4).map { dy in CGVector(dx: dx, dy: dy) }
        }
        return all.sorted { hypot($0.dx, $0.dy) < hypot($1.dx, $1.dy) }
    }()

    /// Largura de um texto monoespaçado: cada caractere ocupa 0,6 do corpo.
    static func textWidth(_ text: String, size: CGFloat) -> CGFloat {
        CGFloat(text.count) * size * 0.6
    }

    /// O caminho de um voo, do nó que mandou ao que recebe, passando pelo meio da LAN.
    func path(of flight: Playback.Flight) -> [CGPoint] {
        let start = point(flight.from)
        let end = flight.to.map(point) ?? internet
        let middle = flight.link == "lan" ? [hub] : []
        var points = [start] + middle + [end]
        points[0] = edge(from: points[0], toward: points[1], margin: 10)
        if flight.to != nil {
            points[points.count - 1] = edge(from: points[points.count - 1], toward: points[points.count - 2], margin: 10)
        }
        return points
    }

    /// Onde a reta que sai do centro de um cartão cruza a borda dele, um pouco para fora.
    private func edge(from center: CGPoint, toward target: CGPoint, margin: CGFloat) -> CGPoint {
        let dx = target.x - center.x, dy = target.y - center.y
        let hw = Self.cardSize.width / 2 + margin, hh = Self.cardSize.height / 2 + margin
        let t = min(dx == 0 ? .infinity : hw / abs(dx), dy == 0 ? .infinity : hh / abs(dy), 1)
        return CGPoint(x: center.x + dx * t, y: center.y + dy * t)
    }

    func position(of flight: Playback.Flight, at progress: Double) -> CGPoint {
        let points = path(of: flight)
        let lengths = zip(points, points.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        var remaining = lengths.reduce(0, +) * progress
        for (i, length) in lengths.enumerated() {
            if remaining <= length || i == lengths.count - 1 {
                let f = length > 0 ? min(remaining / length, 1) : 0
                let a = points[i], b = points[i + 1]
                return CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
            }
            remaining -= length
        }
        return points.first ?? .zero
    }
}

private extension CGRect {
    init(center: CGPoint, size: CGSize) {
        self.init(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }
}

private extension Stage {
    static let hostTint = Color(hex: 0x86AEFF)
    static let routerTint = Color(hex: 0x58D3C4)
    static let serverTint = Color(hex: 0xF2B15C)
}

extension SegmentPalette {
    /// A cor de um quadro: a da família dele, ou a de retransmissão quando o trecho já saiu antes.
    static func color(for frame: Frame) -> Color {
        frame.tcp?.retransmit == true ? retransmit : color(frame.tag)
    }

    /// Tinta do texto sobre as cores da paleta na versão escura.
    static let ink = Color(hex: 0x0C1020)
}

/// O rótulo de um quadro na cor da família dele, o mesmo no palco e no painel. A paleta fica
/// sempre na versão escura, a única em que a tinta escura passa de 4,5:1.
struct FrameChip: View {
    let text: String
    let color: Color
    var lost = false
    var fontSize: CGFloat = 10.5

    private static let spacing: CGFloat = 4

    var body: some View {
        HStack(spacing: Self.spacing) {
            if lost { Image(systemName: "xmark").font(.system(size: Theme.minimumSize, weight: .heavy)) }
            Text(text).font(.system(size: fontSize, weight: .bold, design: .monospaced))
        }
        .foregroundStyle(SegmentPalette.ink)
        .padding(.horizontal, fontSize * 0.66)
        .frame(height: fontSize * 1.9)
        .background(color, in: .capsule)
        .environment(\.colorScheme, .dark)
    }

    /// O tamanho que o rótulo ocupa, para o palco desviar dele sem medir a view.
    static func size(text: String, lost: Bool, fontSize: CGFloat = 10.5) -> CGSize {
        let icon = lost ? Theme.minimumSize + spacing + 2 : 0
        let width = StageLayout.textWidth(text, size: fontSize) + fontSize * 1.32 + icon + 4
        return CGSize(width: width, height: fontSize * 1.9)
    }
}

private struct Wires: View {
    let layout: StageLayout
    let labels: [StageLayout.WireLabel]

    var body: some View {
        ZStack {
            Path { p in
                p.move(to: layout.point("ana"))
                p.addLine(to: layout.hub)
                p.addLine(to: layout.point("r1"))
                p.move(to: layout.point("bia"))
                p.addLine(to: layout.hub)
                p.move(to: layout.point("r1"))
                p.addLine(to: layout.point("web"))
            }
            .stroke(Stage.wire, lineWidth: 2)

            Path { p in
                p.move(to: layout.point("r1"))
                p.addLine(to: layout.internet)
            }
            .stroke(Stage.wire, style: StrokeStyle(lineWidth: 2, dash: [5, 5]))

            Circle().fill(Stage.wire).frame(width: 9, height: 9).position(layout.hub)

            ForEach(labels) { label in
                Text(label.text)
                    .font(.system(size: StageLayout.wireLabelSize, weight: .medium, design: .monospaced))
                    .foregroundStyle(Stage.muted)
                    .fixedSize()
                    .position(label.point)
            }
        }
    }
}

private struct NodeCard: View {
    let name: String
    let node: Topology.Node?
    let status: String?
    let active: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
                Text(name).font(.system(size: 13, weight: .bold))
            }
            Text(address)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Stage.address)
                .lineLimit(1)
                .minimumScaleFactor(Theme.minimumSize / 10.5)
            Text(status ?? "—").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Stage.muted).lineLimit(1)
        }
        .foregroundStyle(Stage.text)
        .padding(.horizontal, 11)
        .frame(width: StageLayout.cardSize.width, height: StageLayout.cardSize.height, alignment: .leading)
        .background(Stage.node, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            // A borda mais grossa marca o nó do passo também para quem não distingue a cor.
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(active ? Theme.link : Stage.nodeBorder, lineWidth: active ? 2.5 : 1)
        )
        .shadow(color: active ? Theme.link.opacity(0.35) : .clear, radius: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var parts = [name]
        if !address.isEmpty { parts.append(address) }
        if let status { parts.append(status) }
        if active { parts.append("age neste passo") }
        return parts.joined(separator: ", ")
    }

    private var symbol: String {
        switch name {
        case "r1": "arrow.triangle.branch"
        case "web": "server.rack"
        default: "desktopcomputer"
        }
    }

    private var tint: Color {
        switch name {
        case "r1": Stage.routerTint
        case "web": Stage.serverTint
        default: Stage.hostTint
        }
    }

    private var address: String {
        guard let node else { return "" }
        return node.kind == "router" ? node.ifaces.map(\.ip).prefix(2).joined(separator: " · ") : node.ifaces.first?.ip ?? ""
    }
}

private struct Internet: View {
    let address: String?

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: "cloud").font(.system(size: 18)).foregroundStyle(Stage.muted)
            Text("provedor").font(.system(size: 11, weight: .semibold)).foregroundStyle(Stage.text)
            Text([address, "ninguém responde"].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Stage.muted)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

private struct PacketChip: View {
    let packet: Playback.Packet
    let frame: Frame?
    let picked: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            FrameChip(text: frame?.label ?? "?", color: color, lost: packet.vanishing)
                .overlay(Capsule().strokeBorder(.white.opacity(picked ? 0.9 : 0), lineWidth: 2))
                .fixedSize()
        }
        .buttonStyle(.plain)
        .help(packet.vanishing ? "Perdido no enlace \(packet.flight.link)" : "Mostrar no painel")
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Mostra o quadro no painel")
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    private var color: Color {
        if packet.vanishing { return SegmentPalette.lost }
        return frame.map(SegmentPalette.color(for:)) ?? Theme.secondary
    }

    private var accessibilityText: String {
        var parts = [frame?.label ?? "Quadro", "de \(packet.flight.from) para \(packet.flight.to ?? "o provedor")"]
        if frame?.tcp?.retransmit == true { parts.append("retransmissão") }
        if packet.vanishing { parts.append("perdido no enlace \(packet.flight.link)") }
        return parts.joined(separator: ", ")
    }
}
