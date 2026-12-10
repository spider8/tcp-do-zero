import SwiftUI
import TCPCore

@main
struct TCPDoZeroApp: App {
    @State private var app = AppModel()
    @AppStorage("textScale") private var textScale = 1.0
    @AppStorage("showInspector") private var showInspector = true

    init() {
        // `-appearance light`, `dark`, `light-hc` ou `dark-hc` na linha de comando, para conferir
        // as telas em cada aparência sem mexer nos Ajustes do Sistema. Sem ele, segue o sistema.
        let names: [String: NSAppearance.Name] = [
            "light": .aqua, "dark": .darkAqua,
            "light-hc": .accessibilityHighContrastAqua, "dark-hc": .accessibilityHighContrastDarkAqua,
        ]
        if let key = UserDefaults.standard.string(forKey: "appearance"), let name = names[key] {
            NSApplication.shared.appearance = NSAppearance(named: name)
        }
        // `-window 1100x680` abre a janela num tamanho, para conferir o mínimo sem arrastar a borda.
        let size = (UserDefaults.standard.string(forKey: "window") ?? "").split(separator: "x").compactMap { Double($0) }
        if size.count == 2 { LaunchWindow.open(at: NSSize(width: size[0], height: size[1])) }
    }

    var body: some Scene {
        // Com id fixo, a janela salva continua reconhecível depois de uma atualização. Sem ele o
        // identificador sai do tipo da view, muda a cada modificador novo, e o macOS "restaura"
        // uma janela que não existe: o app abre sem janela nenhuma.
        WindowGroup("TCP do zero", id: "main") {
            ContentView()
                .environment(app)
                .environment(app.lab)
                .environment(\.textScale, textScale)
                // Só a altura: a largura mínima sai das três colunas. Um mínimo declarado menor que
                // o do conteúdo faz a janela inteira ser centralizada e cortada dos dois lados.
                .frame(minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            SidebarCommands()
            CommandGroup(after: .appInfo) {
                Button("Zerar o progresso…") { app.confirmingReset = true }
            }
            CheckpointCommands()
            CommandGroup(after: .sidebar) {
                Button(showInspector ? "Esconder o painel" : "Mostrar o painel") { showInspector.toggle() }
                    .keyboardShortcut("0", modifiers: [.command, .option])
                Divider()
                Button("Aumentar o texto") { textScale = TextScale.step(textScale, by: 1) }
                    .keyboardShortcut("+", modifiers: .command)
                    .disabled(textScale >= TextScale.steps.last!)
                Button("Diminuir o texto") { textScale = TextScale.step(textScale, by: -1) }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(textScale <= TextScale.steps.first!)
                Button("Tamanho original do texto") { textScale = 1 }
                    .keyboardShortcut("0", modifiers: .command)
                    .disabled(textScale == 1)
            }
            CommandGroup(replacing: .help) {
                Button("Boas-vindas e mapa da pilha") { app.route = .welcome }
                Button("Primeiro capítulo: \(app.readings.first?.title ?? "")") {
                    if let first = app.readings.first { app.route = .reading(first.id) }
                }
                Divider()
                Link("Site do CS 144 de Stanford", destination: URL(string: "https://cs144.github.io/")!)
            }
            // Fora da rede e do Emissor, ⌘↩ é o Testar do checkpoint: os itens desligados deixam o
            // atalho passar.
            CommandMenu("Rede") {
                let lab = app.lab
                Group {
                    Button(lab.playing ? "Pausar" : "Reproduzir") { lab.togglePlay() }
                        .keyboardShortcut(.return, modifiers: .command)
                    Button("Passo seguinte") { lab.go(lab.step + 1) }
                        .keyboardShortcut(.rightArrow, modifiers: .command)
                    Button("Passo anterior") { lab.go(lab.step - 1) }
                        .keyboardShortcut(.leftArrow, modifiers: .command)
                    Button("Voltar ao início") { lab.go(0) }
                        .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                }
                .disabled(app.route != .network && app.route != .sender)
            }
        }
    }
}

/// O tamanho pedido por `-window`, aplicado à primeira janela que aparecer.
@MainActor
private enum LaunchWindow {
    private static var pending: NSSize?

    static func open(at size: NSSize) {
        pending = size
        // Na primeira atualização da janela, e não quando ela vira a principal: aberto em segundo
        // plano (`open -g`), o app nunca recebe esse aviso.
        NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? NSWindow else { return }
            Task { @MainActor in
                guard let size = pending, window.canBecomeMain else { return }
                pending = nil
                // Nunca abaixo do mínimo que a janela aceita ao arrastar.
                let least = window.contentMinSize
                window.setContentSize(NSSize(width: max(size.width, least.width), height: max(size.height, least.height)))
            }
        }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var app
    @AppStorage("showInspector") private var showInspector = true

