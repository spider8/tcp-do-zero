import SwiftUI
import TCPCore

/// Challenges: the entire stack, with the student's pieces, under harsher conditions than unit tests.
struct ChallengesView: View {
    @Environment(AppModel.self) private var app
    @State private var width: CGFloat = 0

    private static let cardWidth: CGFloat = 340
    private static let spacing: CGFloat = 14

    var body: some View {
        let board = app.challenges
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(
                    title: app.t("Challenges", "Desafios"),
                    subtitle: app.t(
                        "The whole stack under harsher conditions than unit tests, with a virtual-clock deadline.",
                        "A pilha inteira sob condições piores que as dos testes, com prazo no relógio virtual."
                    )
                ) {
                    Button { Task { await board.runAll() } } label: {
                        Label(app.t("Run all", "Rodar todos"), systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!board.running.isEmpty)
                }
                piecesNote
                cards
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }

    /// A `Grid` rather than `LazyVGrid` so every card in a row shares height.
    private var cards: some View {
        let all = app.challenges.challenges
        let columns = max(1, Int((width + Self.spacing) / (Self.cardWidth + Self.spacing)))
        let rows = stride(from: 0, to: all.count, by: columns).map {
            Array(all[$0..<min($0 + columns, all.count)])
        }
        return Grid(horizontalSpacing: Self.spacing, verticalSpacing: Self.spacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(row) { ChallengeCard(challenge: $0) }
                }
            }
        }
    }

    private var piecesNote: some View {
        let started = app.lab.started
        let text = started.isEmpty
            ? app.t(
                "You haven't started any piece yet: challenges run with the reference stack and do not count as won.",
                "Você ainda não começou nenhuma peça: os desafios rodam só com a referência e não contam como vencidos."
            )
            : app.t(
                "Using pieces you started: \(started.map(\.title).joined(separator: ", ")). The rest uses the reference stack.",
                "Entram as peças que você começou: \(started.map(\.title).joined(separator: ", ")). O resto é a referência."
            )
        return Label(text, systemImage: started.isEmpty ? "info.circle" : "person.crop.circle.badge.checkmark")
            .font(.callout)
            .foregroundStyle(Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ChallengeCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.textScale) private var scale
    let challenge: Challenge

    var body: some View {
        let board = app.challenges
        let outcome = board.mine[challenge.id]
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(challenge.title).font(.title3.bold())
                Spacer()
                if board.won(challenge) {
                    Label(app.t("won", "vencido"), systemImage: "checkmark.seal.fill")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pass)
                }
            }
            Text(challenge.summary)
                .font(.system(size: 13 * scale))
                .foregroundStyle(Theme.prose)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 14) {
                fact(app.t("Deadline", "Prazo"), Challenge.seconds(challenge.deadline, language: app.language))
                fact(app.t("Stresses", "Põe à prova"), challenge.stresses)
            }
            TimeBar(challenge: challenge, reference: board.reference[challenge.id], outcome: outcome,
                    mine: board.ranWithMine.contains(challenge.id))
            result(outcome)
            Spacer(minLength: 0)
            HStack {
                Button { Task { await board.run(challenge) } } label: {
                    Label(
                        outcome == nil ? app.t("Run", "Rodar") : app.t("Run again", "Rodar de novo"),
                        systemImage: "play.fill"
                    )
                }
                .disabled(board.running.contains(challenge.id))
                if board.running.contains(challenge.id) {
                    ProgressView().controlSize(.small).accessibilityLabel(app.t("Running", "Rodando"))
                }
                Spacer()
                Button {
                    if let scenario = NetworkLab.Scenario(rawValue: challenge.id) {
                        app.lab.choose(scenario)
                        app.route = .network
                    }
                } label: {
                    Label(app.t("View in network", "Ver na rede"), systemImage: "point.3.connected.trianglepath.dotted")
                }
            }
            .controlSize(.small)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
        .overlay {
            if board.won(challenge) {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.pass.opacity(0.4))
            }
        }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            LabelText(name)
            Text(value).font(.callout.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func result(_ outcome: ChallengeBoard.Outcome?) -> some View {
        switch outcome {
        case nil:
            Text(app.t("Not run yet.", "Ainda não rodou.")).font(.callout).foregroundStyle(Theme.secondary)
        case .problem(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(Theme.fail)
                .fixedSize(horizontal: false, vertical: true)
        case .verdict(let verdict):
            VStack(alignment: .leading, spacing: 4) {
                Label(verdict.reason, systemImage: verdict.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(verdict.passed ? Theme.pass : Theme.fail)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verdict.retransmissions == 1
                     ? app.t("1 retransmission along the way.", "1 retransmissão no caminho.")
                     : app.t("\(verdict.retransmissions) retransmissions along the way.", "\(verdict.retransmissions) retransmissões no caminho."))
                    .font(.callout)
                    .foregroundStyle(Theme.secondary)
            }
        }
    }
}

/// Your stack's elapsed time against the deadline, with the reference time marked.
private struct TimeBar: View {
    @Environment(\.appLanguage) private var lang
    let challenge: Challenge
    let reference: Challenge.Verdict?
    let outcome: ChallengeBoard.Outcome?
    /// Run included at least one student piece; otherwise the whole stack was the reference.
    let mine: Bool

    private var who: String {
        mine ? lang.t("yours", "a sua") : lang.t("no custom pieces", "sem peça sua")
    }

    var body: some View {
        let scale = Double(challenge.deadline) * 1.25
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.track)
                    if case .verdict(let v) = outcome {
                        Capsule()
                            .fill(v.passed ? Theme.pass : Theme.fail)
                            .frame(width: max(6, w * min(1, Double(v.endedAt) / scale)))
                    }
                    Rectangle().fill(Theme.text).frame(width: 2, height: 16)
                        .offset(x: w * Double(challenge.deadline) / scale - 1)
                    if let reference {
                        Rectangle().fill(SegmentPalette.color(.ack)).frame(width: 2, height: 16)
                            .offset(x: w * min(1, Double(reference.endedAt) / scale) - 1)
                    }
                }
                .frame(height: 16)
            }
            .frame(height: 16)
            HStack(spacing: 12) {
                key(Theme.text, lang.t("deadline", "prazo"))
                if let reference {
                    key(SegmentPalette.color(.ack), lang.t("reference, ", "referência, ") + Challenge.seconds(reference.endedAt, language: lang))
                }
                if case .verdict(let v) = outcome {
                    key(v.passed ? Theme.pass : Theme.fail, "\(who), \(Challenge.seconds(v.endedAt, language: lang))")
                }
            }
            .font(.subheadline)
            .foregroundStyle(Theme.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lang.t("Time against deadline", "Tempo contra o prazo"))
        .accessibilityValue(summary)
    }

    private var summary: String {
        var parts = [lang.t("deadline ", "prazo de ") + Challenge.seconds(challenge.deadline, language: lang)]
        if let reference {
            parts.append(lang.t("reference in ", "referência em ") + Challenge.seconds(reference.endedAt, language: lang))
        }
        if case .verdict(let v) = outcome {
            let status = v.passed ? lang.t("won", "venceu") : lang.t("failed", "não venceu")
            parts.append(lang.t("\(who) in \(Challenge.seconds(v.endedAt, language: lang)), \(status)",
                                "\(who) em \(Challenge.seconds(v.endedAt, language: lang)), \(status)"))
        }
        return parts.joined(separator: "; ")
    }

    private func key(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Rectangle().fill(color).frame(width: 2, height: 10)
            Text(text).lineLimit(1)
        }
    }
}

