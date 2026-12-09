import SwiftUI
import TCPCore

/// As Boas-vindas: o mapa da pilha, com o que já é do aluno, e por onde continuar.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("TCP do zero").font(.system(size: 34, weight: .bold))
                    Text("do byte ao roteador, numa rede de bolso")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.secondary)
                }
                StackMap()
                StatusLegend()
                shortcuts
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .task { await app.lab.loadIfStale() }
    }

    private var shortcuts: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            if let next = app.nextCheckpoint {
                let saved = app.progress.progress(next.id)
                ShortcutCard(
                    symbol: "arrow.right.circle.fill",
                    title: "Continuar: \(next.title)",
                    text: saved.total > 0 && !saved.solved
                        ? "\(saved.passed) de \(saved.total) testes passando. \(next.concept.prefix(1).uppercased() + next.concept.dropFirst())."
                        : "Checkpoint \(next.number): \(next.concept).",
                    prominent: true
                ) { app.route = .checkpoint(next.id) }
            } else {
                ShortcutCard(symbol: "checkmark.seal.fill", title: "A pilha é toda sua",
                             text: "As seis peças passaram em todos os testes. Ligue Minhas peças na rede e veja tudo rodando.",
                             prominent: true) { app.route = .network }
            }
            ShortcutCard(symbol: "point.3.connected.trianglepath.dotted", title: "Rede de bolso",
                         text: "Rode um cenário passo a passo e abra qualquer quadro em trânsito.") { app.route = .network }
            ShortcutCard(symbol: "chart.xyaxis.line", title: "Tempo × sequência",
                         text: "A conexão vista pelo emissor: perdas e retransmissões saltam à vista.") { app.route = .sender }
            ShortcutCard(symbol: "flag.checkered", title: "Desafios · \(app.challenges.wonCount) de \(Challenge.all.count)",
                         text: "A pilha inteira com prazo: 64 KB por um link que perde um em cada cinco segmentos, em menos de 100 s.") { app.route = .challenges }
        }
    }
}

/// As camadas de ana e web à esquerda, o roteador no meio do caminho à direita.
private struct StackMap: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let mine = app.book.checkpoints.filter { app.status($0) == .mine }.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Mapa da sua pilha").font(.system(size: 15, weight: .bold))
                Spacer()
                Text("\(mine) de \(app.book.checkpoints.count) peças são suas")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(mine > 0 ? Theme.pass : Theme.secondary)
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    LabelText("Em ana e em web", color: Stage.muted)
                    AppLayer()
                    layer("bytestream")
                    layer("reassembler")
                    HStack(spacing: 6) {
                        layer("receiver")
                        layer("sender")
                    }
                    layer("interface")
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 6) {
                    LabelText("No meio do caminho", color: Stage.muted)
                    layer("router")
                    RouteTableMini()
                    Spacer(minLength: 8)
                    LabelText("Fios", color: Stage.muted)
                    Text("LAN 10.0.0.0/24 · hub · 1 ms\nr1 ↔ web · 20 ms\nr1 ↔ provedor · 20 ms")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Stage.address)
                        .lineSpacing(3)
                }
                .frame(width: 270)
            }
        }
        .padding(18)
        .background { StageBackground() }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Stage.border))
    }

    @ViewBuilder private func layer(_ id: String) -> some View {
        if let checkpoint = app.book.checkpoint(id: id) {
            LayerButton(checkpoint: checkpoint, status: app.status(checkpoint), selected: app.mapPiece == id) {
                withAnimation(.smooth(duration: 0.2)) { app.mapPiece = id }
            }
        }
    }
}

private struct AppLayer: View {
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Aplicação").font(.system(size: 13, weight: .semibold))
                Text("lê e escreve bytes").font(.system(size: 11)).foregroundStyle(Stage.muted)
            }
            Spacer()
            Text("do app").font(.system(size: 10, weight: .semibold)).foregroundStyle(Stage.muted)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Stage.node.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Stage.nodeBorder.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    }
}

private struct LayerButton: View {
    let checkpoint: Checkpoint
    let status: AppModel.PieceStatus
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Stage.text)
                    Text("checkpoint \(checkpoint.number)").font(.system(size: 11, design: .monospaced)).foregroundStyle(Stage.muted)
                }
                Spacer(minLength: 6)
                StatusBadge(status: status)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Stage.node, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? Theme.link : Stage.nodeBorder, lineWidth: selected ? 2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(checkpoint.concept)
    }

    private var name: String {
        switch checkpoint.id {
        case "receiver": "Receptor"
        case "sender": "Emissor"
        case "interface": "Interface de rede e ARP"
        case "router": "Roteador r1"
        default: checkpoint.title
        }
    }
}

