# Architecture

This document explains how Scriptable X is put together: targets, runtime
execution, the JavaScript bridge, persistence, widgets, app UI, security and
the build system. It describes the code that is in this repository, not an
aspirational design.

---

## 1. Goals and constraints

- **Native iOS 16+ app.** SwiftUI for screens, UIKit where UIKit is the better
  tool (the Runestone text view, pasteboard, photo picker, view-controller
  presentation).
- **One shared core.** The app and the widget extension must execute the same
  JavaScript surface, so the runtime, bridge, storage and widget renderer live
  in `ScriptableXCore`.
- **Fresh context per run.** A failed or stopped script must not contaminate
  the next run.
- **JSON at the boundary.** Every value crossing JavaScript ↔ Swift is JSON.
  This keeps the bridge inspectable and prevents arbitrary object graphs from
  leaking into the runtime.
- **Sandbox first.** Scripts can only touch the App Group and a per-script
  Keychain namespace. Paths are resolved through `PathGuard`.
- **No private APIs.** Cancellation, app-group access and widget timelines use
  public APIs only. The consequences are documented in
  [LIMITATIONS.md](LIMITATIONS.md).

---

## 2. Targets

| Target | Product | Type | Responsibility |
| --- | --- | --- | --- |
| `ScriptableXCore` | `ScriptableXCore.framework` | static library (`MACH_O_TYPE = staticlib`) | Runtime, bridge, services, storage, models, theme, widget renderer |
| `ScriptableX` | `ScriptableX.app` | application | Five-tab UI, editor, app model, Shortcuts intent |
| `ScriptWidgetExtension` | `ScriptWidgetExtension.appex` | app extension | WidgetKit timeline providers and widget configuration |
| `ScriptableXCoreTests` | `ScriptableXCoreTests.xctest` | unit-test bundle | Core, runtime, storage and widget model tests |

`ScriptableXCore` is built as a **static framework**. The app and the widget
extension both link it, but only one copy exists in each binary. This avoids
embedding and signing a dynamic framework twice. Because the same core contains
UI-backed services, the core cannot be marked
`APPLICATION_EXTENSION_API_ONLY = YES`; the widget target itself keeps that
flag, and UI services are guarded at runtime by `RuntimeMode`.

The app embeds the widget extension through an *Embed Foundation Extensions*
copy phase.

```text
┌─────────────────────────────────────────────────────────────┐
│ ScriptableX.app                                             │
│  SwiftUI screens ── AppModel / EditorModel / ScriptRunner    │
│                              │                               │
│                     ScriptableXCore (static)                 │
│                              │                               │
│  ┌───────────────────────────┴───────────────────────────┐   │
│  │ ScriptRuntime → JSVirtualMachine → JSContext          │   │
│  │ NativeBridge → File/Request/Device/Keychain/...       │   │
│  │ ScriptStore / SettingsStore / ConsoleStore            │   │
│  │ WidgetNodeView (SwiftUI renderer)                     │   │
│  └───────────────────────────┬───────────────────────────┘   │
└──────────────────────────────┼───────────────────────────────┘
                               │ App Group
                  group.com.scriptablex.shared
                               │
┌──────────────────────────────┴───────────────────────────────┐
│ ScriptWidgetExtension.appex                                  │
│  TimelineProvider / AppIntentTimelineProvider                │
│  WidgetScriptRunner → same ScriptableXCore runtime           │
└──────────────────────────────────────────────────────────────┘
```

---

## 3. Module map

### `ScriptableXCore/Sources/JavaScript`

- `ScriptRuntime` — owns one VM, one context, one queue and one timeout timer.
- `NativeBridge` — installs `__native` functions and dispatches service calls.
- `RuntimeSupport` — `RuntimeMode`, `RuntimeEnvironment`, `CancellationToken`,
  `ScriptError`, JSON envelope helpers and payload decoding.
- `ScriptRunner` — main-actor façade used by the app; also
  `WidgetScriptRunner` and `ShortcutRunner`.

### `ScriptableXCore/Sources/API`

Each service handles an `op` and a JSON payload:

