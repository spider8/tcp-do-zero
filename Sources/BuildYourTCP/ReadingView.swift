import SwiftUI
import TCPCore

/// A Fundamentals chapter, set in a 600 pt serif reading column (~70 characters per line).
struct ReadingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.textScale) private var scale
    let reading: Reading

    var body: some View {
        let index = app.readings.firstIndex(of: reading) ?? 0
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header(index)
                    Divider().padding(.top, 24 * scale).padding(.bottom, 26 * scale)
                    MarkdownText(text: reading.text, size: 17, design: .serif, leading: 0.45)
                    footer(index)
                }
                .frame(maxWidth: 600 * scale, alignment: .leading)
                .padding(.horizontal, 40)
                .padding(.top, 28)
                .padding(.bottom, 48)
                .frame(maxWidth: .infinity)
            }
            .scrollEdgeEffectStyle(.hard, for: .top)
            .onChange(of: app.readingJump) { _, heading in
                guard let heading else { return }
                withAnimation(.smooth) { proxy.scrollTo(heading, anchor: .top) }
                app.readingJump = nil
            }
        }
    }

    private func header(_ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                LabelText(
                    app.t("Chapter \(index + 1) of \(app.readings.count)", "Capítulo \(index + 1) de \(app.readings.count)"),
                    color: Theme.link
                )
                if app.progress.isRead(reading.id) {
                    Pill(text: app.t("Read", "Lido"), color: Theme.pass, symbol: "checkmark")
                }
            }
            .frame(height: 20)
            Text(reading.title)
                .font(Theme.display(scale))
                .tracking(-0.4)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 8 * scale)
            Text(reading.summary)
                .font(.system(size: 18 * scale, design: .serif).italic())
                .foregroundStyle(Theme.secondary)
                .lineSpacing(7 * scale)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16 * scale)
        }
    }

    /// End of the chapter: marks as read and links to the next chapter or Checkpoint 0.
    private func footer(_ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider().padding(.top, 32 * scale)
            if index + 1 < app.readings.count {
                let next = app.readings[index + 1]
                Button { app.route = .reading(next.id) } label: {
                    Label(app.t("Next chapter: \(next.title)", "Próximo capítulo: \(next.title)"), systemImage: "arrow.right")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else if let first = app.book.checkpoints.first {
                Text(app.t(
                    "End of Fundamentals. Now build the stack, starting with the byte stream.",
                    "Fim dos Fundamentos. Agora é escrever a pilha, começando pela fila de bytes."
                ))
                    .font(.system(size: 15 * scale, design: .serif))
                    .foregroundStyle(Theme.secondary)
                Button { app.route = .checkpoint(first.id) } label: {
                    Label(app.t("Start building: \(first.title)", "Começar a pilha: \(first.title)"), systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        // VStack is not lazy, so onAppear would fire immediately; mark read when scrolled into view.
        .onScrollVisibilityChange(threshold: 0.6) { visible in
            if visible { app.progress.markRead(reading.id) }
        }
    }
}

/// Chapter inspector: table of contents for this chapter and navigation across Fundamentals.
struct ReadingInspector: View {
    @Environment(AppModel.self) private var app
    let reading: Reading

    var body: some View {
        let headings = MarkdownText.blocks(reading.text).compactMap { block -> String? in
            if case .heading(let text) = block { text } else { nil }
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    LabelText(app.t("In this chapter", "Neste capítulo")).padding(.bottom, 6)
                    ForEach(headings, id: \.self) { heading in
                        row(heading, selected: false) { app.readingJump = heading }
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    LabelText(app.t("Fundamentals", "Fundamentos")).padding(.bottom, 6)
                    ForEach(Array(app.readings.enumerated()), id: \.element.id) { i, other in
                        row(other.title, number: i + 1, read: app.progress.isRead(other.id), selected: other == reading) {
                            app.route = .reading(other.id)
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }

    private func row(_ title: String, number: Int? = nil, read: Bool = false, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let number {
                    Text("\(number)")
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .foregroundStyle(selected ? Theme.link : Theme.secondary)
                }
                Text(title)
                    .font(.body.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.text : Theme.prose)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if read {
                    Image(systemName: "checkmark")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Theme.pass)
                        .accessibilityLabel(app.t("read", "lido"))
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
