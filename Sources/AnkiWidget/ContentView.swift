import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject var state: AppState
    let onHide: () -> Void
    let onQuit: () -> Void

    var body: some View {
        ZStack {
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)

            VStack(alignment: .leading, spacing: 8) {
                headerBar

                Divider()
                    .background(Color.white.opacity(0.12))

                cardBody

                Spacer(minLength: 0)

                if let card = state.currentCard {
                    statsBar(for: card)
                }

                actionBar
            }
            .padding(12)

            if let toast = state.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.75))
                        .cornerRadius(8)
                        .padding(.bottom, 46)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .frame(width: 340, height: 300)
        .opacity(state.effectiveOpacity)
        .animation(.easeInOut(duration: 0.15), value: state.effectiveOpacity)
        .animation(.easeInOut(duration: 0.2), value: state.toastMessage)
        .onHover { hovering in
            state.isHovered = hovering
        }
    }

    private var headerDeckTitle: String {
        guard let selected = state.selectedDeck else {
            return state.currentCard?.deckName ?? "Anki"
        }
        if let cardDeck = state.currentCard?.deckName,
           cardDeck != selected,
           cardDeck.hasPrefix("\(selected)::") {
            let sub = String(cardDeck.dropFirst(selected.count + 2))
            return "\(selected) (\(sub))"
        }
        return selected
    }

    private var headerBar: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(state.currentCard != nil ? Color.green.opacity(0.85) : Color.orange.opacity(0.85))
                .frame(width: 7, height: 7)

            Menu {
                if state.decks.isEmpty {
                    Text("덱 없음")
                } else {
                    ForEach(state.decks, id: \.self) { deck in
                        Button {
                            Task { await state.selectDeck(deck) }
                        } label: {
                            if deck == state.selectedDeck {
                                Label(deck, systemImage: "checkmark")
                            } else {
                                Text(deck)
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(headerDeckTitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.secondary.opacity(0.8))
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: false, vertical: true)

            Spacer()

            if let card = state.currentCard, !card.audioFiles.isEmpty {
                Button {
                    Task { await state.playAudio() }
                } label: {
                    Image(systemName: state.isPlayingAudio ? "speaker.wave.2.fill" : "speaker.wave.2")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("오디오 재생")
            }

            Button {
                Task { await state.undoLastReview() }
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(state.isLoading)
            .help("이전 카드로 되돌리기 (Z)")

            Button {
                Task { await state.refreshCard() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .help("새로고침")

            Button(action: onHide) {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .help("숨기기 (⌥Space)")

            Button(action: onQuit) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .help("완전 종료")
        }
    }

    @ViewBuilder
    private var cardBody: some View {
        if let card = state.currentCard {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 8) {
                    if card.questionText.isEmpty {
                        Text("(빈 질문)")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(card.questionAttributed)
                            .foregroundColor(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }

                    if state.isShowingAnswer {
                        Divider()
                            .background(Color.white.opacity(0.15))

                        if card.answerText.isEmpty {
                            Text("(빈 답변)")
                                .font(.system(size: 14))
                                .foregroundColor(.primary.opacity(0.9))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Text(card.answerAttributed)
                                .foregroundColor(.primary.opacity(0.9))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        } else {
            VStack(spacing: 8) {
                Spacer()
                Text(state.statusMessage ?? "카드 불러오는 중...")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                Spacer()
            }
        }
    }

    private func statsBar(for card: AnkiCard) -> some View {
        HStack(spacing: 8) {
            Text(card.queueType.label)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(queueColor(card.queueType))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(queueColor(card.queueType).opacity(0.16))
                .cornerRadius(4)

            Spacer()

            if let stats = state.deckStats {
                HStack(spacing: 8) {
                    statItem(label: "새", count: stats.newCount, type: .new, active: card.queueType == .new)
                    statItem(label: "학습", count: stats.learnCount, type: .learning, active: card.queueType == .learning)
                    statItem(label: "복습", count: stats.reviewCount, type: .review, active: card.queueType == .review)
                }
            }
        }
    }

    private func statItem(label: String, count: Int, type: CardQueueType, active: Bool) -> some View {
        HStack(spacing: 2) {
            Text(label)
                .font(.system(size: 10.5, weight: active ? .bold : .regular))
                .foregroundColor(.secondary)
            Text("\(count)")
                .font(.system(size: 11, weight: active ? .bold : .medium).monospacedDigit())
                .foregroundColor(queueColor(type).opacity(active ? 1.0 : 0.8))
                .underline(active)
        }
    }

    private func queueColor(_ type: CardQueueType) -> Color {
        switch type {
        case .new:
            return Color(red: 0.376, green: 0.647, blue: 0.980) // #60a5fa
        case .learning:
            return Color(red: 0.973, green: 0.443, blue: 0.443) // #f87171
        case .review:
            return Color(red: 0.290, green: 0.871, blue: 0.502) // #4ade80
        }
    }

    @ViewBuilder
    private var actionBar: some View {
        if let card = state.currentCard {
            if !state.isShowingAnswer {
                Button {
                    Task { await state.revealAnswer() }
                } label: {
                    Text("정답 보기 (Space)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.12))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .disabled(state.isLoading)
            } else {
                HStack(spacing: 8) {
                    let visibleButtons = Array(card.buttons.enumerated()).filter { $0.element == 1 || $0.element == 3 }
                    ForEach(visibleButtons, id: \.offset) { idx, ease in
                        let title = easeLabel(ease: ease, index: idx, intervals: card.nextReviews)
                        Button {
                            Task { await state.submitAnswer(ease: ease) }
                        } label: {
                            Text(title)
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(easeColor(ease: ease).opacity(0.22))
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .disabled(state.isLoading)
                    }
                }
            }
        } else {
            HStack(spacing: 6) {
                if let deck = state.selectedDeck, !state.decks.isEmpty {
                    Button {
                        Task { await state.selectDeck(deck) }
                    } label: {
                        Text("'\(deck)' 학습 시작")
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.14))
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .disabled(state.isLoading)
                }

                Button {
                    Task { await state.initialize() }
                } label: {
                    Text("새로고침")
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .disabled(state.isLoading)
            }
        }
    }

    private func easeLabel(ease: Int, index: Int, intervals: [String]) -> String {
        let base: String
        switch ease {
        case 1: base = "Again"
        case 2: base = "Hard"
        case 3: base = "Good"
        case 4: base = "Easy"
        default: base = "\(ease)"
        }
        if index < intervals.count && !intervals[index].isEmpty {
            return "\(base) \(intervals[index])"
        }
        return base
    }

    private func easeColor(ease: Int) -> Color {
        switch ease {
        case 1: return .red
        case 2: return .orange
        case 3: return .green
        case 4: return .blue
        default: return .gray
        }
    }
}

struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