| Service | JavaScript object | Sync/async |
| --- | --- | --- |
| `FileService` | `FileManager` | sync |
| `DeviceService` | `Device` | sync |
| `KeychainService` | `Keychain` | sync |
| `PasteboardService` | `Pasteboard` | sync |
| `RequestService` | `Request` | async (promise) |
| `NotificationService` | `Notification` | async |
| `LocationService` | `Location` | async |
| `CalendarService` | `Calendar` | async |
| `RemindersService` | `Reminders` | async |
| `PhotosService` | `Photos` | async |

`ServiceSupport` contains shared helpers: main-thread execution, Base64,
ISO-8601 parsing, image decoding and view-controller presentation.

### `ScriptableXCore/Sources/Storage`

- `ScriptStore` — file-per-script index, folders, recents, favourites, tags,
  version history, import/export.
- `FileStore` — atomic text/data writes, JSON coders, file metadata.
- `PathGuard` — relative-path resolution and name validation.
- `SettingsStore` — `@MainActor` observable settings with a nonisolated static
  loader for widget timelines.
- `ConsoleStore` — log and run-history store with debounced persistence.
- `KeychainStore` — generic-password wrapper.

### `ScriptableXCore/Sources/Models`

Codable value types: `Script`, `ScriptVersion`, `AppSettings`,
`ScriptArguments`, `WidgetSpec`, `WidgetNode`, `WidgetSize`, `RunResult`,
`RunRecord`, `ScriptError`, `LogEntry`.

### `ScriptableXCore/Sources/Widget`

`WidgetNodeView` renders a `WidgetNode` tree with SwiftUI. It also contains
`WidgetColorParser`, which accepts `#rgb`, `#rrggbb`, `#rrggbbaa`, `rgb()`,
`rgba()` and named theme colours.

### `ScriptableXCore/Sources/Theme` and `Support`

`SXTheme` centralises the dark-first palette and syntax colours. `AppGroup`
resolves the shared container with a sandbox fallback. `AppInfo` exposes the
bundle version and URL scheme.

### `ScriptableX/`

- `AppModel` wires stores, seeds examples, handles URL-scheme actions and
  notification taps.
- `RootTabView` hosts the five tabs.
- `EditorModel` coordinates open/save/autosave/format/run/share/history.
- `CodeEditorView` wraps Runestone's `TextView` and exposes insert, find and
  keyboard control through `EditorBridge`.
- `EditorTheme` implements Runestone's `Theme` protocol.
- `JavaScriptFormatter` is a conservative re-indenter.
- `RunScriptIntent` exposes scripts to Shortcuts.

### `WidgetExtension/`

- `WidgetTimeline` — resolver, entry factory, refresh calculation, static and
  configurable timeline providers.
- `ScriptableXWidget` — the static and iOS 17 configurable widget definitions.
- `ScriptableXWidgetBundle` — the `@main` bundle with an availability-gated
  widget choice.
- `ScriptSelectionIntent` — iOS 17 App Intent for per-widget script selection.
- `WidgetPlaceholder` — deterministic preview content.

---

## 4. Execution model

A run is a single-use `ScriptRuntime`. The lifecycle is:

1. **Environment.** `ScriptRunner` creates a `RuntimeEnvironment` with the
   script, mode, settings snapshot, arguments, start time and a cancellation
   token. The source is attached to `environment.userSource`.
2. **Registration.** `ScriptRuntime.start()` stores itself in a static registry
   keyed by run ID. The registry keeps the runtime alive while an async
   JavaScript promise is pending, even though the dispatch block returns.
3. **Serial queue.** All JavaScriptCore access happens on
   `com.scriptablex.runtime.<runID>`, a user-initiated serial queue.
4. **VM and context.** A new `JSVirtualMachine` and `JSContext` are created.
   The context name is the script name.
5. **Metadata.** `__sxScriptJSON` is injected with the script ID, name, mode
   and arguments.
6. **Bootstrap.** `globalThis.__native` is created, then `NativeBridge` is
   installed on it. The bridge must exist before the prelude captures it.
