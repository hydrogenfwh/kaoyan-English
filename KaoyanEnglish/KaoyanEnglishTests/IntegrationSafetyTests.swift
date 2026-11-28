import XCTest
#if SWIFT_PACKAGE
@testable import KaoyanCore
#else
@testable import KaoyanEnglish
#endif
final class IntegrationSafetyTests: StoreTestCase {
    func testDifferentOriginIdentifiersArePreservedAlongsideItemDetails() throws {
        var p = fixture()
        let firstOrigin = UUID().uuidString.lowercased(), secondOrigin = UUID().uuidString.lowercased()
        p.vocabulary[0].originId = firstOrigin
        _ = try store.importPackage(p)
        var second = p; second.packageId = UUID().uuidString.lowercased()
        second.articles = []; second.questions = []; second.writingExpressions = []
        second.vocabulary[0].id = UUID().uuidString.lowercased(); second.vocabulary[0].originId = secondOrigin
        let report = try store.importPackage(second)
        XCTAssertEqual(report.items?.first?.outcome, .contextAdded)
        XCTAssertEqual(Set(try store.snapshot().vocabulary.compactMap(\.originId)), [firstOrigin,secondOrigin])
        let backup = try store.backup(to: directory.appendingPathComponent("exports"))
        let restoredURL = directory.appendingPathComponent("restore-integration")
        try BackupService.restore(Data(contentsOf: backup), toNewDirectory: restoredURL)
        let restored = try LibraryStore(directory: restoredURL).snapshot()
        XCTAssertEqual(Set(restored.vocabulary.compactMap(\.originId)), [firstOrigin,secondOrigin])
        XCTAssertEqual(restored.history.first?.items?.first?.outcome, .contextAdded)
    }
    func testEmptyPackageHasEmptyDetailsRatherThanUnavailable() throws {
        var p = fixture(); p.articles = []; p.vocabulary = []; p.questions = []; p.writingExpressions = []
        let report = try store.importPackage(p)
        XCTAssertEqual(report.items?.count, 0)
        XCTAssertEqual(try store.snapshot().history.first?.items?.count, 0)
    }
    func testMasterySurvivesBackupAndCanBeReversed() throws {
        let package = fixture()
        _ = try store.importPackage(package)
        let key = "word:facilitate"
        try store.setMastered(key, value: true)
        let archive = try store.backup(to: directory.appendingPathComponent("exports"))
        let destination = directory.appendingPathComponent("restored")
        try BackupService.restore(Data(contentsOf: archive), toNewDirectory: destination)
        let reopened = try LibraryStore(directory: destination)
        XCTAssertEqual(try reopened.snapshot().masteredKeys, [key])
        try reopened.setMastered(key, value: false)
        XCTAssertTrue(try reopened.snapshot().masteredKeys.isEmpty)
        XCTAssertEqual(try reopened.snapshot().vocabulary.map(\.id), package.vocabulary.map(\.id))
    }
    func testOriginalImageRoundTripAndInvalidImageRollback() throws {
        var p = fixture()
        p.articles[0].imageBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jWZkAAAAASUVORK5CYII="
        _ = try store.importPackage(p)
        let exported = try PackageValidator.decode(store.exportJSON())
        XCTAssertEqual(exported.articles.first?.imageBase64, p.articles[0].imageBase64)
        p.packageId = UUID().uuidString.lowercased()
        p.articles[0].imageBase64 = Data("text".utf8).base64EncodedString()
        XCTAssertThrowsError(try store.importPackage(p))
        XCTAssertEqual(try store.snapshot().history.count, 1)
    }
    func testReflowPreservesParagraphsAndMatchesAcrossLineBreaks() {
        let body = ReadingLayout.prose("  A joint\r\n venture.\n \n\nMore.  ")
        XCTAssertEqual(body, "A joint venture.\nMore.")
        let word = Vocabulary(id: "1", expression: "joint venture", meaning: "合资企业", sourceArticleIds: [])
        XCTAssertEqual(ReadingMatches.find(in: body, vocabulary: [word], writing: []).first?.range, NSRange(location: 2, length: 13))
    }
}
