import AppKit
import AVFoundation
import Combine
import Foundation

@MainActor
final class AppState: ObservableObject {
    @Published var decks: [String] = []
    @Published var selectedDeck: String?
    @Published var currentCard: AnkiCard?
    @Published var deckStats: DeckStats?
    @Published var isShowingAnswer: Bool = false
    @Published var statusMessage: String? = "Anki 연결 확인 중..."
    @Published var isLoading: Bool = false
    @Published var isPlayingAudio: Bool = false
    @Published var didCopyEnglishText: Bool = false
    @Published var toastMessage: String?
    @Published var opacity: Double = 0.85
    @Published var stealthHoverMode: Bool = false
    @Published var isHovered: Bool = false

    private let client = AnkiConnectClient()
    private let deckDefaultsKey = "AnkiWidget.SelectedDeck"
    private var audioPlayer: AVAudioPlayer?
    private var syncTimer: Timer?
    private var autoSyncInterval: TimeInterval = 180
    private var toastTask: Task<Void, Never>?
    private var showAnswerTask: Task<Void, Never>?
    private var copyFeedbackTask: Task<Void, Never>?

    var effectiveOpacity: Double {
        if stealthHoverMode && !isHovered {
            return min(opacity, 0.22)
        }
        return opacity
    }

    func initialize() async {
        await refreshDecks()
        await refreshCard()
    }

    func refreshDecks() async {
        do {
            let fetched = try await client.fetchDeckNames()
            decks = fetched.sorted()
            if selectedDeck == nil {
                if let saved = UserDefaults.standard.string(forKey: deckDefaultsKey),
                   decks.contains(saved) {
                    selectedDeck = saved
                } else {
                    selectedDeck = decks.first(where: { $0 != "기본" && $0 != "Default" }) ?? decks.first
                }
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func selectDeck(_ name: String) async {
        showAnswerTask?.cancel()
        showAnswerTask = nil
        selectedDeck = name
        UserDefaults.standard.set(name, forKey: deckDefaultsKey)
        isLoading = true
        isShowingAnswer = false
        defer { isLoading = false }

        do {
            let started = try await client.startDeckReview(deckName: name)
            if !started {
                currentCard = nil
                statusMessage = "'\(name)' 덱에 학습할 카드 없음"
                return
            }
            await refreshCard()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func refreshCard() async {
        showAnswerTask?.cancel()
        showAnswerTask = nil
        isLoading = true
        defer { isLoading = false }

        do {
            if let card = try await client.fetchCurrentCard() {
                if currentCard?.cardId != card.cardId {
                    resetCopyFeedback()
                }
                currentCard = card
                if let currentSelected = selectedDeck {
                    let isSameOrSubdeck = card.deckName == currentSelected
                        || card.deckName.hasPrefix("\(currentSelected)::")
                    if !isSameOrSubdeck {
                        selectedDeck = card.deckName
                    }
                } else {
                    selectedDeck = card.deckName
                }
                isShowingAnswer = false
                statusMessage = nil
                let statsDeck = selectedDeck ?? card.deckName
                Task { [weak self] in
                    let stats = await self?.client.fetchDeckStats(deckName: statsDeck)
                    self?.deckStats = stats
                }
            } else {
                resetCopyFeedback()
                currentCard = nil
                isShowingAnswer = false
                statusMessage = "현재 학습 중인 카드 없음.\n메뉴바에서 덱 선택 필요."
                if let statsDeck = selectedDeck {
                    Task { [weak self] in
                        let stats = await self?.client.fetchDeckStats(deckName: statsDeck)
                        self?.deckStats = stats
                    }
                } else {
                    deckStats = nil
                }
            }
        } catch {
            currentCard = nil
            statusMessage = error.localizedDescription
        }
    }

    func revealAnswer() async {
        guard currentCard != nil, !isShowingAnswer else { return }
        isShowingAnswer = true
        showAnswerTask?.cancel()
        showAnswerTask = Task { [client] in
            guard !Task.isCancelled else { return }
            _ = try? await client.showAnswer()
        }
    }

    func submitAnswer(ease: Int) async {
        guard currentCard != nil else { return }
        stopAudio()
        isLoading = true
        defer { isLoading = false }

        if let pendingShow = showAnswerTask {
            await pendingShow.value
            showAnswerTask = nil
        }

        do {
            let ok = try await client.answerCard(ease: ease)
            if ok {
                isShowingAnswer = false
                resetAutoSyncTimer()
                await refreshCard()
            } else {
                showToast("답변 전송 실패")
            }
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func playAudio() async {
        guard let filename = currentCard?.audioFiles.first else { return }
        stopAudio()
        isPlayingAudio = true
        defer { isPlayingAudio = false }

        do {
            let data = try await client.fetchMediaData(filename: filename)
            let player = try AVAudioPlayer(data: data)
            self.audioPlayer = player
            player.play()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func stopAudio() {
        audioPlayer?.stop()
        audioPlayer = nil
        isPlayingAudio = false
    }

    func copyEnglishText() {
        guard let text = currentCard?.englishText, !text.isEmpty else { return }
        let quoted = "\"\(text)\""
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(quoted, forType: .string)

        copyFeedbackTask?.cancel()
        didCopyEnglishText = true
        showToast("영어 원문 복사됨")
        copyFeedbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            self?.didCopyEnglishText = false
        }
    }

    private func resetCopyFeedback() {
        copyFeedbackTask?.cancel()
        copyFeedbackTask = nil
        didCopyEnglishText = false
    }

    func startAutoSync(interval: TimeInterval = 180) {
        autoSyncInterval = interval
        resetAutoSyncTimer()
    }

    func resetAutoSyncTimer() {
        stopAutoSync()
        syncTimer = Timer.scheduledTimer(withTimeInterval: autoSyncInterval, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.syncCollection()
            }
        }
    }

    func stopAutoSync() {
        syncTimer?.invalidate()
        syncTimer = nil
    }

    func showToast(_ message: String, duration: TimeInterval = 2.0) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    func syncCollection(showFeedback: Bool = false) async {
        do {
            try await client.sync()
            if showFeedback {
                showToast("서버 동기화 완료")
            }
        } catch {
            if showFeedback {
                showToast("동기화 실패")
            }
        }
    }

    func undoLastReview() async {
        stopAudio()
        let previousCardId = currentCard?.cardId
        let deckToReload = selectedDeck ?? currentCard?.deckName
        isLoading = true
        defer { isLoading = false }

        if let pendingShow = showAnswerTask {
            await pendingShow.value
            showAnswerTask = nil
        }

        do {
            let ok = try await client.undo()
            if ok {
                isShowingAnswer = false
                if let deck = deckToReload {
                    await refreshCard()
                    if currentCard?.cardId == previousCardId {
                        isLoading = true
                        try? await client.exitToDeckBrowser()
                        try? await Task.sleep(nanoseconds: 150_000_000)
                        _ = try? await client.startDeckReview(deckName: deck)
                        try? await Task.sleep(nanoseconds: 150_000_000)
                        await refreshCard()
                    }
                } else {
                    await refreshCard()
                }
                if currentCard?.cardId != previousCardId {
                    showToast("이전 카드로 되돌림")
                } else {
                    showToast("이전 학습 취소됨")
                }
            } else {
                showToast("되돌릴 기록 없음")
            }
        } catch {
            showToast(error.localizedDescription)
        }
    }
}
