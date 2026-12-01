# Roadmap

This roadmap is directional. Items move only after they are verified, and no
date is promised. The first milestone is deliberately about proving what
already exists, not adding more surface.

---

## 0.1 — Source-complete baseline (current)

**Shipped in source**

- Five-tab native app, Runestone editor, script library with folders, search,
  favourites, recents, history, import/export/share.
- Isolated JavaScriptCore runtime with async wrapper, timeout, cancellation and
  structured errors.
- Native APIs: console, Request, FileManager, Pasteboard, Keychain, Device,
  Notification, Location, Calendar, Reminders, Photos.
- JavaScript widgets with stack/text/image/spacer/date components and a live
  in-app preview.
- WidgetKit extension with static iOS 16 provider and configurable iOS 17
  provider.
- URL scheme, Shortcuts intent, confirmation for untrusted runs.
- Project generator, static validators, CI workflow and XCTest suite.

**Exit criteria**

- GitHub Actions build and test are green.
- The app launches on an iPhone 8 Plus running iOS 16.7.15.
- A script runs, a widget appears on the Home Screen, and the widget updates
  after a manual reload.
- The App Group is verified between app and widget on a signed build.
- iOS 16 and iOS 17 widget configuration are tested on real runtimes.
- Any CI-driven API adjustments are folded back into the docs.

---

## 0.2 — Reliability and everyday use

- Fix all issues found by the first CI runs and device testing.
- Add UI tests for the five tabs, editor lifecycle and URL handling.
- Harden the widget availability workaround against the CI Xcode version and
  document the exact validated toolchain.
- Improve timeout UX: show which operation was pending when the limit fired.
- Persist and surface crash-safe console tails (flush before termination).
- Add a run-with-arguments screen for `args.queryParameters` and `args.text`.
- Add “open containing folder”, multi-select move/delete and drag-to-folder.
- Make the formatter aware of switch/case and one-line blocks; keep its
  behaviour-preserving contract.
- Add editor jump-to-line from error cards.
- Add VoiceOver labels and Dynamic Type review for the main flows.
- Add an iOS 16 / iOS 17 widget test checklist to the repository.

---

## 0.3 — API depth

Planned only if the platform can support them safely:

- `Alert`, `DocumentPicker`, `ShareSheet` and `QuickLook` for app-mode scripts.
- `Data` helpers and UTF-8-safe Base64 utilities.
- Request multipart/form-data builder and explicit cookie/redirect controls.
- Richer notification triggers (calendar, time-of-day) and attachment support.
- Keychain accessibility options and an explicit “delete secrets with script”
  option.
- Calendar/Reminders modern authorization APIs once the deployment target can
  move, with the deprecated path retained for iOS 16.
- Optional script metadata: arguments schema, icon, colour.
- Folder-level export/import and a documented backup format.
- Shortcuts: headless execution mode where the platform permits it.
- Widget image caching to reduce timeline work.

---

## 0.4 — Platform polish

- iPad-specific layouts and keyboard shortcuts.
- Localisation infrastructure and at least one non-English locale.
- Accessibility audit with VoiceOver, Switch Control and large text.
- Privacy manifest and App Store privacy answers.
- Performance pass: measure VM startup, editor keystroke latency and widget
  timeline cost.
- Storage maintenance: orphan cleanup, history compaction, storage report.
- Optional iCloud Drive sync for the script library (explicit opt-in).
- Research alternatives for interrupting synchronous loops; if no public API
  exists, keep the documented abandoned-VM behaviour.

---

## 1.0 — Stable release

- Green CI on the supported Xcode range.
- Verified on the oldest supported device (iPhone 8 Plus / iOS 16.7.15) and a
  current iOS release.
- No known data-loss bugs.
- Documented upgrade and backup path.
- Complete API reference with examples for every public symbol.
- App Store-ready metadata, privacy policy and support page.

---

## Non-goals

- **Full Scriptable compatibility.** Scriptable X implements a focused subset.
  APIs that require private frameworks or a different app architecture are out
  of scope.
- **Private APIs.** No `dlsym` tricks, no private JavaScriptCore interruption
  hooks, no entitlement bypasses.
- **Replacing JavaScriptCore.** A different engine would not solve synchronous
  loop termination without breaking the public-API constraint.
- **Background script execution.** iOS does not allow arbitrary long-running
  background JavaScript. Widgets and Shortcuts are the supported integration
  points.
- **A package manager or npm runtime.** Scripts are single files with a
  prelude, not a Node environment.
- **Guaranteed widget refresh intervals.** WidgetKit owns the schedule.

---

## How items are prioritised

1. Correctness and data safety.
2. Verification on the minimum supported OS.
3. Security and sandbox integrity.
4. User-facing reliability.
5. New API surface.
6. Visual polish.

A new feature does not ship while a known data-loss or sandbox bug is open.
