using ClipboardNext.Core;

namespace ClipboardNext.Core.Tests;

public sealed class CurrentSnippetTyperTests
{
    private static readonly ForegroundTarget Target = new((nint)1, (nint)2, 123);

    [Fact]
    public void SendInputUsesTheFullNativeInputSize()
    {
        Assert.Equal(IntPtr.Size == 8 ? 40 : 28, App.WindowsCharacterInput.InputSize);
    }

    [Fact]
    public async Task RejectsAChangedTargetBeforeStartingTheInitialDelay()
    {
        var foreground = new FakeForeground(Target);
        var input = new FakeCharacterInput();
        var typer = new CurrentSnippetTyper(foreground, input, 999, (_, _) =>
            throw new InvalidOperationException("A stale shortcut must not start typing."));
        var shortcutTarget = foreground.Capture();
        foreground.Change();

        await typer.TypeAsync("hello", 25, shortcutTarget);

        Assert.Empty(input.Text);
        Assert.False(typer.IsTyping);
        Assert.Equal("Typing stopped: focus changed (0/5).", typer.Message);
    }

    [Fact]
    public async Task MissingShortcutTargetDoesNotFallBackToTheCurrentWindow()
    {
        var input = new FakeCharacterInput();
        var typer = NewTyper(new FakeForeground(Target), input);

        await typer.TypeAsync("hello", 25, null);

        Assert.Empty(input.Text);
        Assert.Contains("focus a different app", typer.Message);
    }

    [Fact]
    public async Task TypesOnlyWhileTheOriginalForegroundAndFocusRemainCurrent()
    {
        var foreground = new FakeForeground(Target);
        foreground.ChangeAfterSend = 2;
        var input = new FakeCharacterInput(foreground: foreground);
        var typer = NewTyper(foreground, input);

        await typer.TypeAsync("hello", 25, foreground.Capture());

        Assert.Equal("he", input.Text);
        Assert.Equal("Typing stopped: focus changed (2/5).", typer.Message);
        Assert.False(typer.IsTyping);
    }

    [Fact]
    public async Task RechecksFocusAfterTheInitialDelayBeforeSendingAnyCharacter()
    {
        var foreground = new FakeForeground(Target);
        var input = new FakeCharacterInput();
        var typer = new CurrentSnippetTyper(foreground, input, 999, (_, _) =>
        {
            foreground.Change();
            return Task.CompletedTask;
        });

        await typer.TypeAsync("hello", 25, foreground.Capture());

        Assert.Empty(input.Text);
        Assert.Equal("Typing stopped: focus changed (0/5).", typer.Message);
    }

    [Fact]
    public async Task CancelStopsBeforeTheNextCharacter()
    {
        var foreground = new FakeForeground(Target);
        var input = new FakeCharacterInput();
        CurrentSnippetTyper? typer = null;
        typer = new CurrentSnippetTyper(foreground, input, 999, (_, _) =>
        {
            if (input.Text.Length > 0)
            {
                typer!.Cancel();
            }

            return Task.CompletedTask;
        }, initialDelay: TimeSpan.Zero);

        await typer.TypeAsync("hello", 25, foreground.Capture());

        Assert.Equal("h", input.Text);
        Assert.Equal("Typing canceled (1/5).", typer.Message);
        Assert.False(typer.IsTyping);
    }

    [Theory]
    [InlineData("")]
    [InlineData("two\nlines")]
    [InlineData("return\rkey")]
    [InlineData("tab\tkey")]
    [InlineData("line\u2028separator")]
    [InlineData("paragraph\u2029separator")]
    public async Task RejectsEmptyOrControlCharacterTextBeforeInput(string text)
    {
        var foreground = new FakeForeground(Target);
        var input = new FakeCharacterInput();
        var typer = NewTyper(foreground, input);

        await typer.TypeAsync(text, 25, foreground.Capture());

        Assert.Empty(input.Text);
        Assert.False(typer.IsTyping);
    }

    [Fact]
    public async Task RefusesToTypeWhenTheAppItselfHasFocus()
    {
        var foreground = new FakeForeground(Target with { ProcessId = 999 });
        var input = new FakeCharacterInput();
        var typer = NewTyper(foreground, input);

        await typer.TypeAsync("hello", 25, foreground.Capture());

        Assert.Empty(input.Text);
        Assert.False(typer.IsTyping);
        Assert.Contains("focus a different app", typer.Message);
    }

    [Fact]
    public void TypingPreferencesAreRememberedAndInvalidValuesAreClamped()
    {
        var directory = Path.Combine(Path.GetTempPath(), $"ClipboardNextTyping-{Guid.NewGuid():N}");
        Directory.CreateDirectory(directory);
        var path = Path.Combine(directory, "settings.json");
        try
        {
            var settings = new AppSettings(path)
            {
                TypeCurrentSnippetEnabled = true,
                TypeCurrentSnippetShortcut = 1,
                TypeCurrentSnippetSpeed = 200,
            };
            var reloaded = new AppSettings(path);

            Assert.False(new AppSettings().TypeCurrentSnippetEnabled);
            Assert.Equal(25, new AppSettings().TypeCurrentSnippetSpeed);
            Assert.True(reloaded.TypeCurrentSnippetEnabled);
            Assert.Equal(1, reloaded.TypeCurrentSnippetShortcut);
            Assert.Equal(120, reloaded.TypeCurrentSnippetSpeed);
        }
        finally
        {
            Directory.Delete(directory, recursive: true);
        }
    }

    private static CurrentSnippetTyper NewTyper(FakeForeground foreground, FakeCharacterInput input) =>
        new(foreground, input, 999, (_, _) => Task.CompletedTask, TimeSpan.Zero);

    private sealed class FakeForeground(ForegroundTarget target) : IForegroundTarget
    {
        public ForegroundTarget Current { get; private set; } = target;

        public int ChangeAfterSend { get; set; } = -1;

        public ForegroundTarget? Capture() => Current;

        public bool IsCurrent(ForegroundTarget expected) => Current == expected;

        public void Change() => Current = Current with { Focus = (nint)3 };
    }

    private sealed class FakeCharacterInput(Action? afterSend = null, FakeForeground? foreground = null) : ICharacterInput
    {
        private readonly System.Text.StringBuilder _text = new();

        public string Text => _text.ToString();

        public bool SendCharacter(char character)
        {
            _text.Append(character);
            if (foreground?.ChangeAfterSend == _text.Length)
            {
                foreground.Change();
            }

            afterSend?.Invoke();
            return true;
        }
    }
}
