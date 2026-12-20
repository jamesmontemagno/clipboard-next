namespace ClipboardNext.Core;

public readonly record struct ForegroundTarget(nint Window, nint Focus, uint ProcessId);

public interface IForegroundTarget
{
    ForegroundTarget? Capture();

    bool IsCurrent(ForegroundTarget target);
}

public interface ICharacterInput
{
    bool SendCharacter(char character);
}

public sealed class CurrentSnippetTyper
{
    private readonly IForegroundTarget _foreground;
    private readonly ICharacterInput _input;
    private readonly uint _ownProcessId;
    private readonly Func<TimeSpan, CancellationToken, Task> _delay;
    private readonly TimeSpan _initialDelay;
    private CancellationTokenSource? _cancellation;

    public CurrentSnippetTyper(
        IForegroundTarget foreground,
        ICharacterInput input,
        uint ownProcessId,
        Func<TimeSpan, CancellationToken, Task>? delay = null,
        TimeSpan? initialDelay = null)
    {
        _foreground = foreground;
        _input = input;
        _ownProcessId = ownProcessId;
        _delay = delay ?? Task.Delay;
        _initialDelay = initialDelay ?? TimeSpan.FromMilliseconds(150);
    }

    public event EventHandler? Changed;

    public bool IsTyping { get; private set; }

    public int TypedCharacters { get; private set; }

    public int TotalCharacters { get; private set; }

    public string? Message { get; private set; }

    public Task TypeAsync(string text, int charactersPerSecond, ForegroundTarget? shortcutTarget)
    {
        if (IsTyping)
        {
            return Task.CompletedTask;
        }

        if (string.IsNullOrEmpty(text) || text.Any(character =>
                char.IsControl(character) || character is '\u2028' or '\u2029'))
        {
            Message = "Only nonempty, single-line snippets can be typed.";
            Changed?.Invoke(this, EventArgs.Empty);
            return Task.CompletedTask;
        }

        if (charactersPerSecond is < 1 or > 120)
        {
            Message = "Typing speed must be between 1 and 120 characters per second.";
            Changed?.Invoke(this, EventArgs.Empty);
            return Task.CompletedTask;
        }

        if (shortcutTarget is not { } target || target.Window == 0 || target.Focus == 0
            || target.ProcessId == _ownProcessId)
        {
            Message = "Typing stopped: focus a different app with an editable field.";
            Changed?.Invoke(this, EventArgs.Empty);
            return Task.CompletedTask;
        }

        if (!_foreground.IsCurrent(target))
        {
            Message = $"Typing stopped: focus changed (0/{text.Length}).";
            Changed?.Invoke(this, EventArgs.Empty);
            return Task.CompletedTask;
        }

        var cancellation = new CancellationTokenSource();
        _cancellation = cancellation;
        IsTyping = true;
        TypedCharacters = 0;
        TotalCharacters = text.Length;
        Message = $"Typing 0/{TotalCharacters}.";
        Changed?.Invoke(this, EventArgs.Empty);
        return TypeCoreAsync(text, charactersPerSecond, target, cancellation);
    }

    public void Cancel()
    {
        _cancellation?.Cancel();
    }

    private async Task TypeCoreAsync(
        string text,
        int charactersPerSecond,
        ForegroundTarget target,
        CancellationTokenSource cancellation)
    {
        var token = cancellation.Token;
        try
        {
            if (_initialDelay > TimeSpan.Zero)
            {
                await _delay(_initialDelay, token);
            }

            for (var index = 0; index < text.Length; index++)
            {
                token.ThrowIfCancellationRequested();
                if (!_foreground.IsCurrent(target))
                {
                    Message = $"Typing stopped: focus changed ({TypedCharacters}/{TotalCharacters}).";
                    return;
                }

                if (!_input.SendCharacter(text[index]))
                {
                    Message = $"Typing stopped: Windows rejected input ({TypedCharacters}/{TotalCharacters}).";
                    return;
                }

                TypedCharacters++;
                Message = $"Typing {TypedCharacters}/{TotalCharacters}.";
                Changed?.Invoke(this, EventArgs.Empty);
                if (index + 1 < text.Length)
                {
                    await _delay(TimeSpan.FromMilliseconds(1000d / charactersPerSecond), token);
                }
            }

            Message = $"Typed {TypedCharacters}/{TotalCharacters}.";
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested)
        {
            Message = $"Typing canceled ({TypedCharacters}/{TotalCharacters}).";
        }
        finally
        {
            IsTyping = false;
            _cancellation = null;
            cancellation.Dispose();
            Changed?.Invoke(this, EventArgs.Empty);
        }
    }
}
