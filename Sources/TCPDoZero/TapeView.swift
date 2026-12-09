import SwiftUI
import TCPCore

/// A fita do Reassembler depois de um `insert`: o pedaço que chegou, e o fluxo na referência
/// e na peça do aluno, célula por célula. Verde é escrito na saída, âmbar é guardado à espera.
struct TapeView: View {
    let run: TestResult
    /// O passo com a foto a desenhar.
    let upTo: Int

    private static let cell: CGFloat = 22
    private static let gap: CGFloat = 2
    private static let maxCells = 24

    var body: some View {
        let step = run.steps[upTo]
        let shot = step.ref ?? step.snap
        VStack(alignment: .leading, spacing: 6) {
            if let shot {
                HStack(spacing: 10) {
                    LabelText("insert", color: Theme.tertiary).frame(width: 74, alignment: .leading)
                    insertRow(shot)
                }
                HStack(spacing: 10) {
                    Color.clear.frame(width: 74, height: 1)
                    indexRow
                }
                if let ref = step.ref {
                    HStack(spacing: 10) {
                        LabelText("referência", color: Theme.tertiary).frame(width: 74, alignment: .leading)
                        referenceRow(ref)
                    }
                }
                HStack(spacing: 10) {
                    LabelText("sua peça", color: Theme.tertiary).frame(width: 74, alignment: .leading)
                    if let snap = step.snap {
                        studentRow(snap, ref: step.ref)
                    } else {
                        Text("a peça lançou uma exceção neste passo")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.fail)
                            .frame(height: Self.cell)
                    }
                }
                summary(student: step.snap, ref: step.ref)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.tertiary)
                    .frame(width: Self.cell)
            }
        }
    }

    private func insertRow(_ shot: TapeSnapshot) -> some View {
        let range = shot.first..<(shot.first + shot.data.count)
        let chars = Array(shot.data)
        return HStack(spacing: Self.gap) {
            ForEach(0..<count, id: \.self) { i in
                if range.contains(i) {
                    cellBox(String(chars[i - shot.first]), fill: SegmentPalette.color(.data).opacity(0.22), stroke: SegmentPalette.color(.data))
                } else if shot.last, i == range.upperBound {
                    Image(systemName: "flag.checkered")
                        .font(.system(size: 10))
                        .foregroundStyle(SegmentPalette.color(.fin))
                        .frame(width: Self.cell, height: Self.cell)
                        .help("O fluxo acaba aqui")
                } else {
                    Color.clear.frame(width: Self.cell, height: Self.cell)
                }
            }
        }
    }

    private func referenceRow(_ ref: TapeSnapshot) -> some View {
        let written = Array(ref.written)
        let pending = Set(ref.cells ?? [])
        let chars = known
        return HStack(spacing: Self.gap) {
            ForEach(0..<count, id: \.self) { i in
                if i < written.count {
                    cellBox(String(written[i]), fill: Theme.pass.opacity(0.25), stroke: Theme.pass.opacity(0.6))
                } else if pending.contains(i) {
                    cellBox(chars[i].map(String.init) ?? "?", fill: Theme.warn.opacity(0.2), stroke: Theme.warn.opacity(0.7))
                } else {
                    emptyCell(outside: i >= limit(ref))
                }
            }
        }
    }

    /// Da peça do aluno só se vê a saída: o que ficou guardado é só um número.
    private func studentRow(_ snap: TapeSnapshot, ref: TapeSnapshot?) -> some View {
        let written = Array(snap.written)
        let expected = ref.map { Array($0.written) }
        return HStack(spacing: Self.gap) {
            ForEach(0..<count, id: \.self) { i in
                if i < written.count {
                    let wrong = expected.map { i >= $0.count || $0[i] != written[i] } ?? false
                    cellBox(
                        String(written[i]),
                        fill: (wrong ? Theme.fail : Theme.pass).opacity(0.25),
                        stroke: (wrong ? Theme.fail : Theme.pass).opacity(0.7)
                    )
                } else if let expected, i < expected.count {
                    cellBox("", fill: .clear, stroke: Theme.fail.opacity(0.7), dashed: true)
                } else {
                    emptyCell(outside: i >= limit(snap))
                }
            }
        }
    }

    /// O primeiro índice que não cabe: os testes nunca leem da saída, então é a capacidade.
    private func limit(_ shot: TapeSnapshot) -> Int { shot.capacity }

    private func cellBox(_ text: String, fill: Color, stroke: Color, dashed: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .foregroundStyle(Theme.text)
            .frame(width: Self.cell, height: Self.cell)
            .background(fill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(stroke, style: StrokeStyle(lineWidth: 1, dash: dashed ? [3, 2] : []))
            )
    }

    private func emptyCell(outside: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(outside ? Color.clear : Theme.fill)
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 1, dash: outside ? [2, 3] : []))
            )
            .frame(width: Self.cell, height: Self.cell)
    }

    // MARK: Resumo

    private func summary(student: TapeSnapshot?, ref: TapeSnapshot?) -> some View {
        HStack(spacing: 16) {
            legend(Theme.pass, "escrito")
            legend(Theme.warn, "guardado")
            legend(Theme.tertiary, "não cabe", dashed: true)
            Spacer(minLength: 8)
            if let student {
                counter("guardados", student.pending, ref?.pending)
                counter("fechado", student.closed ? "sim" : "não", ref.map { $0.closed ? "sim" : "não" })
            }
        }
        .font(.system(size: 11))
    }

    private func legend(_ color: Color, _ text: String, dashed: Bool = false) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(color, style: StrokeStyle(lineWidth: 1, dash: dashed ? [2, 2] : []))
                .background(dashed ? .clear : color.opacity(0.25), in: RoundedRectangle(cornerRadius: 2))
                .frame(width: 10, height: 10)
            Text(text).foregroundStyle(Theme.secondary).lineLimit(1).fixedSize()
        }
    }

    private func counter<T: Equatable & CustomStringConvertible>(_ name: String, _ mine: T, _ expected: T?) -> some View {
        let wrong = expected.map { $0 != mine } ?? false
        return HStack(spacing: 4) {
            Text(name).foregroundStyle(Theme.secondary)
            Text(mine.description)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(wrong ? Theme.fail : Theme.text)
            if wrong, let expected {
                Text("(referência: \(expected.description))").foregroundStyle(Theme.tertiary)
            }
        }
    }
}
