using System.Text;
using System.Text.Json;
using ClipboardNext.Core;

namespace ClipboardNext.Core.Tests;

public sealed class DemoLibraryStoreTests : IDisposable
{
    private const string DemoWithNullSnippet = """
        {"id":"11111111-2222-4333-8444-555555555555","name":"Demo",
         "createdAt":"2026-01-02T03:04:05Z","updatedAt":"2026-01-02T03:04:05Z","snippets":[null]}
        """;

    private readonly string _directory = Path.Combine(Path.GetTempPath(), $"ClipboardNextLibraryTests-{Guid.NewGuid():N}");
    private string LibraryPath => Path.Combine(_directory, "library.json");
    private string LegacyPath => Path.Combine(_directory, "queue.json");

    public DemoLibraryStoreTests() => Directory.CreateDirectory(_directory);

    public void Dispose() => Directory.Delete(_directory, recursive: true);

    [Fact]
    public void MigratesLegacyQueueAndKeepsTheOriginalFile()
    {
        var old = new[]
        {
            new Snippet(Guid.Parse("e12cbde0-a6db-4617-8fd1-4ad40a0b45dc"), "echo one\n\necho one", "Unicode 🧪"),
            new Snippet("second"),
        };
        QueueFile.Write(LegacyPath, old);
        var legacyBytes = File.ReadAllBytes(LegacyPath);

        var store = new DemoLibraryStore(LibraryPath, LegacyPath);

        Assert.Equal("My Demo", store.ActiveDemo?.Name);
        Assert.Equal(old, store.ActiveDemo?.Snippets);
        Assert.Equal(legacyBytes, File.ReadAllBytes(LegacyPath));
        using var document = JsonDocument.Parse(File.ReadAllBytes(LibraryPath));
        Assert.True(document.RootElement.TryGetProperty("activeDemoId", out _));
        Assert.Equal(1, document.RootElement.GetProperty("schemaVersion").GetInt32());

        var restored = new DemoLibraryStore(LibraryPath, LegacyPath);
        Assert.Single(restored.Demos);
        Assert.Equal(old, restored.ActiveDemo?.Snippets);
    }

    [Fact]
    public void MalformedLibraryIsPreservedInsteadOfFallingBackToLegacyQueue()
    {
        var invalid = Encoding.UTF8.GetBytes("truncated library");
        File.WriteAllBytes(LibraryPath, invalid);
        QueueFile.Write(LegacyPath, [new Snippet("must not replace corrupt library")]);

        var store = new DemoLibraryStore(LibraryPath, LegacyPath);

        Assert.True(store.HasLoadFailed);
        Assert.Null(store.ActiveDemo);
        Assert.NotNull(store.StorageError);
        Assert.Equal(invalid, File.ReadAllBytes(LibraryPath));
    }

    [Theory]
    [InlineData("null")]
    [InlineData(DemoWithNullSnippet)]
    public void NullRecordsPreventLoadingAndRestoringWithoutReplacingFiles(string demo)
    {
        var invalid = Encoding.UTF8.GetBytes($$"""
            {"schemaVersion":1,"activeDemoId":"11111111-2222-4333-8444-555555555555","demos":[{{demo}}]}
            """);
        File.WriteAllBytes(LibraryPath, invalid);

        var store = new DemoLibraryStore(LibraryPath, LegacyPath);

        Assert.True(store.HasLoadFailed);
        Assert.NotNull(store.StorageError);
        Assert.Null(store.ActiveDemo);
        Assert.False(store.RetrySave());
        Assert.Equal(invalid, File.ReadAllBytes(LibraryPath));

        File.Move(LibraryPath, Path.ChangeExtension(LibraryPath, ".backup.json"));
        File.WriteAllText(LibraryPath, "unreadable");
        Assert.True(store.HasBackup);
        Assert.False(store.RestoreBackup());
        Assert.True(store.HasLoadFailed);
        Assert.Equal("unreadable", File.ReadAllText(LibraryPath));
    }

    [Fact]
    public void NullSnippetImportLeavesActiveDemoAndLibraryUnchanged()
    {
        var store = new DemoLibraryStore(LibraryPath, LegacyPath);
        var original = store.ActiveDemo;
        var bytes = File.ReadAllBytes(LibraryPath);

        Assert.Null(store.ImportDemoFile(Encoding.UTF8.GetBytes(DemoWithNullSnippet)));

        Assert.NotNull(store.StorageError);
        Assert.Equal(original, Assert.Single(store.Demos));
        Assert.Equal(original, store.ActiveDemo);
        Assert.Equal(bytes, File.ReadAllBytes(LibraryPath));
    }