7. **Prelude.** `Shared/prelude.js` is evaluated. The prelude builds the
   Scriptable-compatible API (`console`, `Script`, widget classes, `Request`,
   `FileManager`, etc.) on top of `__native`.
8. **User code.** The source is wrapped:

   ```js
   async function __sxMain() {
   <user source>
   }
   __sxMain();
   ```

   The wrapper makes top-level `await` work and always yields a promise.
9. **Completion.** Fulfilment maps to `.success`; rejection maps to
   `.failure` with name, message, stack, line and column. The wrapper adds one
   line, so reported line numbers subtract one.
10. **Cleanup.** The registry entry, timeout timer and context references are
    released. The result is delivered on the main queue.

### Timeout

A `DispatchSourceTimer` on a separate queue fires after
`settings.scriptTimeLimit` (app/shortcut) or `settings.widgetTimeLimit`
(widget). On fire it cancels the token, rejects pending bridge promises and
finishes the run as `.timedOut`.

JavaScriptCore has no public API to interrupt a synchronous loop. A blocking
loop therefore keeps its VM and queue occupied; the run is reported as timed
out so the UI recovers, but the underlying thread cannot be reclaimed until the
loop exits or the process ends. This is documented prominently in
[LIMITATIONS.md](LIMITATIONS.md).

### Cancellation

`ScriptRunner.stop()` calls `ScriptRuntime.cancel()`. Cancellation is
cooperative:

- bridge calls check `environment.isCancelled` before dispatching;
- pending async promises are resolved with a `CancelledError` envelope;
- the run finishes as `.stopped`.

A synchronous loop does not observe cancellation.

---

## 5. Bridge protocol

`NativeBridge` installs six functions on `globalThis.__native`:

| Function | Signature | Purpose |
| --- | --- | --- |
| `sync` | `(service, json) -> string` | Synchronous service call |
| `async` | `(service, json) -> Promise` | Asynchronous service call |
| `log` | `(level, message) -> void` | Console forwarding |
| `setWidget` | `(json) -> void` | Captures a widget spec |
| `complete` | `() -> void` | Ends the run early |
| `setShortcutOutput` | `(string) -> void` | Records Shortcut/URL output |

Request payloads always include an `op` field:

```json
{ "op": "readString", "path": "notes/today.txt" }
```

Responses use a single envelope:

```json
{ "ok": true, "value": ... }
```

```json
{ "ok": false, "error": { "name": "TypeError", "message": "…", "stack": "…", "line": 3, "column": 8 } }
```

The prelude's `sync()` and `asyncCall()` unwrap the envelope, turning failures
into real JavaScript `Error` objects with native name, message and stack. JSON
is the only data format, so dates are ISO-8601 strings and binary data is
Base64.

### Async dispatch

`async` creates a JavaScript promise with `JSValue(newPromiseIn:)`. The native
service calls back on an arbitrary queue; the bridge hops back to the runtime
queue and resolves or rejects the promise there. Pending promises are tracked so
cancellation and timeout can settle them.

### Modes

`RuntimeMode` controls capabilities:

| Mode | Used by | UI/prompting |
| --- | --- | --- |
| `.app` | Editor and library runs | yes |
| `.shortcut` | URL scheme, Shortcuts | yes |
| `.preview` | In-app widget preview if used as a preview mode | yes |
| `.widget` | WidgetKit timeline | no |

