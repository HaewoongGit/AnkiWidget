import Foundation
import SwiftUI

enum CardQueueType: Sendable, Equatable {
    case new
    case learning
    case review

    var label: String {
        switch self {
        case .new: return "새 카드"
        case .learning: return "학습 중"
        case .review: return "복습"
        }
    }
}

struct DeckStats: Sendable, Equatable {
    let newCount: Int
    let learnCount: Int
    let reviewCount: Int
}

struct AnkiCard: Sendable, Equatable {
    let cardId: Int
    let deckName: String
    let questionHTML: String
    let answerHTML: String
    let questionText: String
    let answerText: String
    let questionAttributed: AttributedString
    let answerAttributed: AttributedString
    let buttons: [Int]
    let nextReviews: [String]
    let audioFiles: [String]
    let englishText: String
    let queueType: CardQueueType
}

enum AnkiConnectError: LocalizedError {
    case invalidURL
    case ankiNotRunning
    case reviewNotActive
    case apiError(String)
    case decodingError

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "잘못된 AnkiConnect 주소"
        case .ankiNotRunning:
            return "Anki 연결 실패 (Anki 실행 및 AnkiConnect 애드온 확인 필요)"
        case .reviewNotActive:
            return "현재 학습 중인 덱 없음.\n덱을 선택해 학습 시작."
        case .apiError(let msg):
            return "Anki 오류: \(msg)"
        case .decodingError:
            return "응답 데이터 파싱 실패"
        }
    }
}

