import SwiftUI
import TCPCore

/// Welcome screen: the stack map showing which pieces are yours, and shortcuts to continue.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(app.t("Build Your TCP", "TCP do zero")).font(Theme.display()).tracking(-0.4).foregroundStyle(Theme.text)
                        Text(app.t("from bytes to a router, in a pocket network", "do byte ao roteador, numa rede de bolso"))
                            .font(.title3)
                            .foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 12)
                    languageSwitcher
                }
                StackMap()
                StatusLegend()
                Label(app.t(
                    "There is no Checkpoint 4. In CS 144 it measures the real Internet, while our network is simulated; numbering follows the course.",
                    "Não tem checkpoint 4. No CS 144 ele mede a internet de verdade, e aqui a rede é simulada; a numeração segue a do curso."
                ), systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                shortcuts
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .task { await app.lab.loadIfStale() }
    }

    private var languageSwitcher: some View {
        Menu {
            Picker(app.t("Language", "Idioma"), selection: Binding(
                get: { app.language },
                set: { app.setLanguage($0) }
            )) {
                ForEach(AppLanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label(app.language.displayName, systemImage: "globe")
                .labelStyle(.titleAndIcon)
        }
        .menuStyle(.button)
        .fixedSize()
        .help(app.t("Switch language", "Trocar o idioma"))
    }

    /// A `Grid` rather than `LazyVGrid` so every card in a row matches height.
    private var shortcuts: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                continueCard.gridCellColumns(2)
            }
            GridRow {
                fundamentals
                ShortcutCard(
                    symbol: "point.3.connected.trianglepath.dotted",
                    title: app.t("Pocket Network", "Rede de bolso"),
                    text: app.t(
                        "Step through a scenario and inspect any frame in flight.",
                        "Rode um cenário passo a passo e abra qualquer quadro em trânsito."
                    )
                ) { app.route = .network }
            }
            GridRow {
                ShortcutCard(
                    symbol: "chart.xyaxis.line",
                    title: app.t("Sender & Retransmission", "Emissor e retransmissão"),
                    text: app.t(
                        "Time-sequence diagram of the connection: losses and retransmissions stand out.",
                        "O gráfico tempo × sequência da conexão: perdas e retransmissões saltam à vista."
                    )
                ) { app.route = .sender }
                ShortcutCard(
                    symbol: "flag.checkered",
                    title: app.t(
                        "Challenges · \(app.challenges.wonCount) of \(app.challenges.challenges.count)",
                        "Desafios · \(app.challenges.wonCount) de \(app.challenges.challenges.count)"
                    ),
                    text: app.t(
                        "The whole stack on a deadline: 64 KB across a link that drops one in five segments, under 100 s.",
                        "A pilha inteira com prazo: 64 KB por um link que perde um em cada cinco segmentos, em menos de 100 s."
                    )
                ) { app.route = .challenges }
            }
        }
    }

    @ViewBuilder private var continueCard: some View {
        if let next = app.nextCheckpoint {
            let saved = app.progress.progress(next.id)
            ShortcutCard(
                symbol: "arrow.right.circle.fill",
                title: app.t("Continue: \(next.title)", "Continuar: \(next.title)"),
                text: saved.total > 0 && !saved.solved
                    ? app.t(
                        "\(saved.passed) of \(saved.total) tests passing. \(next.concept.prefix(1).uppercased() + next.concept.dropFirst()).",
                        "\(saved.passed) de \(saved.total) testes passando. \(next.concept.prefix(1).uppercased() + next.concept.dropFirst())."
                    )
                    : "Checkpoint \(next.number): \(next.concept).",
                prominent: true
            ) { app.route = .checkpoint(next.id) }
        } else {
            ShortcutCard(
                symbol: "checkmark.seal.fill",
                title: app.t("The whole stack is yours", "A pilha é toda sua"),
                text: app.t(
                    "All \(app.book.checkpoints.count) pieces passed every test. Turn on My pieces in the network and watch it all run.",
                    "As \(app.book.checkpoints.count) peças passaram em todos os testes. Ligue Minhas peças na rede e veja tudo rodando."
                ),
                prominent: true
            ) { app.route = .network }
        }
    }

    private var fundamentals: some View {
        let read = app.readings.filter { app.progress.isRead($0.id) }.count
        let next = app.readings.first { !app.progress.isRead($0.id) } ?? app.readings.first
        return ShortcutCard(
            symbol: "book",
            title: app.t(
                "Fundamentals · \(read) of \(app.readings.count) read",
                "Fundamentos · \(read) de \(app.readings.count) lidos"
            ),
            text: app.t(
                "Layers, addresses, a full connection from start to finish, and handling loss. Read before or between checkpoints.",
                "Camadas, endereços, uma conexão do começo ao fim e o que fazer com a perda. Leia antes ou no meio dos checkpoints."
            )
        ) {
            if let next { app.route = .reading(next.id) }
        }
    }
}

