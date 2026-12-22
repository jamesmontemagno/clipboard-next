import Foundation
import Observation

struct SavedDemo: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date
    var snippets: [Snippet]

    init(id: UUID = UUID(), name: String, snippets: [Snippet] = [], createdAt: Date = .now, updatedAt: Date = .now) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.snippets = snippets
    }
}

private struct DemoLibraryDocument: Codable {
    var schemaVersion: Int
    var activeDemoID: UUID
    var demos: [SavedDemo]

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case activeDemoID = "activeDemoId"
        case demos
    }
}

@MainActor
@Observable
final class DemoLibraryStore {
    private(set) var demos: [SavedDemo] = []
    private(set) var activeDemoID: UUID?
    private(set) var storageError: String?

    private let libraryURL: URL
    private let legacyURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var loadFailed = false
    private(set) var hasSaveFailed = false

    var hasLoadFailed: Bool { loadFailed }

    var hasBackup: Bool { FileManager.default.fileExists(atPath: backupURL.path) }

    var activeDemo: SavedDemo? {
        demos.first { $0.id == activeDemoID }
    }

    var sortedDemos: [SavedDemo] {
        demos.sorted {
            let left = $0.name.lowercased()
            let right = $1.name.lowercased()
            return left == right ? $0.name < $1.name : left < right
        }
    }

    init(libraryURL: URL, legacyURL: URL) {
        self.libraryURL = libraryURL
        self.legacyURL = legacyURL
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        load()
    }

    func load() {
        loadFailed = false
        hasSaveFailed = false
        storageError = nil
        do {
            if FileManager.default.fileExists(atPath: libraryURL.path) {
                let document = try decoder.decode(DemoLibraryDocument.self, from: Data(contentsOf: libraryURL))
                guard document.schemaVersion == 1 else {
                    throw LibraryError.unsupportedVersion
                }
                try validate(document.demos)
                guard !document.demos.isEmpty else {
                    demos = [SavedDemo(name: "My Demo")]
                    activeDemoID = demos[0].id
                    _ = persist()
                    return
                }
                demos = document.demos
                if document.demos.contains(where: { $0.id == document.activeDemoID }) {
                    activeDemoID = document.activeDemoID
                } else {
                    activeDemoID = sortedDemos[0].id
                    storageError = "The selected demo was missing. The first saved demo is selected."
                }
                return
            }

            if FileManager.default.fileExists(atPath: legacyURL.path) {
                let snippets = try decoder.decode([Snippet].self, from: Data(contentsOf: legacyURL))
                let demo = SavedDemo(name: "My Demo", snippets: snippets)
                demos = [demo]
                activeDemoID = demo.id
                _ = persist()
                return
            }

            let demo = SavedDemo(name: "My Demo")
            demos = [demo]
            activeDemoID = demo.id
            _ = persist()
        } catch {
            loadFailed = true
            storageError = "Could not load the demo library: \(error.localizedDescription). The saved files have not been replaced."
            demos = []
            activeDemoID = nil
        }
    }

    @discardableResult
    func saveActiveSnippets(_ snippets: [Snippet]) -> Bool {
        guard !loadFailed, let activeDemoID,
              let index = demos.firstIndex(where: { $0.id == activeDemoID }) else { return false }
        guard demos[index].snippets != snippets || storageError != nil else { return true }
        if demos[index].snippets == snippets {
            return persist()
        }
        demos[index].snippets = snippets
        demos[index].updatedAt = .now
        return persist()
    }

    @discardableResult
    func select(_ id: UUID) -> Bool {
        guard !loadFailed, demos.contains(where: { $0.id == id }) else { return false }
        guard activeDemoID != id else { return true }
        let previous = activeDemoID
        activeDemoID = id
        guard persist() else {
            activeDemoID = previous
            return false
        }
        return true
    }

    @discardableResult
    func create(name: String, snippets: [Snippet] = []) -> UUID? {
        guard validName(name), !loadFailed else { return nil }
        let demo = SavedDemo(name: name.trimmingCharacters(in: .whitespacesAndNewlines), snippets: snippets)
        demos.append(demo)
        let previous = activeDemoID
        activeDemoID = demo.id
        guard persist() else {
            demos.removeAll { $0.id == demo.id }
            activeDemoID = previous
            return nil
        }
        return demo.id
    }

    @discardableResult
    func renameActive(to name: String) -> Bool {
        guard validName(name, excluding: activeDemoID), !loadFailed, let id = activeDemoID,
              let index = demos.firstIndex(where: { $0.id == id }) else { return false }
        let old = demos[index]
        demos[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        demos[index].updatedAt = .now
        guard persist() else {
            demos[index] = old
            return false
        }
        return true
    }

    @discardableResult
    func duplicateActive(as name: String) -> UUID? {
        guard validName(name), let current = activeDemo, !loadFailed else { return nil }
        let copied = current.snippets.map { Snippet(title: $0.title, text: $0.text) }
        return create(name: name, snippets: copied)
    }

    @discardableResult
    func importDemo(_ imported: SavedDemo) -> UUID? {
        guard validNameFormat(imported.name), !loadFailed else { return nil }
        let snippets = imported.snippets.map { Snippet(title: $0.title, text: $0.text) }
        var name = "\(imported.name) copy"
        var suffix = 2
        while demos.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            name = "\(imported.name) copy \(suffix)"
            suffix += 1
        }
        return create(name: name, snippets: snippets)
    }

