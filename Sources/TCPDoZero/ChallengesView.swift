import SwiftUI
import TCPCore

/// Os desafios: a pilha inteira, com as peças do aluno, sob condições piores que as dos testes.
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
                    title: "Desafios",
                    subtitle: "A pilha inteira sob condições piores que as dos testes, com prazo no relógio virtual."
                ) {
                    Button { Task { await board.runAll() } } label: {
                        Label("Rodar todos", systemImage: "play.fill")
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.accent)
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

    /// Uma `Grid`, e não `LazyVGrid`: só ela dá a altura da linha a todos os cartões dela.
    private var cards: some View {
        let columns = max(1, Int((width + Self.spacing) / (Self.cardWidth + Self.spacing)))
        let rows = stride(from: 0, to: Challenge.all.count, by: columns).map {
            Challenge.all[$0..<min($0 + columns, Challenge.all.count)]
        }
        return Grid(horizontalSpacing: Self.spacing, verticalSpacing: Self.spacing) {
            ForEach(rows, id: \.startIndex) { row in
                GridRow {
                    ForEach(row) { ChallengeCard(challenge: $0) }
                }
            }
        }
    }

    private var piecesNote: some View {
        let started = app.lab.started
        let text = started.isEmpty
            ? "Você ainda não começou nenhuma peça: os desafios rodam só com a referência e não contam como vencidos."
            : "Entram as peças que você começou: \(started.map(\.title).joined(separator: ", ")). O resto é a referência."
        return Label(text, systemImage: started.isEmpty ? "info.circle" : "person.crop.circle.badge.checkmark")
            .font(.system(size: 12))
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
                Text(challenge.title).font(.system(size: 16, weight: .bold))
                Spacer()
                if board.won(challenge) {
                    Label("vencido", systemImage: "checkmark.seal.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.pass)
                }
            }
            Text(challenge.summary)
                .font(.system(size: 12.5 * scale))
                .foregroundStyle(Theme.prose)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                fact("Prazo", Challenge.seconds(challenge.deadline))
                fact("Põe à prova", challenge.stresses)
            }
            TimeBar(challenge: challenge, reference: board.reference[challenge.id], outcome: outcome)
            result(outcome)
            Spacer(minLength: 0)
            HStack {
                Button { Task { await board.run(challenge) } } label: {
                    Label(outcome == nil ? "Rodar" : "Rodar de novo", systemImage: "play.fill")
                }
                .buttonStyle(.glass)
                .disabled(board.running.contains(challenge.id))
                if board.running.contains(challenge.id) {
                    ProgressView().controlSize(.small).accessibilityLabel("Rodando")
                }
                Spacer()
                Button {
                    if let scenario = NetworkLab.Scenario(rawValue: challenge.id) {
                        app.lab.choose(scenario)
                        app.route = .network
                    }
                } label: {
                    Label("Ver na rede", systemImage: "point.3.connected.trianglepath.dotted")
                }
                .buttonStyle(.glass)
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
            Text(value).font(.system(size: 12, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func result(_ outcome: ChallengeBoard.Outcome?) -> some View {
        switch outcome {
        case nil:
            Text("Ainda não rodou.").font(.system(size: 12)).foregroundStyle(Theme.secondary)
        case .problem(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Theme.fail)
                .fixedSize(horizontal: false, vertical: true)
        case .verdict(let verdict):
            VStack(alignment: .leading, spacing: 4) {
                Label(verdict.reason, systemImage: verdict.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(verdict.passed ? Theme.pass : Theme.fail)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verdict.retransmissions == 1 ? "1 retransmissão no caminho." : "\(verdict.retransmissions) retransmissões no caminho.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
            }
        }
    }
}

/// O tempo da sua pilha contra o prazo, com o da referência marcado.
private struct TimeBar: View {
    let challenge: Challenge
    let reference: Challenge.Verdict?
    let outcome: ChallengeBoard.Outcome?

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
                key(Theme.text, "prazo")
                if let reference { key(SegmentPalette.color(.ack), "referência, \(Challenge.seconds(reference.endedAt))") }
                if case .verdict(let v) = outcome { key(v.passed ? Theme.pass : Theme.fail, "a sua, \(Challenge.seconds(v.endedAt))") }
            }
            .font(.system(size: 10.5))
            .foregroundStyle(Theme.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tempo contra o prazo")
        .accessibilityValue(summary)
    }

    private var summary: String {
        var parts = ["prazo de \(Challenge.seconds(challenge.deadline))"]
        if let reference { parts.append("referência em \(Challenge.seconds(reference.endedAt))") }
        if case .verdict(let v) = outcome {
            parts.append("a sua em \(Challenge.seconds(v.endedAt)), " + (v.passed ? "venceu" : "não venceu"))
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

/// O painel dos Desafios: como ler o resultado.
struct ChallengesInspector: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LabelText("Laboratório")
                Text("Desafios").font(.system(size: 20, weight: .bold))
                MarkdownText(text: """
                Os testes de cada checkpoint olham uma peça de cada vez. Aqui é a pilha inteira, num cenário feito para doer: perdas em sequência, um leitor que quase nunca libera espaço, duas conexões disputando o mesmo servidor.

                Cada desafio roda com as peças que você começou e, para comparar, com a referência. Vence quem entrega todos os bytes íntegros, fecha as conexões e termina **dentro do prazo** do relógio virtual.

                Passar nos testes e perder o prazo quer dizer, quase sempre, que o emissor espera mais do que precisa: o RTO que não volta ao inicial com um ack novo, ou uma janela zero tratada como zero, e não como 1.
                """, size: 13)
                TipBox(
                    title: "\(app.challenges.wonCount) de \(Challenge.all.count) vencidos",
                    text: "Só conta como vencido o desafio que rodou com ao menos uma peça sua. Abra um desafio na rede de bolso para ver onde o tempo foi."
                )
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }
}
