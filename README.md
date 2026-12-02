# Scriptable X

A native iOS 16+ scripting app and widget runtime built with SwiftUI, UIKit,
JavaScriptCore and WidgetKit. Write JavaScript on your iPhone, call native
APIs, and turn a script into a Home Screen widget.

Scriptable X is an independent implementation. It is not affiliated with or
endorsed by the makers of Scriptable.

---

## Status

**Pre-release `0.1.0` — CI build, unit tests, unsigned IPA and TrollStore IPA
verified; device runtime pending.**

The repository contains the complete app, widget extension, core framework,
JavaScript prelude, project generator, static validators and XCTest suite.
GitHub Actions run `46843062628` (commit `f9999a0`) compiled the app and widget
extension and passed the XCTest suite; the `IPA` workflow run `46844922426`
produced an inspected unsigned IPA and a TrollStore IPA with the App Group
entitlement embedded in both binaries. The development machine is Windows, so
nothing has been run on a physical iPhone. Treat iOS 16.7.15 device behaviour
as **unverified** until the reference iPhone 8 Plus is tested.

See [BUILD.md](BUILD.md) for the exact verification path and
[LIMITATIONS.md](LIMITATIONS.md) for known gaps.

---

## Highlights

- **Real JavaScriptCore runtime.** Every run gets a fresh `JSVirtualMachine`
  and `JSContext`, a dedicated serial queue, a generated async entry point,
  structured errors with line numbers and a time limit.
- **Script library.** Create, rename, duplicate, delete, move, search, tag,
  favourite, import, export and share plain `.js` files. Folder hierarchy,
  recents, and per-script version history.
- **Native code editor.** Runestone with tree-sitter JavaScript highlighting,
  line numbers, system find-and-replace, autosave, a JavaScript-aware accessory
  bar, and RUN / STOP / SAVE / FORMAT / SHARE actions.
- **Native APIs.** Console, HTTP requests, files, pasteboard, Keychain, device
  information, local notifications, location, Calendar, Reminders and Photos.
- **JavaScript widgets.** Define `ListWidget` trees in JavaScript and render
  them in small, medium and large WidgetKit families, with a live in-app
  gallery and preview.
- **Shortcuts and URL scheme.** `scriptablex://run`, `open` and `create`, plus
  an App Intent that exposes scripts to the Shortcuts app.
- **Security-minded defaults.** Isolated contexts, JSON-only bridge values,
  App Group path confinement, per-script Keychain namespaces, network switch,
  and confirmation for external run links.

---

## Requirements

| Component | Requirement |
| --- | --- |
| Deployment target | iOS 16.0 |
| Reference device | iPhone 8 Plus, iOS 16.7.15 |
| Build machine | macOS with Xcode 15 or newer |
| CI runner | `macos-15` with the default Xcode and simulator runtime |
| Language | Swift 5 language mode |
| Project generator | Python 3.9+ |
| Static checks | Node.js 18+ |
| Third-party Swift packages | Runestone `0.5.2`, TreeSitterLanguages `0.1.10` |

The app must keep `IPHONEOS_DEPLOYMENT_TARGET = 16.0`. Newer APIs, especially
WidgetKit configuration APIs, are guarded with `#available`.

---

## Quick start

From the repository root:

```bash
python3 Tools/generate_xcodeproj.py
python3 Tools/validate_project.py
node Tools/swift_syntax_check.mjs
open ScriptableX.xcodeproj
```

On Windows the first two commands run with `python` instead of `python3`; the
Node check is identical. Xcode itself is macOS-only.

Then, in Xcode:

1. Select the **ScriptableX** target → *Signing & Capabilities* → choose your
   team. Repeat for **ScriptWidgetExtension**.
2. Make sure both targets have the **App Groups** capability with
   `group.com.scriptablex.shared`.
3. If you use your own App Group or bundle identifiers, update:
   - `ScriptableX/Resources/ScriptableX.entitlements`
   - `WidgetExtension/Resources/Widget.entitlements`
   - `AppGroup.identifier` in `ScriptableXCore/Sources/Support/AppGroup.swift`
   - `PRODUCT_BUNDLE_IDENTIFIER` in `Config/App.xcconfig` and
     `Config/Widget.xcconfig`
4. Select an iPhone simulator or a connected device and run.

The shared scheme is `ScriptableX`. The generated project is committed so the
repository opens without running the generator, but **do not hand-edit
`ScriptableX.xcodeproj`**; see [BUILD.md](BUILD.md).

---

## First script

```js
// Hello World
console.log("Hello from Scriptable X!");
console.log("Device:", Device.name(), Device.systemName(), Device.systemVersion());

const battery = Device.batteryLevel();
if (battery !== null) {
  console.log("Battery:", Math.round(battery * 100) + "%");
}

Script.setShortcutOutput("Hello at " + new Date().toISOString());
```