/// Host layers on ana and web on the left; the router in the middle on the right.
private struct StackMap: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width = CGFloat.infinity

    var body: some View {
        let mine = app.book.checkpoints.filter { app.status($0) == .mine }.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(app.t("Your stack map", "Mapa da sua pilha")).font(.title3.bold()).foregroundStyle(Stage.text)
                Spacer()
                Text(app.t(
                    "\(mine) of \(app.book.checkpoints.count) pieces are yours",
                    "\(mine) de \(app.book.checkpoints.count) peças são suas"
                ))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(mine > 0 ? Theme.pass : Theme.secondary)
            }
            if width >= 640 {
                HStack(alignment: .top, spacing: 16) {
                    ends.frame(maxWidth: .infinity)
                    middle.frame(width: 270)
                }
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    ends
                    middle
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(18)
        .stage()
    }

    private var ends: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabelText(app.t("On ana and web", "Em ana e em web"), color: Stage.muted)
            AppLayer()
            layer("bytestream")
            layer("reassembler")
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
    }

    private var middle: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabelText(app.t("In the middle", "No meio do caminho"), color: Stage.muted)
            layer("router")
            RouteTableMini()
            Spacer(minLength: 8)
            LabelText(app.t("Links", "Fios"), color: Stage.muted)
            Text(app.t(
                "LAN 10.0.0.0/24 · hub · 1 ms\nr1 ↔ web · 20 ms\nr1 ↔ isp · 20 ms",
                "LAN 10.0.0.0/24 · hub · 1 ms\nr1 ↔ web · 20 ms\nr1 ↔ provedor · 20 ms"
            ))
                .font(.subheadline.monospaced())
                .foregroundStyle(Stage.address)
                .lineSpacing(3)
        }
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
    @Environment(\.appLanguage) private var lang

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(lang.t("Application", "Aplicação")).font(.body.weight(.semibold)).foregroundStyle(Stage.text)
                Text(lang.t("reads and writes bytes", "lê e escreve bytes")).font(.subheadline).foregroundStyle(Stage.muted)
            }
            Spacer()
            Text(lang.t("built-in", "do app")).font(.caption.weight(.semibold)).foregroundStyle(Stage.muted)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Stage.node.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous).strokeBorder(Stage.nodeBorder.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    }
}

