# Build and Test

## Verification status

Verified on **2026-12-02** with GitHub Actions:

| Check | Result | Run / commit |
| --- | --- | --- |
| Static checks, `xcodebuild build` (iOS Simulator), `xcodebuild test` | success | `46843062628` / `f9999a0` |
| Unsigned and TrollStore IPA archive, packaging and entitlement check | success | `46844922426` / `f9999a0` |

Both artifacts were downloaded from run `46844922426` and inspected:

- `ScriptableX-0.1.0-1-unsigned.ipa`, 1,439,584 bytes,
  SHA-256 `e2c9a86ca541e5de210c1deb950773c98be4640644fedd0e7c48c3b5a2e4d9e0`;
- `ScriptableX-0.1.0-1-trollstore.ipa`, 1,487,787 bytes,
  SHA-256 `dcae2b0c9b1c8435a46ee8c20af4941984c31300436521de23b61f84b6e1fe94`;
- `Payload/ScriptableX.app` with bundle ID `com.scriptablex.app`;
- `PlugIns/ScriptWidgetExtension.appex` with bundle ID
  `com.scriptablex.app.widget` and extension point
  `com.apple.widgetkit-extension`;
- `prelude.js`, the Runestone and TreeSitter query bundles, and
  `MinimumOSVersion = 16.0` in both Info.plists;
- the unsigned IPA has no `LC_CODE_SIGNATURE`;
- the TrollStore IPA embeds a code signature in both `ScriptableX` and
  `ScriptWidgetExtension`, and both signatures contain
  `com.apple.security.application-groups` =
  `group.com.scriptablex.shared`.

This proves compilation, unit tests, archive packaging and the TrollStore
entitlement patch on the CI toolchain. It does **not** prove runtime behaviour
on the reference iPhone 8 Plus / iOS 16.7.15, and the unsigned IPA must be
signed locally before installation (see section 7).

---

## Toolchain

| Tool | Version | Used for |
| --- | --- | --- |
| macOS | 14+ | Xcode |
| Xcode | 15+ | Build, tests, simulator |
| Swift | 5 language mode | Source |
| Python | 3.9+ | Project generation and validation |
| Node.js | 18+ | Static syntax check and `node --check` |
| iOS Simulator | Any available iPhone runtime | Unit tests |
| iOS device | iOS 16.0+ | Manual validation |

The minimum deployment target is fixed at **iOS 16.0** in
`Config/Base.xcconfig`. The reference device is **iPhone 8 Plus / iOS
16.7.15**. Newer APIs are guarded with `#available`.

CI uses `macos-15`, which supplies the current Xcode and simulator runtimes.
That validates compilation and tests on a modern runtime, but it does **not**
prove runtime behaviour on iOS 16.7.15. Run the app on the reference device
before claiming iOS 16 device support.

---

## 0. Static checks (any OS)

From the repository root:

```bash
python3 Tools/generate_xcodeproj.py
python3 Tools/validate_project.py
node Tools/swift_syntax_check.mjs
```

On Windows:

```powershell
python Tools\generate_xcodeproj.py
python Tools\validate_project.py
node Tools\swift_syntax_check.mjs
```

Expected output:

- generator: writes `ScriptableX.xcodeproj`, prints file and target counts;
- validator: `Project validation passed (0 warning(s))`;
- syntax check: all Swift and JavaScript files pass with 0 warnings.

These checks do **not** type-check Swift. They catch missing files, broken
build phases, stale references, unbalanced delimiters, suspicious tokens and
JavaScript syntax errors.

---

## 1. Generate the project

`ScriptableX.xcodeproj` is generated; `project.pbxproj` must not be edited by
hand.

```bash
python3 Tools/generate_xcodeproj.py
```

Run it after:

- adding, renaming or deleting a Swift/JavaScript/resource file;
- changing target membership in `Tools/generate_xcodeproj.py`;
- adding a root document listed in `ROOT_FILES`;
- changing package versions.

