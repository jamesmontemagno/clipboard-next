using System.Text.Json;
using System.Globalization;

namespace ClipboardNext.Core;

public sealed record SavedDemo(
    Guid Id,
    string Name,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    IReadOnlyList<Snippet> Snippets);

internal sealed class DemoLibraryDocument
{
    public int SchemaVersion { get; set; }

    public Guid? ActiveDemoId { get; set; }

    public List<SavedDemoRecord>? Demos { get; set; }
}

internal sealed class SavedDemoRecord
{
    public Guid? Id { get; set; }

    public string? Name { get; set; }

    public string? CreatedAt { get; set; }

    public string? UpdatedAt { get; set; }

    public List<SnippetRecord>? Snippets { get; set; }
}

/// <summary>Persists the named demo catalog and migrates a legacy queue without deleting it.</summary>
public sealed class DemoLibraryStore
{
    private const int CurrentSchemaVersion = 1;
    private readonly string _libraryPath;
    private readonly string _legacyQueuePath;
    private List<SavedDemo> _demos = [];
    private Guid? _activeDemoId;
    private bool _loadFailed;
    private bool _saveFailed;

    public DemoLibraryStore(string libraryPath, string legacyQueuePath)
    {
        _libraryPath = libraryPath;
        _legacyQueuePath = legacyQueuePath;
        Load();
    }

    public IReadOnlyList<SavedDemo> Demos => _demos;

    public IReadOnlyList<SavedDemo> SortedDemos => _demos
        .OrderBy(demo => demo.Name, StringComparer.OrdinalIgnoreCase)
        .ThenBy(demo => demo.Name, StringComparer.Ordinal)
        .ToList();

    public Guid? ActiveDemoId => _activeDemoId;

    public SavedDemo? ActiveDemo => _demos.FirstOrDefault(demo => demo.Id == _activeDemoId);

    public string? StorageError { get; private set; }

    public bool HasLoadFailed => _loadFailed;

    public bool HasSaveFailed => _saveFailed;
    public bool HasBackup => File.Exists(BackupPath);

    public bool SaveActiveSnippets(IReadOnlyList<Snippet> snippets)
    {
        if (_loadFailed || _activeDemoId is not { } id)
        {
            return false;
        }

        var index = _demos.FindIndex(demo => demo.Id == id);
        if (index < 0)
        {
            return false;
        }

        if (_demos[index].Snippets.SequenceEqual(snippets) && StorageError is null)
        {
            return true;
        }

        var previous = _demos[index];
        _demos[index] = previous with { Snippets = snippets.ToList(), UpdatedAt = DateTimeOffset.UtcNow };
        if (Persist())
        {
            return true;
        }

        // Keep the draft in memory; the queue can retry this same content later.
        return false;
    }

    public bool Select(Guid id)
    {
        if (_loadFailed || _demos.All(demo => demo.Id != id))
        {
            return false;
        }

        if (_activeDemoId == id)
        {
            return true;
        }

        var previous = _activeDemoId;
        _activeDemoId = id;
        if (Persist())
        {
            return true;
        }

        _activeDemoId = previous;
        return false;
    }

    public Guid? Create(string name, IEnumerable<Snippet>? snippets = null)
    {
        if (_loadFailed || !ValidName(name))
        {
            return null;
        }

        var now = DateTimeOffset.UtcNow;
        var demo = new SavedDemo(Guid.NewGuid(), name.Trim(), now, now, snippets?.ToList() ?? []);
        var previous = _activeDemoId;
        _demos.Add(demo);
        _activeDemoId = demo.Id;
        if (Persist())
        {
            return demo.Id;
        }

        _demos.RemoveAll(item => item.Id == demo.Id);
        _activeDemoId = previous;
        return null;
    }

    public bool RenameActive(string name)
    {
        if (_loadFailed || _activeDemoId is not { } id || !ValidName(name, id))
        {
            return false;
        }

        var index = _demos.FindIndex(demo => demo.Id == id);
        if (index < 0)
        {
            return false;
        }

        var previous = _demos[index];
        _demos[index] = previous with { Name = name.Trim(), UpdatedAt = DateTimeOffset.UtcNow };
        if (Persist())
        {
            return true;
        }

        _demos[index] = previous;
        return false;
    }

    public Guid? DuplicateActive(string name)
    {
        var source = ActiveDemo;
        if (_loadFailed || source is null)
        {
            return null;
        }

        return Create(name, source.Snippets.Select(snippet => new Snippet(Guid.NewGuid(), snippet.Text, snippet.Title)));
    }

    public Guid? ImportDemo(SavedDemo imported)
    {
        if (_loadFailed || string.IsNullOrWhiteSpace(imported.Name)
            || imported.Name.Contains('\r') || imported.Name.Contains('\n'))
        {
            return null;
        }

        var name = $"{imported.Name} copy";
        for (var suffix = 2; _demos.Any(demo => string.Equals(demo.Name, name, StringComparison.OrdinalIgnoreCase)); suffix++)
        {
            name = $"{imported.Name} copy {suffix}";
        }

        return Create(name, imported.Snippets.Select(snippet => new Snippet(Guid.NewGuid(), snippet.Text, snippet.Title)));
    }