`RuntimeMode.allowsInteractiveUI` is false for `.widget`.
`ServiceSupport.requireAuthorized` and the services use it to reject pickers or
permission prompts that cannot be shown from an extension. If permission was
granted earlier in the app, read-only widget access can still work. The exact
matrix is in [API_REFERENCE.md](API_REFERENCE.md#runtime-modes).

---

## 6. Persistence

### App Group layout

`AppGroup.containerURL` is
`group.com.scriptablex.shared`. If the entitlement is unavailable (unsigned
simulator, unit tests), the code falls back to
`Application Support/ScriptableXShared` instead of crashing. Widgets cannot see
that fallback, so a misconfigured App Group means the widget sees no scripts.

```text
<App Group>/
  Scripts/
    .scriptablex/
      index.json                 script metadata, recents
      history/<scriptUUID>/      ScriptVersion JSON snapshots
    Hello World.js
    Examples/
      Widget Gallery.js
  Documents/                     FileManager sandbox for scripts
  Widgets/                       reserved for widget artifacts
  Cache/                         reserved for caches
  console-history.json           logs + run records
```

`Settings` is stored in the shared `UserDefaults` suite under
`ScriptableX.settings.v1` as JSON. `AppSettings` decodes missing keys with
defaults, so adding settings does not invalidate older data.

### Script index

Script contents are always plain `.js` files; the index only stores metadata
(ID, relative path, creation date, favourite, tags, notes, last-opened date,
recents). The file system is the source of truth for existence: deleting a file
outside the app prunes its index entry on the next scan.

- Names are validated by `PathGuard.validate(scriptName:)`: no `/ \ : ? % * | "
  < >`, no leading dot, maximum 80 characters.
- Folders are validated component by component.
- `ScriptStore.create` uses a unique file name; duplicate script names are
  rejected case-insensitively. `duplicate` produces `Name Copy`, `Name Copy 2`.
- `save` records the previous content as a version before overwriting, subject
  to the history limit.
- `exportURL` copies a script to a temporary standalone `.js` file for sharing.
- `importScript` reads a file URL supplied by the system document picker.

### Console

`ConsoleStore` keeps logs and run records in memory and persists a snapshot
with debounced writes. Entries are capped by `consoleRetentionLimit`. Logging
is callable from the runtime queue; published state is updated on the main
actor.

### Keychain

`KeychainService` creates a `KeychainStore` whose service is
`com.scriptablex.scripts.<script UUID>`. Renaming or moving a script keeps its
secrets because the ID is stable. Deleting a script does not delete its
Keychain items; *Settings → Security → Remove All Keychain Secrets* clears all
namespaces, and a script can call `Keychain.removeAll()` for its own namespace.

---

## 7. Widget pipeline

```text
Script.setWidget(widget)
        │  prelude calls widget.__toSpec()
        ▼
WidgetSpec JSON  ── native.setWidget ──► RuntimeEnvironment.widgetSpec
        │
        ▼
RunResult.widgetSpec
        │
        ▼
WidgetSpec (Codable) ──► ScriptWidgetEntry ──► ScriptWidgetEntryView
        │
        ▼
WidgetNodeView (recursive SwiftUI renderer)
```

- The prelude flattens widget objects into a `WidgetNode` tree: `list`, `stack`,
  `text`, `image`, `spacer`, `date`.
- `WidgetSpec` also carries script ID/name, an optional `refreshAfter` date, an
  optional `timeline` of precomputed future states, an optional error and an
  update timestamp.
- If a widget script throws before calling `Script.setWidget()`, the runner
  returns `WidgetSpec.failure` and the widget shows an error card instead of
  crashing.
- `WidgetEntryFactory.nextRefresh` asks for the configured interval, honours
  `refreshAfterDate` only when it is at least 60 seconds in the future, and
  never asks for more than the configured interval.
- `WidgetTimelineExpansion` drops past entries, sorts the rest, removes duplicate
  dates and keeps at most 24. The provider emits one `ScriptWidgetEntry` per
  entry and uses `.atEnd` when there is more than one, so the system renders
  known future states without waking the extension.
- Images accept `data:image/...;base64,...`, `base64:...`, relative paths in
  the shared Documents directory, `sf-symbol:name`, `symbol:name`, or a bare
  SF Symbol name.

### iOS 16 vs iOS 17 configuration

- **iOS 17+** uses `AppIntentConfiguration` with `ScriptSelectionIntent`. The
  user picks a script per placed widget. `ConfigurableWidgetTimelineProvider`
  resolves that entity to a script ID.
- **iOS 16** uses `StaticConfiguration` and a `TimelineProvider`. There is no
  per-widget parameter, so the provider uses the default widget script; if none
  is selected it prefers a script named `Widget Gallery`, then the most
  recently modified script.

`WidgetBundleBuilder` cannot branch on arbitrary conditions, and a helper
returning `some Widget` cannot return two different bundle types from its
branches. The extension therefore uses a custom `@main` entry point
(`ScriptableXWidgetLauncher`) that calls `main()` on
`ScriptableXWidgetBundle17` on iOS 17+ and on `ScriptableXWidgetBundle16`
otherwise. The iOS 17 bundle is availability-gated, so the iOS 16 bundle never
references `AppIntentConfiguration`. Both configurations use the same `kind`,
so only one is registered at runtime. This shape is source-reviewed and will be
validated by the macOS CI build.

### Refresh

`WidgetCenter.shared.reloadAllTimelines()` is called when the default script
changes and from the Widgets tab. WidgetKit treats the requested interval as a
hint; battery, usage and system policy decide the real schedule.

---

## 8. App UI

Five tabs, each a separate file and `NavigationStack`:

| Tab | File | Contents |
| --- | --- | --- |
| Scripts | `Scripts/ScriptsView.swift` | Search, filter (all/favourites/recent), sort, folder sections, row actions, import, new folder, share, history, delete |
| Editor | `Editor/EditorView.swift` | Runestone editor, status bar, error card, accessory bar, toolbar menu (rename, history, duplicate, format, find, share, close) and RUN/STOP |
| Widgets | `Widgets/WidgetsView.swift` | Default-script picker, preview-script chips, size picker, live preview, run/set-default/edit actions, setup notes |
| Console | `Console/ConsoleView.swift` | Log and run modes, level filter, search, clear, export |
| Settings | `Settings/SettingsView.swift` | Appearance, editor, execution, widgets, security, history, about, diagnostics, reset |

Cross-screen state lives in `AppModel` (scripts, folders, selected tab, pending
external action, toast) and `EditorModel` (current script, text, dirty flag,
last result). `ScriptRunner` owns the active runtime. `AppModel.open(_:)`
switches to the Editor tab; there is only one editor.

The design system uses `SXTheme`: dark background `#0D0F14`, secondary
`#171A21`, accent `#8B7CFF`, text `#FFFFFF`/`#9298A5`, success `#50D890`,
error `#FF5C70`. Light-mode variants are provided for every token.

---

## 9. Shortcuts and URL scheme

- `RunScriptIntent` is an `AppIntent` with an `AppEntity` script parameter and
  optional input text. `perform()` reads the script through `ScriptStore`,
  runs it with `ShortcutRunner`, and returns the script's
  `setShortcutOutput`/`complete` value as the intent result.
- `ScriptableXAppShortcuts` registers phrases such as “Run a script in
  Scriptable X”.
- URL handling lives in `AppModel.handle(url:)`. It parses the host
  (`run`/`open`/`create`), resolves the name from `name`, `script` or the path,
  and constructs a `ScriptArguments` value. Untrusted `run` links become a
  `pendingAction` shown as a confirmation alert when
  `confirmExternalRuns` is on.
- Notification taps can carry a `url` in `userInfo`; the notification delegate
  routes it through the same handler.

---

## 10. Security model

| Threat | Mitigation |
| --- | --- |
| Script reads/writes outside its sandbox | `FileService` roots at `AppGroup.documentsURL`; `PathGuard` rejects absolute paths, `~`, NUL, Windows separators after normalisation, and `..` escapes |
| Script name/path injection | `PathGuard.validate(scriptName:)` and folder component validation |
| Secrets leak between scripts | Per-script Keychain service namespaces |
| Cross-run contamination | New `JSVirtualMachine`/`JSContext` per run; registry removes runtime on finish |
| Runaway script | Cooperative cancellation, timeout, abandoned VM (see limitations) |
| Arbitrary native objects crossing the bridge | JSON-only envelopes |
| Untrusted external run links | Confirmation alert controlled by `confirmExternalRuns` |
| Over-broad network access | Global `allowNetwork` switch and per-request timeout |
| Widget performing UI actions | `RuntimeMode` gates pickers and permission prompts |
| Widget rendering arbitrary local files | Relative paths confined by `PathGuard` to shared Documents |

The App Group is not a security boundary against other apps signed by the same
team, but it is the boundary available to a sandboxed iOS app. The Keychain is
the appropriate place for credentials; script files and history are not
encrypted by the app.

---

## 11. Error model

Native failures become `ScriptError` with a name, message and optional stack,
line and column. The bridge serialises that shape; the prelude reconstructs an
`Error` and copies name/stack/line/column. The runtime converts uncaught
JavaScript exceptions the same way. `RunOutcome` is one of:

- `.success` — the promise fulfilled or `Script.complete()`/`exit()` was called.
- `.failure` — the promise rejected or a native error escaped.
- `.stopped` — the user pressed STOP.
- `.timedOut` — the runtime timer fired.

The editor shows the outcome, duration and a tappable error card with the line
number and stack. Console runs record the same data.

---

## 12. Build system

`ScriptableX.xcodeproj` is generated by `Tools/generate_xcodeproj.py`. The
generator:

- derives every object UUID deterministically from stable keys, so regeneration
  does not reshuffle the project;
- discovers source files by walking each target directory;
- adds `Shared/prelude.js` as a resource for the app, widget and tests;
- adds the Runestone and TreeSitterLanguages package references;
- writes the shared scheme, workspace metadata and build configurations;
- emits logical PBX groups whose file references use project-relative paths.

`Tools/validate_project.py` parses the generated file and checks file
existence, group reachability, Sources/Resources phases, scheme targets, plist
and entitlement consistency, the deployment target and the JavaScript surface.
`Tools/swift_syntax_check.mjs` performs balanced-delimiter and lexical checks on
Swift and JavaScript, plus `node --check` on JavaScript.

The repository is the source of truth. Add or remove files on disk, then rerun
the generator. Do not hand-edit the project file.

---

## 13. Testing

`ScriptableXCoreTests` covers:

- `PathGuardTests` — relative resolution, absolute/home paths, traversal,
  normalisation, NUL bytes, script and folder names, sanitised file names.
- `ScriptStoreTests` — CRUD, duplicate names, rename identity, duplicate copies,
  folders, folder rename/delete, favourites/tags/search, recents, history,
  export/import, index persistence.
- `WidgetSpecCodecTests` — JSON round-trip, every node field, malformed input,
  failure specs, sizes, colour parsing.
- `ScriptRuntimeTests` — console forwarding, log levels, top-level await,
  thrown/syntax errors, widget tree generation, stack/padding, API surface,
  Base64, arguments, device bridge, timeout, cancellation, script name.

The tests host the app (`TEST_HOST`) so `prelude.js` is available from the app
bundle; the resource is also copied into the test bundle. CI runs them on the
first available iPhone simulator.

---

## 14. Design decisions and trade-offs

- **Static framework instead of a Swift package.** Keeps the app and extension
  on exactly the same code without a second package manifest, and avoids
  embedding a dynamic framework in an extension.
- **JSON bridge instead of `JSExport`.** Explicit, testable, language-neutral,
  and impossible to accidentally expose arbitrary Swift objects. The cost is
  serialisation overhead and Base64 for binary data.
- **Fresh VM per run instead of reusing a context.** Correct isolation is worth
  the startup cost; scripts are not hot loops.
- **Plain files plus a metadata index.** Users can inspect, back up and export
  `.js` files. The index is rebuildable from the file system.
- **One editor.** Scripts rows open the Editor tab instead of pushing a second
  editor, matching the five-tab brief and avoiding divergent editor state.
- **Custom widget entry point instead of a conditional bundle body.** A `@main`
  launcher selects an availability-gated iOS 17 `WidgetBundle` or the iOS 16
  bundle, avoiding the result-builder and opaque-return-type limitations of
  `WidgetBundleBuilder`.
- **Honest limitations over false guarantees.** Synchronous loop termination,
  iOS 16 per-widget configuration and widget refresh cadence cannot be solved
  with public APIs; the app reports and documents them instead of pretending.