The generator is deterministic: UUIDs are derived from stable keys, so a
regeneration without file changes produces the same project.

The generator discovers files by walking these directories:

- `ScriptableXCore/` → core target;
- `ScriptableX/` → app target;
- `WidgetExtension/` → widget target;
- `Tests/` → test target.

`Shared/prelude.js` is added explicitly as a resource to the app, widget and
test targets.

---

## 2. Open in Xcode

```bash
open ScriptableX.xcodeproj
```

The shared scheme is `ScriptableX`. It builds the app and includes
`ScriptableXCoreTests` as a testable.

### Signing

1. Select the `ScriptableX` target → *Signing & Capabilities*.
2. Choose your development team.
3. Repeat for `ScriptWidgetExtension`.
4. Confirm both targets have **App Groups** with
   `group.com.scriptablex.shared`.

If you change identifiers, update all of:

| Setting | File |
| --- | --- |
| App bundle ID | `Config/App.xcconfig` |
| Widget bundle ID | `Config/Widget.xcconfig` |
| App Group entitlement | `ScriptableX/Resources/ScriptableX.entitlements` |
| App Group entitlement | `WidgetExtension/Resources/Widget.entitlements` |
| App Group constant | `ScriptableXCore/Sources/Support/AppGroup.swift` |

The App Group must be identical in both entitlements and in `AppGroup.identifier`.
If the entitlement is unavailable, the app falls back to a sandbox directory,
but the widget cannot see that directory.

### Running without a team

Simulator builds can use:

```bash
xcodebuild build \
  -project ScriptableX.xcodeproj \
  -scheme ScriptableX \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY=""
```

Without signing, the App Group entitlement may not resolve in the simulator.
The app still runs using the fallback container; widget sharing may not work.
For full widget testing, use a signed run with a valid App Group.

---

## 3. Build from the command line

```bash
xcodebuild build \
  -project ScriptableX.xcodeproj \
  -scheme ScriptableX \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/DerivedData \
  -skipPackagePluginValidation \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY=""
```

Swift packages are resolved automatically. To resolve explicitly:

```bash
xcodebuild -resolvePackageDependencies \
  -project ScriptableX.xcodeproj \
  -scheme ScriptableX \
  -derivedDataPath build/DerivedData
```

Packages:

- [Runestone](https://github.com/simonbs/Runestone) `0.5.2`
- [TreeSitterLanguages](https://github.com/simonbs/TreeSitterLanguages)
  `0.1.10`, product `TreeSitterJavaScriptRunestone`

No other third-party dependencies are used.

---

## 4. Tests

List simulators:

```bash
xcrun simctl list devices available
```

Run the suite on a specific iPhone simulator:

```bash
xcodebuild test \
  -project ScriptableX.xcodeproj \
  -scheme ScriptableX \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -derivedDataPath build/DerivedData \
  -skipPackagePluginValidation \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY=""
```

Or select the first available iPhone with `simctl list -j` as CI does.

The test bundle hosts the app (`TEST_HOST`) so `prelude.js` is available from
the app bundle. The prelude is also copied into the test bundle as a resource.
Expect deprecation warnings for `EKEventStore.requestAccess(to:)` and
`fetchReminders`; they are not errors.

### What the tests cover

| File | Coverage |
| --- | --- |
| `PathGuardTests` | Path resolution, traversal, separators, names, folders |
| `ScriptStoreTests` | CRUD, folders, rename, duplicate, history, import/export, persistence |
| `WidgetSpecCodecTests` | JSON round-trip, every node field, malformed input, sizes, colours |
| `ScriptRuntimeTests` | Console, await, errors, widgets, API surface, arguments, timeout, cancellation |

Tests manipulate temporary directories and the shared App Group fallback. They
do not modify your real scripts unless a test explicitly uses the shared store;
the current suite injects temporary roots where it matters.

---

## 5. CI

The workflow runs on every push and pull request:

1. checkout;
2. print Xcode, simulator runtimes, Python, Node and Swift versions;
3. `python3 Tools/generate_xcodeproj.py`;
4. `python3 Tools/validate_project.py`;
5. `node Tools/swift_syntax_check.mjs`;
6. `xcodebuild -resolvePackageDependencies`;
7. `xcodebuild build` for `generic/platform=iOS Simulator`;
8. `xcodebuild test` on the first available iPhone simulator;
9. upload `build/*.log` as an artifact.

Signing is disabled in CI. Build and test logs are attached to the workflow run.

CI targets `macos-15-intel` (x64). The arm64 `macos-15` label is often
backlogged for public repositories; GitHub cancels a job that never gets a
runner (`The job was not acquired by Runner of type hosted`). If the x64 image
is unavailable, switch `runs-on` to `macos-15` and re-run later. Compiler errors
and test failures are also republished as check-run annotations, because raw
logs require an authenticated download.

### If CI fails

Start with the first error, not the last. Likely areas:

- **Unreadable project.** If `xcodebuild` reports `Unable to read project`,
  check `project.pbxproj` for unquoted values. Xcode's plist parser only
  accepts a limited unquoted alphabet; a value such as `gnu++20` must be
  quoted. `python3 Tools/validate_project.py` now fails on this class of bug.
- **WidgetBundle availability.** The extension uses a custom `@main` launcher
  that calls `main()` on an availability-gated iOS 17 `WidgetBundle` or on the
  iOS 16 bundle. If the compiler rejects it, check the
  `@available(iOSApplicationExtension 17.0, *)` annotations and the
  `WidgetBundle.main()` signatures.
- **Runestone API drift.** The project pins `0.5.2`. If the tag is unavailable
  or the API differs, align `EditorTheme`, `CodeEditorView` and
  `TextViewState(text:theme:language:)` with the resolved version.
- **AppIntents signatures.** `RunScriptIntent`, `ScriptSelectionIntent`,
  `AppEntity` queries and `String.IntentInputOptions()` must match the SDK.
- **Test host resources.** If `prelude.js` is missing at runtime, confirm the
  app and test resource phases in `Tools/validate_project.py` output.
- **Signing in CI.** Keep `CODE_SIGNING_ALLOWED=NO`,
  `CODE_SIGNING_REQUIRED=NO` and an empty identity.
- **Simulator selection.** The CI script requires an available iPhone; a runner
  image without one needs a different destination.

Do not “fix” a compile error by deleting a test or disabling a feature. Fix the
signature or document a real limitation.

---

## 6. Release build

Manual archive (requires a team and provisioning):

```bash
xcodebuild archive \
  -project ScriptableX.xcodeproj \
  -scheme ScriptableX \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath build/ScriptableX.xcarchive
```

Then export with an `ExportOptions.plist` appropriate for your distribution
method, or use Xcode's Organizer.

Before release:

- run all static checks;
- confirm CI is green;
- run on the reference iPhone 8 Plus / iOS 16.7.15;
- test widgets on both an iOS 16 and an iOS 17+ device;
- verify App Group sharing and Keychain behaviour after reinstall;
- check the URL scheme and Shortcuts intent;
- review the privacy usage descriptions in `ScriptableX/Resources/Info.plist`.

---

## 7. Installing on a device without a Mac

The `IPA` workflow (`.github/workflows/ipa.yml`) builds two artifacts on
GitHub's macOS runners. Run it manually from the Actions tab, or push a tag:

```bash
git tag v0.1.0
git push origin v0.1.0
```

The `ScriptableX-ipas` artifact contains:

| File | Use |
| --- | --- |
| `ScriptableX-<version>-<build>-unsigned.ipa` | Sign locally with Sideloadly, AltStore or Xcode |
| `ScriptableX-<version>-<build>-trollstore.ipa` | Install with TrollStore / TrollStore Lite |
| `ipa.sha256` | SHA-256 of both IPAs |

### TrollStore

The TrollStore IPA is fake-signed in CI with `ldid` and embeds the App Group
entitlement `group.com.scriptablex.shared` in **both** binaries: the app
(`ScriptableX`) and the widget extension (`ScriptWidgetExtension`). TrollStore
preserves entitlements that are already present in the Mach-O signature, so
this build is the one that lets the widget read the app's scripts.

1. Download and unzip `ScriptableX-ipas`.
2. Open `ScriptableX-<version>-<build>-trollstore.ipa` with TrollStore Lite.
3. Install, then open the app once so it can create the shared container.
4. Add the widget. The Settings → About screen should show
   **Shared Storage: Available**.

If you previously installed the unsigned IPA through TrollStore, replace it
with the TrollStore build. On first launch the app copies scripts from the old
per-process fallback container into the shared one, keeping their IDs. If the
widget still shows an empty state, open Settings → About and check the Shared
Storage row, then reselect the default widget script.

### Sideloadly / AltStore

Install the unsigned IPA with Sideloadly or AltStore on Windows or macOS:

1. Download and unzip the artifact.
2. Connect the iPhone and let the tool detect it.
3. Drop the unsigned `.ipa` in, sign in with a free Apple ID, start.
4. Trust the developer certificate in Settings → General → VPN & Device
   Management.

Free Apple ID signing limits the install to **7 days** and three apps, and the
app must be re-signed to keep working. It also does **not** grant the App Groups
capability, so the widget extension cannot read the shared script container.
The app itself works; the widget reports that shared storage is unavailable.
Widgets require a paid Apple Developer account with the App Group enabled for
both bundle identifiers, or a TrollStore build.

Unsigned builds also cannot use push, HealthKit or other entitlement-backed
features. Do not attach a personal Apple ID to CI secrets unless you accept that
risk; a paid team certificate and provisioning profile can be added as
repository secrets later.

---

## 8. Troubleshooting

### “prelude.js is missing from the application bundle”

`ScriptRuntime` looks in `Bundle(for: ScriptRuntime.self)` and `Bundle.main`.
Confirm `Shared/prelude.js` is in the app target's *Copy Bundle Resources*
phase (`Tools/validate_project.py` checks this). In tests, confirm it is also in
the test bundle.

### Widget shows “Shared storage is unavailable”

The extension has no App Group entitlement, so it cannot see the app's scripts.
This is expected for the unsigned IPA signed with a free Apple ID. Install the
`-trollstore.ipa` with TrollStore, or sign with a paid account that enables
`group.com.scriptablex.shared` for both bundle identifiers. Settings → About
shows the same diagnostic as **Shared Storage**.

### Widget shows “Create a script and choose it as the default widget script”

- no scripts exist;
- the default widget script ID points at a deleted script;
- the App Group is misconfigured, so the extension sees an empty library.

Select a default in *Settings → Widgets* or the Widgets tab, then reload
timelines.

### Widgets do not update

WidgetKit controls the schedule. The app's refresh interval is a request.
Use the Widgets tab's refresh button or `WidgetCenter.reloadAllTimelines()` by
reopening the app. Low Power Mode and usage patterns can delay refreshes.

### Build fails on the widget bundle

See the CI section. The availability workaround is the highest-risk source
construct and is documented in `WidgetExtension/ScriptableXWidgetBundle.swift`.

### Package resolution fails

```bash
rm -rf build/DerivedData
xcodebuild -resolvePackageDependencies -project ScriptableX.xcodeproj -scheme ScriptableX
```

Check network access to GitHub and that the pinned versions still exist.

### Changed a file but Xcode does not see it

Rerun the generator, close and reopen the project. Never add files directly in
Xcode's project navigator unless you also update the generator; the next
regeneration will remove them.

---

## 9. Windows notes

Windows can run the generator, validator and Node checks. It cannot run
`xcodebuild`, the simulator, or the XCTest suite. WSL does not change this: the
iOS SDK is macOS-only.

Use Windows for editing and static checks, then push to GitHub and read the CI
logs. Do not infer a successful build from the static checks.
