using ClipboardNext.Core;
using Microsoft.UI.Dispatching;

namespace ClipboardNext.App;

/// <summary>
/// The app's long-lived state: the queue, its settings, paste detection, and the floating badge.
/// Created once on the UI thread and shared by the tray popup, the editor, and the badge.
/// </summary>
internal sealed class AppModel : IDisposable
{
    private static readonly TimeSpan ClipboardPollInterval = TimeSpan.FromMilliseconds(200);
    private static readonly TimeSpan TypingStatusDuration = TimeSpan.FromSeconds(1);

    private readonly DispatcherQueue _dispatcher;
    private readonly SystemClipboard _clipboard = new();
    private readonly DispatcherQueueTimer _clipboardTimer;
    private readonly DispatcherQueueTimer _typingStatusTimer;
    private Guid? _typingSnippetId;
    private string? _typingSnippetText;

    public AppModel(DispatcherQueue dispatcher)
    {
        _dispatcher = dispatcher;
        Settings = new AppSettings(AppPaths.SettingsPath);
        Library = new DemoLibraryStore(AppPaths.LibraryPath, AppPaths.QueuePath);
        Queue = new DemoQueue(
            _clipboard, AppPaths.QueuePath, Settings, Schedule,
            saveSnippets: snippets => Library.SaveActiveSnippets(snippets),
            loadFromStorage: false);
        Queue.LoadDocument(Library.ActiveDemo?.Snippets ?? []);
        var foreground = new WindowsForegroundTarget();
        Typer = new CurrentSnippetTyper(foreground, new WindowsCharacterInput(), (uint)Environment.ProcessId);
        Monitor = new PasteMonitor(Queue, Settings, dispatcher, foreground, StartTypingCurrentSnippet);
        Flash = new PasteFlash(Queue, dispatcher);
        Badge = new FloatingBadge(this);
        Typer.Changed += OnTyperChanged;

        _clipboardTimer = dispatcher.CreateTimer();
        _clipboardTimer.Interval = ClipboardPollInterval;
        _clipboardTimer.Tick += (_, _) => Queue.CheckClipboard();
        _typingStatusTimer = dispatcher.CreateTimer();
        _typingStatusTimer.Interval = TypingStatusDuration;
        _typingStatusTimer.IsRepeating = false;
        _typingStatusTimer.Tick += (_, _) =>
        {
            IsTypingStatusVisible = false;
            Badge.HideAfterTyping();
            Changed?.Invoke(this, EventArgs.Empty);
        };
        Queue.Changed += OnQueueChanged;
    }

    public AppSettings Settings { get; }

    public DemoLibraryStore Library { get; }

    public DemoQueue Queue { get; }

    public bool IsImportOpen { get; private set; }

    public bool IsTypingStatusVisible { get; private set; }

    public event EventHandler? Changed;

    public void SetImportOpen(bool value)
    {
        if (IsImportOpen == value)
        {
            return;
        }

        IsImportOpen = value;
        Changed?.Invoke(this, EventArgs.Empty);
    }

    public PasteMonitor Monitor { get; }

    public CurrentSnippetTyper Typer { get; }

    public PasteFlash Flash { get; }

    public FloatingBadge Badge { get; }

    public void SetTypeCurrentSnippetEnabled(bool enabled)
    {
        Monitor.SetTypeCurrentSnippetEnabled(enabled);
        if (!enabled)
        {
            Typer.Cancel();
        }
    }

    public bool SwitchDemo(Guid id)
    {
        if (Library.ActiveDemoId == id)
        {
            return true;
        }

        if (Queue.Status == QueueStatus.Running || IsImportOpen || Queue.StorageError is not null
            || Library.HasLoadFailed || Library.HasSaveFailed
            || !Library.Select(id) || Library.ActiveDemo is not { } demo)
        {
            return false;
        }

        Queue.LoadDocument(demo.Snippets);
        return true;
    }

