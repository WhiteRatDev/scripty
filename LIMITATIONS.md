# Known Limitations

This document lists real constraints, not TODOs disguised as features. If a
limitation can be removed with public APIs, it is on the
[roadmap](ROADMAP.md); otherwise it is a platform boundary.

---

## Verification

### 1. CI verifies the build; no local Xcode run

The project is developed on Windows. The Swift sources and project graph are
checked statically and the JavaScript with `node --check`; `xcodebuild` and
XCTest only run in GitHub Actions.

**Status:** CI run `46846646597` (commit `a9995ef`) compiled the app and widget
extension and passed the XCTest suite, and the `IPA` workflow run `46848934079`
archived and packaged an unsigned IPA plus a TrollStore IPA with the App Group
entitlement. See [BUILD.md](BUILD.md) for the inspected artifacts.

**Consequence:** compilation, unit tests and archive packaging are verified on
the CI toolchain. Device runtime, signing and App Store readiness are not.

### 2. CI does not exercise iOS 16 at runtime

CI builds and tests on the simulator runtime bundled with the `macos-15`
runner, which is newer than iOS 16. The deployment target is 16.0 and APIs are
guarded, but iOS 16.7.15 behaviour must be tested manually on the reference
iPhone 8 Plus.

**Consequence:** “compiles for iOS 16” is not the same as “runs correctly on
iOS 16”.

### 3. No Apple-signed binary release

The `IPA` workflow produces an **unsigned** `.ipa` that must be signed locally
with Sideloadly, AltStore or Xcode, plus a **fake-signed** TrollStore `.ipa`
created with `ldid`. Neither is signed by Apple. There is no TestFlight build or
App Store listing, and no paid-team CI signing configured.

---

## Runtime

### 4. Synchronous infinite loops cannot be interrupted

JavaScriptCore has no public API to terminate script execution. If user code
enters a blocking loop such as `while (true) {}`, the serial runtime queue is
occupied. The timeout timer still fires and reports `.timedOut` to the UI, but
the VM and its thread cannot be reclaimed until the loop exits or the process
terminates.

**Consequence:** a malicious or buggy synchronous loop can leak one VM/thread
per occurrence for the process lifetime. The app remains usable because each
run has its own queue and VM, but memory can grow. Do not run untrusted
synchronous code expecting a hard kill.

Cooperative cancellation works for pending promises and bridge calls; it does
not preempt synchronous JavaScript.

### 5. Timeout is a report, not a kill switch

The timeout resolves the run result and rejects pending native promises. It
does not stop a currently executing native operation, and it does not interrupt
JavaScript. Network requests are bounded by their own timeout; location has a
15-second internal timeout.

### 6. One run at a time in the app

`ScriptRunner` stops the previous run before starting a new one. There is no
concurrent execution UI. Widget timelines can execute independently in the
extension process.

### 7. No background execution

Scripts run while the app or widget extension is active. There is no scheduler,
background task, or “run every hour” feature. Widget timelines are the only
periodic integration, and WidgetKit controls their cadence.

---

## Widgets

### 8. Per-widget script selection requires iOS 17

On iOS 17 and later, `AppIntentConfiguration` lets each placed widget choose a
script. On iOS 16 there is no widget configuration intent, so
`StaticConfiguration` uses the **default widget script**. If no default is set,
the resolver prefers a script named `Widget Gallery`, then the most recently
modified script.

**This is a deliberate deviation from an ideal “choose a script per widget on
iOS 16” requirement.** It cannot be implemented with public WidgetKit APIs on
iOS 16.

### 9. Widget refresh is a request

A single-entry timeline uses `Timeline(entries:policy:.after)` with the
configured refresh interval. WidgetKit may delay or skip refreshes based on
battery, usage, Low Power Mode and system policy. `refreshAfterDate` requests
sooner than 60 seconds are clamped to 60 seconds, and the app never requests
later than the configured interval.

`Widget.reloadAllTimelines()` / `Widget.reloadTimelines(kind)` ask WidgetKit for
an earlier rebuild, but the system still applies its own throttling, so neither
call guarantees an immediate home-screen update. Calls from inside the widget
extension are ignored to avoid a reload loop. Running a widget script in the app
or a shortcut reloads timelines automatically after `Script.setWidget()`.

The exception is a precomputed timeline. `widget.timeline = [{ date, widget }]`
lets the script hand WidgetKit up to 24 future states, and the system renders
each one at its date without waking the extension. A lesson boundary therefore
appears on time even when a provider refresh is delayed. The trade-off is that
a schedule change made after the timeline was built is not visible until the
last precomputed entry runs out; editing the script or reloading timelines
rebuilds it.