    [Fact]
    public void DuplicateGetsFreshIdsAndSwitchLeavesTheLibraryIndependent()
    {
        var store = new DemoLibraryStore(LibraryPath, LegacyPath);
        var firstId = store.ActiveDemo!.Id;
        var original = new[] { new Snippet("same\ntext", "Title"), new Snippet("same\ntext", "Again") };
        Assert.True(store.SaveActiveSnippets(original));

        var duplicateId = store.DuplicateActive("My Demo copy");

        Assert.NotNull(duplicateId);
        var duplicate = store.ActiveDemo!;
        Assert.NotEqual(firstId, duplicate.Id);
        Assert.Equal(original.Select(item => item.Text), duplicate.Snippets.Select(item => item.Text));
        Assert.Equal(original.Select(item => item.Title), duplicate.Snippets.Select(item => item.Title));
        Assert.Empty(original.Select(item => item.Id).Intersect(duplicate.Snippets.Select(item => item.Id)));
        Assert.True(store.Select(firstId));
        Assert.Equal(firstId, store.ActiveDemo?.Id);
        Assert.Equal(original, store.ActiveDemo?.Snippets);
    }

    [Fact]
    public void SingleDemoExportCanBeImportedAsAnIndependentDemo()
    {
        var store = new DemoLibraryStore(LibraryPath, LegacyPath);
        Assert.True(store.SaveActiveSnippets([new Snippet("echo 🧪\nnext", "Export")]));
        Assert.True(store.RenameActive("Exported Demo"));
        var originalId = store.ActiveDemo!.Snippets[0].Id;

        var importedId = store.ImportDemoFile(store.ExportActiveDemo());

        Assert.NotNull(importedId);
        Assert.Equal("Exported Demo copy", store.ActiveDemo?.Name);
        Assert.Equal("echo 🧪\nnext", store.ActiveDemo?.Snippets[0].Text);
        Assert.NotEqual(originalId, store.ActiveDemo?.Snippets[0].Id);
    }

    [Fact]
    public void CorruptLibraryCanRestoreValidatedBackupAndPreserveOriginalBytes()
    {
        var initial = new DemoLibraryStore(LibraryPath, LegacyPath);
        Assert.True(initial.SaveActiveSnippets([new Snippet("backup contents")]));
        Assert.True(initial.SaveActiveSnippets([new Snippet("newer contents")]));
        var invalid = Encoding.UTF8.GetBytes("corrupt current library");
        File.WriteAllBytes(LibraryPath, invalid);

        var store = new DemoLibraryStore(LibraryPath, LegacyPath);
        Assert.True(store.HasLoadFailed);
        Assert.True(store.HasBackup);
        Assert.True(store.RestoreBackup());
        Assert.Equal("backup contents", store.ActiveDemo?.Snippets[0].Text);
        var preserved = Directory.GetFiles(_directory, "library.corrupt-*.json").Single();
        Assert.Equal(invalid, File.ReadAllBytes(preserved));
    }

    [Fact]
    public void SharedCrossPlatformFixtureLoadsWithoutStartingOrWritingClipboard()
    {
        var fixture = Path.Combine(AppContext.BaseDirectory, "Fixtures", "demo-library.json");
        var store = new DemoLibraryStore(fixture, LegacyPath);
        var clipboard = new FakeClipboard();
        var queue = new DemoQueue(
            clipboard, Path.Combine(_directory, "runtime.json"), new AppSettings(),
            (_, _) => () => { }, loadFromStorage: false);
        queue.LoadDocument(store.ActiveDemo?.Snippets ?? []);

        Assert.Equal("Fixture 🧪 Demo", store.ActiveDemo?.Name);
        Assert.Equal(
            new[] { "echo one\n\necho one", "second line\nthird line" },
            store.ActiveDemo?.Snippets.Select(item => item.Text).ToArray());
        Assert.Equal(QueueStatus.Idle, queue.Status);
        Assert.Equal(0, clipboard.ChangeCount);
    }
}