struct StatusBadge: View {
    let status: AppModel.PieceStatus

    var body: some View {
        let (text, color): (String, Color) = switch status {
        case .mine: ("sua", Theme.pass)
        case .building: ("em construção", Theme.warn)
        case .reference: ("referência", Stage.muted)
        }
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .frame(height: 18)
            .background(color.opacity(0.14), in: Capsule())
            .fixedSize()
    }
}

/// A tabela de r1, a mesma que o motor monta.
private struct RouteTableMini: View {
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        let routes = lab.simulation?.topology.routes ?? []
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(routes.sorted { $0.length > $1.length }.enumerated()), id: \.offset) { _, route in
                HStack {
                    Text("\(route.prefix)/\(route.length)")
                    Spacer()
                    Text(lab.simulation?.topology.iface(route.iface, of: "r1")?.name ?? "eth\(route.iface)")
                        .foregroundStyle(Stage.muted)
                }
            }
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundStyle(Stage.address)
        .padding(10)
        .background(Stage.node.opacity(0.7), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct StatusLegend: View {
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            item(.mine, "passou em todos os testes")
            item(.building, "você começou; os testes ainda falham")
            item(.reference, "a peça pronta do app, até você escrever a sua")
        }
        .font(.system(size: 11.5))
        .foregroundStyle(Theme.secondary)
    }

    private func item(_ status: AppModel.PieceStatus, _ text: String) -> some View {
        HStack(spacing: 6) {
            StatusBadge(status: status)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ShortcutCard: View {
    let symbol: String
    let title: String
    let text: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(prominent ? Theme.pass : Theme.link)
                Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.text)
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .background(prominent ? Theme.pass.opacity(0.08) : Theme.fill, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(prominent ? Theme.pass.opacity(0.3) : Theme.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// O painel das Boas-vindas: a peça escolhida no mapa.
struct WelcomeInspector: View {
    @Environment(AppModel.self) private var app
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        ScrollView {
            if let checkpoint = app.book.checkpoint(id: app.mapPiece) {
                let saved = app.progress.progress(checkpoint.id)
                let status = app.status(checkpoint)
                VStack(alignment: .leading, spacing: 14) {
                    LabelText("Peça selecionada")
                    VStack(alignment: .leading, spacing: 4) {
                        Text(checkpoint.reading?.title ?? checkpoint.title).font(.system(size: 20, weight: .bold))
                        Text("Checkpoint \(checkpoint.number) · \(checkpoint.pieces.joined(separator: ", "))")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Theme.secondary)
                    }
                    MarkdownText(text: firstParagraph(checkpoint), size: 13)
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                        row("Testes", saved.total > 0 ? "\(saved.passed) de \(saved.total)" : "ainda não rodou")
                        row("Roda em", checkpoint.id == "router" ? "r1" : "ana, bia e web")
                        row("Na rede agora", lab.isMine(checkpoint.pieces.last ?? "") ? "a sua peça" : "a referência")
                        GridRow {
                            Text("Situação").foregroundStyle(Theme.secondary)
                            StatusBadge(status: status)
                        }
                    }
                    .font(.system(size: 12))
                    VStack(alignment: .leading, spacing: 8) {
                        Button { app.route = .checkpoint(checkpoint.id) } label: {
                            Label(status == .reference ? "Começar esta peça" : "Abrir o checkpoint", systemImage: "chevron.left.forwardslash.chevron.right")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.accent)
                        Button {
                            if status != .reference { lab.myPieces = true }
                            app.route = .network
                        } label: {
                            Label("Ver na rede de bolso", systemImage: "point.3.connected.trianglepath.dotted")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                    }
                    .controlSize(.large)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }

    private func firstParagraph(_ checkpoint: Checkpoint) -> String {
        let text = checkpoint.reading?.text ?? checkpoint.summary
        return text.components(separatedBy: "\n\n").first ?? text
    }

    private func row(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(Theme.secondary)
            Text(value).fontWeight(.semibold)
        }
    }
}
