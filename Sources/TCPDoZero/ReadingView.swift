import SwiftUI
import TCPCore

/// Um capítulo dos Fundamentos, para ler antes (ou no meio) dos checkpoints.
struct ReadingView: View {
    let reading: Reading

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    LabelText("Fundamentos")
                    Text(reading.title).font(.system(size: 30, weight: .bold))
                    Text(reading.summary)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                MarkdownText(text: reading.text, size: 15)
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 24)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }
}

/// O painel de um capítulo: os títulos dele e para onde seguir.
struct ReadingInspector: View {
    @Environment(AppModel.self) private var app
    let reading: Reading

    var body: some View {
        let headings = MarkdownText.blocks(reading.text).compactMap { block -> String? in
            if case .heading(let text) = block { text } else { nil }
        }
        let index = app.readings.firstIndex(of: reading) ?? 0
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    LabelText("Neste capítulo")
                    ForEach(headings, id: \.self) { heading in
                        Text(heading).font(.system(size: 13)).foregroundStyle(Theme.prose)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    LabelText("Fundamentos")
                    ForEach(Array(app.readings.enumerated()), id: \.element.id) { i, other in
                        Button { app.route = .reading(other.id) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(i + 1)").font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(other == reading ? Theme.link : Theme.tertiary)
                                Text(other.title)
                                    .font(.system(size: 13, weight: other == reading ? .semibold : .regular))
                                    .foregroundStyle(other == reading ? Theme.text : Theme.prose)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                if index + 1 < app.readings.count {
                    let next = app.readings[index + 1]
                    Button { app.route = .reading(next.id) } label: {
                        Label("Próximo: \(next.title)", systemImage: "arrow.right")
                    }
                    .buttonStyle(.glass)
                } else if let first = app.book.checkpoints.first {
                    Button { app.route = .checkpoint(first.id) } label: {
                        Label("Começar a pilha: \(first.title)", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.accent)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }
}