### 10. Widget scripts cannot prompt or pick

Widget extensions cannot present permission prompts or the photo picker.
`Photos.pick()` rejects with `UnsupportedInWidgetError`. Location, Calendar,
Reminders and Photos reads/writes only work if permission was granted earlier in
the app. `Notification.schedule` cannot show an authorization prompt from the
extension.

### 11. Widget resource limits

WidgetKit imposes CPU, memory and wall-clock limits on timeline providers.
Complex scripts, large images or heavy JSON parsing can be killed by the
system. The app's `widgetTimeLimit` is an additional, shorter limit.

### 12. One widget kind

Both the static and configurable widgets use `WidgetConstants.kind`
(`"ScriptableXWidget"`). Only one is registered at runtime, but there is no
separate “small-only” or themed widget kind in the gallery.

### 13. Widget bundle uses a custom `@main` launcher

`WidgetBundleBuilder` lacks general control-flow support, and a helper returning
`some Widget` cannot return two different bundle types from its branches. The
extension uses a custom `@main` type that calls `main()` on an
availability-gated iOS 17 `WidgetBundle` or on the iOS 16 bundle. This is a
documented community workaround, but it has not yet been compiled against the
iOS SDK from this checkout. It is still one of the highest-risk source
constructs in the project.

### 14. Widget images are always resizable

`WidgetImage.resizable` is accepted for compatibility but has no effect; the
renderer always uses `.resizable().scaledToFit()`. Image sizing is controlled by
`imageSize`.

### 15. `WidgetColor.dynamic` is not a dynamic colour

`Color.dynamic(color)` returns the given colour. It does not create a
light/dark pair. Use explicit colours or rely on the widget background theme.

---

## JavaScript API

### 16. Focused subset, not full Scriptable

The following are not implemented in `0.1.0`:

- UI: `UITable`, `WebView`, `Safari`, `Alert`, `ShareSheet`, `QuickLook`,
  `DocumentPicker`, `Photos.fromLibrary` (use `Photos.pick`),
  `Calendar.presentPicker`.
- Communication: `Mail`, `Message`.
- Data: the `Data` class, `URLScheme`, clipboard rich types beyond text/image.
- Modules: `require`, `import` of local files, npm packages, Node built-ins.
- Advanced HTTP: multipart builders, streaming, cookie jars, certificate
  pinning, custom redirect policy.
- Advanced notifications: calendar/location triggers, attachments, custom
  actions.
- Background/scheduled scripts.

Code written for Scriptable that uses these APIs will fail. Port deliberately.

### 17. Base64 helpers are not UTF-8 safe

`btoa` and `atob` operate on byte-valued code units, matching browser
behaviour. Non-Latin-1 text is corrupted. Encode UTF-8 bytes first if you need
Unicode round-tripping.

### 18. `args.urls` is always empty

The URL scheme carries query parameters and text, not file URLs. `plainTexts`
contains the input text when present.

### 19. Dates cross the bridge as ISO-8601

Wrappers convert known date fields (`Calendar` events, `Reminders` due dates,
`Location.timestamp`, `FileManager` metadata, `WidgetDate`) to `Date` objects.
Other native payloads may expose ISO strings. Parse with `new Date(value)`.

### 20. File paths are relative only

`FileManager.documentsDirectory()` returns an absolute path.
`joinPath(documentsDirectory(), name)` strips the sandbox prefix, so the common
Scriptable pattern works. All operations accept paths relative to the shared
Documents directory. `FileManager.iCloud()` and `FileManager.local()` both
return the same manager because Scriptable X has a single sandbox. There is no
access to iCloud Drive, the app bundle, or arbitrary security-scoped URLs.

### 21. Hidden files are invisible

Directory listings omit names starting with `.`, including the
`.scriptablex` metadata directory. Scripts cannot enumerate their own history
through `FileManager`.

### 22. Deleting a script leaves its Keychain namespace

Secrets are namespaced by script UUID. Deleting the script file removes the
script but not its Keychain items. Use `Keychain.removeAll()` before deletion,
or clear all secrets in *Settings → Security*. The same applies to version
history: deleting a script removes its history directory entry, but exported
copies are independent files.

### 23. Network is all-or-nothing

*Allow Network Requests* disables every `Request` call. There is no per-host
allowlist, no per-script permission and no certificate pinning. The client
follows URLSession's default redirect and cookie behaviour.

### 24. Notification repeats need at least 60 seconds

`UNTimeIntervalNotificationTrigger` requires a repeating interval of at least
60 seconds. Shorter repeating intervals are invalid; use a one-shot
notification or a longer interval.

### 25. Calendar and Reminders use deprecated authorization calls

