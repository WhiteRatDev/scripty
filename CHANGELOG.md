# Changelog

All notable changes to Scriptable X are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
semantic versioning once it reaches a verified release.

## [Unreleased — 0.1.0]

Source-complete initial implementation. Verified by GitHub Actions on
2026-12-02: run `46846646597` built the app and widget extension and passed the
XCTest suite, and the `IPA` workflow run `46848934079` produced an inspected
unsigned IPA and a TrollStore IPA whose binaries embed the App Group
entitlement. Device runtime on iOS 16.7.15 and signed distribution remain
unverified.

### Fixed

- `PathGuard` now resolves paths component by component and anchors the result
  to the root instead of comparing path strings. This fixes the widget on device
  where the App Group `Documents` URL and the candidate URL disagree on
  `/var` vs `/private/var` or keep a trailing slash, which used to reject every
  relative path with “The path escapes the script directory.”
- `widget.refreshAfterDate` requests just inside the 60-second window are
  clamped to 60 seconds instead of being discarded and falling back to the
  configured interval.
- The widget could not read scripts when the installed build had no App Group
  entitlement. The `IPA` workflow now also produces a TrollStore IPA whose app
  and widget binaries are fake-signed with `group.com.scriptablex.shared`, and
  the app migrates scripts from the old per-process fallback container on first
  launch. Settings → About reports the shared-storage state, and the widget
  states explicitly when the entitlement is missing.

### Added

#### App and UI

- `Widget.reloadAllTimelines()` and `Widget.reloadTimelines(kind)` for manual
  WidgetKit reloads. Running a script in the app or a shortcut also reloads
  timelines after `Script.setWidget()`.
- Native SwiftUI app with five tabs: Scripts, Editor, Widgets, Console and
  Settings.
- Dark-first design system (`#0D0F14`, `#171A21`, `#8B7CFF`, `#FFFFFF` /
  `#9298A5`, `#50D890`, `#FF5C70`) with light-mode variants.
- Script library with folders, search across names/paths/tags/content, filters
  (all, favourites, recent), sorting, favourites, recents, tags and notes.
- Create, rename, duplicate, move, delete, import, export and share scripts.
- Per-script version history with restore.
- Runestone editor with tree-sitter JavaScript highlighting, line numbers,
  system find-and-replace, autosave, configurable font size/tab width/wrapping,
  invisible-character display, and insert/find/keyboard access from SwiftUI.
- JavaScript-aware accessory bar (`{}`, `[]`, `()`, quotes, `=>`, `log`, `if`,
  `for`, `await`, `try`).
- RUN / STOP / SAVE / FORMAT / SHARE actions, status bar, duration, outcome and
  a tappable error card with line and stack.
- Console with log/run modes, level filtering, search, clear and export.
- Settings for appearance, editor, execution limits, network, widgets,
  security, history, diagnostics and reset.
- Diagnostics copy/share and an in-app URL scheme reference.

#### JavaScript runtime

- Fresh `JSVirtualMachine` and `JSContext` per run on a dedicated serial queue.
- `Shared/prelude.js` evaluated before user code, with a Scriptable-style API.
- Async wrapper enabling top-level `await`.
- Structured `ScriptError` with name, message, stack, line and column.
- Cooperative cancellation, run timeout, abandoned-VM handling and a runtime
  registry for pending promises.
- Separate app, shortcut, widget and preview runtime modes with interactive-UI gating.
- `config` global with `runsInWidget`, `runsInApp`, `runsInShortcut` and
  `runsInPreview`, so scripts can branch on where they run. The in-app widget
  preview now uses its own `.preview` mode instead of masquerading as a placed
  widget, and preview runs no longer trigger WidgetKit reloads.

#### Native APIs

- `console` with log/info/warning/error/system levels.
- `Request` with GET/POST/PUT/PATCH/DELETE, headers, query parameters, text,
  JSON and binary bodies, redirects, timeouts, Base64 downloads and response
  headers.
- `FileManager` with string/JSON/Base64 I/O, append, listing, exists, metadata,
  create, remove, move, copy and download, confined to the App Group.
- `Pasteboard` for text and images.
- `Keychain` with per-script namespaces.
- `Device` battery, system, screen, brightness, language, locale, time zone and
  dark-mode information.
- `Notification` authorization, scheduling, cancellation and pending requests.
- `Location` current location and reverse geocoding.
- `Calendar` calendars, events, event creation and removal.
- `Reminders` lists, fetching, creation, completion and removal.
- `Photos` picker, save, latest and count.
- `btoa` / `atob`.

#### Widgets

- `ListWidget`, `WidgetStack`, `WidgetText`, `WidgetImage`, `WidgetSpacer`,
  `WidgetDate`, `Color`, `Font` and `Size`.