final class AnkiConnectClient: Sendable {
    private let endpoint = URL(string: "http://127.0.0.1:8765")
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3.0
        config.timeoutIntervalForResource = 5.0
        self.session = URLSession(configuration: config)
    }

    func fetchDeckNames() async throws -> [String] {
        let data = try await sendRequest(action: "deckNames", params: nil)
        let decoded = try JSONDecoder().decode(AnkiResponse<[String]>.self, from: data)
        if let error = decoded.error {
            throw AnkiConnectError.apiError(error)
        }
        return decoded.result ?? []
    }

    func startDeckReview(deckName: String) async throws -> Bool {
        let data = try await sendRequest(action: "guiDeckReview", params: ["name": deckName])
        let decoded = try JSONDecoder().decode(AnkiResponse<Bool>.self, from: data)
        if let error = decoded.error {
            throw AnkiConnectError.apiError(error)
        }
        return decoded.result ?? false
    }

    func fetchCurrentCard() async throws -> AnkiCard? {
        let data = try await sendRequest(action: "guiCurrentCard", params: nil)
        let decoded = try JSONDecoder().decode(AnkiResponse<CurrentCardPayload?>.self, from: data)
        if let error = decoded.error {
            if error.localizedCaseInsensitiveContains("Gui review is not currently active") {
                throw AnkiConnectError.reviewNotActive
            }
            throw AnkiConnectError.apiError(error)
        }
        guard let payload = decoded.result ?? nil else {
            return nil
        }

        let questionTagged = HTMLCleaner.clean(payload.question ?? "", keepFormattingTags: true)
        let rawAnswerTagged = HTMLCleaner.clean(payload.answer ?? "", keepFormattingTags: true)

        let questionPlain = HTMLCleaner.stripFormattingTags(questionTagged)
        let rawAnswerPlain = HTMLCleaner.stripFormattingTags(rawAnswerTagged)

        let answerTagged = stripFrontFromAnswer(
            frontPlain: questionPlain,
            answerTagged: rawAnswerTagged,
            answerPlain: rawAnswerPlain
        )
        let answerPlain = HTMLCleaner.stripFormattingTags(answerTagged)
        let audioFiles = Self.extractAudioFiles(from: payload.fields)
        let englishText = Self.extractEnglishText(from: payload.fields)
        let queueType = await fetchCardQueueType(cardId: payload.cardId)

        return AnkiCard(
            cardId: payload.cardId,
            deckName: payload.deckName ?? "Anki",
            questionHTML: payload.question ?? "",
            answerHTML: payload.answer ?? "",
            questionText: questionPlain,
            answerText: answerPlain,
            questionAttributed: HTMLCleaner.toAttributedString(questionTagged, fontSize: 15, baseWeight: .medium),
            answerAttributed: HTMLCleaner.toAttributedString(answerTagged, fontSize: 14, baseWeight: .regular),
            buttons: payload.buttons ?? [1, 2, 3, 4],
            nextReviews: payload.nextReviews ?? [],
            audioFiles: audioFiles,
            englishText: englishText,
            queueType: queueType
        )
    }

    func fetchCardQueueType(cardId: Int) async -> CardQueueType {
        do {
            let data = try await sendRequest(action: "cardsInfo", params: ["cards": [cardId]])
            let decoded = try JSONDecoder().decode(AnkiResponse<[CardInfoPayload]>.self, from: data)
            if let info = decoded.result?.first {
                switch info.queue {
                case 0: return .new
                case 1, 3: return .learning
                case 2: return .review
                default:
                    switch info.type {
                    case 0: return .new
                    case 1, 3: return .learning
                    default: return .review
                    }
                }
            }
        } catch {
            return .review
        }
        return .review
    }

    func fetchDeckStats(deckName: String) async -> DeckStats? {
        do {
            let data = try await sendRequest(action: "getDeckStats", params: ["decks": [deckName]])
            let decoded = try JSONDecoder().decode(AnkiResponse<[String: DeckStatPayload]>.self, from: data)
            guard let stat = decoded.result?.values.first else {
                return nil
            }
            return DeckStats(
                newCount: stat.new_count ?? 0,
                learnCount: stat.learn_count ?? 0,
                reviewCount: stat.review_count ?? 0
            )
        } catch {
            return nil
        }
    }

    func fetchMediaData(filename: String) async throws -> Data {
        let data = try await sendRequest(action: "retrieveMediaFile", params: ["filename": filename])
        let decoded = try JSONDecoder().decode(AnkiResponse<String?>.self, from: data)
        if let error = decoded.error {
            throw AnkiConnectError.apiError(error)
        }
        guard let base64 = decoded.result ?? nil,
              let mediaData = Data(base64Encoded: base64) else {
            throw AnkiConnectError.decodingError
        }
        return mediaData
    }

    func sync() async throws {
        let data = try await sendRequest(action: "sync", params: nil)
        let decoded = try JSONDecoder().decode(AnkiResponse<String?>.self, from: data)
        if let error = decoded.error {
            throw AnkiConnectError.apiError(error)
        }
    }

    func showAnswer() async throws -> Bool {
        let data = try await sendRequest(action: "guiShowAnswer", params: nil)
        let decoded = try JSONDecoder().decode(AnkiResponse<Bool>.self, from: data)
        if let error = decoded.error {
            throw AnkiConnectError.apiError(error)
        }
        return decoded.result ?? false
    }

    func answerCard(ease: Int) async throws -> Bool {
        let actions: [[String: Any]] = [
            ["action": "guiShowAnswer", "version": 6],
            ["action": "guiAnswerCard", "version": 6, "params": ["ease": ease]]
        ]
        let data = try await sendRequest(action: "multi", params: ["actions": actions])
        let decoded = try JSONDecoder().decode(AnkiResponse<[AnkiResponse<Bool>]>.self, from: data)
        if let error = decoded.error {
            throw AnkiConnectError.apiError(error)
        }
        guard let results = decoded.result, results.count >= 2 else {
            return false
        }
        let answerResult = results[1]
        if let error = answerResult.error {
            throw AnkiConnectError.apiError(error)
        }
        return answerResult.result ?? false
    }

    func undo() async throws -> Bool {
        let actions: [[String: Any]] = [
            ["action": "guiUndo", "version": 6]
        ]
        let data = try await sendRequest(action: "multi", params: ["actions": actions])
        let decoded = try JSONDecoder().decode(AnkiResponse<[AnkiResponse<Bool>]>.self, from: data)
        if let error = decoded.error {
            throw AnkiConnectError.apiError(error)
        }
        guard let first = decoded.result?.first else {
            return false
        }
        if let error = first.error {
            if error.localizedCaseInsensitiveContains("Nothing to undo") {
                return false
            }
            throw AnkiConnectError.apiError(error)
        }
        return first.result ?? false
    }

    func exitToDeckBrowser() async throws {
        _ = try await sendRequest(action: "guiDeckBrowser", params: nil)
    }

    private func sendRequest(action: String, params: [String: Any]?) async throws -> Data {
        guard let url = endpoint else {
            throw AnkiConnectError.invalidURL
        }

        var body: [String: Any] = [
            "action": action,
            "version": 6
        ]
        if let params {
            body["params"] = params
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        do {
            let (data, _) = try await session.data(for: request)
            return data
        } catch {
            throw AnkiConnectError.ankiNotRunning
        }
    }

    private func stripFrontFromAnswer(frontPlain: String, answerTagged: String, answerPlain: String) -> String {
        let frontLines = frontPlain
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "---" }

        let taggedLines = answerTagged
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)

        let nonEmptyEntries: [(index: Int, plain: String)] = taggedLines.enumerated().compactMap { idx, line in
            let plain = HTMLCleaner.stripFormattingTags(line).trimmingCharacters(in: .whitespacesAndNewlines)
            if plain.isEmpty || plain == "---" { return nil }
            return (idx, plain)
        }

        guard !frontLines.isEmpty, nonEmptyEntries.count > frontLines.count else {
            return HTMLCleaner.trimEdgeDividers(answerTagged)
        }

        // Find contiguous match of frontLines anywhere inside nonEmptyEntries
        let limit = nonEmptyEntries.count - frontLines.count
        for start in 0...limit {
            let slice = nonEmptyEntries[start..<(start + frontLines.count)].map(\.plain)
            if slice == frontLines {
                let firstIdx = nonEmptyEntries[start].index
                let lastIdx = nonEmptyEntries[start + frontLines.count - 1].index
                var remaining = taggedLines
                remaining.removeSubrange(firstIdx...lastIdx)
                let joined = remaining.joined(separator: "\n")
                return HTMLCleaner.trimEdgeDividers(joined)
            }
        }

        return HTMLCleaner.trimEdgeDividers(answerTagged)
    }
}

