import SwiftUI
import TCPCore

/// Reassembler tape after an `insert`: incoming substring, plus the reference and student streams
/// cell by cell.
struct TapeView: View {
    @Environment(\.appLanguage) private var lang
    let run: TestResult
    /// Step containing the snapshot to render.
    let upTo: Int

    private static let gap: CGFloat = 2
    private static let maxCells = 24
    private static let labelWidth: CGFloat = 78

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
                    row(lang.t("reference", "referência"), cells: cells, description: describe(written: ref.written, cells: cells))
                }
                if let snap = step.snap {
                    let cells = studentCells(snap, ref: step.ref)
                    row(lang.t("yours", "sua peça"), cells: cells, description: describe(written: snap.written, cells: cells))
                } else {
                    HStack(spacing: 10) {
                        LabelText(lang.t("yours", "sua peça")).frame(width: Self.labelWidth, alignment: .leading)
                        Text(lang.t("your piece threw an exception on this step", "a peça lançou uma exceção neste passo"))
                            .font(.callout)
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

    // MARK: Cells

    private var shots: [TapeSnapshot] {
        run.steps[...upTo].compactMap { $0.ref ?? $0.snap }
    }

    private var count: Int {
        let reach = shots.map { max($0.capacity, $0.first + $0.data.count) }.max() ?? 0
        return min(Self.maxCells, max(12, reach))
    }

    /// Character at each index from all substrings seen up to this step.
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

    /// Only the student's written output is observable; buffered bytes are reported as a count.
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
        lang.t(
            "\"\(shot.data)\" starting at index \(shot.first)" + (shot.last ? ", last substring" : ""),
            "\"\(shot.data)\" a partir do índice \(shot.first)" + (shot.last ? ", último pedaço" : "")
        )
    }

    private func describe(written: String, cells: [TapeCell]) -> String {
        var parts = [written.isEmpty
            ? lang.t("nothing written", "nada escrito")
            : lang.t("written \"\(written)\"", "escrito \"\(written)\"")]
        let groups: [(String, (TapeCell) -> Bool)] = [
            (lang.t("buffered", "guardados"), { if case .pending = $0 { true } else { false } }),
            (lang.t("wrong", "errados"), { if case .wrong = $0 { true } else { false } }),
            (lang.t("missing", "faltando"), { $0 == .missing }),
        ]
        for (name, matches) in groups {
            let indices = cells.indices.filter { matches(cells[$0]) }
            if !indices.isEmpty {
                let list = indices.map(String.init).joined(separator: ", ")
                parts.append(lang.t("\(name) at indices \(list)", "\(name) nos índices \(list)"))
            }
        }
        if let first = cells.firstIndex(of: .outside) {
            parts.append(lang.t("beyond capacity from index \(first)", "não cabe a partir do índice \(first)"))
        }
        return parts.joined(separator: "; ")
    }

    // MARK: Summary

    private func summary(student: TapeSnapshot?, ref: TapeSnapshot?) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                GridRow {
                    legend(.written(nil), lang.t("written", "escrito"))
                    legend(.pending(nil), lang.t("buffered", "guardado"))
                }
                GridRow {
                    legend(.wrong(nil), lang.t("wrong", "errado"))
                    legend(.outside, lang.t("beyond capacity", "não cabe"))
                }
            }
            Spacer(minLength: 8)
            if let student {
                VStack(alignment: .trailing, spacing: 4) {
                    counter(lang.t("buffered", "guardados"), student.pending, ref?.pending)
                    let yes = lang.t("yes", "sim")
                    let no = lang.t("no", "não")
                    counter(lang.t("closed", "fechado"), student.closed ? yes : no, ref.map { $0.closed ? yes : no })
                }
            }
        }
        .font(.subheadline)
    }

    private func legend(_ cell: TapeCell, _ text: String) -> some View {
        HStack(spacing: 5) {
            TapeCellView(cell: cell, size: 12)
            Text(text).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lang.t("Legend: \(text)", "Legenda: \(text)"))
    }

    private func counter<T: Equatable & CustomStringConvertible>(_ name: String, _ mine: T, _ expected: T?) -> some View {
        let wrong = expected.map { $0 != mine } ?? false
        return HStack(spacing: 4) {
            Text(name).foregroundStyle(Theme.secondary)
            Text(mine.description)
                .font(.subheadline.weight(.semibold).monospaced())
                .foregroundStyle(wrong ? Theme.fail : Theme.text)
            if wrong, let expected {
                Text(lang.t("(reference: \(expected.description))", "(referência: \(expected.description))")).foregroundStyle(Theme.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// State of a single tape cell. Character is optional for legend icons.
private enum TapeCell: Equatable {
    case incoming(Character)
    /// Marker after the last substring: end of stream.
    case end
    case blank
    case written(Character?)
    case wrong(Character?)
    case pending(Character?)
    /// Reference wrote here, student piece did not.
    case missing
    case free
    case outside
}

private struct TapeCellView: View {
    @Environment(\.appLanguage) private var lang
    static let size: CGFloat = 22

    let cell: TapeCell
    var size: CGFloat = Self.size

    var body: some View {
        switch cell {
        case .blank:
            Color.clear.frame(width: size, height: size)
        case .end:
            Image(systemName: "flag.checkered")
                .font(.caption)
                .foregroundStyle(SegmentPalette.color(.fin))
                .frame(width: size, height: size)
                .help(lang.t("Stream ends here", "O fluxo acaba aqui"))
        default:
            box
        }
    }

    private var box: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
        let style = self.style
        return Text(character.map(String.init) ?? "")
            .font(.callout.weight(.medium).monospaced())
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

/// Diagonal hatch so buffered cells don't rely on amber color alone.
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

/// Marked top-right corner: the cell differs from the reference.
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