    var body: some View {
        NavigationSplitView {
            Sidebar()
        } detail: {
            detail
                .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
        }
        // Aplicado ao split view, e não ao detalhe, o painel vira uma coluna de altura total em
        // vidro, com a sua parte da barra de ferramentas por cima.
        .inspector(isPresented: $showInspector) {
            inspector
                .inspectorColumnWidth(min: 280, ideal: 330, max: 440)
                .background { BehindWindowMaterial().ignoresSafeArea() }
                .toolbar {
                    ToolbarSpacer(.flexible)
                    ToolbarItem(placement: .primaryAction) { inspectorToggle }
                }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) { breadcrumb }
                .sharedBackgroundVisibility(.hidden)
        }
        // Sem `.toolbarBackgroundVisibility(.hidden)`: ele também desliga o efeito de borda da
        // rolagem, e o texto passava por baixo do caminho na barra. O painel segue de altura total.
        .confirmationDialog("Zerar o progresso?", isPresented: Bindable(app).confirmingReset) {
            Button("Zerar", role: .destructive) { app.resetProgress() }
        } message: {
            Text("Apaga o código que você escreveu nos checkpoints, os testes passados, as dicas vistas, os capítulos lidos e os desafios vencidos. Não dá para desfazer.")
        }
    }

    @ViewBuilder private var detail: some View {
        switch app.route {
        case .welcome: WelcomeView()
        case .network: NetworkView()
        case .sender: SenderView()
        case .challenges: ChallengesView()
        case .checkpoint:
            if let checkpoint = app.currentCheckpoint {
                CheckpointView(session: app.session(checkpoint))
                    .id(checkpoint.id)
            }
        case .reading:
            if let reading = app.currentReading {
                ReadingView(reading: reading).id(reading.id)
            }
        }
    }

    @ViewBuilder private var inspector: some View {
        switch app.route {
        case .welcome: WelcomeInspector()
        case .network: NetworkInspector()
        case .sender: SenderInspector()
        case .challenges: ChallengesInspector()
        case .checkpoint:
            if let checkpoint = app.currentCheckpoint {
                CheckpointInspector(session: app.session(checkpoint))
                    .id(checkpoint.id)
            }
        case .reading:
            if let reading = app.currentReading {
                ReadingInspector(reading: reading).id(reading.id)
            }
        }
    }

    private var breadcrumb: some View {
        let (section, title): (String, String) = switch app.route {
        case .welcome: ("TCP do zero", "Boas-vindas")
        case .network: ("Laboratório", "Rede de bolso")
        case .sender: ("Laboratório", "Emissor e retransmissão")
        case .challenges: ("Laboratório", "Desafios")
        case .checkpoint: ("Construa sua pilha", app.currentCheckpoint.map { "\($0.number) · \($0.title)" } ?? "")
        case .reading: ("Fundamentos", app.currentReading?.title ?? "")
        }
        return HStack(spacing: 6) {
            Text(section).foregroundStyle(Theme.secondary)
            Image(systemName: "chevron.compact.right").foregroundStyle(Theme.tertiary)
            Text(title).fontWeight(.semibold)
        }
        .font(.body)
        .lineLimit(1)
        .padding(.horizontal, 6)
    }

    private var inspectorToggle: some View {
        Button { showInspector.toggle() } label: {
            Label(showInspector ? "Esconder o painel" : "Mostrar o painel", systemImage: "sidebar.right")
        }
        .labelStyle(.iconOnly)
        .help(showInspector ? "Esconder o painel (⌥⌘0)" : "Mostrar o painel (⌥⌘0)")
    }
}

