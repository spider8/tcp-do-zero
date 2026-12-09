import AppKit
import SwiftUI
import TCPCore

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// Cores e tipos do protótipo "TCP do zero", os mesmos do Parsers e do SQL a fundo.
enum Theme {
    static let text = Color(hex: 0xECECEE)
    static let prose = Color(hex: 0xE4E4E6)
    static let secondary = Color(hex: 0x98989D)
    static let tertiary = Color(hex: 0x6E6E73)
    static let link = Color(hex: 0x6AA5FF)
    /// Tinta dos botões principais (`.buttonStyle(.glassProminent).tint(Theme.accent)`).
    static let accent = Color(hex: 0x3567E0)
    /// Fundo do editor e da margem de números.
    static let panel = Color(hex: 0x1A1A1C)
    static let panelRaised = Color(hex: 0x2A2A2D)
    static let cardRadius: CGFloat = 14
    static let innerRadius: CGFloat = 10
    /// Fundos que podem cair no painel translúcido: branco com opacidade funciona nos dois fundos.
    static let fill = Color.white.opacity(0.05)
    static let selection = Color.white.opacity(0.09)
    static let hairline = Color.white.opacity(0.08)
    static let pass = Color(hex: 0x5BC98A)
    static let fail = Color(hex: 0xF0716B)
    static let warn = Color(hex: 0xF2B15C)

    static let screenTitle = Font.system(size: 22, weight: .bold)
    static let serif = Font.system(size: 15, design: .serif)
    static let mono = Font.system(size: 12, design: .monospaced)

    /// Rótulo em caixa alta e monoespaçado ("CAMADAS", "EMISSOR").
    static func label(_ size: CGFloat = 10) -> Font {
        .system(size: size, weight: .semibold, design: .monospaced)
    }
}

/// Cores do código, as mesmas do Parsers.
enum TokenPalette {
    static let number = Color(hex: 0xF2B15C)
    static let op = Color(hex: 0xF681B4)
    static let identifier = Color(hex: 0x86AEFF)
    static let punctuation = Color(hex: 0xA9B2C4)
    static let type = Color(hex: 0x58D3C4)
    static let keyword = Color(hex: 0xBEA4FF)
    static let string = Color(hex: 0x8FD49A)
}

/// O palco da rede: azul-noite com grade, como no protótipo.
enum Stage {
    static let background = Color(hex: 0x131A36)
    static let border = Color(hex: 0x27356A)
    static let grid = Color.white.opacity(0.035)
    static let node = Color(hex: 0x0E1430)
    static let nodeBorder = Color(hex: 0x3B4A86)
    static let wire = Color(hex: 0x3B4A86)
    static let text = Color(hex: 0xEEF1FB)
    static let muted = Color(hex: 0x93A3D6)
    static let address = Color(hex: 0xC3CBE6)
}

/// Uma cor por família de quadro, a mesma na rede, na lista e no inspector.
enum SegmentPalette {
    static func color(_ tag: FrameTag) -> Color {
        switch tag {
        case .arp: Color(hex: 0xBEA4FF)
        case .syn: Color(hex: 0xF2B15C)
        case .ack: Color(hex: 0x58D3C4)
        case .data: Color(hex: 0x86AEFF)
        case .fin: Color(hex: 0xF681B4)
        case .rst: Theme.fail
        }
    }

    static let lost = Theme.fail
    static let retransmit = Color(hex: 0xF5B964)
}

struct LabelText: View {
    let text: String
    var color: Color = Theme.secondary

    init(_ text: String, color: Color = Theme.secondary) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .font(Theme.label())
            .tracking(1.2)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// Barra flutuante de ações: botões em vidro num só contêiner, para o vidro se fundir quando
/// eles ficam próximos.
struct ActionBar<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: Content

    var body: some View {
        GlassEffectContainer(spacing: spacing) {
            HStack(spacing: spacing) { content }
        }
    }
}

/// Título e subtítulo das telas de trabalho, com um controle opcional à direita.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.screenTitle).foregroundStyle(Theme.text)
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            trailing
        }
    }
}

/// Número em pt-BR: 32.000.
enum Numbers {
    static func integer(_ n: Int) -> String {
        n.formatted(.number.locale(Locale(identifier: "pt_BR")))
    }

