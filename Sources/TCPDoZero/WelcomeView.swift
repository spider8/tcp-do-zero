import SwiftUI
import TCPCore

/// As Boas-vindas: o mapa da pilha, com o que já é do aluno, e por onde continuar.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("TCP do zero").font(.system(size: 34, weight: .bold)).foregroundStyle(Theme.text)
                    Text("do byte ao roteador, numa rede de bolso")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.secondary)
                }
                StackMap()
                StatusLegend()
                Label("Não tem checkpoint 4. No CS 144 ele mede a internet de verdade, e aqui a rede é simulada; a numeração segue a do curso.",
                      systemImage: "info.circle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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

    /// Uma `Grid`, e não `LazyVGrid`: só ela dá a altura da linha a todos os cartões dela.
    private var shortcuts: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                continueCard.gridCellColumns(2)
            }
            GridRow {
                fundamentals
                ShortcutCard(symbol: "point.3.connected.trianglepath.dotted", title: "Rede de bolso",
                             text: "Rode um cenário passo a passo e abra qualquer quadro em trânsito.") { app.route = .network }
            }
            GridRow {
                ShortcutCard(symbol: "chart.xyaxis.line", title: "Emissor e retransmissão",
                             text: "O gráfico tempo × sequência da conexão: perdas e retransmissões saltam à vista.") { app.route = .sender }
                ShortcutCard(symbol: "flag.checkered", title: "Desafios · \(app.challenges.wonCount) de \(Challenge.all.count)",
                             text: "A pilha inteira com prazo: 64 KB por um link que perde um em cada cinco segmentos, em menos de 100 s.") { app.route = .challenges }
            }
        }
    }

    @ViewBuilder private var continueCard: some View {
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
                         text: "As \(app.book.checkpoints.count) peças passaram em todos os testes. Ligue Minhas peças na rede e veja tudo rodando.",
                         prominent: true) { app.route = .network }
        }
    }

    private var fundamentals: some View {
        let read = app.readings.filter { app.progress.isRead($0.id) }.count
        let next = app.readings.first { !app.progress.isRead($0.id) } ?? app.readings.first
        return ShortcutCard(symbol: "book", title: "Fundamentos · \(read) de \(app.readings.count) lidos",
                            text: "Camadas, endereços, uma conexão do começo ao fim e o que fazer com a perda. Leia antes ou no meio dos checkpoints.") {
            if let next { app.route = .reading(next.id) }
        }
    }
}

/// As camadas de ana e web à esquerda, o roteador no meio do caminho à direita.
private struct StackMap: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let mine = app.book.checkpoints.filter { app.status($0) == .mine }.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Mapa da sua pilha").font(.system(size: 15, weight: .bold)).foregroundStyle(Stage.text)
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
                    // Lado a lado quando cabe; numa janela estreita, um embaixo do outro.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            layer("receiver")
                            layer("sender")
                        }
                        VStack(spacing: 6) {
                            layer("receiver")
                            layer("sender")
                        }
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
        .stage()
    }

    @ViewBuilder private func layer(_ id: String) -> some View {
        if let checkpoint = app.book.checkpoint(id: id) {
            LayerButton(checkpoint: checkpoint, status: app.status(checkpoint), selected: app.mapPiece == id) {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) { app.mapPiece = id }
            }
        }
    }
}

private struct AppLayer: View {
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Aplicação").font(.system(size: 13, weight: .semibold)).foregroundStyle(Stage.text)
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
                    Text(checkpoint.title).font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(Stage.text)
                    Text("\(checkpoint.role) · checkpoint \(checkpoint.number)").font(.system(size: 11)).foregroundStyle(Stage.muted)
                }
                .lineLimit(1)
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
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// O papel de cada peça em português e o capítulo dos Fundamentos que a explica. O nome da
/// classe vem primeiro em toda parte: é o que o aluno escreve.
private extension Checkpoint {
    var role: String {
        switch id {
        case "bytestream": "fila de bytes"
        case "reassembler": "remontador"
        case "receiver": "receptor"
        case "sender": "emissor"
        case "interface": "interface de rede e ARP"
        case "router": "roteador"
        default: concept
        }
    }

    var chapter: String? {
        switch id {
        case "bytestream": "camadas"
        case "reassembler", "receiver": "conexao"
        case "sender": "perda"
        case "interface", "router": "enderecos"
        default: nil
        }
    }
}

struct StatusBadge: View {
    let status: AppModel.PieceStatus

    var body: some View {
        let (text, color): (String, Color) = switch status {
        case .mine: ("sua", Theme.pass)
        case .building: ("em construção", Theme.warn)
        case .reference: ("referência", Theme.secondary)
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
                    .accessibilityHidden(true)
                Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.text)
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 104, maxHeight: .infinity, alignment: .topLeading)
            .card(fill: prominent ? Theme.pass.opacity(0.08) : Theme.fill)
            .overlay {
                if prominent {
                    RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.pass.opacity(0.3))
                }
            }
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
                        Text(checkpoint.title).font(.system(size: 20, weight: .bold, design: .monospaced)).foregroundStyle(Theme.text)
                        Text("Checkpoint \(checkpoint.number) · \(checkpoint.role)")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondary)
                        if checkpoint.pieces != [checkpoint.title] {
                            Text("Você escreve \(checkpoint.pieces.joined(separator: ", "))")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                    if let title = checkpoint.reading?.title {
                        Text(title).font(.headline).foregroundStyle(Theme.text)
                    }
                    MarkdownText(text: firstParagraph(checkpoint), size: 13)
                    if let chapter = app.readings.first(where: { $0.id == checkpoint.chapter }) {
                        Button { app.route = .reading(chapter.id) } label: {
                            Label("Fundamentos: \(chapter.title)", systemImage: "book")
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 12))
                        .help("Abrir o capítulo dos Fundamentos que explica esta peça")
                    }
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
