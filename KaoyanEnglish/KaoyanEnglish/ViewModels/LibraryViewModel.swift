import Foundation
import SwiftUI
import Translation

actor LibraryWorker {
    private var store: LibraryStore?
    private var readingLexicon: ReadingLexicon?
    private func opened() throws -> LibraryStore {
        if let store { return store }
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("KaoyanEnglish", isDirectory: true)
        let result = try LibraryStore(directory: root)
        #if os(iOS)
        for (_, filename) in DatabaseSchema.files {
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: root.appendingPathComponent(filename).path)
        }
        #endif
        guard let url = Bundle.main.url(forResource: "reading-lexicon", withExtension: "sqlite") else {
            throw LibraryError.missing("离线英语词典")
        }
        let lexicon = try ReadingLexicon(url: url)
        try result.backfillReadingLexicon(lexicon)
        readingLexicon = lexicon
        store = result; return result
    }
    func snapshot() throws -> LibrarySnapshot {
        let store = try opened()
        let state = try store.snapshot()
        // Only a genuinely empty new library is populated automatically. Existing
        // histories, edits and deleted records are never reconstructed on launch.
        if state.history.isEmpty && state.articles.isEmpty && state.vocabulary.isEmpty && state.questions.isEmpty && state.writing.isEmpty {
            _ = try importPrepared()
            return try store.snapshot()
        }
        return state
    }
    func importPrepared() throws -> [ImportReport] {
        let files = try ["prepared-media-literacy", "prepared-technology"].map { name -> Data in
            guard let url = Bundle.main.url(forResource: name, withExtension: "json") else { throw LibraryError.missing("已整理文章资料") }
            return try Data(contentsOf: url)
        }
        return try opened().importBatch(files)
    }
    func importFiles(_ urls: [URL]) throws -> [ImportReport] {
        let files = try urls.map { url -> Data in
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > PackageValidator.maximumBytes {
                throw LibraryError.validation(["\(url.lastPathComponent) 超过 20 MB；本批次未导入。"])
            }
            // Coordinate with Files/iCloud providers; downloaded content is read while access is held.
            let coordinator = NSFileCoordinator()
            var coordinationError: NSError?
            var result: Result<Data, Error>?
            coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { readable in
                result = Result { try Data(contentsOf: readable) }
            }
            if let coordinationError { throw coordinationError }
            guard let result else { throw LibraryError.missing(url.lastPathComponent) }
            return try result.get()
        }
        return try opened().importBatch(files)
    }
    func importSample() throws -> [ImportReport] {
        guard let url = Bundle.main.url(forResource: "sample-package", withExtension: "json") else { throw LibraryError.missing("内置示例资料") }
        return [try opened().importData(Data(contentsOf: url))]
    }
    func collect(_ word: Vocabulary) throws -> Vocabulary {
        let store = try opened()
        return try store.collectForReading(word, lexicon: readingLexicon)
    }
    func fillTranslation(_ word: Vocabulary, _ gloss: String) throws {
        try opened().fillReadingTranslation(for: word, with: gloss)
    }
    func favoriteVocabulary(ids: [String], value: Bool) throws { try opened().setVocabularyFavorites(ids: ids, favorite: value) }
    func favorite(_ id: String, kind: EntityKind, value: Bool) throws { try opened().setFavorite(id: id, kind: kind, favorite: value) }
    func delete(_ id: String, kind: EntityKind) throws { try opened().delete(id: id, kind: kind) }
    func save(_ value: Vocabulary, isNew: Bool) throws {
        let store = try opened()
        if isNew { _ = try store.importPackage(package(vocabulary: [value])) }
        else { try store.updateVocabulary(value) }
    }
    func save(_ value: WritingExpression, isNew: Bool) throws {
        let store = try opened()
        if isNew { _ = try store.importPackage(package(writing: [value])) }
        else { try store.updateWriting(value) }
    }
    func save(_ value: Article) throws { try opened().updateArticle(value) }
    func save(_ value: Question) throws { try opened().updateQuestion(value) }
    func submit(_ attempt: AnswerAttempt) throws { try opened().saveAttempt(attempt) }
    func setMastered(_ key: String, value: Bool) throws { try opened().setMastered(key, value: value) }
    func check() throws { try opened().checkIntegrity() }
    func export(backup: Bool) throws -> URL {
        let store = try opened()
        let directory = store.directory.appendingPathComponent("Exports", isDirectory: true)
        if backup { return try store.backup(to: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("KaoyanEnglish-\(UUID().uuidString.lowercased()).json")
        try store.exportJSON().write(to: url, options: .atomic)
        return url
    }
    private func package(vocabulary: [Vocabulary] = [], writing: [WritingExpression] = []) -> LearningPackage {
        LearningPackage(packageId: UUID().uuidString.lowercased(), createdAt: Timestamp.now(), sources: [], articles: [], vocabulary: vocabulary, questions: [], writingExpressions: writing)
    }
}
struct ExportItem: Identifiable {
    let id = UUID()
    let url: URL
    let isBackup: Bool
}
@MainActor
final class LibraryViewModel: ObservableObject {
    @Published private(set) var snapshot = LibrarySnapshot()
    @Published private(set) var busy = false
    @Published private(set) var ready = false
    @Published var message: String?
    @Published var reports: [ImportReport] = []
    @Published var showImportReport = false
    @Published var exportItem: ExportItem?
    let worker = LibraryWorker()
    var topics: [String] { Array(Set(DefaultTopics.all + snapshot.vocabulary.flatMap { $0.topics ?? [] } + snapshot.writing.flatMap { $0.topics ?? [] })).sorted() }
    @discardableResult
    func perform(_ action: () async throws -> Void) async -> Bool {
        guard !busy else { message = "当前操作尚未完成，请稍后再试。"; return false }
        busy = true; defer { busy = false }
        do {
            try await action()
            snapshot = try await worker.snapshot(); ready = true
            return true
        } catch { message = error.localizedDescription; return false }
    }
    func load() async { _ = await perform {} }
    func importFiles(_ urls: [URL]) async {
        if await perform({ reports = try await worker.importFiles(urls) }) { showImportReport = true }
    }
    func importSample() async {
        if await perform({ reports = try await worker.importSample() }) { showImportReport = true }
    }
    func importPrepared() async {
        if await perform({ reports = try await worker.importPrepared() }) { showImportReport = true }
    }
    func quickCollect(_ draft: Vocabulary) async {
        do {
            let word = try await worker.collect(draft)
            snapshot = try await worker.snapshot()
            if #available(iOS 18.0, *) { requestTranslation(word) }
        } catch { message = error.localizedDescription }
    }
    @Published private(set) var translationBatch: UUID?
    private var translationQueue: [Vocabulary] = []

    func requestTranslation(_ word: Vocabulary) {
        guard word.glossSource == "pending", !translationQueue.contains(where: { $0.id == word.id }) else { return }
        translationQueue.append(word)
        if translationBatch == nil { translationBatch = UUID() }
    }

    @available(iOS 18.0, *)
    func translateCollectedWords(_ session: TranslationSession, batch: UUID) async {
        guard batch == translationBatch else { return }
        defer {
            if translationBatch == batch {
                translationQueue.removeAll()
                translationBatch = nil
            }
        }
        do {
            // UIKit presents Apple's consent/download UI through the SwiftUI-hosted session.
            try await session.prepareTranslation()
        } catch {
            if !Task.isCancelled { message = "英中翻译尚未就绪。生词已保存，可以稍后点“补上系统译文”重试。" }
            return
        }
        while let word = translationQueue.first, !Task.isCancelled {
            do {
                let result = try await session.translate(word.expression)
                try await worker.fillTranslation(word, result.targetText)
                snapshot = try await worker.snapshot()
            } catch {
                if !Task.isCancelled { message = "“" + word.expression + "”已保存，本次翻译未完成。" }
            }
            translationQueue.removeFirst()
        }
    }

    func favoriteVocabulary(ids: [String], value: Bool) async {
        await perform { try await worker.favoriteVocabulary(ids: ids, value: value) }
    }
    func favorite(_ id: String, kind: EntityKind, value: Bool) async {
        await perform { try await worker.favorite(id, kind: kind, value: value) }
    }
    func delete(_ id: String, kind: EntityKind) async -> Bool {
        await perform { try await worker.delete(id, kind: kind) }
    }
    func export(backup: Bool) async {
        await perform { exportItem = ExportItem(url: try await worker.export(backup: backup), isBackup: backup) }
    }
}
