using ClipboardNext.Core;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace ClipboardNext.App;

/// <summary>
/// The content of the tray popup: the queue's status, the current and next snippet, the
/// transport buttons, and shortcuts to the badge, the editor, and Exit.
/// </summary>
public sealed partial class TrayPopupView : UserControl
{
    /// <summary>The popup's size in device-independent pixels. Its content is laid out to fit.</summary>
    public const double PopupWidth = 360;
    public const double PopupHeight = 432;

    private readonly AppModel _model;
    private readonly Action _openEditor;
    private readonly Action _openSettings;
    private readonly Action _exit;
    private readonly Action _dismiss;
    private NoticeAction _noticeAction;
    private bool _syncingDemoPicker;
    private IReadOnlyList<(Guid Id, string Name, int Count)> _demoPickerState = [];

    internal TrayPopupView(AppModel model, Action openEditor, Action openSettings, Action exit, Action dismiss)
    {
        _model = model;
        _openEditor = openEditor;
        _openSettings = openSettings;
        _exit = exit;
        _dismiss = dismiss;
        InitializeComponent();

        Controls.Attach(model.Queue);
        model.Queue.Changed += OnStateChanged;
        model.Monitor.Changed += OnStateChanged;
        model.Badge.Changed += OnStateChanged;
        model.Changed += OnStateChanged;
        Refresh();
    }

    private enum NoticeAction
    {
        None,
        OpenEditor,
        EnablePasteDetection,
    }

    private enum NoticeKind
    {
        Info,
        Warning,
        Ok,
    }

    private void OnStateChanged(object? sender, EventArgs e) => Refresh();

    private void Refresh()
    {
        var queue = _model.Queue;
        StatusText.Text = queue.Status.DisplayName();
        ProgressText.Text = $"{_model.Library.ActiveDemo?.Name ?? "Unavailable"} · {queue.Progress}";
        RefreshDemoPicker();
        CurrentText.Text = queue.Current?.Text ?? "—";
        NextText.Text = queue.Next?.Text ?? "—";

        var badgeVisible = _model.Badge.IsVisible;
        BadgeToggle.IsChecked = badgeVisible;
        ResetBadgeButton.Visibility = badgeVisible ? Visibility.Visible : Visibility.Collapsed;
        DemoPicker.IsEnabled = queue.Status != QueueStatus.Running && !_model.IsImportOpen
            && queue.StorageError is null && !_model.Library.HasLoadFailed && !_model.Library.HasSaveFailed;
        DemoSwitchNotice.Text = _model.IsImportOpen
            ? "Finish or cancel the import before switching demos."
            : "Pause to switch demos.";
        DemoSwitchNotice.Visibility = queue.Status == QueueStatus.Running || _model.IsImportOpen
            ? Visibility.Visible : Visibility.Collapsed;
        Controls.IsEnabled = !_model.IsImportOpen && !_model.Library.HasLoadFailed && !_model.Library.HasSaveFailed;

        var monitor = _model.Monitor;
        if (queue.StorageError is not null || _model.Library.StorageError is not null)
        {
            ShowNotice(NoticeKind.Warning, "The queue could not be saved or loaded. Open the editor to fix it.", NoticeAction.OpenEditor, "Open");
        }

        private void RefreshDemoPicker()
        {
            var demos = _model.Library.SortedDemos;
            var state = demos.Select(demo => (demo.Id, demo.Name, demo.Snippets.Count)).ToList();
            _syncingDemoPicker = true;
            try
            {
                if (!_demoPickerState.SequenceEqual(state))
                {
                    DemoPicker.Items.Clear();
                    foreach (var demo in demos)
                    {
                        DemoPicker.Items.Add(new ComboBoxItem
                        {
                            Content = $"{demo.Name} · {demo.Snippets.Count} snippets",
                            Tag = demo.Id,
                        });
                    }

                    _demoPickerState = state;
                }

                DemoPicker.SelectedItem = DemoPicker.Items.OfType<ComboBoxItem>()
                    .FirstOrDefault(item => item.Tag is Guid id && id == _model.Library.ActiveDemoId);
                ToolTipService.SetToolTip(DemoPicker, _model.Queue.Status == QueueStatus.Running
                    ? "Pause to switch demos." : "Select the active demo.");
            }
            finally
            {
                _syncingDemoPicker = false;
            }
        }

        private void OnDemoSelectionChanged(object sender, SelectionChangedEventArgs e)
        {
            if (_syncingDemoPicker || DemoPicker.SelectedItem is not ComboBoxItem { Tag: Guid id })
            {
                return;
            }

            if (!_model.SwitchDemo(id))
            {
                ShowNotice(NoticeKind.Info, "Pause the queue and finish saving before switching demos.", NoticeAction.None, null);
                RefreshDemoPicker();
            }
        }
        else if (queue.Message is { } message)
        {
            ShowNotice(NoticeKind.Info, message, NoticeAction.None, null);
        }
        else if (monitor.Error is { } error)
        {
            ShowNotice(NoticeKind.Warning, error, NoticeAction.EnablePasteDetection, "Retry");
        }
        else if (!monitor.IsMonitoring)
        {
            ShowNotice(NoticeKind.Info, "Manual mode. Turn on paste detection to advance when you paste.", NoticeAction.EnablePasteDetection, "Turn on");
        }
        else
        {
            ShowNotice(NoticeKind.Ok, "Paste detection is on. Each paste copies the next snippet.", NoticeAction.None, null);
        }
    }

    private void ShowNotice(NoticeKind kind, string text, NoticeAction action, string? actionLabel)
    {
        NoticeInfoIcon.Visibility = kind == NoticeKind.Info ? Visibility.Visible : Visibility.Collapsed;
        NoticeWarningIcon.Visibility = kind == NoticeKind.Warning ? Visibility.Visible : Visibility.Collapsed;
        NoticeOkIcon.Visibility = kind == NoticeKind.Ok ? Visibility.Visible : Visibility.Collapsed;
        NoticeText.Text = text;
        _noticeAction = action;
        NoticeButton.Content = actionLabel;
        NoticeButton.Visibility = action == NoticeAction.None ? Visibility.Collapsed : Visibility.Visible;
    }

    private void OnNoticeButtonClick(object sender, RoutedEventArgs e)
    {
        switch (_noticeAction)
        {
            case NoticeAction.OpenEditor:
                OpenEditor();
                break;
            case NoticeAction.EnablePasteDetection:
                _model.Monitor.Enable();
                break;
        }
    }

    private void OnOpenEditorClick(object sender, RoutedEventArgs e) => OpenEditor();

    private void OnSettingsClick(object sender, RoutedEventArgs e)
    {
        _dismiss();
        _openSettings();
    }

    private void OnBadgeToggleClick(object sender, RoutedEventArgs e) =>
        _model.Badge.IsVisible = BadgeToggle.IsChecked == true;

    private void OnResetBadgeClick(object sender, RoutedEventArgs e) => _model.Badge.ResetPosition();

    private void OnExitClick(object sender, RoutedEventArgs e)
    {
        _dismiss();
        _exit();
    }

    private void OpenEditor()
    {
        _dismiss();
        _openEditor();
    }
}