- `widget.timeline = [{ date, widget }]` for precomputed future states. The
  extension appends up to 24 entries to the WidgetKit timeline, so a
  time-sensitive widget can change at an exact date without waiting for a
  provider refresh.
- Stack layout, spacing, alignment, padding, backgrounds, corner radius,
  borders, opacity, links, text styling and image sizing.
- Small, medium and large previews in the Widgets tab.
- In-app widget preview that runs the script in widget mode.
- Default widget script selection and timeline reload.
- WidgetKit extension with static timeline provider and error/placeholder
  states.
- iOS 17 `AppIntentConfiguration` with per-widget script selection.
- Availability-gated `WidgetBundle` so one binary registers the configurable
  widget on iOS 17+ and the static widget on iOS 16.

#### Integration

- `scriptablex://run`, `scriptablex://open` and `scriptablex://create`.
- Confirmation for external run links, controlled by a setting.
- Query parameters, input text and shortcut name exposed through `args`.
- `RunScriptIntent` App Intent and App Shortcut phrases for Shortcuts.
- Notification tap routing through the same URL handler.

#### Persistence and security

- App Group container with a sandbox fallback for unsigned/test environments.
- File-per-script storage plus a rebuildable JSON metadata index.
- Settings in shared `UserDefaults` with forward-compatible decoding.
- Debounced console and run-history persistence.
- `PathGuard` rejecting absolute paths, `~`, NUL bytes, Windows separators and
  traversal outside the sandbox.
- Name and folder validation.
- Per-script Keychain isolation.
- Global network switch and confirmation for untrusted runs.

#### Tooling and quality

- Deterministic `ScriptableX.xcodeproj` generator.
- Static project validator covering file references, groups, build phases,
  scheme, plists, entitlements, deployment target and prelude symbols.
- Swift/JavaScript syntax checker with balanced-delimiter and lexical checks.
- GitHub Actions macOS workflow: generate, validate, syntax-check, resolve
  packages, build, test and upload logs.
- XCTest suite for path safety, storage, widget codec and runtime behaviour.
- README, architecture, API reference, build guide, roadmap, limitations and
  MIT license.

### Fixed

- **Unreadable project file.** The generator wrote
  `CLANG_CXX_LANGUAGE_STANDARD = gnu++20;` without quotes. Xcode's old-style
  plist parser rejects `+` in unquoted tokens and reported the whole project as
  damaged (`Unable to read project`). All build-setting values are now quoted
  unless they use a strict unquoted alphabet, and the validator fails on any
  unquoted token Xcode cannot read.
- **Widget bundle registration.** The extension now uses a custom `@main`
  launcher that calls `main()` on an availability-gated iOS 17 bundle or on the
  iOS 16 bundle, instead of a result-builder workaround.
- **Package resolution.** A pinned `Package.resolved` is committed so CI
  resolves the exact Runestone, TreeSitterLanguages and tree-sitter revisions.

### Known issues and deviations

- **Per-widget script selection requires iOS 17 or later.** On iOS 16 the
  widget uses the default script. This is a deliberate platform limitation,
  not the original ideal.
- **Synchronous infinite loops cannot be terminated.** JavaScriptCore exposes
  no public interruption API. The run is reported as timed out, but the blocked
  VM/thread is abandoned until the loop exits or the process ends.
- **CI covers build, tests and unsigned packaging only.** Run `46833788561`
  compiled the app and widget and passed XCTest; run `46835055148` produced an
  inspected unsigned IPA. Device runtime and signed distribution remain
  unverified.
- **iOS 16 runtime is not covered by CI.** CI builds for a modern simulator
  runtime; iOS 16.7.15 requires manual device testing.
- The JavaScript API is a focused subset, not every Scriptable API.
- `btoa`/`atob` are byte-oriented and not UTF-8 safe.
- Widget refresh cadence is controlled by WidgetKit.
- `RunScriptIntent` sets `openAppWhenRun = true`, so Shortcuts brings the app to
  the foreground.

### Verification

- Static project validation (`python Tools/validate_project.py`): **passed**, 0 warnings.
- Swift/JavaScript syntax check (`node Tools/swift_syntax_check.mjs`): **passed**,
  53 Swift files and 1 JavaScript file, 0 warnings.
- Xcode build (CI run `46846646597`, commit `a9995ef`): **passed**.
- XCTest (same CI run): **passed**.
- Unsigned and TrollStore IPA archive, packaging and entitlement check (CI run
  `46848934079`, commit `a9995ef`): **passed**; both artifacts downloaded and
  inspected. The TrollStore IPA embeds `group.com.scriptablex.shared` in the app
  and widget binaries.
- Device testing on iPhone 8 Plus / iOS 16.7.15: **not run**.
- Signed install, TestFlight and App Store: **not done**.
