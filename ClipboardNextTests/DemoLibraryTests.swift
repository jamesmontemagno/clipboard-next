import XCTest
@testable import ClipboardNext

@MainActor
final class DemoLibraryTests: XCTestCase {
    private let demoWithNullSnippet = """
        {"id":"11111111-2222-4333-8444-555555555555","name":"Demo",
         "createdAt":"2026-01-02T03:04:05Z","updatedAt":"2026-01-02T03:04:05Z","snippets":[null]}
        """

    private func fixture() throws -> (DemoLibraryStore, URL, URL, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardNextLibraryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let libraryURL = directory.appendingPathComponent("library.json")
        let legacyURL = directory.appendingPathComponent("queue.json")
        return (DemoLibraryStore(libraryURL: libraryURL, legacyURL: legacyURL), libraryURL, legacyURL, directory)
    }

    func testMigratesLegacyQueueOnceWithoutChangingItsBytesOrSnippets() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardNextLibraryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let libraryURL = directory.appendingPathComponent("library.json")
        let legacyURL = directory.appendingPathComponent("queue.json")
        let snippets = [
            Snippet(id: UUID(uuidString: "E12CBDE0-A6DB-4617-8FD1-4AD40A0B45DC")!,
                    title: "Unicode 🧪", text: "echo one\n\necho one"),
            Snippet(title: "", text: "second")
        ]
        let legacyBytes = try JSONEncoder().encode(snippets)
        try legacyBytes.write(to: legacyURL)
        let store = DemoLibraryStore(libraryURL: libraryURL, legacyURL: legacyURL)
        XCTAssertEqual(store.activeDemo?.name, "My Demo")
        XCTAssertEqual(store.activeDemo?.snippets, snippets)
        XCTAssertEqual(try Data(contentsOf: legacyURL), legacyBytes)
        XCTAssertTrue(FileManager.default.fileExists(atPath: libraryURL.path))