`EKEventStore.requestAccess(to:)` and `fetchReminders` are deprecated on newer
iOS versions but remain functional. The project keeps them for iOS 16
compatibility; expect warnings, not errors.

### 26. Device identity is limited

`Device.name()` may return a generic value such as `"iPhone"` unless the app has
the appropriate entitlement. `Device.identifier()` is `identifierForVendor`,
which changes when all vendor apps are removed, and may be `"unknown"` early in
launch.

### 27. Pasteboard inside widgets is unreliable

`Pasteboard` forwards to `UIPasteboard.general`. iOS may ignore pasteboard
access from a widget extension. Do not design a widget around clipboard I/O.

---

## Storage and data

### 28. Scripts and history are not encrypted at rest

Scripts are plain `.js` files in the App Group. Version history and the console
log are JSON snapshots. They are protected by iOS Data Protection at the file
system level, but the app does not add its own encryption. Use `Keychain` for
credentials.

### 29. App Group fallback hides misconfiguration

If the App Group entitlement is unavailable, the app uses
`Application Support/ScriptableXShared`. The app keeps working, but the widget
extension cannot see that fallback directory. A widget showing “no scripts” on
a signed build usually means the App Group is missing or different between
targets.

### 30. The metadata index is rebuildable but not transactional

Script files are the source of truth. The index stores IDs, favourites, tags,
notes and recents. If the index is lost or corrupted, scripts are rediscovered
from disk, but IDs and metadata may change. Export important scripts.

### 31. No conflict resolution

There is no sync, so there are no merge conflicts. If iCloud sync is added
later, this section must be revisited.

---

## Editor and UI

### 32. FORMAT is a re-indenter, not a parser

`JavaScriptFormatter` normalises indentation, trailing whitespace and blank
lines. It never moves tokens between lines and preserves template literals, but
it is not a full JavaScript pretty-printer. It can mis-indent unusual
constructs; it cannot change program behaviour.

### 33. Find and replace uses the system UI

Find/replace is the UITextView find interaction (`isFindInteractionEnabled`),
presented through Runestone. Its appearance and behaviour follow iOS, not the
app theme.

### 34. One editor document

Scripts open in the single Editor tab. There are no split panes or multiple
open documents. Unsaved changes are saved when switching scripts, closing, or
autosaving.

### 35. English-only UI

User-facing strings and most native error messages are English. There is no
localisation catalogue yet.

### 36. Accessibility is not audited

Buttons have labels and the layout uses Dynamic Type-capable fonts in many
places, but VoiceOver, Switch Control, large text and contrast have not been
systematically tested.

### 37. iPad uses the phone layout

The app supports iPad (`TARGETED_DEVICE_FAMILY = 1,2`) but does not provide a
dedicated iPad information architecture.

---

## Integration

### 38. Untrusted URL runs are only confirmation-gated

Any app or web page that can open a custom URL can ask Scriptable X to run a
script by name. The confirmation alert is the only defense. There is no
per-source allowlist, signature or token. Users who disable confirmation
accept the risk.

### 39. URL scheme cannot create complex scripts reliably

`create` accepts `name`, `folder` and `content` query items. Long scripts must
be percent-encoded and are subject to URL length limits. There is no file
attachment or multipart input.

### 40. Shortcuts opens the app

`RunScriptIntent.openAppWhenRun` is `true`, so the Shortcuts action brings
Scriptable X to the foreground. It is not a headless background runner.

### 41. Notification taps only carry a URL

The notification delegate routes a `url` from `userInfo` through the app's URL
handler. Arbitrary notification payloads are not executed as scripts.

---

## Platform and distribution

### 42. Custom URL schemes are not exclusive

Another app could register `scriptablex://` on a device. iOS decides which app
receives the URL. A universal link would require a domain and associated
domains entitlement, which this project does not configure.

### 43. Widgets and app may run different builds during development

Xcode can install an updated app with an older widget extension or vice versa.
If behaviour diverges, delete the app from the device/simulator and reinstall,
then re-add widgets.

### 44. No analytics or crash reporting

The project does not include a third-party analytics or crash SDK. Diagnostics
are user-initiated (copy/share) and logs stay local.

### 45. Only two third-party packages

Runestone and TreeSitterLanguages are the only Swift packages. This is a
deliberate dependency-minimisation choice, not a claim that the editor is as
feature-complete as a dedicated IDE.

---

## If you hit a new limitation

Record:

1. device and iOS version;
2. app build and Xcode version;
3. the script (minimal reproduction);
4. whether it reproduces in app mode, widget mode or both;
5. the console output and any crash log.

Add it to this document if it is a real constraint, or to the
[roadmap](ROADMAP.md) if it is solvable with public APIs.