struct Sidebar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        // O rodapé fica abaixo da lista, e não num safeAreaInset: numa janela baixa a última
        // linha da lista aparecia por baixo dele.
        VStack(spacing: 0) {
            list
                .safeAreaBar(edge: .top, spacing: 4) { NetworkHeader() }
                .scrollEdgeEffectStyle(.hard, for: .top)
            Divider().padding(.horizontal, 12)
            ProgressFooter()
        }
        // Na raiz da coluna: aplicada só à lista, de dentro da pilha, a largura era ignorada e
        // numa primeira abertura a barra lateral saía com 144 pt, com os nomes cortados.
        .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 340)
    }

    private var list: some View {
        @Bindable var app = app
        return List(selection: Binding(get: { app.route }, set: { if let r = $0 { app.route = r } })) {
            NavigationLink(value: Route.welcome) {
                SidebarLabel(title: "Boas-vindas", symbol: "house")
            }
            Section("Fundamentos") {
                ForEach(Array(app.readings.enumerated()), id: \.element.id) { i, reading in
                    NavigationLink(value: Route.reading(reading.id)) {
                        Label {
                            HStack(spacing: 6) {
                                Text(reading.title).lineLimit(1)
                                Spacer(minLength: 4)
                                if app.progress.isRead(reading.id) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .rowTint(Theme.pass)
                                        .accessibilityLabel("lido")
                                }
                            }
                        } icon: {
                            Image(systemName: "\(i + 1).circle").whiteWhenSelected()
                        }
                        .whiteWhenSelected()
                    }
                }
            }
            Section("Construa sua pilha") {
                ForEach(app.book.checkpoints) { checkpoint in
                    NavigationLink(value: Route.checkpoint(checkpoint.id)) {
                        CheckpointRow(checkpoint: checkpoint, progress: app.progress.progress(checkpoint.id))
                    }
                }
            }
            Section("Laboratório") {
                NavigationLink(value: Route.network) {
                    SidebarLabel(title: "Rede de bolso", symbol: "point.3.connected.trianglepath.dotted")
                }
                NavigationLink(value: Route.sender) {
                    SidebarLabel(title: "Emissor e retransmissão", symbol: "chart.xyaxis.line")
                }
                NavigationLink(value: Route.challenges) {
                    Label {
                        HStack {
                            Text("Desafios")
                            Spacer()
                            Text("\(app.challenges.wonCount)/\(Challenge.all.count)")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .rowTint(app.challenges.wonCount > 0 ? Theme.pass : Theme.secondary)
                        }
                    } icon: {
                        Image(systemName: "flag.checkered").whiteWhenSelected()
                    }
                    .whiteWhenSelected()
                }
            }
        }
        .listStyle(.sidebar)
    }
}

private struct CheckpointRow: View {
    let checkpoint: Checkpoint
    let progress: CheckpointProgress

    var body: some View {
        Label {
            HStack(spacing: 6) {
                Text(checkpoint.title).lineLimit(1)
                Spacer(minLength: 4)
                if progress.solved {
                    Image(systemName: "checkmark.circle.fill").rowTint(Theme.pass)
                } else if progress.total > 0 {
                    Text("\(progress.passed)/\(progress.total)")
                        .font(.subheadline.monospacedDigit())
                        .rowTint(Theme.secondary)
                }
            }
        } icon: {
            Text("\(checkpoint.number)")
                .font(.subheadline.weight(.semibold).monospaced())
                .rowTint(progress.solved ? Theme.pass : Theme.secondary)
        }
        .whiteWhenSelected()
        .help(checkpoint.concept)
    }
}

private struct SidebarLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol).whiteWhenSelected()
        }
        .whiteWhenSelected()
    }
}

/// Cor de um ícone ou selo numa linha da barra lateral. Na linha selecionada vira branco:
/// sobre o azul da seleção as cores do app somem, ainda mais com "Aumentar contraste".
private struct RowTint: ViewModifier {
    @Environment(\.backgroundProminence) private var prominence
    let color: Color

    func body(content: Content) -> some View {
        content.foregroundStyle(prominence == .increased ? AnyShapeStyle(.white) : AnyShapeStyle(color))
    }
}

/// Branco na linha selecionada, e a cor do sistema fora dela. O sistema já faz isso, menos no
/// escuro com "Aumentar contraste", em que deixa texto e ícone num azul-claro apagado sobre
/// o azul da seleção. O ícone de um `Label` não herda o estilo do rótulo: leva o seu.
private struct WhiteWhenSelected: ViewModifier {
    @Environment(\.backgroundProminence) private var prominence

    func body(content: Content) -> some View {
        if prominence == .increased {
            content.foregroundStyle(.white)
        } else {
            content
        }
    }
}

private extension View {
    func rowTint(_ color: Color) -> some View { modifier(RowTint(color: color)) }
    func whiteWhenSelected() -> some View { modifier(WhiteWhenSelected()) }
}

/// Quantas peças da pilha já passaram em todos os testes.
private struct ProgressFooter: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let total = app.book.checkpoints.count
        let solved = app.book.checkpoints.filter { app.progress.progress($0.id).solved }.count
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Progresso")
                Spacer()
                Text("\(solved) de \(total) peças").monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.secondary)
            ProgressView(value: Double(solved), total: Double(max(total, 1)))
                .accessibilityLabel("Progresso")
                .accessibilityValue("\(solved) de \(total) peças")
                .tint(Theme.pass)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }
}

/// O projeto aberto, no topo da barra lateral como no protótipo: a rede de bolso e o cenário.
private struct NetworkHeader: View {
    @Environment(NetworkLab.self) private var lab

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Theme.brand.gradient, in: RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("rede-de-bolso").font(.body.weight(.semibold).monospaced())
                Text("Cenário: \(lab.scenario.title)")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .help("4 nós e 3 enlaces: ana e bia na LAN, o roteador r1, web e o provedor")
        .accessibilityElement(children: .combine)
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
    }
}
