import Foundation

struct ReadingMatch: Equatable {
    let range: NSRange
    let vocabularyIDs: [String]
    let writingIDs: [String]
}

enum ReadingMatches {
    private static let wordPattern = try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}_])[A-Za-z]+(?:['’\-][A-Za-z]+)*(?![\p{L}\p{N}_])"#)

    static func unmarkedWords(in text: String, excluding matches: [ReadingMatch]) -> [NSRange] {
        var next = 0
        return wordPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { word in
            while next < matches.count && NSMaxRange(matches[next].range) <= word.range.location { next += 1 }
            if next < matches.count && NSIntersectionRange(matches[next].range, word.range).length > 0 { return nil }
            return word.range
        }
    }

    /// Longest exact, case-insensitive matches win; no guessed inflection or substring inside words.
    static func find(in text: String, vocabulary: [Vocabulary], writing: [WritingExpression]) -> [ReadingMatch] {
        struct Candidate { let range: NSRange; let vocabularyID: String?; let writingID: String? }
        var candidates: [Candidate] = []
        func add(_ phrase: String, vocabularyID: String? = nil, writingID: String? = nil) {
            let value = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { return }
            let escaped = NSRegularExpression.escapedPattern(for: value)
            let pattern = "(?<![\\p{L}\\p{N}_])" + escaped + "(?![\\p{L}\\p{N}_])"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return }
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                candidates.append(Candidate(range: match.range, vocabularyID: vocabularyID, writingID: writingID))
            }
        }
        for word in vocabulary { add(word.expression, vocabularyID: word.id) }
        for expression in writing { add(expression.expression, writingID: expression.id) }
        candidates.sort { $0.range.location != $1.range.location ? $0.range.location < $1.range.location : $0.range.length > $1.range.length }
        var results: [ReadingMatch] = []
        for c in candidates {
            if let index = results.indices.last, results[index].range == c.range {
                let existing = results[index]
                results[index] = ReadingMatch(range: existing.range,
                    vocabularyIDs: Array(Set(existing.vocabularyIDs + (c.vocabularyID.map { [$0] } ?? []))).sorted(),
                    writingIDs: Array(Set(existing.writingIDs + (c.writingID.map { [$0] } ?? []))).sorted())
            } else if let last = results.last, NSMaxRange(last.range) > c.range.location {
                continue
            } else {
                results.append(ReadingMatch(range: c.range, vocabularyIDs: c.vocabularyID.map { [$0] } ?? [], writingIDs: c.writingID.map { [$0] } ?? []))
            }
        }
        return results
    }
}

enum ReadingLayout {
    enum Block: Equatable {
        case text(String)
        case figure(Int)
    }

    static func blocks(for article: Article) -> [Block] {
        let text = prose(article.body)
        guard article.kind == .original, let figures = article.figures, !figures.isEmpty else {
            return [.text(text)]
        }
        let paragraphs = text.components(separatedBy: "\n")
        let positions = Dictionary(grouping: paragraphs.indices, by: { paragraphs[$0] })
        var placements: [Int: [Int]] = [:]
        for (index, figure) in figures.enumerated() {
            let matches = figure.afterParagraph.flatMap { positions[prose($0)] }
            let position = matches?.count == 1 ? matches?.first : nil
            placements[position ?? paragraphs.count, default: []].append(index)
        }
        var blocks: [Block] = []
        var start = 0
        for position in placements.keys.sorted() {
            let end = min(position + 1, paragraphs.count)
            if start < end {
                blocks.append(.text(paragraphs[start..<end].joined(separator: "\n")))
                start = end
            }
            blocks.append(contentsOf: placements[position, default: []].map(Block.figure))
        }
        if start < paragraphs.count {
            blocks.append(.text(paragraphs[start...].joined(separator: "\n")))
        }
        return blocks
    }

    /// Reflow visual line wraps while retaining the author's paragraph breaks.
    static func prose(_ body: String) -> String {
        body.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\n[ \\t]*\\n+", with: "\n\n", options: .regularExpression)
            .components(separatedBy: "\n\n")
            .map { $0.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ") }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}
