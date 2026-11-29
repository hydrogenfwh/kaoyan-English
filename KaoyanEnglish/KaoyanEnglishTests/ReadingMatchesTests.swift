import XCTest
#if SWIFT_PACKAGE
@testable import KaoyanCore
#else
@testable import KaoyanEnglish
#endif

final class ReadingMatchesTests: StoreTestCase {
    private func lexicon() throws -> ReadingLexicon {
        #if SWIFT_PACKAGE
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("KaoyanEnglish/Resources/reading-lexicon.sqlite")
        #else
        let url = try XCTUnwrap(Bundle.main.url(forResource: "reading-lexicon", withExtension: "sqlite"))
        #endif
        return try ReadingLexicon(url: url)
    }

    func testOfflineQuickCollectionUsesSurfacePronunciationAndDictionaryDefinition() throws {
        let p = fixture()
        _ = try store.importPackage(p)
        let draft = Vocabulary(id: UUID().uuidString.lowercased(), expression: "dentures", meaning: "",
                               sourceArticleIds: [p.articles[0].id], originalSentence: "She wears dentures.")
        let word = try store.collectForReading(draft, lexicon: lexicon())
        XCTAssertEqual(word.phonetic, "/ˈdɛntʃɝz/")
        XCTAssertEqual(word.partOfSpeech, "名词")
        XCTAssertTrue(word.englishDefinition?.contains("missing teeth") == true)
        XCTAssertEqual(try store.vocabulary(id: word.id).englishDefinition, word.englishDefinition)
    }

    func testBackfillCompletesQuickRecordsAndPreservesEditedFields() throws {
        let p = fixture()
        _ = try store.importPackage(p)
        var draft = Vocabulary(id: UUID().uuidString.lowercased(), expression: "denture", meaning: "",
                               sourceArticleIds: [p.articles[0].id])
        draft.phonetic = "my transcription"
        let word = try store.collectForReading(draft)
        let dictionary = try lexicon()
        try store.backfillReadingLexicon(dictionary)
        try store.backfillReadingLexicon(dictionary)
        let saved = try store.vocabulary(id: word.id)
        XCTAssertEqual(saved.phonetic, "my transcription")
        XCTAssertEqual(saved.meaning, word.meaning)
        XCTAssertNotNil(saved.englishDefinition)
        XCTAssertNil(try store.vocabulary(id: p.vocabulary[0].id).englishDefinition)
    }

    func testQuickCollectionPreservesContextAndManualEdits() throws {
        let p = fixture()
        _ = try store.importPackage(p)
        var draft = Vocabulary(id: UUID().uuidString.lowercased(), expression: "denture", meaning: "",
                               sourceArticleIds: [p.articles[0].id], originalSentence: "A denture fits.")
        let first = try store.collectForReading(draft)
        draft.id = UUID().uuidString.lowercased()
        XCTAssertEqual(try store.collectForReading(draft).id, first.id)
        try store.fillReadingTranslation(for: first, with: "假牙")
        var saved = try store.vocabulary(id: first.id)
        XCTAssertEqual(saved.meaning, "假牙")
        XCTAssertEqual(saved.originalSentence, draft.originalSentence)
        saved.meaning = "义齿"; saved.glossSource = nil
        try store.updateVocabulary(saved)
        try store.fillReadingTranslation(for: first, with: "假牙")
        XCTAssertEqual(try store.vocabulary(id: first.id).meaning, "义齿")
    }

    func testMissingPartOfSpeechOnImportManualAddQuickCollectAndReplay() throws {
        let library = try LibraryStore(directory: directory.appendingPathComponent("enriched"), readingLexicon: lexicon())
        var p = fixture()
        p.vocabulary[0].expression = "implant"
        p.vocabulary[0].originalSentence = "Advances in brain implants are encouraging."
        let data = try JSONCoding.encoder().encode(p)
        _ = try library.importData(data)
        XCTAssertTrue(try library.importData(data).alreadyImported)
        let implant = try library.vocabulary(id: p.vocabulary[0].id)
        XCTAssertEqual(VocabularyPronunciation.partOfSpeech(implant.partOfSpeech), "n.")
        XCTAssertEqual(implant.phonetic, p.vocabulary[0].phonetic)
        XCTAssertEqual(implant.englishDefinition, p.vocabulary[0].englishDefinition)
        var draft = Vocabulary(id: UUID().uuidString.lowercased(), expression: "dwell on", meaning: "细想", sourceArticleIds: [p.articles[0].id])
        var manual = LearningPackage(packageId: UUID().uuidString.lowercased(), createdAt: Timestamp.now(), sources: [], articles: [], vocabulary: [draft], questions: [], writingExpressions: [])
        _ = try library.importPackage(manual)
        XCTAssertEqual(VocabularyPronunciation.partOfSpeech(try library.vocabulary(id: draft.id).partOfSpeech), "phr. v.")
        draft.id = UUID().uuidString.lowercased()
        draft.expression = "vigilance"
        let quick = try library.collectForReading(draft)
        XCTAssertEqual(VocabularyPronunciation.partOfSpeech(quick.partOfSpeech), "n.")
        draft.id = UUID().uuidString.lowercased()
        draft.expression = "unlisted-sample-expression"
        draft.partOfSpeech = "形容词"
        manual.packageId = UUID().uuidString.lowercased()
        manual.vocabulary = [draft]
        _ = try library.importPackage(manual)
        let labeled = try library.vocabulary(id: draft.id)
        XCTAssertEqual(labeled.partOfSpeech, "形容词")
        XCTAssertEqual(VocabularyPronunciation.partOfSpeech(labeled.partOfSpeech), "adj.")
    }