        let restored = DemoLibraryStore(libraryURL: libraryURL, legacyURL: legacyURL)
        XCTAssertEqual(restored.demos.count, 1)
        XCTAssertEqual(restored.activeDemo?.snippets, snippets)
        try FileManager.default.removeItem(at: directory)
    }

    func testMalformedLibraryIsPreservedAndDoesNotFallBackToLegacyQueue() throws {
        let (initial, libraryURL, legacyURL, directory) = try fixture()
        XCTAssertNotNil(initial.activeDemo)
        let invalid = Data("truncated library".utf8)
        try invalid.write(to: libraryURL)
        try JSONEncoder().encode([Snippet(text: "must not replace corrupt library")]).write(to: legacyURL)

        let store = DemoLibraryStore(libraryURL: libraryURL, legacyURL: legacyURL)
        XCTAssertTrue(store.hasLoadFailed)
        XCTAssertNil(store.activeDemo)
        XCTAssertNotNil(store.storageError)
        XCTAssertEqual(try Data(contentsOf: libraryURL), invalid)
        try FileManager.default.removeItem(at: directory)
    }

    func testNullRecordsPreventLoadingAndRestoringWithoutReplacingFiles() throws {
        for demo in ["null", demoWithNullSnippet] {
            let (_, libraryURL, legacyURL, directory) = try fixture()
            defer { try? FileManager.default.removeItem(at: directory) }
            let invalid = Data("""
                {"schemaVersion":1,"activeDemoId":"11111111-2222-4333-8444-555555555555","demos":[\(demo)]}
                """.utf8)
            try invalid.write(to: libraryURL)

            let store = DemoLibraryStore(libraryURL: libraryURL, legacyURL: legacyURL)
            XCTAssertTrue(store.hasLoadFailed)
            XCTAssertNotNil(store.storageError)
            XCTAssertNil(store.activeDemo)
            XCTAssertFalse(store.retrySave())
            XCTAssertEqual(try Data(contentsOf: libraryURL), invalid)

            try invalid.write(to: directory.appendingPathComponent("library.backup.json"))
            let unreadable = Data("unreadable".utf8)
            try unreadable.write(to: libraryURL)
            XCTAssertTrue(store.hasBackup)
            XCTAssertFalse(store.restoreBackup())
            XCTAssertTrue(store.hasLoadFailed)
            XCTAssertEqual(try Data(contentsOf: libraryURL), unreadable)
        }
    }

    func testNullSnippetImportLeavesActiveDemoAndLibraryUnchanged() throws {
        let (store, libraryURL, _, directory) = try fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = try XCTUnwrap(store.activeDemo)
        let bytes = try Data(contentsOf: libraryURL)

        XCTAssertNil(store.importDemo(from: Data(demoWithNullSnippet.utf8)))
        XCTAssertEqual(store.demos, [original])
        XCTAssertEqual(store.activeDemo, original)
        XCTAssertEqual(try Data(contentsOf: libraryURL), bytes)
    }

    func testDuplicateUsesIndependentIDsAndPreservesOrderedText() throws {
        let (store, _, _, directory) = try fixture()
        let first = store.activeDemo!
        XCTAssertTrue(store.saveActiveSnippets([
            Snippet(title: "Title", text: "same\ntext"),
            Snippet(title: "Again", text: "same\ntext")
        ]))
        let originalIDs = Set(store.activeDemo!.snippets.map(\.id))
        let duplicateID = store.duplicateActive(as: "My Demo copy")
        XCTAssertNotNil(duplicateID)
        let duplicate = store.activeDemo!
        XCTAssertEqual(duplicate.id, duplicateID)
        XCTAssertEqual(duplicate.snippets.map(\.text), ["same\ntext", "same\ntext"])
        XCTAssertTrue(Set(duplicate.snippets.map(\.id)).isDisjoint(with: originalIDs))
        XCTAssertTrue(store.select(first.id))
        XCTAssertEqual(store.activeDemo?.name, "My Demo")
        XCTAssertEqual(store.activeDemo?.snippets.count, 2)
        try FileManager.default.removeItem(at: directory)
    }

    func testSingleDemoExportCanBeImportedAsAnIndependentDemo() throws {
        let (store, _, _, directory) = try fixture()
        XCTAssertTrue(store.saveActiveSnippets([Snippet(title: "Export", text: "echo 🧪\nnext")]))
        XCTAssertTrue(store.renameActive(to: "Exported Demo"))
        let originalID = store.activeDemo?.snippets.first?.id
        let data = try store.exportActiveDemo()
        XCTAssertNotNil(store.importDemo(from: data))
        XCTAssertEqual(store.activeDemo?.name, "Exported Demo copy")
        XCTAssertEqual(store.activeDemo?.snippets.first?.text, "echo 🧪\nnext")
        XCTAssertNotEqual(store.activeDemo?.snippets.first?.id, originalID)
        try FileManager.default.removeItem(at: directory)
    }

    func testCorruptLibraryCanRestoreValidatedBackupAfterPreservingOriginalBytes() throws {
        let (initial, libraryURL, legacyURL, directory) = try fixture()
        XCTAssertTrue(initial.saveActiveSnippets([Snippet(text: "backup contents")]))
        XCTAssertTrue(initial.saveActiveSnippets([Snippet(text: "newer contents")]))
        let invalid = Data("corrupt current library".utf8)
        try invalid.write(to: libraryURL)

        let store = DemoLibraryStore(libraryURL: libraryURL, legacyURL: legacyURL)
        XCTAssertTrue(store.hasLoadFailed)
        XCTAssertTrue(store.hasBackup)
        XCTAssertTrue(store.restoreBackup())
        XCTAssertEqual(store.activeDemo?.snippets.first?.text, "backup contents")
        let preserved = try XCTUnwrap(
            FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .first { $0.lastPathComponent.hasPrefix("library.corrupt-") })
        XCTAssertEqual(try Data(contentsOf: preserved), invalid)
        try FileManager.default.removeItem(at: directory)
    }

    func testSharedCrossPlatformFixtureLoadsWithoutStartingOrWritingClipboard() throws {
        let fixtureURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/demo-library.json")
        let legacyURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = DemoLibraryStore(libraryURL: fixtureURL, legacyURL: legacyURL)
        let clipboard = FakeClipboard()
        let queue = DemoQueue(
            clipboard: clipboard,
            storageURL: legacyURL,
            saveSnippets: { _ in true },
            loadFromStorage: false)
        queue.loadDocument(library.activeDemo?.snippets ?? [])

        XCTAssertEqual(library.activeDemo?.name, "Fixture 🧪 Demo")
        XCTAssertEqual(library.activeDemo?.snippets.map(\.text), ["echo one\n\necho one", "second line\nthird line"])
        XCTAssertEqual(queue.status, .idle)
        XCTAssertEqual(clipboard.changeCount, 0)
    }
}