private struct LayerButton: View {
    @Environment(\.appLanguage) private var lang
    let checkpoint: Checkpoint
    let status: AppModel.PieceStatus
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(checkpoint.title).font(.body.weight(.semibold).monospaced()).foregroundStyle(Stage.text)
                    Text("\(checkpoint.role(language: lang)) · checkpoint \(checkpoint.number)").font(.subheadline).foregroundStyle(Stage.muted)
                }
                .lineLimit(1)
                Spacer(minLength: 6)
                StatusBadge(status: status)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Stage.node, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous)
                    .strokeBorder(selected ? Theme.link : Stage.nodeBorder, lineWidth: selected ? 2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(checkpoint.concept)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Role of each piece in plain language and the Fundamentals chapter that explains it.
private extension Checkpoint {
    func role(language: AppLanguage) -> String {
        switch id {
        case "bytestream": language.t("byte queue", "fila de bytes")
        case "reassembler": language.t("reassembler", "remontador")
        case "receiver": language.t("receiver", "receptor")
        case "sender": language.t("sender", "emissor")
        case "interface": language.t("network interface & ARP", "interface de rede e ARP")
        case "router": language.t("router", "roteador")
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
    @Environment(\.appLanguage) private var lang
    let status: AppModel.PieceStatus

    var body: some View {
        let (text, color): (String, Color) = switch status {
        case .mine: (lang.t("yours", "sua"), Theme.pass)
        case .building: (lang.t("in progress", "em construção"), Theme.warn)
        case .reference: (lang.t("reference", "referência"), Theme.secondary)
        }
        Text(text)
            .font(.caption.bold())
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .frame(height: 18)
            .background(color.opacity(0.14), in: Capsule())
            .fixedSize()
    }
}

/// r1's routing table, matching the engine's routes.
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
        .font(.subheadline.monospaced())
        .foregroundStyle(Stage.address)
        .padding(10)
        .background(Stage.node.opacity(0.7), in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
    }
}

private struct StatusLegend: View {
    @Environment(\.appLanguage) private var lang

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            item(.mine, lang.t("passes every test", "passa em todos os testes"))
            item(.building, lang.t("started; some tests still fail", "começada; algum teste ainda falha"))
            item(.reference, lang.t("the built-in piece, until you write your own", "a do app, até você escrever a sua"))
        }
        .font(.callout)
        .foregroundStyle(Theme.secondary)
    }

    private func item(_ status: AppModel.PieceStatus, _ text: String) -> some View {
        HStack(spacing: 6) {
            StatusBadge(status: status)
            Text(text)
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
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(prominent ? Theme.pass : Theme.link)
                    .accessibilityHidden(true)
                Text(title).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                Text(text)
                    .font(.callout)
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

/// Welcome inspector: details for the piece selected on the stack map.
struct WelcomeInspector: View {
    @Environment(AppModel.self) private var app
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        ScrollView {
            if let checkpoint = app.book.checkpoint(id: app.mapPiece) {
                let saved = app.progress.progress(checkpoint.id)
                let status = app.status(checkpoint)
                VStack(alignment: .leading, spacing: 14) {
                    LabelText(app.t("Selected piece", "Peça selecionada"))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(checkpoint.title).font(Theme.panelTitle.monospaced()).foregroundStyle(Theme.text)
                        Text("Checkpoint \(checkpoint.number) · \(checkpoint.role(language: app.language))")
                            .font(.callout)
                            .foregroundStyle(Theme.secondary)
                        if checkpoint.pieces != [checkpoint.title] {
                            Text(app.t("You write ", "Você escreve ") + checkpoint.pieces.joined(separator: ", "))
                                .font(.subheadline.monospaced())
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                    if let title = checkpoint.reading?.title {
                        Text(title).font(.headline).foregroundStyle(Theme.text)
                    }
                    MarkdownText(text: firstParagraph(checkpoint), size: 13)
                    if let chapter = app.readings.first(where: { $0.id == checkpoint.chapter }) {
                        Button { app.route = .reading(chapter.id) } label: {
                            Label(app.t("Fundamentals: \(chapter.title)", "Fundamentos: \(chapter.title)"), systemImage: "book")
                        }
                        .buttonStyle(.link)
                        .font(.callout)
                        .help(app.t(
                            "Open the Fundamentals chapter that explains this piece",
                            "Abrir o capítulo dos Fundamentos que explica esta peça"
                        ))
                    }
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                        row(
                            app.t("Tests", "Testes"),
                            saved.total > 0
                                ? app.t("\(saved.passed) of \(saved.total)", "\(saved.passed) de \(saved.total)")
                                : app.t("not run yet", "ainda não rodou")
                        )
                        row(
                            app.t("Runs on", "Roda em"),
                            checkpoint.id == "router" ? "r1" : app.t("ana, bia, and web", "ana, bia e web")
                        )
                        row(
                            app.t("In network now", "Na rede agora"),
                            lab.isMine(checkpoint.pieces.last ?? "")
                                ? app.t("your piece", "a sua peça")
                                : app.t("reference", "a referência")
                        )
                        GridRow {
                            Text(app.t("Status", "Situação")).foregroundStyle(Theme.secondary)
                            StatusBadge(status: status)
                        }
                    }
                    .font(.callout)
                    VStack(alignment: .leading, spacing: 8) {
                        Button { app.route = .checkpoint(checkpoint.id) } label: {
                            Label(
                                status == .reference
                                    ? app.t("Start this piece", "Começar esta peça")
                                    : app.t("Open checkpoint", "Abrir o checkpoint"),
                                systemImage: "chevron.left.forwardslash.chevron.right"
                            )
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        Button {
                            if status != .reference { lab.myPieces = true }
                            app.route = .network
                        } label: {
                            Label(app.t("View in Pocket Network", "Ver na rede de bolso"), systemImage: "point.3.connected.trianglepath.dotted")
                                .frame(maxWidth: .infinity)
                        }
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
