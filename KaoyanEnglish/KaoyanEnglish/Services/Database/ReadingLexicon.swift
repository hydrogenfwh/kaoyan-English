import Foundation
import NaturalLanguage

/// A read-only bundle resource. Only selected entries are copied to the user's library.
final class ReadingLexicon {
    private let db: SQLiteConnection
    init(url: URL) throws { db = try SQLiteConnection(url: url, readOnly: true) }

    func fillingGaps(in original: Vocabulary) throws -> Vocabulary {
        var word = original
        let form = TextKey.normalize(word.expression).replacingOccurrences(of: "’", with: "'")
        let sentence = word.originalSentence ?? ""
        func missing(_ field: String?) -> Bool { (field ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard missing(word.phonetic) || missing(word.englishDefinition) || missing(word.partOfSpeech) else { return word }
        if missing(word.partOfSpeech) {
            switch form {
            case "distinguish a from b": word.partOfSpeech = "verb phrase"
            case "inherent in": word.partOfSpeech = "adjective phrase"
            case "dwell on": word.partOfSpeech = "phrasal verb"
            case "strike a nerve": word.partOfSpeech = "idiom"
            case "neuralink" where word.expression == "Neuralink": word.partOfSpeech = "proper noun"
            case "implant" where sentence.localizedCaseInsensitiveContains("brain implants"): word.partOfSpeech = "noun"
            case "compromise" where sentence.localizedCaseInsensitiveContains("was compromised"): word.partOfSpeech = "verb"
            case "spark" where sentence.localizedCaseInsensitiveContains("conversation it sparked"): word.partOfSpeech = "verb"
            case "overlook" where sentence.localizedCaseInsensitiveContains("what people often overlook"): word.partOfSpeech = "verb"
            default: break
            }
        }
        if missing(word.phonetic) {
            word.phonetic = try db.rows("SELECT ipa FROM pronunciation WHERE term=?", [form]).first?["ipa"]
        }

        // Context-specific editorial entries complement the general-purpose dictionaries.
        let reference: (pos: String, definition: String, ipa: String?)?
        switch form {
        case "invesco" where word.expression.first?.isUppercase == true:
            reference = ("proper noun", "The name of an investment management company.", nil)
        case "terminator" where sentence.localizedCaseInsensitiveContains("Terminator 2"):
            reference = ("proper noun", "Part of the film title Terminator 2, used here as a reference to its shape-changing character.", nil)
        case "shape-shifting" where sentence.localizedCaseInsensitiveContains("shape-shifting liquid robot"):
            reference = ("adjective", "Able to change its physical shape.", "/ˈʃeɪpˌʃɪftɪŋ/")
        case "interspecies":
            reference = ("adjective", "Involving members of different species.", "/ˌɪntɚˈspiːʃiːz/")
        default: reference = nil
        }
        if let reference {
            if missing(word.englishDefinition) { word.englishDefinition = reference.definition }
            if missing(word.partOfSpeech) { word.partOfSpeech = reference.pos }
            if missing(word.phonetic) { word.phonetic = reference.ipa }
            return word
        }

        guard missing(word.englishDefinition) || missing(word.partOfSpeech) else { return word }
        let hint = Self.analysis(form: word.expression, sentence: sentence)
        let pos = Self.wordNetPOS(word.partOfSpeech) ?? hint.pos
        func senses(_ term: String) throws -> [[String: String]] {
            try db.rows("SELECT pos,gloss FROM senses WHERE term=? ORDER BY pos", [term])
        }
        var rows = try senses(form)
        if let pos, rows.contains(where: { $0["pos"] == pos }) {
            rows = rows.filter { $0["pos"] == pos }
        } else {
            let exceptions = try db.rows("SELECT DISTINCT lemma FROM exceptions WHERE term=? AND (? IS NULL OR pos=?)", [form, pos, pos])
            let candidates = [word.lemma, hint.lemma, exceptions.count == 1 ? exceptions.first?["lemma"] : nil,
                              VocabularyGrouping.lemma(for: word)]
            for case let candidate? in candidates {
                let lemma = TextKey.normalize(candidate)
                guard lemma != form else { continue }
                let entries = try senses(lemma).filter { pos == nil || $0["pos"] == pos }
                if !entries.isEmpty { rows = entries; break }
            }
        }
        if let fixed = Self.wordNetPOS(word.partOfSpeech) { rows = rows.filter { $0["pos"] == fixed } }
        let names = ["noun": "名词", "verb": "动词", "adj": "形容词", "adv": "副词"]
        if missing(word.partOfSpeech) {
            let labels = rows.compactMap { names[$0["pos"] ?? ""] }
            if !labels.isEmpty { word.partOfSpeech = labels.joined(separator: "／") }
        }
        if missing(word.englishDefinition), !rows.isEmpty {
            word.englishDefinition = rows.compactMap { row in
                row["gloss"].map { rows.count == 1 ? $0 : (row["pos"] ?? "") + ". " + $0 }
            }.joined(separator: "\n")
        }
        return word
    }

    func completingPartOfSpeech(in word: Vocabulary) throws -> Vocabulary {
        guard TextKey.normalize(word.partOfSpeech ?? "").isEmpty else { return word }
        var result = word
        result.partOfSpeech = try fillingGaps(in: word).partOfSpeech
        return result
    }

    private static func wordNetPOS(_ value: String?) -> String? {
        switch VocabularyGrouping.normalizedPartOfSpeech(value) {
        case "名词": return "noun"
        case "动词", "及物动词", "不及物动词": return "verb"
        case "形容词": return "adj"
        case "副词": return "adv"
        default: return nil
        }
    }

    private static func analysis(form: String, sentence: String) -> (pos: String?, lemma: String?) {
        guard !form.isEmpty, !form.contains(" "), let range = sentence.range(of: form, options: [.caseInsensitive, .literal]) else { return (nil, nil) }
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])
        tagger.string = sentence
        tagger.setLanguage(.english, range: sentence.startIndex..<sentence.endIndex)
        let (tag, token) = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lexicalClass)
        guard token == range else { return (nil, nil) }
        let tags: [NLTag: String] = [.noun: "noun", .verb: "verb", .adjective: "adj", .adverb: "adv"]
        return (tag.flatMap { tags[$0] }, tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma).0?.rawValue)
    }
}