private struct AnkiResponse<T: Decodable>: Decodable {
    let result: T?
    let error: String?
}

private struct CurrentCardPayload: Decodable {
    let cardId: Int
    let deckName: String?
    let question: String?
    let answer: String?
    let buttons: [Int]?
    let nextReviews: [String]?
    let fields: [String: FieldPayload]?
}

private struct FieldPayload: Decodable {
    let value: String?
    let order: Int?
}

private struct CardInfoPayload: Decodable {
    let queue: Int?
    let type: Int?
}

private struct DeckStatPayload: Decodable {
    let new_count: Int?
    let learn_count: Int?
    let review_count: Int?
}

extension AnkiConnectClient {
    private static func extractEnglishText(from fields: [String: FieldPayload]?) -> String {
        guard let fields else { return "" }
        let preferredKeys = ["English_Text", "Text", "Word", "Front"]
        for key in preferredKeys {
            if let raw = fields[key]?.value {
                let cleaned = HTMLCleaner.clean(raw, keepFormattingTags: false)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    return cleaned
                }
            }
        }
        return ""
    }

    private static func extractAudioFiles(from fields: [String: FieldPayload]?) -> [String] {
        guard let fields else { return [] }
        let sortedValues = fields.values
            .sorted { ($0.order ?? Int.max) < ($1.order ?? Int.max) }
            .compactMap(\.value)

        let pattern = #"\[sound:([^\]]+)\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        var results: [String] = []
        var seen = Set<String>()
        for value in sortedValues {
            let nsRange = NSRange(value.startIndex..<value.endIndex, in: value)
            for match in regex.matches(in: value, range: nsRange) {
                if let range = Range(match.range(at: 1), in: value) {
                    let filename = String(value[range])
                    if seen.insert(filename).inserted {
                        results.append(filename)
                    }
                }
            }
        }
        return results
    }
}