    public byte[] ExportActiveDemo()
    {
        var demo = ActiveDemo ?? throw new InvalidOperationException("There is no active demo to export.");
        var record = ToRecord(demo);
        return JsonSerializer.SerializeToUtf8Bytes(record, CoreJsonContext.Default.SavedDemoRecord);
    }

    public Guid? ImportDemoFile(byte[] data)
    {
        if (_loadFailed)
        {
            return null;
        }

        try
        {
            var record = JsonSerializer.Deserialize(data, CoreJsonContext.Default.SavedDemoRecord)
                ?? throw new JsonException("The file does not contain a demo.");
            var demo = ToSavedDemos([record]).Single();
            Validate([demo]);
            return ImportDemo(demo);
        }
        catch (Exception ex) when (ex is JsonException or FormatException or ArgumentException)
        {
            StorageError = $"Could not import demo: {ex.Message}";
            return null;
        }
    }

    public bool DeleteActive()
    {
        if (_loadFailed || _activeDemoId is not { } id)
        {
            return false;
        }

        var previousDemos = _demos;
        var previousId = _activeDemoId;
        _demos = _demos.Where(demo => demo.Id != id).ToList();
        if (_demos.Count == 0)
        {
            var now = DateTimeOffset.UtcNow;
            _demos.Add(new SavedDemo(Guid.NewGuid(), "My Demo", now, now, []));
        }

        _activeDemoId = SortedDemos[0].Id;
        if (Persist())
        {
            return true;
        }

        _demos = previousDemos;
        _activeDemoId = previousId;
        return false;
    }

    public bool RetrySave() => !_loadFailed && Persist();

    public bool RetryLoad()
    {
        Load();
        return !_loadFailed;
    }

    public bool RestoreBackup()
    {
        if (!_loadFailed || !HasBackup)
        {
            return false;
        }

        try
        {
            var backup = File.ReadAllBytes(BackupPath);
            var document = JsonSerializer.Deserialize(backup, CoreJsonContext.Default.DemoLibraryDocument)
                ?? throw new JsonException("The backup does not contain a demo library.");
            if (document.SchemaVersion != CurrentSchemaVersion)
            {
                throw new JsonException("The backup was created by a newer version of Clipboard Next.");
            }

            Validate(ToSavedDemos(document.Demos));
            var recoveryPath = Path.Combine(
                Path.GetDirectoryName(_libraryPath) ?? ".",
                $"library.corrupt-{Guid.NewGuid():N}.json");
            AtomicFile.WriteAllBytes(recoveryPath, File.ReadAllBytes(_libraryPath));
            AtomicFile.WriteAllBytes(_libraryPath, backup);
            Load();
            return !_loadFailed;
        }
        catch (Exception ex) when (ex is JsonException or IOException or UnauthorizedAccessException or FormatException)
        {
            StorageError = $"Could not restore the demo library backup: {ex.Message} The original file was preserved.";
            return false;
        }
    }

    private void Load()
    {
        _loadFailed = false;
        _saveFailed = false;
        StorageError = null;
        try
        {
            if (File.Exists(_libraryPath))
            {
                var document = JsonSerializer.Deserialize(
                    File.ReadAllBytes(_libraryPath), CoreJsonContext.Default.DemoLibraryDocument)
                    ?? throw new JsonException("The file does not contain a demo library.");
                if (document.SchemaVersion != CurrentSchemaVersion)
                {
                    throw new JsonException("This demo library was created by a newer version of Clipboard Next.");
                }

                _demos = ToSavedDemos(document.Demos);
                Validate(_demos);
                if (_demos.Count == 0)
                {
                    var now = DateTimeOffset.UtcNow;
                    _demos = [new SavedDemo(Guid.NewGuid(), "My Demo", now, now, [])];
                    _activeDemoId = _demos[0].Id;
                    Persist();
                    return;
                }

                _activeDemoId = document.ActiveDemoId is { } activeId && _demos.Any(demo => demo.Id == activeId)
                    ? activeId
                    : SortedDemos[0].Id;
                if (document.ActiveDemoId != _activeDemoId)
                {
                    StorageError = "The selected demo was missing. The first saved demo is selected.";
                }

                return;
            }

            if (File.Exists(_legacyQueuePath))
            {
                var snippets = QueueFile.Read(_legacyQueuePath);
                var now = DateTimeOffset.UtcNow;
                _demos = [new SavedDemo(Guid.NewGuid(), "My Demo", now, now, snippets)];
            }
            else
            {
                var now = DateTimeOffset.UtcNow;
                _demos = [new SavedDemo(Guid.NewGuid(), "My Demo", now, now, [])];
            }

            _activeDemoId = _demos[0].Id;
            Persist();
        }
        catch (Exception ex) when (ex is JsonException or IOException or UnauthorizedAccessException or FormatException)
        {
            _loadFailed = true;
            StorageError = $"Could not load the demo library: {ex.Message} The saved files have not been replaced.";
            _demos = [];
            _activeDemoId = null;
        }
    }