/// Challenges inspector: how to read results.
struct ChallengesInspector: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LabelText(app.t("Lab", "Laboratório"))
                Text(app.t("Challenges", "Desafios")).font(Theme.panelTitle)
                MarkdownText(text: app.t(
                    """
                    Checkpoint unit tests inspect one piece at a time. Here it's the entire stack in scenarios built to hurt: back-to-back drops, a reader that barely frees space, two connections competing for the same server.

                    Each challenge runs with the pieces you've started and, for comparison, with the reference stack. You win by delivering every byte intact, closing the connections, and finishing **within the deadline** on the virtual clock.

                    Passing unit tests yet missing a deadline almost always means the sender waits longer than needed: an RTO that fails to reset on a new ack, or a zero window treated as zero instead of 1.
                    """,
                    """
                    Os testes de cada checkpoint olham uma peça de cada vez. Aqui é a pilha inteira, num cenário feito para doer: perdas em sequência, um leitor que quase nunca libera espaço, duas conexões disputando o mesmo servidor.

                    Cada desafio roda com as peças que você começou e, para comparar, com a referência. Vence quem entrega todos os bytes íntegros, fecha as conexões e termina **dentro do prazo** do relógio virtual.

                    Passar nos testes e perder o prazo quer dizer, quase sempre, que o emissor espera mais do que precisa: o RTO que não volta ao inicial com um ack novo, ou uma janela zero tratada como zero, e não como 1.
                    """
                ), size: 13)
                TipBox(
                    title: app.t(
                        "\(app.challenges.wonCount) of \(app.challenges.challenges.count) won",
                        "\(app.challenges.wonCount) de \(app.challenges.challenges.count) vencidos"
                    ),
                    text: app.t(
                        "A challenge only counts as won when run with at least one piece of yours. Open a challenge in the Pocket Network to see where time went.",
                        "Só conta como vencido o desafio que rodou com ao menos uma peça sua. Abra um desafio na rede de bolso para ver onde o tempo foi."
                    )
                )
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }
}