    static func ms(_ n: Int) -> String {
        integer(n) + " ms"
    }
}

/// O vidro do painel da direita: deixa a área de trabalho aparecer por trás da janela.
struct BehindWindowMaterial: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        view.material = material
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

extension Theme {
    /// Fundo do `código` no meio do texto.
    static let inlineCode = Color.white.opacity(0.09)
}

/// Pílula de estado ("Resolvido", "3 de 13 testes") em vidro tingido.
struct Pill: View {
    let text: String
    var color: Color = Theme.secondary
    var symbol: String?

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
            Text(text)
        }
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .frame(height: 20)
        .glassEffect(.regular.tint(color.opacity(0.18)), in: .capsule)
    }
}

/// Atalho exibido ao lado do rótulo de um botão.
struct KeyHint: View {
    let keys: String

    var body: some View {
        Text(keys)
            .font(.system(size: 11, weight: .regular))
            .opacity(0.7)
    }
}

/// O Markdown dos enunciados e dicas: parágrafos separados por linha em branco, `código` e
/// **negrito**.
struct MarkdownText: View {
    let text: String
    var size: CGFloat = 14
    var color: Color = Theme.prose

    enum Block: Hashable {
        case paragraph(String)
        case heading(String)
        case list([String])
        case code(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: size * 0.7) {
            ForEach(Array(Self.blocks(text).enumerated()), id: \.offset) { _, block in
                view(block)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder private func view(_ block: Block) -> some View {
        switch block {
        case .paragraph(let text):
            prose(text)
        case .heading(let text):
            Text(text)
                .font(.system(size: size * 1.3, weight: .bold))
                .foregroundStyle(Theme.text)
                .padding(.top, size * 0.6)
        case .list(let items):
            VStack(alignment: .leading, spacing: size * 0.35) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(Theme.tertiary)
                        prose(item)
                    }
                }
            }
        case .code(let code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: size * 0.82, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .lineSpacing(3)
                    .fixedSize()
                    .padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline))
        }
    }

    private func prose(_ text: String) -> some View {
        Text(Self.attributed(text, size: size))
            .foregroundStyle(color)
            .lineSpacing(size * 0.25)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Divide o texto em blocos: linhas em branco separam parágrafos, e dentro de um bloco de
    /// código nada é interpretado.
    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var items: [String] = []
        var code: [String]?

        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))) }
            if !items.isEmpty { blocks.append(.list(items)) }
            paragraph = []
            items = []
        }

        for line in text.components(separatedBy: "\n") {
            if var open = code {
                if line.hasPrefix("```") {
                    blocks.append(.code(open.joined(separator: "\n")))
                    code = nil
                } else {
                    open.append(line)
                    code = open
                }
                continue
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                flush()
                code = []
            } else if trimmed.isEmpty {
                flush()
            } else if trimmed.hasPrefix("## ") {
                flush()
                blocks.append(.heading(String(trimmed.dropFirst(3))))
            } else if trimmed.hasPrefix("- ") {
                if !paragraph.isEmpty { flush() }
                items.append(String(trimmed.dropFirst(2)))
            } else if !items.isEmpty, line.hasPrefix("  ") {
                items[items.count - 1] += " " + trimmed
            } else {
                if !items.isEmpty { flush() }
                paragraph.append(trimmed)
            }
        }
        if let code { blocks.append(.code(code.joined(separator: "\n"))) }
        flush()
        return blocks
    }

    static func attributed(_ markdown: String, size: CGFloat) -> AttributedString {
        var out = (try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(markdown)
        out.font = .system(size: size)
        for run in out.runs {
            guard let intent = run.inlinePresentationIntent else { continue }
            if intent.contains(.code) {
                out[run.range].font = .system(size: size * 0.9, design: .monospaced)
                out[run.range].backgroundColor = Theme.inlineCode
                out[run.range].foregroundColor = Theme.text
            } else if intent.contains(.stronglyEmphasized) {
                out[run.range].font = .system(size: size, weight: .semibold)
                out[run.range].foregroundColor = Theme.text
            }
        }
        return out
    }
}
