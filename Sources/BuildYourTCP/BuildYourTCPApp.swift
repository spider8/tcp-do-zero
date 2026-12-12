import SwiftUI
import TCPCore

@main
struct BuildYourTCPApp: App {
    @State private var app = AppModel()
    @AppStorage("textScale") private var textScale = 1.0
    @AppStorage("showInspector") private var showInspector = true

    init() {
        // `-appearance light`, `dark`, `light-hc`, or `dark-hc` on the command line to inspect
        // screens in any appearance without changing System Settings.
        let names: [String: NSAppearance.Name] = [
            "light": .aqua, "dark": .darkAqua,
            "light-hc": .accessibilityHighContrastAqua, "dark-hc": .accessibilityHighContrastDarkAqua,
        ]
        if let key = UserDefaults.standard.string(forKey: "appearance"), let name = names[key] {
            NSApplication.shared.appearance = NSAppearance(named: name)
        }
        // `-window 1100x680` opens the window at a fixed size.
        let size = (UserDefaults.standard.string(forKey: "window") ?? "").split(separator: "x").compactMap { Double($0) }
        if size.count == 2 { LaunchWindow.open(at: NSSize(width: size[0], height: size[1])) }
    }

    var body: some Scene {
        // Fixed id so macOS recognizes the saved window across updates.
        WindowGroup(app.t("Build Your TCP", "TCP do zero"), id: "main") {
            ContentView()
                .environment(app)
                .environment(app.lab)
                .environment(\.textScale, textScale)
                .environment(\.appLanguage, app.language)
                // Minimum height only: minimum width comes from the three columns.
                .frame(minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            SidebarCommands()
            CommandGroup(after: .appInfo) {
                Button(app.t("Reset Progress…", "Zerar o progresso…")) { app.confirmingReset = true }
            }
            CheckpointCommands(language: app.language)
            CommandGroup(after: .sidebar) {
                Button(showInspector
                       ? app.t("Hide Inspector", "Esconder o painel")
                       : app.t("Show Inspector", "Mostrar o painel")) { showInspector.toggle() }
                    .keyboardShortcut("0", modifiers: [.command, .option])
                Divider()
                Button(app.t("Larger Text", "Aumentar o texto")) { textScale = TextScale.step(textScale, by: 1) }
                    .keyboardShortcut("+", modifiers: .command)
                    .disabled(textScale >= TextScale.steps.last!)
                Button(app.t("Smaller Text", "Diminuir o texto")) { textScale = TextScale.step(textScale, by: -1) }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(textScale <= TextScale.steps.first!)
                Button(app.t("Actual Size", "Tamanho original do texto")) { textScale = 1 }
                    .keyboardShortcut("0", modifiers: .command)
                    .disabled(textScale == 1)
            }
            CommandGroup(replacing: .help) {
                Button(app.t("Welcome & Stack Map", "Boas-vindas e mapa da pilha")) { app.route = .welcome }
                Button(app.t("First Chapter: ", "Primeiro capítulo: ") + (app.readings.first?.title ?? "")) {
                    if let first = app.readings.first { app.route = .reading(first.id) }
                }
                Divider()
                Link(app.t("Stanford CS 144 Website", "Site do CS 144 de Stanford"), destination: URL(string: "https://cs144.github.io/")!)
            }
            // Outside Pocket Network and Sender, ⌘↩ runs checkpoint tests; disabled items pass the shortcut through.
            CommandMenu(app.t("Network", "Rede")) {
                let lab = app.lab
                Group {
                    Button(lab.playing ? app.t("Pause", "Pausar") : app.t("Play", "Reproduzir")) { lab.togglePlay() }
                        .keyboardShortcut(.return, modifiers: .command)
                    Button(app.t("Next Step", "Passo seguinte")) { lab.go(lab.step + 1) }
                        .keyboardShortcut(.rightArrow, modifiers: .command)
                    Button(app.t("Previous Step", "Passo anterior")) { lab.go(lab.step - 1) }
                        .keyboardShortcut(.leftArrow, modifiers: .command)
                    Button(app.t("Jump to Start", "Voltar ao início")) { lab.go(0) }
                        .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                }
                .disabled(app.route != .network && app.route != .sender)
            }
            CommandMenu(app.t("Language", "Idioma")) {
                Picker(app.t("Language", "Idioma"), selection: Binding(get: { app.language }, set: { app.setLanguage($0) })) {
                    ForEach(AppLanguage.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        }
    }
}

/// Applies the size requested by `-window` to the first window that appears.
@MainActor
private enum LaunchWindow {
    private static var pending: NSSize?

    static func open(at size: NSSize) {
        pending = size
        NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? NSWindow else { return }
            Task { @MainActor in
                guard let size = pending, window.canBecomeMain else { return }
                pending = nil
                let least = window.contentMinSize
                window.setContentSize(NSSize(width: max(size.width, least.width), height: max(size.height, least.height)))
            }
        }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var app
    @AppStorage("showInspector") private var showInspector = true
    /// Below this, the breadcrumb drops its section so the checkpoint's Test button stays in the
    /// toolbar instead of moving to the overflow menu.
    @State private var narrowDetail = false

    var body: some View {
        NavigationSplitView {
            Sidebar()
        } detail: {
            detail
                .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
                .onGeometryChange(for: Bool.self) { $0.size.width < 640 } action: { narrowDetail = $0 }
        }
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
        .confirmationDialog(app.t("Reset progress?", "Zerar o progresso?"), isPresented: Bindable(app).confirmingReset) {
            Button(app.t("Reset", "Zerar"), role: .destructive) { app.resetProgress() }
            Button(app.t("Cancel", "Cancelar"), role: .cancel) {}
        } message: {
            Text(app.t(
                "Deletes your English progress: the code you wrote in the checkpoints, passed tests, revealed hints, read chapters, and won challenges. This cannot be undone.",
                "Apaga o progresso em português: o código que você escreveu nos checkpoints, os testes passados, as dicas vistas, os capítulos lidos e os desafios vencidos. Não dá para desfazer."
            ))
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
                    .id("\(checkpoint.id)-\(app.language.rawValue)")
            }
        case .reading:
            if let reading = app.currentReading {
                ReadingView(reading: reading).id("\(reading.id)-\(app.language.rawValue)")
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
                    .id("\(checkpoint.id)-\(app.language.rawValue)")
            }
        case .reading:
            if let reading = app.currentReading {
                ReadingInspector(reading: reading).id("\(reading.id)-\(app.language.rawValue)")
            }
        }
    }

    private var breadcrumb: some View {
        let (section, title): (String, String) = switch app.route {
        case .welcome: (app.t("Build Your TCP", "TCP do zero"), app.t("Welcome", "Boas-vindas"))
        case .network: (app.t("Lab", "Laboratório"), app.t("Pocket Network", "Rede de bolso"))
        case .sender: (app.t("Lab", "Laboratório"), app.t("Sender & Retransmission", "Emissor e retransmissão"))
        case .challenges: (app.t("Lab", "Laboratório"), app.t("Challenges", "Desafios"))
        case .checkpoint: (app.t("Build Your Stack", "Construa sua pilha"), app.currentCheckpoint.map { "\($0.number) · \($0.title)" } ?? "")
        case .reading: (app.t("Fundamentals", "Fundamentos"), app.currentReading?.title ?? "")
        }
        return HStack(spacing: 6) {
            if !narrowDetail {
                Text(section).foregroundStyle(Theme.secondary)
                Image(systemName: "chevron.compact.right").foregroundStyle(Theme.tertiary)
            }
            Text(title).fontWeight(.semibold)
        }
        .font(.body)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 6)
        // A new identity makes the toolbar measure the item again when the window grows back;
        // otherwise it keeps the narrow width and truncates the section.
        .id(narrowDetail)
    }

    private var inspectorToggle: some View {
        Button { showInspector.toggle() } label: {
            Label(showInspector
                  ? app.t("Hide Inspector", "Esconder o painel")
                  : app.t("Show Inspector", "Mostrar o painel"),
                  systemImage: "sidebar.right")
        }
        .labelStyle(.iconOnly)
        .help(showInspector
              ? app.t("Hide inspector (⌥⌘0)", "Esconder o painel (⌥⌘0)")
              : app.t("Show inspector (⌥⌘0)", "Mostrar o painel (⌥⌘0)"))
    }
}

struct Sidebar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            list
                .safeAreaBar(edge: .top, spacing: 4) { NetworkHeader() }
                .scrollEdgeEffectStyle(.hard, for: .top)
            Divider().padding(.horizontal, 12)
            ProgressFooter()
        }
        .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 340)
    }

    private var list: some View {
        @Bindable var app = app
        return List(selection: Binding(get: { app.route }, set: { if let r = $0 { app.route = r } })) {
            NavigationLink(value: Route.welcome) {
                SidebarLabel(title: app.t("Welcome", "Boas-vindas"), symbol: "house")
            }
            Section(app.t("Fundamentals", "Fundamentos")) {
                ForEach(Array(app.readings.enumerated()), id: \.element.id) { i, reading in
                    NavigationLink(value: Route.reading(reading.id)) {
                        Label {
                            HStack(spacing: 6) {
                                Text(reading.title).lineLimit(1)
                                Spacer(minLength: 4)
                                if app.progress.isRead(reading.id) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .rowTint(Theme.pass)
                                        .accessibilityLabel(app.t("read", "lido"))
                                }
                            }
                        } icon: {
                            Image(systemName: "\(i + 1).circle").whiteWhenSelected()
                        }
                        .whiteWhenSelected()
                    }
                }
            }
            Section(app.t("Build Your Stack", "Construa sua pilha")) {
                ForEach(app.book.checkpoints) { checkpoint in
                    NavigationLink(value: Route.checkpoint(checkpoint.id)) {
                        CheckpointRow(checkpoint: checkpoint, progress: app.progress.progress(checkpoint.id))
                    }
                }
            }
            Section(app.t("Lab", "Laboratório")) {
                NavigationLink(value: Route.network) {
                    SidebarLabel(title: app.t("Pocket Network", "Rede de bolso"), symbol: "point.3.connected.trianglepath.dotted")
                }
                NavigationLink(value: Route.sender) {
                    SidebarLabel(title: app.t("Sender & Retransmission", "Emissor e retransmissão"), symbol: "chart.xyaxis.line")
                }
                NavigationLink(value: Route.challenges) {
                    Label {
                        HStack {
                            Text(app.t("Challenges", "Desafios"))
                            Spacer()
                            Text("\(app.challenges.wonCount)/\(app.challenges.challenges.count)")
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

private struct RowTint: ViewModifier {
    @Environment(\.backgroundProminence) private var prominence
    let color: Color

    func body(content: Content) -> some View {
        content.foregroundStyle(prominence == .increased ? AnyShapeStyle(.white) : AnyShapeStyle(color))
    }
}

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

/// How many stack pieces have passed every test.
private struct ProgressFooter: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let total = app.book.checkpoints.count
        let solved = app.book.checkpoints.filter { app.progress.progress($0.id).solved }.count
        let progressText = app.t("\(solved) of \(total) pieces", "\(solved) de \(total) peças")
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(app.t("Progress", "Progresso"))
                Spacer()
                Text(progressText).monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.secondary)
            ProgressView(value: Double(solved), total: Double(max(total, 1)))
                .accessibilityLabel(app.t("Progress", "Progresso"))
                .accessibilityValue(progressText)
                .tint(Theme.pass)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }
}

/// Project badge at the top of the sidebar: the pocket network and active scenario.
private struct NetworkHeader: View {
    @Environment(AppModel.self) private var app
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
                Text(app.t("pocket-network", "rede-de-bolso")).font(.body.weight(.semibold).monospaced())
                Text(app.t("Scenario: ", "Cenário: ") + lab.scenario.title(language: app.language))
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .help(app.t(
            "4 nodes and 3 links: ana and bia on the LAN, router r1, web, and the ISP",
            "4 nós e 3 enlaces: ana e bia na LAN, o roteador r1, web e o provedor"
        ))
        .accessibilityElement(children: .combine)
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
    }
}
