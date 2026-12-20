# Clipboard Next for Windows

A native Windows port of [Clipboard Next](../README.md): a WinUI 3 app that lives in the taskbar's notification area (the system tray). Prepare commands or prompts, press Start, and paste them one at a time without returning to your notes.

It is distributed **only through the Microsoft Store**, as a packaged (MSIX) app. There is no direct download, sideload, or winget flavor: the Store signs the package and delivers updates.

> **Available now:** [Get Clipboard Next from Microsoft Store](https://apps.microsoft.com/detail/9NCXV6W499WM) for Windows 11 21H2 or later, on x64 or ARM64. Installation and updates are handled by the Store.

## Using it

- **Tray icon.** Click it (either button) for the quick popup: active demo, status, the current and next snippet, **Back / Start · Pause · Resume / Next**, the floating badge toggle, **Settings**, **Manage demos…**, and **Exit**. The gear to the left of **Badge** opens Settings directly; **Manage demos…** opens the editor. A green dot on the icon marks a running queue, the tooltip shows progress such as `3 of 12`, and the icon flashes a checkmark when a paste is detected.
- **Named demos.** The active demo and snippet count appear in the tray and editor. Select another demo from the tray or editor only when paused. In the editor, **Demos** lets you create, rename, duplicate, permanently delete, import, and export one demo as JSON. Each switch returns the selected demo to Ready and leaves the clipboard unchanged. A green dot on the icon marks a running queue, the tooltip shows progress such as `3 of 12`, and the icon flashes a checkmark when a paste is detected.
- **Editor.** Opens on a normal launch and from the tray. Add, edit, delete, and reorder snippets; **Start here** begins from the selected one; **Import** turns Markdown or plain text into snippets. Closing the editor keeps the app running in the tray.
- **Paste detection** is off until you turn it on (in the editor's notice bar, the tray popup, or **Settings**). Then each **Ctrl+V** copies the next snippet after the **Next after** delay (0.10–3.00 s, default 0.35 s). Turn on **Terminal paste shortcuts** in Settings to also count **Ctrl+Shift+V** and **Shift+Insert**.
- **Type current snippet (unreleased).** An opt-in Windows action is being evaluated in this source change; it is **not in the current Microsoft Store release**. When enabled in **Settings**, **Ctrl+Shift+F12** or **Ctrl+Shift+F11** explicitly types the current snippet into the focused app. The queue must be running. Choose the shortcut and speed (1–120 characters per second) in Settings. Only single-line text is accepted. The action captures the foreground window and focused control when you press the shortcut, checks both before starting and before each character, and stops on focus change or rejected input. It shows a temporary non-activating progress badge with **Cancel** and never presses Enter. It does not type on import, library switch, or queue edits.
- **Floating badge.** An optional always-on-top badge showing the current snippet's title and progress, such as `Seed demo data · 3/12`, without taking keyboard focus. Untitled snippets and queues that haven't started keep the compact progress-only badge. Long titles use an ellipsis; hover for the full title. Titles are labels and are never copied. Drag it anywhere on any display; **Reset position** puts it back in the top-right corner, and it returns there by itself if its display is unplugged.
- **Start with Windows** (Settings) starts the app quietly in the tray at sign-in.
- **Theme** (Settings) offers **System**, **Light**, and **Dark**. The choice is remembered and applies immediately to the editor, settings flyouts, tray popup, and floating badge. **System** (the default) follows Windows, including appearance changes while the app is running.

If another app changes the clipboard, the queue pauses and leaves that content alone; **Resume** copies the current snippet again. Commands are copied as plain text, never executed, and the app never presses Enter.

### Importing snippets

Choose **Import**, then select **Markdown** or **Plain Text** at the top. The format is remembered across imports and app launches, with Markdown as the initial default. Paste your text or open a UTF-8 `.md`, `.markdown`, or `.txt` file; the selector controls parsing, not the file extension.

- **Markdown:** code blocks are selected by default, blockquoted prompts are optional, and headings supply optional titles. Each nonblank code line becomes a snippet unless **Keep each code block as one multiline snippet** is enabled.
- **Plain Text:** each nonblank line becomes a selected snippet with no title. Whitespace, source order, and repeated lines are preserved. Markdown-looking lines are ordinary text; the whole-code-block option is hidden.

Press **Preview**, review and select candidates, then append them or confirm replacing snippets in the named demo. Changing formats keeps your input but clears the preview and parsing error; preview again before importing.

## How it differs from the macOS app

| | macOS | Windows |
| --- | --- | --- |
| Home | Menu bar extra | Notification-area icon with a popup |
| Paste shortcut | Command-V | Ctrl+V, plus optional Ctrl+Shift+V and Shift+Insert |
| Detection | Listen-only event tap; needs the Input Monitoring permission | Listen-only low-level keyboard hook; no system permission, but off until you turn it on |
| Type current snippet | Experimental opt-in action in non-sandboxed source builds; requires Accessibility and event-posting permission | Experimental source-only opt-in action; not in the current Store release |
| Progress while running | Text in the menu bar | Tray tooltip, a dot on the tray icon, and the badge |
| Confirmations and settings | Dialogs and sheets | Flyouts; import is a page inside the editor |
| Line endings | LF | LF in the queue file; CR LF on the clipboard, as Windows apps expect |
| Storage | `~/Library/Application Support/ClipboardNext` | `%LOCALAPPDATA%\ClipboardNext` (redirected into the package's storage; removed on uninstall) |
| Distribution | Homebrew cask and GitHub Releases | Microsoft Store only |

`library.json` uses the same versioned format on both platforms, so the complete local demo library can be copied between installations. **Import demo…** and **Export active demo…** in the editor's **Demos** menu move a single demo as JSON.

### Paste detection on Windows

Paste detection never blocks, changes, or records a keystroke. It examines keys only while a queue is running, and then only V and Insert, to recognize a paste gesture. If the unreleased typing action is explicitly enabled, the hook additionally watches only the configured Ctrl+Shift+F12 or Ctrl+Shift+F11 shortcut while the queue is running and consumes that shortcut; no other typing is recorded.

- **Elevated windows.** Windows does not deliver keystrokes typed into a window running as administrator to a non-elevated app. Pastes into an elevated terminal are not detected; use **Next**.
- **Not a paste.** Win+V (clipboard history) and Ctrl+Alt+V (Paste Special) are ignored, as is AltGr+V. Right-click and menu Paste are not detected.
- **Ctrl+Shift+V** is the paste shortcut in some terminals but means something else in some apps (Markdown preview in VS Code's editor, for example). That is why **Terminal paste shortcuts** is off by default; like the macOS app, only the plain paste shortcut counts until you say otherwise.
- **A detected gesture is not proof of a successful paste.** Leave a beat between pastes, and test your terminal or editor before presenting.
- **Clipboard sync tools** (remote desktop, virtual machines, clipboard managers) can republish the same text. The queue only pauses when the clipboard's text actually differs from the current snippet.

### For app-hotkeytyper users

Clipboard Next is not a drop-in replacement for app-hotkeytyper in current releases. The Windows typing action described above and the macOS action are opt-in and remain unreleased. The macOS action requires Accessibility and event-posting permissions and is disabled in the sandboxed Mac App Store build; normal clipboard and paste workflows do not require those permissions. Review the release notes before relying on any typing replacement.

## Requirements

- Windows 11 **21H2 (build 22000)** or later
- [.NET 10 SDK](https://dotnet.microsoft.com/)
- **Developer Mode** enabled (Settings → System → For developers) to register the package locally
- [Windows App Development CLI (`winapp`)](https://learn.microsoft.com/windows/apps/dev-tools/winapp-cli/), which `dotnet run` uses to launch with package identity:
  ```powershell
  winget install Microsoft.winappcli --source winget
  ```

## Project layout

```
windows/
  ClipboardNext.Windows.slnx     Solution
  Directory.Build.props          Shared build settings
  src/
    ClipboardNext.Core/          UI-free logic: queue, snippet import, settings, paste rules (plain .NET)
    ClipboardNext.App/           WinUI 3 packaged app: tray icon, popup, editor, badge, keyboard hook
  tests/
    ClipboardNext.Core.Tests/    xUnit tests, ported from the macOS tests (run on any OS)
  packaging/                     Store upload verification
  docs/                          Store listing and submission guide
  tools/generate-icons.py        Regenerates every icon in ClipboardNext.App/Assets
```

`ClipboardNext.Core` has no Windows dependencies, so its tests run anywhere, including on Linux in CI. Everything that touches Windows (the clipboard, the keyboard hook, windows, the tray) lives in `ClipboardNext.App`.

## Build, run, and test

WinUI 3 requires an explicit platform (`x64` or `ARM64`; `AnyCPU` is not supported). Run these from the repository root:

```powershell
# Restore
dotnet restore windows/ClipboardNext.Windows.slnx

# Build the app
dotnet build windows/src/ClipboardNext.App/ClipboardNext.App.csproj -c Debug -p:Platform=x64

# Run with package identity (uses the winapp CLI under the hood)
dotnet run --project windows/src/ClipboardNext.App/ClipboardNext.App.csproj -c Debug -p:Platform=x64

# Test (works on Windows, macOS, and Linux)
dotnet test windows/tests/ClipboardNext.Core.Tests/ClipboardNext.Core.Tests.csproj
```

Start the app through `dotnet run` or Visual Studio's **Package** profile rather than by double-clicking the built `.exe`: it is a packaged app and expects package identity.

For manual sparse debug registrations, include the build's `resources.pri` and assets in the registered package layout. Without that resource index, Toolkit settings cards can render only their controls, with no headers or descriptions, even though the app builds successfully.

The tests cover Markdown and plain-text import and queue behavior with a fake clipboard and deterministic deferred callbacks (repeated keys, canceled work, external copies, final-item behavior, persistence protection, and reading the macOS file format), plus the Windows-only rules: which shortcuts count as a paste, badge placement across displays, and settings, including the remembered import format.

For a live check, add three harmless snippets, turn on paste detection, start, and paste into Notepad (not a shell). Confirm the first snippet appears before the next becomes available, the badge flashes without taking focus, the third paste finishes the queue, and copying unrelated text pauses it.

## Storage

The demo library is saved atomically to `%LOCALAPPDATA%\ClipboardNext\library.json`, with the last valid copy at `library.backup.json` and preferences beside it in `settings.json`. On first launch, the existing `queue.json` is imported once as **My Demo** and retained unchanged; older app versions will see that frozen queue rather than later library edits. Because the app is packaged, Windows redirects that folder to `%LOCALAPPDATA%\Packages\<package family name>\LocalCache\Local\ClipboardNext` and removes it when the app is uninstalled.

Restoring never arms the queue or changes the clipboard. Corrupt library files are preserved, with **Retry load** and **Restore backup…** recovery in the editor; failed saves retain edits in memory and provide **Retry save**. Queue text is stored unencrypted; avoid storing credentials or secrets. Unexpected errors are logged to `Logs\crash.log` in the same folder, with exception details only. There are no network services, telemetry, or cloud sync.

## Design notes

The tray behavior follows what [Tiny Clips for Windows](https://github.com/jamesmontemagno/tiny-clips/tree/main/windows) learned the hard way:

- **Single instance before XAML.** `Program.cs` replaces the generated entry point and hands a second launch to the running instance, which opens the editor.
- **Tray-first lifetime.** `DispatcherShutdownMode.OnExplicitShutdown` keeps the process alive without a window; only **Exit** ends it.
- **Guarded startup.** An exception escaping `OnLaunched` is fatal even when "handled", so every startup step is wrapped and logged.
- **Tray icon registration.** `ForceCreate(enablesEfficiencyMode: false)` (the default would throttle the whole process and distort paste timing), with retry and backoff when the shell has no taskbar yet.
- **Popup, not a context menu.** A borderless acrylic window shown at the cursor that light-dismisses, and closes its flyouts before hiding.
- **DPI.** Window sizes are kept in DIPs and converted per monitor; the badge re-measures when it lands on a display with a different scale.
- **No trimming or NativeAOT.** WinUI 3 and H.NotifyIcon rely on reflection.

Specific to this app:

- **The keyboard hook has its own thread.** Windows calls a low-level hook synchronously for every keystroke in every app, so it never waits on the UI thread.
- **The clipboard is written through Win32**, not a WinRT `DataPackage`, whose lazy rendering would move the clipboard sequence number after the write and look like another app taking the clipboard.
- **The badge is a non-activating tool window** (`WS_EX_NOACTIVATE`), so showing, clicking, or dragging it never takes focus from the app being demoed.

## Icons

Every file in `src/ClipboardNext.App/Assets` is generated from the macOS app icon's artwork:

```powershell
pip install pillow
python windows/tools/generate-icons.py
```

## CI and releases

- [`windows-build.yml`](../.github/workflows/windows-build.yml) runs on pushes and pull requests that touch `windows/`: the core tests on Linux, then an unsigned MSIX build for x64 and ARM64 on Windows.
- [`windows-store-publish.yml`](../.github/workflows/windows-store-publish.yml) runs for tags like `v1.0.0-windows`: it tests and verifies the Store upload, creates a GitHub release with generated release notes and a Store link, then waits for approval to submit it to the **Internal Testing** flight, and for a second approval to submit that same upload to the public listing. Manual runs with **publish** checked follow the same sequence; build-only and diagnostics runs do not create releases. The GitHub release is available before Store submission, so its Store link may still install the previous version until certification and publication finish. No Windows installer or Store upload is attached to the release, and the macOS **Latest** release is left unchanged.

See [`docs/microsoft-store-listing.md`](docs/microsoft-store-listing.md) for the listing copy, the first submission, and the one-time setup, and [`packaging/README.md`](packaging/README.md) for how the upload is built and verified.

- [Partner Center secret and variable setup](docs/partner-center-setup.md): the four `microsoft-store` environment secrets, two repository variables, portal locations, approvals, and safe diagnostics.
- [Three Store screenshots and capture instructions](docs/store-assets/README.md): real queue, Markdown import, and presenting views, prefilled with WinUI examples.

## Windows release validation

The app is live in the Microsoft Store. For future releases, use a Windows machine to:

1. Confirm `windows-build.yml` compiles and packages the app, and fix whatever the XAML compiler reports.
2. Run the app and walk through the live check above, the tray popup, the badge on a second display, and both light and dark themes.
3. Confirm the package identity in `Package.appxmanifest` still matches the **Clipboard Next** product in Partner Center.
4. Review the [three Store screenshots](docs/store-assets/README.md) against the release candidate and re-capture after any UI changes.