enum HTMLCleaner {
    static func clean(_ html: String, keepFormattingTags: Bool = false) -> String {
        var text = html

        // Remove <style>...</style> and <script>...</script> blocks
        text = text.replacingOccurrences(
            of: #"(?is)<(style|script)\b[^>]*>.*?</\1>"#,
            with: "",
            options: .regularExpression
        )

        // Remove inline hidden elements (e.g. <div style="display: none;">...</div>)
        text = text.replacingOccurrences(
            of: #"(?is)<(div|span|p)\b[^>]*\bstyle\s*=\s*["'][^"']*display\s*:\s*none[^"']*["'][^>]*>.*?</\1>"#,
            with: "",
            options: .regularExpression
        )

        // Remove card metadata tag blocks like <div class="tag">v1.00.5_333</div>
        text = text.replacingOccurrences(
            of: #"(?is)<(div|span)\b[^>]*\bclass\s*=\s*["'][^"']*\btag\b[^"']*["'][^>]*>.*?</\1>"#,
            with: "",
            options: .regularExpression
        )

        // Remove Anki [sound:...] and [anki:play:...] tags
        text = text.replacingOccurrences(
            of: #"\[(sound|anki):[^\]]+\]"#,
            with: "",
            options: .regularExpression
        )

        // Replace block/line break tags with newlines
        text = text.replacingOccurrences(
            of: #"(?i)<br\s*/?>"#,
            with: "\n",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"(?i)<li\b[^>]*>"#,
            with: "\n• ",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"(?i)<(ul|ol|p|div|h[1-6])\b[^>]*>"#,
            with: "\n",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"(?i)</(p|div|li|ul|ol|tr|h[1-6])>"#,
            with: "\n",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"(?i)<hr\s*/?>"#,
            with: "\n---\n",
            options: .regularExpression
        )

        if keepFormattingTags {
            // Preserve <b>, </b>, <strong>, </strong>, <i>, </i>, <em>, </em>, and cloze highlights
            let tokens: [(String, String)] = [
                (#"(?is)<span\b[^>]*\bclass\s*=\s*["'][^"']*\bcloze\b[^"']*["'][^>]*>(.*?)</span>"#, "[[B_OPEN]]$1[[B_CLOSE]]"),
                (#"\{\{c\d+::(.*?)(?:::.*?)?\}\}"#, "[[B_OPEN]]$1[[B_CLOSE]]"),
                (#"(?i)<(b|strong)\b[^>]*>"#, "[[B_OPEN]]"),
                (#"(?i)</(b|strong)>"#, "[[B_CLOSE]]"),
                (#"(?i)<(i|em)\b[^>]*>"#, "[[I_OPEN]]"),
                (#"(?i)</(i|em)>"#, "[[I_CLOSE]]")
            ]
            for (pattern, token) in tokens {
                text = text.replacingOccurrences(of: pattern, with: token, options: .regularExpression)
            }
        } else {
            text = text.replacingOccurrences(
                of: #"\{\{c\d+::(.*?)(?:::.*?)?\}\}"#,
                with: "$1",
                options: .regularExpression
            )
        }

        // Strip remaining HTML tags
        text = text.replacingOccurrences(
            of: #"<[^>]+>"#,
            with: "",
            options: .regularExpression
        )

        // Decode common HTML entities
        let entities: [(String, String)] = [
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'")
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }

        // Trim per-line HTML indentation spaces
        text = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")

        // Collapse excessive blank lines and remove blank lines before bullet items
        text = text.replacingOccurrences(
            of: #"\n{3,}"#,
            with: "\n\n",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"\n{2,}(?=• )"#,
            with: "\n",
            options: .regularExpression
        )

        return trimEdgeDividers(text)
    }

    static func trimEdgeDividers(_ text: String) -> String {
        var lines = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)

        while let first = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines),
              first.isEmpty || first == "---" {
            lines.removeFirst()
        }
        while let last = lines.last?.trimmingCharacters(in: .whitespacesAndNewlines),
              last.isEmpty || last == "---" {
            lines.removeLast()
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func stripFormattingTags(_ text: String) -> String {
        text
            .replacingOccurrences(of: "[[B_OPEN]]", with: "")
            .replacingOccurrences(of: "[[B_CLOSE]]", with: "")
            .replacingOccurrences(of: "[[I_OPEN]]", with: "")
            .replacingOccurrences(of: "[[I_CLOSE]]", with: "")
    }

    static func toAttributedString(_ tagged: String, fontSize: CGFloat, baseWeight: Font.Weight) -> AttributedString {
        let highlightColor = Color(red: 0.506, green: 0.549, blue: 0.973) // #818cf8
        let markerPattern = #"\[\[(B|I)_(OPEN|CLOSE)\]\]"#
        guard let regex = try? NSRegularExpression(pattern: markerPattern) else {
            return AttributedString(stripFormattingTags(tagged))
        }

        var result = AttributedString()
        var isBold = false
        var isItalic = false
        var currentIndex = tagged.startIndex

        let nsRange = NSRange(tagged.startIndex..<tagged.endIndex, in: tagged)
        let matches = regex.matches(in: tagged, range: nsRange)

        func appendSegment(_ substring: Substring) {
            guard !substring.isEmpty else { return }
            var part = AttributedString(String(substring))
            var font = Font.system(size: fontSize, weight: isBold ? .bold : baseWeight)
            if isItalic {
                font = font.italic()
            }
            part.font = font
            if isBold {
                part.foregroundColor = highlightColor
            }
            result.append(part)
        }

        for match in matches {
            guard let fullRange = Range(match.range, in: tagged),
                  let tagRange = Range(match.range(at: 1), in: tagged),
                  let actionRange = Range(match.range(at: 2), in: tagged) else {
                continue
            }
            appendSegment(tagged[currentIndex..<fullRange.lowerBound])
            let tag = tagged[tagRange]
            let action = tagged[actionRange]
            if tag == "B" {
                isBold = (action == "OPEN")
            } else if tag == "I" {
                isItalic = (action == "OPEN")
            }
            currentIndex = fullRange.upperBound
        }

        appendSegment(tagged[currentIndex..<tagged.endIndex])
        return result
    }
}