Two example scripts are seeded on first launch:

- `Examples/Hello World`
- `Examples/Widget Gallery`

### A widget

```js
const widget = new ListWidget();
widget.backgroundColor = new Color("#0D0F14");
widget.setPadding(16, 16, 16, 16);

const title = widget.addText("Scriptable X");
title.textColor = new Color("#8B7CFF");
title.font = Font.boldSystemFont(18);

widget.addSpacer(8);

const body = widget.addText("Built with JavaScript on iPhone.");
body.textColor = new Color("#9298A5");
body.font = Font.systemFont(12);
body.lineLimit = 3;

widget.refreshAfterDate = new Date(Date.now() + 30 * 60 * 1000);
Script.setWidget(widget);
```

Open the **Widgets** tab to run the selected script in widget mode and preview
small, medium and large layouts. On the Home Screen:

- iOS 17 and later: long-press the placed widget → *Edit Widget* → choose a
  script. Each placed widget can use a different script.
- iOS 16: the widget uses the **Default Widget Script** from Settings.

The per-widget picker on iOS 16 is a platform limitation, not an omission;
see [LIMITATIONS.md](LIMITATIONS.md).

---

## URL scheme

The app registers `scriptablex://`:

```text
scriptablex://run?name=Hello%20World
scriptablex://run?name=Hello%20World&text=From%20Shortcuts
scriptablex://open?name=Hello%20World
scriptablex://create?name=New%20Script&folder=Examples
scriptablex://create?name=New%20Script&content=console.log(%22hi%22)
```

`run` links are treated as untrusted. By default the app asks for confirmation
before executing a script opened from outside. You can turn this off in
*Settings → Security*.

`run` also accepts `script` as an alias for `name`, `input` as an alias for
`text`, and `shortcutParameter`. Every query item is exposed to JavaScript
through `args.queryParameters`.

---

## Repository layout

```text
ScriptableX/                 App target (SwiftUI + UIKit editor)
  App/                       AppModel, root tabs, shared components
  Scripts/                   Script library UI
  Editor/                    Runestone editor, theme, formatter, model
  Widgets/                   Widget gallery and preview UI
  Console/                   Logs and run history UI
  Settings/                  Settings, diagnostics, URL documentation
  Shortcuts/                 App Intents / Shortcuts integration
  Resources/                 Info.plist, entitlements, assets

ScriptableXCore/             Static core framework shared by app + widget
  Sources/JavaScript/        ScriptRuntime, NativeBridge, ScriptRunner
  Sources/API/               Native bridge services
  Sources/Storage/           ScriptStore, FileStore, PathGuard, Keychain
  Sources/Models/            Script, widget, settings and run models
  Sources/Widget/            WidgetNode -> SwiftUI renderer
  Sources/Theme/             Design tokens and colour helpers
  Sources/Support/           App Group and app metadata

WidgetExtension/             WidgetKit extension
Shared/prelude.js            JavaScript API surface (bundled by app/widget/tests)
Tests/                       XCTest suite for core and runtime
Config/                      Shared and per-target xcconfig files
Tools/                       Deterministic project generator + validators
.github/workflows/ci.yml     macOS build + test workflow
```

---

## Build and test

Static checks (work on Windows, Linux and macOS):

```bash
python Tools/generate_xcodeproj.py
python Tools/validate_project.py
node Tools/swift_syntax_check.mjs
```

Real build and tests (macOS only):

```bash
xcodebuild build \
  -project ScriptableX.xcodeproj \
  -scheme ScriptableX \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO

xcodebuild test \
  -project ScriptableX.xcodeproj \
  -scheme ScriptableX \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO
```

The CI workflow runs the generator, the validator, the syntax checker, Swift
package resolution, a simulator build and the unit tests. See
[BUILD.md](BUILD.md) for details.

---

## Documentation

- [ARCHITECTURE.md](ARCHITECTURE.md) — targets, execution model, storage,
  bridge protocol, widget pipeline, security.
- [API_REFERENCE.md](API_REFERENCE.md) — every JavaScript API, signatures,
  return shapes, examples and mode availability.
- [BUILD.md](BUILD.md) — local and CI builds, signing, troubleshooting.
- [CHANGELOG.md](CHANGELOG.md) — release history.
- [ROADMAP.md](ROADMAP.md) — planned work.
- [LIMITATIONS.md](LIMITATIONS.md) — honest platform and implementation limits.
- [LICENSE](LICENSE) — MIT.

---

## License

MIT. See [LICENSE](LICENSE).
