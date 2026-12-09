import SwiftUI
import TCPCore

/// A fita do Reassembler depois de um `insert`: o pedaço que chegou, e o fluxo na referência
/// e na peça do aluno, célula por célula. Cada estado tem cor e forma: escrito é cheio,
/// guardado é listrado, errado leva um canto marcado e o que não cabe é tracejado.
struct TapeView: View {
    let run: TestResult
    /// O passo com a foto a desenhar.
    let upTo: Int

    private static let gap: CGFloat = 2
    private static let maxCells = 24
    private static let labelWidth: CGFloat = 74

    var body: some View {
        let step = run.steps[upTo]
        VStack(alignment: .leading, spacing: 6) {
            if let shot = step.ref ?? step.snap {
                row("insert", cells: insertCells(shot), description: insertDescription(shot))
                HStack(spacing: 10) {
                    Color.clear.frame(width: Self.labelWidth, height: 1)
                    indexRow
                }
                if let ref = step.ref {
                    let cells = referenceCells(ref)
                    row("referência", cells: cells, description: describe(written: ref.written, cells: cells))
                }
                if let snap = step.snap {
                    let cells = studentCells(snap, ref: step.ref)
                    row("sua peça", cells: cells, description: describe(written: snap.written, cells: cells))
                } else {
                    HStack(spacing: 10) {
                        LabelText("sua peça").frame(width: Self.labelWidth, alignment: .leading)
                        Text("a peça lançou uma exceção neste passo")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.fail)
                            .frame(height: TapeCellView.size)
                    }
                    .accessibilityElement(children: .combine)
                }
                summary(student: step.snap, ref: step.ref)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ title: String, cells: [TapeCell], description: String) -> some View {
        HStack(spacing: 10) {
            LabelText(title).frame(width: Self.labelWidth, alignment: .leading)
            HStack(spacing: Self.gap) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                    TapeCellView(cell: cell)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(description)
    }

    // MARK: Células

    private var shots: [TapeSnapshot] {
        run.steps[...upTo].compactMap { $0.ref ?? $0.snap }
    }

    private var count: Int {
        let reach = shots.map { max($0.capacity, $0.first + $0.data.count) }.max() ?? 0
        return min(Self.maxCells, max(12, reach))
    }

    /// O caractere de cada índice, pelo que já chegou até este passo.
    private var known: [Int: Character] {
        var chars: [Int: Character] = [:]
        for shot in shots {
            for (k, c) in shot.data.enumerated() { chars[shot.first + k] = c }
        }
        return chars
    }

    private var indexRow: some View {
        HStack(spacing: Self.gap) {
            ForEach(0..<count, id: \.self) { i in
                Text("\(i)")
                    .font(.system(size: Theme.minimumSize, design: .monospaced))
                    .foregroundStyle(Theme.tertiary)
                    .frame(width: TapeCellView.size)
            }
        }
        .accessibilityHidden(true)
    }

    private func insertCells(_ shot: TapeSnapshot) -> [TapeCell] {
        let chars = Array(shot.data)
        let range = shot.first..<(shot.first + chars.count)
        return (0..<count).map { i in
            if range.contains(i) { return .incoming(chars[i - shot.first]) }
            if shot.last, i == range.upperBound { return .end }
            return .blank
        }
    }

    // Os testes nunca leem da saída, então o primeiro índice que não cabe é a capacidade.
    private func referenceCells(_ ref: TapeSnapshot) -> [TapeCell] {
        let written = Array(ref.written)
        let pending = Set(ref.cells ?? [])
        let chars = known
        return (0..<count).map { i in
            if i < written.count { return .written(written[i]) }
            if pending.contains(i) { return .pending(chars[i] ?? "?") }
            return i >= ref.capacity ? .outside : .free
        }
    }

    /// Da peça do aluno só se vê a saída: o que ficou guardado é só um número.
    private func studentCells(_ snap: TapeSnapshot, ref: TapeSnapshot?) -> [TapeCell] {
        let written = Array(snap.written)
        let expected = ref.map { Array($0.written) }
        return (0..<count).map { i in
            if i < written.count {
                let wrong = expected.map { i >= $0.count || $0[i] != written[i] } ?? false
                return wrong ? .wrong(written[i]) : .written(written[i])
            }
            if let expected, i < expected.count { return .missing }
            return i >= snap.capacity ? .outside : .free
        }
    }

    // MARK: VoiceOver

    private func insertDescription(_ shot: TapeSnapshot) -> String {
        "\"\(shot.data)\" a partir do índice \(shot.first)" + (shot.last ? ", último pedaço" : "")
    }

    private func describe(written: String, cells: [TapeCell]) -> String {
        var parts = [written.isEmpty ? "nada escrito" : "escrito \"\(written)\""]
        let groups: [(String, (TapeCell) -> Bool)] = [
            ("guardados", { if case .pending = $0 { true } else { false } }),
            ("errados", { if case .wrong = $0 { true } else { false } }),
            ("faltando", { $0 == .missing }),
        ]
        for (name, matches) in groups {
            let indices = cells.indices.filter { matches(cells[$0]) }
            if !indices.isEmpty { parts.append("\(name) nos índices " + indices.map(String.init).joined(separator: ", ")) }
        }
        if let first = cells.firstIndex(of: .outside) { parts.append("não cabe a partir do índice \(first)") }
        return parts.joined(separator: "; ")
    }

    // MARK: Resumo

    private func summary(student: TapeSnapshot?, ref: TapeSnapshot?) -> some View {
        HStack(alignment: .top, spacing: 16) {
            // Quatro itens numa grade: numa linha só, com `fixedSize`, alargavam a tela.
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                GridRow {
                    legend(.written(nil), "escrito")
                    legend(.pending(nil), "guardado")
                }
                GridRow {
                    legend(.wrong(nil), "errado")
                    legend(.outside, "não cabe")
                }
            }
            Spacer(minLength: 8)
            if let student {
                VStack(alignment: .trailing, spacing: 4) {
                    counter("guardados", student.pending, ref?.pending)
                    counter("fechado", student.closed ? "sim" : "não", ref.map { $0.closed ? "sim" : "não" })
                }
            }
        }
        .font(.system(size: 11))
    }

    private func legend(_ cell: TapeCell, _ text: String) -> some View {
        HStack(spacing: 5) {
            TapeCellView(cell: cell, size: 12)
            Text(text).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Legenda: \(text)")
    }

    private func counter<T: Equatable & CustomStringConvertible>(_ name: String, _ mine: T, _ expected: T?) -> some View {
        let wrong = expected.map { $0 != mine } ?? false
        return HStack(spacing: 4) {
            Text(name).foregroundStyle(Theme.secondary)
            Text(mine.description)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(wrong ? Theme.fail : Theme.text)
            if wrong, let expected {
                Text("(referência: \(expected.description))").foregroundStyle(Theme.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// O estado de uma célula da fita. O caractere é opcional para a legenda, que só mostra a forma.
private enum TapeCell: Equatable {
    case incoming(Character)
    /// Depois do último pedaço: o fim do fluxo.
    case end
    case blank
    case written(Character?)
    case wrong(Character?)
    case pending(Character?)
    /// A referência escreveu aqui e a peça não.
    case missing
    case free
    case outside
}

private struct TapeCellView: View {
    static let size: CGFloat = 22

    let cell: TapeCell
    var size: CGFloat = Self.size

    var body: some View {
        switch cell {
        case .blank:
            Color.clear.frame(width: size, height: size)
        case .end:
            Image(systemName: "flag.checkered")
                .font(.system(size: 10))
                .foregroundStyle(SegmentPalette.color(.fin))
                .frame(width: size, height: size)
                .help("O fluxo acaba aqui")
        default:
            box
        }
    }

    private var box: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
        let style = self.style
        return Text(character.map(String.init) ?? "")
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .foregroundStyle(Theme.text)
            .frame(width: size, height: size)
            .background {
                ZStack {
                    shape.fill(style.fill)
                    if let hatch = style.hatch {
                        Hatch().stroke(hatch, lineWidth: 1).clipShape(shape)
                    }
                }
            }
            .overlay {
                shape.strokeBorder(style.stroke, style: StrokeStyle(lineWidth: style.lineWidth, dash: style.dash))
                if style.corner {
                    Corner(length: size * 0.4).fill(Theme.fail).clipShape(shape)
                }
            }
    }

    private var character: Character? {
        switch cell {
        case .incoming(let c): c
        case .written(let c), .wrong(let c), .pending(let c): c
        default: nil
        }
    }

    private struct Style {
        var fill: Color = .clear
        var stroke: Color
        var lineWidth: CGFloat = 1
        var dash: [CGFloat] = []
        var hatch: Color?
        var corner = false
    }

    private var style: Style {
        switch cell {
        case .incoming:
            let blue = SegmentPalette.color(.data)
            return Style(fill: blue.opacity(0.22), stroke: blue)
        case .written:
            return Style(fill: Theme.pass.opacity(0.22), stroke: Theme.pass.opacity(0.7))
        case .wrong:
            return Style(fill: Theme.fail.opacity(0.22), stroke: Theme.fail, lineWidth: 1.5, corner: true)
        case .pending:
            return Style(fill: Theme.warn.opacity(0.1), stroke: Theme.warn.opacity(0.8), hatch: Theme.warn.opacity(0.35))
        case .missing:
            return Style(stroke: Theme.fail, dash: [3, 2], corner: true)
        case .free:
            return Style(fill: Theme.fill, stroke: Theme.hairline)
        case .outside:
            return Style(stroke: Theme.tertiary.opacity(0.6), dash: [2, 3])
        case .end, .blank:
            return Style(stroke: .clear)
        }
    }
}

/// Listras diagonais, para o guardado não depender só do âmbar.
private struct Hatch: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += 5
        }
        return path
    }
}

/// O canto de cima à direita, marcado: a célula difere da referência.
private struct Corner: Shape {
    let length: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.maxX - length, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + length))
            path.closeSubpath()
        }
    }
}