    public bool CreateDemo(string name, bool duplicate = false)
    {
        if (Queue.Status == QueueStatus.Running || IsImportOpen || Queue.StorageError is not null
            || Library.HasLoadFailed || Library.HasSaveFailed)
        {
            return false;
        }

        var id = duplicate ? Library.DuplicateActive(name) : Library.Create(name);
        if (id is null || Library.ActiveDemo is not { } demo)
        {
            return false;
        }

        Queue.LoadDocument(demo.Snippets);
        return true;
    }

    public bool RenameDemo(string name) =>
        RenameDemoCore(name);

    public bool DeleteDemo()
    {
        if (Queue.Status == QueueStatus.Running || IsImportOpen || Queue.StorageError is not null
            || Library.HasLoadFailed || Library.HasSaveFailed
            || !Library.DeleteActive() || Library.ActiveDemo is not { } demo)
        {
            return false;
        }

        Queue.LoadDocument(demo.Snippets);
        Changed?.Invoke(this, EventArgs.Empty);
        return true;
    }

    private bool RenameDemoCore(string name)
    {
        var renamed = Queue.Status != QueueStatus.Running && !IsImportOpen && Queue.StorageError is null
            && !Library.HasLoadFailed && !Library.HasSaveFailed && Library.RenameActive(name);
        if (renamed)
        {
            Changed?.Invoke(this, EventArgs.Empty);
        }

        return renamed;
    }

    public bool ImportDemo(byte[] data)
    {
        if (Queue.Status == QueueStatus.Running || IsImportOpen || Queue.StorageError is not null
            || Library.HasLoadFailed || Library.HasSaveFailed
            || Library.ImportDemoFile(data) is null || Library.ActiveDemo is not { } demo)
        {
            return false;
        }

        Queue.LoadDocument(demo.Snippets);
        return true;
    }

    public byte[] ExportActiveDemo() => Library.ExportActiveDemo();

    public bool RestoreLibraryBackup()
    {
        if (!Library.RestoreBackup() || Library.ActiveDemo is not { } demo)
        {
            return false;
        }

        Queue.LoadDocument(demo.Snippets);
        return true;
    }

    public string DefaultCopyName()
    {
        var baseName = $"{Library.ActiveDemo?.Name ?? "My Demo"} copy";
        var candidate = baseName;
        for (var suffix = 2; Library.Demos.Any(demo =>
                 string.Equals(demo.Name, candidate, StringComparison.OrdinalIgnoreCase)); suffix++)
        {
            candidate = $"{baseName} {suffix}";
        }

        return candidate;
    }

    public void Dispose()
    {
        Queue.Changed -= OnQueueChanged;
        _clipboardTimer.Stop();
        _typingStatusTimer.Stop();
        Typer.Cancel();
        Typer.Changed -= OnTyperChanged;
        Monitor.Dispose();
        Badge.Close();
        _clipboard.Dispose();
    }

    // Watching for another app's copy only matters while the queue's snippet is on the clipboard.
    private void OnQueueChanged(object? sender, EventArgs e)
    {
        if (Typer.IsTyping && (Queue.Status != QueueStatus.Running
            || Queue.Current?.Id != _typingSnippetId || Queue.Current?.Text != _typingSnippetText))
        {
            Typer.Cancel();
        }

        if (!Queue.OwnsClipboard)
        {
            _clipboardTimer.Stop();
        }
        else if (!_clipboardTimer.IsRunning)
        {
            _clipboardTimer.Start();
        }
    }

    private void StartTypingCurrentSnippet(ForegroundTarget? shortcutTarget)
    {
        if (!Settings.TypeCurrentSnippetEnabled || Queue.Status != QueueStatus.Running
            || Queue.Current is not { } snippet)
        {
            return;
        }

        _typingSnippetId = snippet.Id;
        _typingSnippetText = snippet.Text;
        _ = Typer.TypeAsync(snippet.Text, Settings.TypeCurrentSnippetSpeed, shortcutTarget);
    }

