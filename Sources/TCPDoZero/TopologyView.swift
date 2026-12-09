import SwiftUI
import TCPCore

/// O palco: os nós da rede de bolso, os enlaces e os quadros no fio no passo atual.
struct TopologyView: View {
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        GeometryReader { geo in
            let layout = StageLayout(size: geo.size)
            ZStack(alignment: .topLeading) {
                Wires(layout: layout, topology: lab.simulation?.topology)
                Internet().position(layout.internet)
                ForEach(StageLayout.nodeNames, id: \.self) { name in
                    NodeCard(name: name, node: lab.simulation?.topology.node(name), status: status(of: name), active: lab.event?.node == name)
                        .position(layout.point(name))
                }
                ForEach(placed(layout)) { item in
                    PacketChip(packet: item.packet, frame: lab.simulation?.frames[item.packet.flight.frame], picked: lab.pickedFrame == item.packet.flight.frame) {
                        lab.pickedFrame = item.packet.flight.frame
                    }
                    .position(item.point)
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
            }
            .animation(.easeInOut(duration: 0.45), value: lab.step)
        }
        .background(StageBackground())
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Stage.border))
    }

    /// O que aparece embaixo do endereço: o estado da conexão do nó, ou o papel dele.
    private func status(of name: String) -> String {
        if name == "r1" { return "roteador · 3 interfaces" }
        let states = lab.connections.filter { $0.node == name }.map(\.state)
        return states.isEmpty ? "—" : states.joined(separator: " · ")
    }

    private struct Placed: Identifiable {
        let packet: Playback.Packet
        let point: CGPoint
        var id: Int { packet.id }
    }

    /// Quadros no mesmo ponto (três segmentos saindo juntos) ficam empilhados, não sobrepostos.
    /// As cópias de um quadro que o hub ainda não separou aparecem uma vez só.
    private func placed(_ layout: StageLayout) -> [Placed] {
        var taken: [CGPoint] = []
        var copies: [(frame: Int, at: CGPoint)] = []
        return lab.packets.compactMap { packet in
            let origin = layout.position(of: packet.flight, at: packet.progress)
            if copies.contains(where: { $0.frame == packet.flight.frame && hypot($0.at.x - origin.x, $0.at.y - origin.y) < 1 }) {
                return nil
            }
            copies.append((packet.flight.frame, origin))
            var point = origin
            while taken.contains(where: { abs($0.x - point.x) < 30 && abs($0.y - point.y) < 16 }) {
                point.y += 20
            }
            taken.append(point)
            return Placed(packet: packet, point: point)
        }
    }
}

/// Onde cada coisa fica no palco, em frações do tamanho, e o caminho de cada quadro.
struct StageLayout {
    static let nodeNames = ["ana", "bia", "r1", "web"]
    static let cardSize = CGSize(width: 164, height: 66)

    let size: CGSize

    private func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x * size.width, y: y * size.height)
    }

    func point(_ node: String) -> CGPoint {
        switch node {
        case "ana": at(0.12, 0.2)
        case "bia": at(0.12, 0.66)
        case "r1": at(0.5, 0.43)
        case "web": at(0.87, 0.43)
        default: internet
        }
    }

    /// O meio da LAN, onde os cabos de ana, bia e r1 se encontram.
    var hub: CGPoint { at(0.31, 0.43) }
    /// A ponta do enlace do provedor, onde ninguém responde.
    var internet: CGPoint { at(0.7, 0.72) }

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

struct StageBackground: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Stage.background))
            var grid = Path()
            for x in stride(from: 0, through: size.width, by: 24) {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: 0, through: size.height, by: 24) {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            ctx.stroke(grid, with: .color(Stage.grid), lineWidth: 1)
        }
    }
}

private struct Wires: View {
    let layout: StageLayout
    let topology: Topology?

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

            wireLabel("lan", at: CGPoint(x: layout.hub.x, y: layout.hub.y + 18))
            wireLabel("wan", at: CGPoint(x: (layout.point("r1").x + layout.point("web").x) / 2, y: layout.point("web").y - 14))
            wireLabel("isp", at: CGPoint(x: (layout.point("r1").x + layout.internet.x) / 2 + 34, y: (layout.point("r1").y + layout.internet.y) / 2))
        }
    }

    private func wireLabel(_ link: String, at point: CGPoint) -> some View {
        let latency = topology?.links.first { $0.name == link }?.latency
        return Text(latency.map { "\(link) · \($0) ms" } ?? link)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(Stage.muted)
            .fixedSize()
            .position(point)
    }
}

private struct NodeCard: View {
    let name: String
    let node: Topology.Node?
    let status: String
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
                .minimumScaleFactor(0.8)
            Text(status).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Stage.muted).lineLimit(1)
        }
        .foregroundStyle(Stage.text)
        .padding(.horizontal, 11)
        .frame(width: StageLayout.cardSize.width, height: StageLayout.cardSize.height, alignment: .leading)
        .background(Stage.node, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(active ? Theme.link : Stage.nodeBorder, lineWidth: active ? 2 : 1)
        )
        .shadow(color: active ? Theme.link.opacity(0.35) : .clear, radius: 10)
        .accessibilityElement(children: .combine)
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
        case "r1": Color(hex: 0x58D3C4)
        case "web": Color(hex: 0xF2B15C)
        default: Color(hex: 0x86AEFF)
        }
    }

    private var address: String {
        guard let node else { return "" }
        return name == "r1" ? node.ifaces.map(\.ip).prefix(2).joined(separator: " · ") : node.ifaces.first?.ip ?? ""
    }
}

private struct Internet: View {
    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: "cloud").font(.system(size: 18)).foregroundStyle(Stage.muted)
            Text("provedor").font(.system(size: 11, weight: .semibold)).foregroundStyle(Stage.text)
            Text("172.16.0.2 · ninguém responde").font(.system(size: 10, design: .monospaced)).foregroundStyle(Stage.muted)
        }
        .fixedSize()
        .opacity(0.8)
    }
}

private struct PacketChip: View {
    let packet: Playback.Packet
    let frame: Frame?
    let picked: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 4) {
                if packet.vanishing { Image(systemName: "xmark").font(.system(size: 9, weight: .heavy)) }
                Text(frame?.label ?? "?").font(.system(size: 10.5, weight: .bold, design: .monospaced))
            }
            .foregroundStyle(Color(hex: 0x0C1020))
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(color, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(picked ? 0.9 : 0), lineWidth: 2))
            .opacity(packet.vanishing ? 0.85 : 1)
            .fixedSize()
        }
        .buttonStyle(.plain)
        .help(packet.vanishing ? "Perdido no enlace \(packet.flight.link)" : "Mostrar no painel")
    }

    private var color: Color {
        if packet.vanishing { return SegmentPalette.lost }
        if frame?.tcp?.retransmit == true { return SegmentPalette.retransmit }
        return frame.map { SegmentPalette.color($0.tag) } ?? Theme.secondary
    }
}
