import SwiftUI
import TCPCore

@main
struct TCPDoZeroApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        WindowGroup("TCP do zero") {
            ContentView()
                .environment(app)
                .environment(app.lab)
                .preferredColorScheme(.dark)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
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
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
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
        .font(.system(size: 13))
        .lineLimit(1)
        .padding(.horizontal, 6)
    }

    private var inspectorToggle: some View {
        Button { showInspector.toggle() } label: {
            Label(showInspector ? "Esconder o painel" : "Mostrar o painel", systemImage: "sidebar.right")
                .foregroundStyle(showInspector ? Theme.link : .primary)
        }
        .labelStyle(.iconOnly)
        .help(showInspector ? "Esconder o painel" : "Mostrar o painel")
        .keyboardShortcut("0", modifiers: [.command, .option])
    }
}

struct Sidebar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        list
            .safeAreaInset(edge: .top, spacing: 4) { NetworkHeader() }
            .safeAreaInset(edge: .bottom, spacing: 0) { ProgressFooter() }
    }

    private var list: some View {
        @Bindable var app = app
        return List(selection: Binding(get: { app.route }, set: { if let r = $0 { app.route = r } })) {
            NavigationLink(value: Route.welcome) {
                Label {
                    Text("Boas-vindas")
                } icon: {
                    Image(systemName: "house").foregroundStyle(Theme.link)
                }
            }
            Section("Fundamentos") {
                ForEach(Array(app.readings.enumerated()), id: \.element.id) { i, reading in
                    NavigationLink(value: Route.reading(reading.id)) {
                        Label {
                            Text(reading.title)
                        } icon: {
                            Image(systemName: "\(i + 1).circle").foregroundStyle(Theme.secondary)
                        }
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
                    Label {
                        Text("Rede de bolso")
                    } icon: {
                        Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(Theme.link)
                    }
                }
                NavigationLink(value: Route.sender) {
                    Label {
                        Text("Emissor e retransmissão")
                    } icon: {
                        Image(systemName: "chart.xyaxis.line").foregroundStyle(Theme.link)
                    }
                }
                NavigationLink(value: Route.challenges) {
                    Label {
                        HStack {
                            Text("Desafios")
                            Spacer()
                            Text("\(app.challenges.wonCount)/\(Challenge.all.count)")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(app.challenges.wonCount > 0 ? Theme.pass : Theme.tertiary)
                        }
                    } icon: {
                        Image(systemName: "flag.checkered").foregroundStyle(Theme.link)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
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
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.pass)
                } else if progress.total > 0 {
                    Text("\(progress.passed)/\(progress.total)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.tertiary)
                }
            }
        } icon: {
            Text("\(checkpoint.number)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(progress.solved ? Theme.pass : Theme.secondary)
        }
        .help(checkpoint.concept)
    }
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
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.secondary)
            ProgressView(value: Double(solved), total: Double(max(total, 1)))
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
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color(hex: 0x17907E).gradient, in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 1) {
                Text("rede-de-bolso").font(.system(size: 13, weight: .semibold, design: .monospaced))
                Text("4 nós · 3 enlaces · \(lab.scenario.title.lowercased())")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
    }
}