    private bool Persist()
    {
        try
        {
            Validate(_demos);
            if (_activeDemoId is not { } activeId || _demos.All(demo => demo.Id != activeId))
            {
                throw new JsonException("The selected demo is missing from the library.");
            }
            var document = new DemoLibraryDocument
            {
                SchemaVersion = CurrentSchemaVersion,
                ActiveDemoId = activeId,
                Demos = _demos.Select(ToRecord).ToList(),
            };
            var bytes = JsonSerializer.SerializeToUtf8Bytes(document, CoreJsonContext.Default.DemoLibraryDocument);
            Directory.CreateDirectory(Path.GetDirectoryName(_libraryPath) ?? ".");
            if (File.Exists(_libraryPath))
            {
                var oldBytes = File.ReadAllBytes(_libraryPath);
                var previous = JsonSerializer.Deserialize(oldBytes, CoreJsonContext.Default.DemoLibraryDocument)
                    ?? throw new JsonException("The existing demo library could not be validated.");
                if (previous.SchemaVersion != CurrentSchemaVersion)
                {
                    throw new JsonException("The existing demo library uses an unsupported schema version.");
                }

                Validate(ToSavedDemos(previous.Demos));
                AtomicFile.WriteAllBytes(BackupPath, oldBytes);
            }

            AtomicFile.WriteAllBytes(_libraryPath, bytes);
            StorageError = null;
            _saveFailed = false;
            return true;
        }
        catch (Exception ex) when (ex is JsonException or IOException or UnauthorizedAccessException or FormatException)
        {
            _saveFailed = true;
            StorageError = $"Could not save the demo library: {ex.Message} Your edits remain in memory.";
            return false;
        }
    }

    private string BackupPath => Path.ChangeExtension(_libraryPath, ".backup.json");

    private bool ValidName(string name, Guid? excluding = null)
    {
        var trimmed = name.Trim();
        return trimmed.Length > 0
            && !trimmed.Any(character => character is '\r' or '\n' or '\u0085' or '\u2028' or '\u2029')
            && _demos.All(demo => demo.Id == excluding || !string.Equals(demo.Name, trimmed, StringComparison.OrdinalIgnoreCase));
    }

    private static List<SavedDemo> ToSavedDemos(List<SavedDemoRecord>? records)
    {
        if (records is null)
        {
            throw new JsonException("The demo library is missing its demo list.");
        }

        return records.Select(record => record.Id is { } id
                && record.Name is { } name
                && record.CreatedAt is { } createdText
                && record.UpdatedAt is { } updatedText
                && record.Snippets is { } snippets
                ? new SavedDemo(id, name, ParseTimestamp(createdText), ParseTimestamp(updatedText), snippets.Select(snippet =>
                    snippet.Id is { } snippetId && snippet.Text is { } text
                        ? new Snippet(snippetId, text, snippet.Title ?? "")
                        : throw new JsonException("A snippet is missing its id or text.")).ToList())
                : throw new JsonException("A demo is missing required fields."))
            .ToList();
    }

    private static SavedDemoRecord ToRecord(SavedDemo demo) => new()
    {
        Id = demo.Id,
        Name = demo.Name,
        CreatedAt = FormatTimestamp(demo.CreatedAt),
        UpdatedAt = FormatTimestamp(demo.UpdatedAt),
        Snippets = demo.Snippets.Select(snippet => new SnippetRecord
        {
            Id = snippet.Id,
            Title = snippet.Title,
            Text = snippet.Text,
        }).ToList(),
    };

    private static string FormatTimestamp(DateTimeOffset value) =>
        value.UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture);

    private static DateTimeOffset ParseTimestamp(string value) =>
        DateTimeOffset.ParseExact(value, "yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal);

    private static void Validate(IReadOnlyList<SavedDemo> demos)
    {
        if (demos.Select(demo => demo.Id).Distinct().Count() != demos.Count)
        {
            throw new JsonException("The demo library contains duplicate demo IDs.");
        }

        var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var demo in demos)
        {
            if (string.IsNullOrWhiteSpace(demo.Name)
                || demo.Name.Any(character => character is '\r' or '\n' or '\u0085' or '\u2028' or '\u2029')
                || !names.Add(demo.Name.Trim()))
            {
                throw new JsonException("The demo library contains invalid or duplicate names.");
            }

            if (demo.Snippets.Select(snippet => snippet.Id).Distinct().Count() != demo.Snippets.Count)
            {
                throw new JsonException("The demo library contains duplicate snippet IDs.");
            }
        }
    }
}