    private void OnTyperChanged(object? sender, EventArgs e)
    {
        _typingStatusTimer.Stop();
        IsTypingStatusVisible = Typer.Message is not null;
        Badge.ShowForTyping();
        if (!Typer.IsTyping && IsTypingStatusVisible)
        {
            _typingStatusTimer.Start();
        }

        Changed?.Invoke(this, EventArgs.Empty);
    }

    private Action Schedule(int milliseconds, Action action)
    {
        var timer = _dispatcher.CreateTimer();
        timer.Interval = TimeSpan.FromMilliseconds(milliseconds);
        timer.IsRepeating = false;
        timer.Tick += (_, _) => action();
        timer.Start();
        return timer.Stop;
    }
}

/// <summary>
/// The brief "paste detected" confirmation shown by the tray icon and the badge: on for
/// <see cref="QueuePresentation.PasteFlashDuration"/> after each detected paste.
/// </summary>
internal sealed class PasteFlash
{
    private readonly DemoQueue _queue;
    private readonly DispatcherQueueTimer _timer;
    private int _seenPastes;

    public PasteFlash(DemoQueue queue, DispatcherQueue dispatcher)
    {
        _queue = queue;
        _seenPastes = queue.DetectedPastes;
        _timer = dispatcher.CreateTimer();
        _timer.Interval = QueuePresentation.PasteFlashDuration;
        _timer.IsRepeating = false;
        _timer.Tick += (_, _) =>
        {
            IsActive = false;
            Changed?.Invoke(this, EventArgs.Empty);
        };
        queue.Changed += OnQueueChanged;
    }

    public event EventHandler? Changed;

    public bool IsActive { get; private set; }

    private void OnQueueChanged(object? sender, EventArgs e)
    {
        if (_queue.LastDetectedPaste is null && _queue.DetectedPastes == 0)
        {
            _seenPastes = _queue.DetectedPastes;
            IsActive = false;
            _timer.Stop();
            Changed?.Invoke(this, EventArgs.Empty);
        }

        if (_queue.DetectedPastes == _seenPastes)
        {
            return;
        }

        _seenPastes = _queue.DetectedPastes;
        IsActive = true;
        _timer.Stop();
        _timer.Start();
        Changed?.Invoke(this, EventArgs.Empty);
    }
}

/// <summary>The optional always-on-top progress badge: whether it is shown, and where.</summary>
internal sealed class FloatingBadge
{
    private readonly AppModel _model;
    private BadgeWindow? _window;
    private bool _shown;
    private bool _shownForTyping;

    public FloatingBadge(AppModel model)
    {
        _model = model;
    }

    public event EventHandler? Changed;

    public bool IsVisible
    {
        get => _model.Settings.ShowFloatingBadge;
        set
        {
            if (value == _model.Settings.ShowFloatingBadge)
            {
                return;
            }

            _model.Settings.ShowFloatingBadge = value;
            if (value)
            {
                Show();
            }
            else if (_model.Typer.IsTyping)
            {
                _shownForTyping = true;
            }
            else
            {
                _window?.AppWindow.Hide();
                _shown = false;
            }

            Changed?.Invoke(this, EventArgs.Empty);
        }
    }

    public void ShowForTyping()
    {
        if (!_shown)
        {
            _shownForTyping = true;
            Show();
        }
    }

    public void HideAfterTyping()
    {
        if (_shownForTyping && !IsVisible)
        {
            _window?.AppWindow.Hide();
            _shown = false;
        }

        _shownForTyping = false;
    }

    /// <summary>Shows the badge at launch if it was showing when the app last ran.</summary>
    public void Restore()
    {
        if (IsVisible)
        {
            Show();
        }
    }

    /// <summary>Puts the badge back in the top-right corner of the primary display.</summary>
    public void ResetPosition()
    {
        _model.Settings.BadgePosition = null;
        _window?.Place();
    }

    public void Close()
    {
        _window?.Close();
        _window = null;
        _shown = false;
    }

    private void Show()
    {
        if (_shown)
        {
            return;
        }

        _window ??= new BadgeWindow(_model);
        _window.ShowBadge();
        _shown = true;
    }
}