    func exportActiveDemo() throws -> Data {
        guard let activeDemo else { throw LibraryError.missingDemo }
        return try encoder.encode(activeDemo)
    }

    func importDemo(from data: Data) -> UUID? {
        guard !loadFailed, let imported = try? decoder.decode(SavedDemo.self, from: data) else { return nil }
        return importDemo(imported)
    }

    @discardableResult
    func deleteActive() -> Bool {
        guard !loadFailed, let id = activeDemoID else { return false }
        let oldDemos = demos
        let oldActive = activeDemoID
        demos.removeAll { $0.id == id }
        if demos.isEmpty {
            demos = [SavedDemo(name: "My Demo")]
        }
        activeDemoID = sortedDemos[0].id
        guard persist() else {
            demos = oldDemos
            activeDemoID = oldActive
            return false
        }
        return true
    }

    @discardableResult
    func retrySave() -> Bool {
        guard !loadFailed else { return false }
        return persist()
    }

    @discardableResult
    func retryLoad() -> Bool {
        load()
        return !loadFailed
    }

    func restoreBackup() -> Bool {
        guard loadFailed, hasBackup else { return false }
        do {
            let backup = try Data(contentsOf: backupURL)
            let document = try decoder.decode(DemoLibraryDocument.self, from: backup)
            guard document.schemaVersion == 1 else { throw LibraryError.unsupportedVersion }
            try validate(document.demos)
            let recoveryURL = libraryURL.deletingLastPathComponent()
                .appendingPathComponent("library.corrupt-\(UUID().uuidString).json")
            let original = try Data(contentsOf: libraryURL)
            try original.write(to: recoveryURL, options: .atomic)
            try backup.write(to: libraryURL, options: .atomic)
            load()
            return !loadFailed
        } catch {
            storageError = "Could not restore the demo library backup: \(error.localizedDescription). The original file was preserved."
            return false
        }
    }

    private func persist() -> Bool {
        do {
            try validate(demos)
            guard let activeDemoID, demos.contains(where: { $0.id == activeDemoID }) else {
                throw LibraryError.invalidLibrary
            }
            let document = DemoLibraryDocument(schemaVersion: 1, activeDemoID: activeDemoID, demos: demos)
            let data = try encoder.encode(document)
            try FileManager.default.createDirectory(
                at: libraryURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: libraryURL.path) {
                let oldData = try Data(contentsOf: libraryURL)
                let oldDocument = try decoder.decode(DemoLibraryDocument.self, from: oldData)
                guard oldDocument.schemaVersion == 1 else { throw LibraryError.unsupportedVersion }
                try validate(oldDocument.demos)
                try oldData.write(to: backupURL, options: .atomic)
            }
            try data.write(to: libraryURL, options: .atomic)
            storageError = nil
            hasSaveFailed = false
            return true
        } catch {
            hasSaveFailed = true
            storageError = "Could not save the demo library: \(error.localizedDescription). Your edits remain in memory."
            return false
        }
    }

    private var backupURL: URL {
        libraryURL.deletingPathExtension().appendingPathExtension("backup.json")
    }

    private func validName(_ name: String, excluding excludedID: UUID? = nil) -> Bool {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return validNameFormat(value)
            && !demos.contains { $0.id != excludedID && $0.name.caseInsensitiveCompare(value) == .orderedSame }
    }

    private func validNameFormat(_ name: String) -> Bool {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !value.isEmpty && !value.contains(where: \.isNewline)
    }

    private func validate(_ demos: [SavedDemo]) throws {
        guard Set(demos.map(\.id)).count == demos.count else { throw LibraryError.invalidLibrary }
        var names = Set<String>()
        for demo in demos {
            let name = demo.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !name.contains(where: \.isNewline),
                  names.insert(name.lowercased()).inserted else { throw LibraryError.invalidLibrary }
            guard Set(demo.snippets.map(\.id)).count == demo.snippets.count else {
                throw LibraryError.invalidLibrary
            }
        }
    }

    private enum LibraryError: LocalizedError {
        case invalidLibrary
        case unsupportedVersion
        case missingDemo

        var errorDescription: String? {
            switch self {
            case .invalidLibrary: "The demo library contains invalid or duplicate records."
            case .unsupportedVersion: "This demo library was created by a newer version of Clipboard Next."
            case .missingDemo: "There is no active demo to export."
            }
        }
    }
}
