# Clipboard Next

A small, local-only app for demo presenters on macOS and Windows. Prepare commands or prompts, press Start, and paste them one at a time without returning to your notes.

Website: <https://clipboardnext.com/> · [Get it for Windows from Microsoft Store](https://apps.microsoft.com/detail/9NCXV6W499WM).

## Install

### macOS

Requires macOS 14+ on Apple silicon or Intel.

```sh
brew tap jamesmontemagno/clipboard-next https://github.com/jamesmontemagno/clipboard-next
brew trust jamesmontemagno/clipboard-next
brew install --cask clipboard-next
```

Or download the notarized zip from [GitHub Releases](https://github.com/jamesmontemagno/clipboard-next/releases/latest).

### Windows

Install [Clipboard Next from Microsoft Store](https://apps.microsoft.com/detail/9NCXV6W499WM). Requires Windows 11 21H2 or later, on x64 or ARM64. The Store delivers installation and updates; there is no direct download or sideload edition.

Turn on paste detection in the editor, tray popup, or Settings to advance after **Ctrl+V**. Optional **Terminal paste shortcuts** also detect **Ctrl+Shift+V** and **Shift+Insert**. See the [Windows guide](windows/README.md) for details.

## Run from source

Requires macOS 14+. Use Xcode 27.2 to match macOS CI and release builds.

The app icon is maintained in [`ClipboardNext/AppIcon.icon`](ClipboardNext/AppIcon.icon) with Icon Composer. Xcode generates the icon for older supported macOS releases at build time.

Open `ClipboardNext.xcodeproj`, choose the **ClipboardNext** scheme and **My Mac**, and Run. No external packages are needed. The app target signs with the `Apple Development` identity for team `8P95D2238B`, so Input Monitoring approval survives rebuilds. Contributors without that team can build ad hoc by appending `CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=` to `xcodebuild`.

Or build and launch from this directory:

```sh
xcodebuild -project ClipboardNext.xcodeproj -scheme ClipboardNext \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath build build
open build/Build/Products/Release/ClipboardNext.app
```

The Release build supports Apple Silicon and Intel. Find the clipboard icon in the menu bar; **Open Editor** in the dropdown reopens the window. Closing the window keeps the app running. Use the power button at the bottom right of the dropdown to quit.

## Prepare a demo

Choose a demo from the selector in the editor or directly below **Clipboard Next** in the menu bar dropdown. Use **New Demo**, **Rename**, **Duplicate**, or **Delete Demo…** in the editor to manage your local library. A duplicate gets new snippet IDs while preserving all text, titles, and order. The menu bar selector shows the active demo and snippet count; hover over it to see the full name. Changing demos never starts playback or changes the clipboard. Pause before switching. Each demo returns in Ready state.

Use **Import Demo…** or **Export Active Demo…** in the editor's **Demo** menu to move one demo as a JSON file. Markdown and plain-text imports remain scoped to the named demo shown in the import screen.

1. Add a snippet and enter its text, or choose **Import**.
2. Choose **Markdown** or **Plain Text** at the top, then paste your text or open a UTF-8 file and press **Preview**. The format is remembered across imports and app launches; the initial default is Markdown. The selected format, not the file extension, controls parsing.
3. **Markdown:** fenced code blocks are selected by default; blockquoted prompts (`>`) are unchecked. Headings become optional snippet titles and language labels provide preview context; neither is copied. Each nonblank code line becomes one snippet unless you enable **Keep each code block as one multiline snippet** for multiline commands, scripts, or shell continuations. Splitting is not shell-aware.
4. **Plain Text:** each nonblank line becomes a selected snippet with no title. Spaces, tabs, source order, and repeated lines are preserved; blank lines are skipped. Markdown syntax is treated literally, and the whole-code-block option does not apply.
5. Append selected candidates, or confirm replacing snippets in the active demo. Edit, delete, or move snippets up/down before starting.

Switching formats keeps your source text but clears the preview and any parsing error. Press **Preview** again before importing.

For the TheaterLog script, select the commands needed for your chosen demo path, leaving troubleshooting commands unselected unless needed. Optional Copilot prompts appear separately. PowerShell commands remain PowerShell commands; import never converts shell syntax.

## Present

- **Start** copies the selected snippet (or the first) and arms the queue.
- Press **Command-V** in your destination app. After releasing V and waiting the **Next after** delay, the next snippet is copied. Adjust the delay with the **Next after** slider in **Settings** (0.10–3.00 s, default 0.35 s); raise it if a slow app pastes the wrong snippet. The setting is remembered.
- The menu bar icon briefly becomes a checkmark when a paste gesture is detected.
- Turn on the **Badge** button in the menu dropdown or **Show floating badge** in **Settings** for an always-on-top capsule showing the current snippet's title and progress, such as `Seed demo data · 3/12`. Untitled snippets and queues that haven't started keep the compact progress-only badge. Long titles are shortened with an ellipsis; hover to read the full title. Titles are labels, never clipboard content. Drag it anywhere on any display; **Reset Badge Position** in **Settings** puts it back in the top-right corner. If its saved spot ends up off screen (for example, after unplugging a monitor), it returns there automatically. Its clipboard icon flashes to a green checkmark on detection, without taking keyboard focus. Visibility and position are remembered.
- **Pause** cancels pending advancement. **Resume** copies the current snippet again.
- **Next** skips to and copies the next snippet without pasting. When paused, it stays paused. Before starting, it copies the first snippet.
- **Back** puts the previous snippet back on the clipboard, for example to redo a step. It cancels a paste that's still waiting to advance, and stepping back from a finished queue resumes it.
- **Start Here** restarts from the selected snippet. Pause first to edit the queue.
- The last paste marks the queue **Finished**, leaving the final snippet on the clipboard. Start again to replay.
- The refresh icon at the top of the menu dropdown **resets the queue** to Ready. It cancels pending advancement without deleting snippets or changing the clipboard; the next **Start** begins at the first snippet.

Open **Settings** with the gear in the menu dropdown (it opens in place) or from the editor for floating badge options, paste detection setup, and the advancement delay. **Start with Mac** uses macOS Login Items to open the app at sign-in; macOS may require approval in **System Settings > General > Login Items**. Settings also shows the installed version and links to the website and privacy policy.

Under **Appearance**, choose **Theme > System**, **Light**, or **Dark**. The choice is remembered and applies immediately to the editor, menu dropdown, settings, and floating badge. **System** (the default) follows your Mac's appearance, including changes while the app is running.

If another app changes the clipboard, the queue pauses and preserves that content. Resume explicitly to copy the current queued snippet again. The clipboard is not cleared or restored on pause, quit, or launch.

## Permission and limitations

On first launch, the menu dropdown shows a one-time card explaining paste detection with **Enable Paste Detection** and **Not Now**. Later, open **Settings > Paste Detection**, choose **Enable / Retry**, and allow **Clipboard Next** in **System Settings > Privacy & Security > Input Monitoring**. The Enable action opens that settings pane every time, including on retries. The app uses a listen-only keyboard event tap, never intercepts keystrokes, and does not request permission until you ask. macOS may require quitting and reopening it after changing permission. Manual Next works without permission.

Debug and Release have separate app identities and require separate approvals. For demos, consistently use the Release app from the build command above. **Reveal This App** in **Settings > Paste Detection** locates the running copy, so you can add the correct one in System Settings.

Local builds use a stable Apple Development signature, so a grant persists across rebuilds. Ad-hoc builds (`CODE_SIGN_IDENTITY=-`) get a new signature on every rebuild, which invalidates the grant even if Settings still shows the toggle enabled. If that happens, quit the app, remove its stale Input Monitoring entry with the minus button, add the current app with the plus button, enable it, and reopen that same copy. No permissions are reset automatically.

Automatic detection observes an unmodified Command-V gesture on the physical V key (standard US layout). It ignores key repeats and pastes inside Clipboard Next. Shift/Option/Control variants, menu-based Paste, remote paste, alternate keyboard layouts/shortcuts, and applications using Secure Keyboard Entry may not be detected. Use Next manually for those workflows.

**A detected gesture is not proof of a successful paste.** macOS offers no universal successful-paste notification. Some apps read the clipboard asynchronously; the delay reduces races but cannot guarantee correctness in every app. Leave a beat between pastes: rapid repeated pastes during the delay may repeat the current snippet. Test your terminal/editor before presenting.

All commands are copied as plain text, never executed, and the app never presses Return. Multiline text can still execute when pasted into some terminals: review imported content before use.

### For app-hotkeytyper users

Clipboard Next is not a drop-in replacement for app-hotkeytyper in current releases. **Type Current Snippet** is experimental and unreleased on macOS and Windows. On macOS, enable it explicitly in Settings, grant Accessibility and keyboard-event-posting permission, start the queue, focus an accessible text field in another app, and press **Control-Shift-F12** (or select **Control-Shift-F11**). Choose the typing speed in Settings; the non-activating progress panel offers **Cancel**. The action accepts only single-line snippets, checks the foreground app, window and focused control before each character, and never presses Return or advances the queue. It stops on a detected focus or queue change. Posting provides no delivery confirmation, and focus can change between the check and delivery: test with harmless text before presenting. Secure fields and controls that do not expose usable accessibility information are unsupported.

**Type Current Snippet** is not available in the sandboxed Mac App Store build and does not appear in Settings. Normal clipboard and paste use never requests the additional typing permissions. Windows Store availability is described in the [Windows guide](windows/README.md).

## Storage

The named demo library is saved atomically to:

```text
~/Library/Application Support/ClipboardNext/library.json
```

The app also keeps the last valid library as `library.backup.json`. The old `queue.json` is imported once as **My Demo** and retained as a migration backup; older app versions will continue to see that original queue, not edits made in the library. Restore loads demos in Ready state without arming playback or changing the clipboard. Load/save errors and retry or backup recovery actions are shown in the editor. Queue text is stored unencrypted on your Mac; avoid storing credentials or secrets. There are no network services, telemetry, or cloud sync.

The Mac App Store build saves its queue and preferences inside its sandbox container. It does not import the queue from the Developer ID build automatically.

## Releases

The `ClipboardNext` Xcode target sets **Developer Tools** as its macOS app category in all configurations.

Releases follow the tiny-clips pattern. Pushing a tag like `v1.0.0-mac` (or running **Release** via workflow dispatch) triggers [`.github/workflows/release.yml`](.github/workflows/release.yml). It runs the tests, archives a universal build, signs it with Developer ID, notarizes and staples it, and publishes `ClipboardNext-v1.0.0-mac.zip` to GitHub Releases. It then opens a PR that updates the version and SHA-256 in [`Casks/clipboard-next.rb`](Casks/clipboard-next.rb). This repo is its own Homebrew tap. Merge that PR before announcing; until the first release, the cask's SHA is a placeholder.

Required repository secrets: `APPLE_MACOS_DIRECT_CERTIFICATE_P12` (base64-encoded Developer ID Application `.p12`), `APPLE_MACOS_DIRECT_CERTIFICATE_PASSWORD`, `APPLE_REFRACTORED_KEY_ID`, `APPLE_REFRACTORED_ISSUER_ID`, and `APPLE_REFRACTORED_P8_KEY` (the App Store Connect API private key). The workflow generates a temporary keychain password; the Apple team ID is already configured in the Xcode project. The installer certificate secrets are not needed because the release is a ZIP containing the signed app, not a `.pkg`. Allow GitHub Actions to create pull requests in repository settings.

[`.github/workflows/build.yml`](.github/workflows/build.yml) builds and tests every push and PR that touches the macOS app (ad-hoc signed, no secrets).

### Mac App Store (Xcode Cloud)

In App Store Connect, use the app record for `com.refractored.clipboardnext`. Set the Xcode Cloud macOS **Archive** action to the shared **ClipboardNext-MAS** scheme and **Deployment Preparation** to **TestFlight and App Store**. The scheme archives the `MAS` configuration, which uses automatic signing and App Sandbox with read/write access to user-selected files for import and export. Keep the existing **ClipboardNext** scheme for the Developer ID release.

Before submitting, install the Cloud build from TestFlight and verify optional Command-V paste detection, Markdown and plain-text file import, **Export Active Demo…** and **Import Demo…** outside the app container, queue persistence after relaunch, and **Start with Mac**.

## Windows

A native Windows port lives in [`windows/`](windows/): a WinUI 3 app in the taskbar's notification area, with the same queue, Markdown and plain-text import, paste detection (Ctrl+V), and floating badge. It is available exclusively through the [Microsoft Store](https://apps.microsoft.com/detail/9NCXV6W499WM).

- [`windows/README.md`](windows/README.md): how it works, how it differs from the macOS app, and how to build, run, and test it.
- [`windows/docs/microsoft-store-listing.md`](windows/docs/microsoft-store-listing.md): the Store listing and the submission and release process.

The queue and named-library formats are shared across platforms. The one-time `queue.json` migration preserves snippet IDs, titles, text, and order. Its tests run on any OS:

```sh
dotnet test windows/tests/ClipboardNext.Core.Tests/ClipboardNext.Core.Tests.csproj
```

[`.github/workflows/windows-build.yml`](.github/workflows/windows-build.yml) tests and packages the Windows app on pushes and PRs that touch `windows/`. Windows releases use their own tags (`v1.0.0-windows`), which run [`.github/workflows/windows-store-publish.yml`](.github/workflows/windows-store-publish.yml): the Store upload goes to an Internal Testing flight first, and to the public listing only after a second approval.

## Website

The static site lives in [`site/`](site/) and deploys through [`.github/workflows/deploy-pages.yml`](.github/workflows/deploy-pages.yml) on pushes to `main` that touch `site/`. Enable it once in **Settings → Pages → Source: GitHub Actions**, then set **Custom domain** to `clipboardnext.com` and turn on **Enforce HTTPS**. Workflow-based deploys ignore `site/CNAME`, so the Settings field is what binds the domain; the file is only a reference. Preview locally with `cd site && python3 -m http.server 8765`.

Both macOS and Windows downloads stay visible. The site detects supported desktop platforms to recommend a download and tailor shortcuts and setup guidance; the **Show instructions for** selector overrides detection for the current page without saving a preference. Mobile, Linux, unknown platforms, and JavaScript-disabled browsers see labeled guidance for both platforms. When verifying changes, check automatic detection, both manual overrides, the JavaScript-disabled fallback, and narrow-screen layouts. [`site/privacy.html`](site/privacy.html) is the privacy policy the Microsoft Store listing links to; keep it in step with what the apps actually do.

### Search and social previews

Every public page includes its own title, description, canonical URL, and Open Graph/Twitter large-image metadata directly in the HTML, so crawlers do not need JavaScript. The homepage also describes the free macOS/Windows app with Schema.org JSON-LD. Keep [`site/sitemap.xml`](site/sitemap.xml) in step with public pages; the 404 page is intentionally not indexed.

The shared preview image is [`site/assets/social-card-v1.png`](site/assets/social-card-v1.png), an opaque 1200 × 630 PNG with an editable [SVG source](site/assets/social-card-v1.svg). Export the SVG at its native size when changing the artwork; use the PNG, not the SVG, in social metadata for crawler compatibility. Version the filename and update all metadata when replacing an already-published image to avoid stale image caches.

Run the dependency-free website checks from the repository root:

```sh
python3 -m unittest discover -s tools -p 'test_site.py' -v
```

The Pages workflow runs these checks on website pull requests and before deployment; pull requests do not deploy. After deployment, check that the canonical page and image URLs return HTTP 200 without authentication. Social platforms cache previews, so use their re-scrape/inspection tools after the update (for example, LinkedIn Post Inspector or Facebook Sharing Debugger). These checks cannot verify public DNS, crawler access, or refresh third-party caches.

## Tests

### Workflow file filters

Automatic validation runs only when a push to `main` or a pull request changes an input owned by that workflow:

| Workflow | Relevant paths |
| --- | --- |
| macOS Build (`build.yml`) | `ClipboardNext/**`, `ClipboardNextTests/**`, `ClipboardNext.xcodeproj/**`, or `.github/workflows/build.yml`; Markdown-only changes are excluded |
| Windows Build (`windows-build.yml`) | `windows/**`, `global.json`, or `.github/workflows/windows-build.yml`; Markdown-only changes are excluded |
| Website (`deploy-pages.yml`) | `site/**`, `tools/test_site.py`, or `.github/workflows/deploy-pages.yml`; PRs validate without deploying |

Mixed-platform changes run each affected workflow. Root documentation, `.gitignore`, website tooling, and unrelated workflow changes do not trigger app builds. When adding build inputs outside these paths, update both the push and PR filters for the affected workflow.

Manual runs remain available for all workflows regardless of changed files. Release workflows are intentionally separate: `v*-mac` tags run the macOS release, and `v*-windows` tags run Windows Store publishing, with existing approvals unchanged. GitHub does not apply path filters to tag pushes.

If configuring required status checks, account for path-filtered workflows: GitHub does not produce a successful check for a workflow it skips. Requiring an unrelated platform's check on every PR can block website-only or other-platform PRs.

### App tests

```sh
xcodebuild -project ClipboardNext.xcodeproj -scheme ClipboardNext \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build test
```

On Intel, use `arch=x86_64`. Tests cover Markdown and plain-text import and queue behavior using a fake clipboard and deterministic deferred callbacks, including repeated keys, canceled work, external copies, final-item behavior, and persistence protection.

For a live permission-dependent check, add three harmless snippets, start, and paste into a blank text document (not a shell). Confirm the first snippet appears before the next becomes available, the optional badge flashes without stealing focus, the third paste finishes, and copying unrelated text pauses the queue. This interactive check requires granting Input Monitoring on your Mac.

## License

[MIT](LICENSE) © James Montemagno