    func testReviewedOverlookOccurrenceKeepsLaterUserEdits() throws {
        let dictionary = try lexicon()
        for edited in [false, true] {
            let library = try LibraryStore(directory: directory.appendingPathComponent("review-\(edited)"))
            var p = fixture()
            p.vocabulary[0].id = "0bbc5268-fef4-4f3b-a540-8ac9c20e6cdd"
            p.vocabulary[0].expression = "overlook"
            p.vocabulary[0].partOfSpeech = "名词／动词"
            p.vocabulary[0].originalSentence = "Consider what people often overlook."
            p.vocabulary[0].createdAt = "2026-11-28T09:45:25Z"
            p.vocabulary[0].updatedAt = edited ? "2026-11-29T09:45:25Z" : p.vocabulary[0].createdAt
            _ = try library.importPackage(p)
            try library.db.execute("CREATE TABLE vocab.lexicon_updates (version INTEGER PRIMARY KEY)")
            try library.db.execute("INSERT INTO vocab.lexicon_updates VALUES (1), (2)")
            try library.backfillReadingLexicon(dictionary)
            try library.backfillReadingLexicon(dictionary)
            let saved = try library.vocabulary(id: p.vocabulary[0].id)
            XCTAssertEqual(saved.partOfSpeech, edited ? "名词／动词" : "verb")
            XCTAssertEqual(saved.updatedAt, p.vocabulary[0].updatedAt)
        }
    }

    func testTapTargetsSkipSavedPhrasesAndKeepCompoundWords() {
        let text = "☕ A joint venture can’t be short-lived."
        let phrase = Vocabulary(id: "1", expression: "joint venture", meaning: "合资", sourceArticleIds: [])
        let matches = ReadingMatches.find(in: text, vocabulary: [phrase], writing: [])
        XCTAssertEqual(ReadingMatches.unmarkedWords(in: text, excluding: matches).map { (text as NSString).substring(with: $0) },
                       ["A", "can’t", "be", "short-lived"])
    }

    func testPreparedArticlesImportAndReimport() throws {
        #if SWIFT_PACKAGE
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("KaoyanEnglish/Resources")
        let urls = ["prepared-media-literacy", "prepared-technology"].map { resources.appendingPathComponent($0 + ".json") }
        #else
        let urls = try ["prepared-media-literacy", "prepared-technology"].map { try XCTUnwrap(Bundle.main.url(forResource: $0, withExtension: "json")) }
        #endif
        let files = try urls.map { try Data(contentsOf: $0) }
        _ = try store.importBatch(files)
        let state = try store.snapshot()
        XCTAssertEqual(state.articles.filter { $0.kind == .original }.count, 3)
        XCTAssertEqual(state.vocabulary.count, 11)
        XCTAssertEqual(state.questions.count, 3)
        XCTAssertEqual(state.writing.count, 3)
        XCTAssertTrue(try store.importBatch(files).allSatisfy(\.alreadyImported))
        XCTAssertEqual(try store.snapshot().articles.count, state.articles.count)
    }
    func testWholeWordsCaseAndUnicodeOffsets() throws {
        let word = fixture().vocabulary[0]
        let text = "中文 FACILITATE, facilitates; facilitate."
        let matches = ReadingMatches.find(in: text, vocabulary: [word], writing: [])
        XCTAssertEqual(matches.count, 2)
        let source = text as NSString
        XCTAssertEqual(matches.map { source.substring(with: $0.range) }, ["FACILITATE", "facilitate"])
        XCTAssertEqual(matches[0].vocabularyIDs, [word.id])
    }
    func testLongestPhraseAndSharedEntriesRemainAccessible() throws {
        var word = fixture().vocabulary[0]; word.expression = "learning"
        var phrase = fixture().writingExpressions[0]; phrase.expression = "effective learning"
        var same = phrase; same.id = UUID().uuidString.lowercased()
        let text = "Effective learning helps learning."
        let matches = ReadingMatches.find(in: text, vocabulary: [word], writing: [phrase,same])
        XCTAssertEqual(matches.count, 2)
        XCTAssertEqual((text as NSString).substring(with: matches[0].range), "Effective learning")
        XCTAssertEqual(Set(matches[0].writingIDs), [phrase.id, same.id])
        XCTAssertEqual(matches[1].vocabularyIDs, [word.id])
    }
    func testNoSubstringMatches() {
        var word = fixture().vocabulary[0]; word.expression = "art"
        XCTAssertTrue(ReadingMatches.find(in: "article artificial", vocabulary: [word], writing: []).isEmpty)
        XCTAssertEqual(ReadingMatches.find(in: "art, art's", vocabulary: [word], writing: []).count, 2)
    }
}
