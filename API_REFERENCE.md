# JavaScript API Reference

This is the API surface implemented by `Shared/prelude.js` and the native
bridge in `ScriptableXCore`. It is a focused, Scriptable-inspired subset, not a
drop-in implementation of every Scriptable API. Unsupported APIs are listed in
[LIMITATIONS.md](LIMITATIONS.md).

---

## Conventions

- All API objects are globals: `console`, `Script`, `Widget`, `Request`,
  `FileManager`, `Pasteboard`, `Keychain`, `Device`, `Notification`, `Location`,
  `Calendar`, `Reminders`, `Photos`, and the widget classes.
- Synchronous APIs throw a JavaScript `Error` on failure.
- Asynchronous APIs return a promise and reject with an `Error` on failure.
- Dates returned from native code are JavaScript `Date` objects where the
  wrapper converts them; otherwise they are ISO-8601 strings.
- Binary data is Base64 unless a method explicitly returns a data URL.
- All file paths are **relative to the shared Documents directory**. The absolute
  string returned by `FileManager.documentsDirectory()` is accepted by
  `joinPath()` and stripped back to a relative path.
- Distances are points, durations are seconds, and colours are strings.

### Error shape

```js
try {
  FileManager.readString("missing.txt");
} catch (error) {
  console.error(error.name);     // "BridgeError" or a native error name
  console.error(error.message);  // human-readable text
  console.error(error.stack);    // present for JavaScript and many native errors
  console.error(error.line);     // present when known
}
```

Common native names: `TypeError`, `BridgeError`, `RequestError`,
`NetworkDisabledError`, `AuthorizationError`, `LocationError`, `CalendarError`,
`RemindersError`, `PhotosError`, `DataError`, `CancelledError`,
`TimeoutError`, `UnsupportedInWidgetError`, `RuntimeError`.

---

## Global environment

### `args`

Arguments supplied by the URL scheme, a Shortcut, or the host app.

| Property | Type | Description |
| --- | --- | --- |
| `args.queryParameters` | `object<string, string>` | Every query item from a URL, or an empty object |
| `args.text` | `string \| undefined` | Input text (`text`/`input` query item or Shortcut input) |
| `args.shortcutName` | `string \| undefined` | Shortcut name when launched from Shortcuts |
| `args.shortcutParameter` | `string \| undefined` | Getter alias for `args.text` |
| `args.plainTexts` | `string[]` | `[args.text]` when text is present, otherwise `[]` |
| `args.urls` | `string[]` | Always empty in this release |

```js
console.log(args.text);
console.log(args.queryParameters.name);
```

### `console`

| Method | Level stored |
| --- | --- |
| `console.log(...values)` | `log` |
| `console.info(...values)` | `info` |
| `console.warn(...values)` | `warning` |
| `console.error(...values)` | `error` |
| `console.debug(...values)` | `log` |
| `console.system(...values)` | `system` |

Values are formatted with a Scriptable-like `stringify`:

- strings are unchanged;
- `null` → `"null"`, `undefined` → `"undefined"`;
- errors use `stack` when available;
- objects and arrays use `JSON.stringify`;
- multiple arguments are joined with spaces.

### `Script`

| Member | Description |
| --- | --- |
| `Script.name()` | Returns the script name |
| `Script.scriptName` | The script name as a string property |
| `Script.setWidget(widget)` | Serialises a widget built with `ListWidget` and sends it to the host |
| `Script.setShortcutOutput(value)` | Records a string result for Shortcuts/URL callers |
| `Script.complete(value?)` | Optionally records output, then finishes the run successfully |
| `Script.exit()` | Finishes the run successfully without output |

Calling `complete()` or `exit()` ends the reported run early; JavaScript queued
after the call may still execute, but its result is ignored. `setWidget()` may
be called more than once; the last spec wins.

### Base64

| Function | Description |
| --- | --- |
| `btoa(text)` | Encode a byte string to Base64 |
| `atob(base64)` | Decode Base64 to a byte string |

These helpers mirror browser `btoa`/`atob`: they operate on code units masked to
8 bits, **not** UTF-8. They are suitable for HTTP Basic auth and small binary
buffers. They corrupt non-Latin-1 text; encode UTF-8 yourself first.

---

## `Request`

HTTP client backed by `URLSession`.

```js
const request = new Request("https://api.example.com/items");
request.method = "POST";
request.setHeader("Authorization", "Bearer " + Keychain.get("token"));
request.addParameter("page", "2");
request.body = { name: "Example" };
request.timeout = 15;

const response = await request.send();
if (response.statusCode === 200) {
  const data = JSON.parse(response.text);
  console.log(data);
}
```

### Constructor

`new Request(url)` — `url` must be an absolute `http` or `https` URL.

### Properties

| Property | Type | Description |
| --- | --- | --- |
| `url` | `string` | Request URL |
| `method` | `string` | HTTP method; uppercase is applied (`GET` by default) |
| `headers` | `object<string, string>` | Request headers |
| `body` | `string \| object \| ArrayBuffer \| TypedArray \| undefined` | Request body |
| `timeout` | `number \| undefined` | Per-request timeout in seconds |
| `params` | `object<string, string>` | Query parameters appended to the URL |
| `response` | `object \| undefined` | Last response returned by `send()` |

### Methods

| Method | Returns | Description |
| --- | --- | --- |
| `addParameterToUrl(key, value)` | `this` | Add a query parameter |
| `addParameter(key, value)` | `this` | Alias |
| `setHeader(key, value)` | `this` | Set a header |
| `addHeader(key, value)` | `this` | Alias |
| `send()` | `Promise<Response>` | Perform the request |
| `loadString()` | `Promise<string>` | Perform and return `response.text` or `""` |
| `loadJSON()` | `Promise<any>` | Perform and parse `response.text` as JSON |
| `loadImage()` | `Promise<{base64, mimeType, dataURL}>` | Perform a binary request |
| `load()` | `Promise<string>` | Alias for `loadString()` |
| `getResponseHeader(name)` | `string \| null` | Case-insensitive response header lookup |

### Body encoding

- `string` → UTF-8 body; no automatic `Content-Type`.
- plain object/array → `JSON.stringify`; `Content-Type: application/json` is
  added only when no content-type header exists.
- `ArrayBuffer` / typed array → Base64 body (`bodyBase64`).
- `Blob`, `FormData` and streams are not supported.

### Response

```ts
{
  statusCode: number;
  headers: { [name: string]: string };
  url: string;
  mimeType: string;
  byteCount: number;
  text?: string;   // present when the data decodes as UTF-8
  base64?: string; // present for binary requests or non-UTF-8 data
}
```

`send()` does not throw on HTTP error statuses; check `statusCode`. Network
failures, invalid URLs and timeouts reject the promise.

`FileManager.downloadFile(url, path)` uses the same service with
`op: "download"` and writes the response body to `path`.

### Network switch

When *Settings → Execution → Allow Network Requests* is off, every request
rejects with `NetworkDisabledError` before any network I/O occurs.

---

## `FileManager`

Sandboxed file access under `<App Group>/Documents`. Every path argument must be
relative; absolute paths, `~`, NUL bytes and traversal outside the root are
rejected by `PathGuard`.

```js
const path = "notes/today.txt";
FileManager.createDirectory("notes");
FileManager.writeString(path, "hello");
console.log(FileManager.readString(path));
console.log(FileManager.fileExists(path)); // true
```

### Paths

| Member | Description |
| --- | --- |
| `FileManager.documentsDirectory()` | Absolute sandbox path. `joinPath` strips this prefix, so the usual Scriptable pattern works. |
| `FileManager.joinPath(...parts)` | Joins parts with `/`, trimming leading/trailing slashes and the sandbox prefix |
| `FileManager.listDirectory(path)` | Array of names |
| `FileManager.listDirectoryDetailed(path)` | Array of `{ name, path, isDirectory }` |
| `FileManager.iCloud()` | Returns the sandbox manager; Scriptable X has one storage location |
| `FileManager.local()` | Returns the sandbox manager |
| `FileManager.isFileDownloaded(path)` | `boolean`; same as `fileExists(path)` |
| `FileManager.isFileStoredIniCloud(path)` | Always `false` |
| `FileManager.downloadFileFromiCloud(path)` | Resolved promise; files are already local |

Hidden entries (names starting with `.`) are omitted from directory listings. An
empty path refers to the sandbox root.

### Reading

| Method | Returns |
| --- | --- |
| `readString(path)` | `string` |
| `readJSON(path)` | Parsed JSON value |
| `readData(path)` | Base64 string |

### Writing

| Method | Description |
| --- | --- |
| `writeString(path, content)` | Atomic UTF-8 write; creates parent directories |
| `writeJSON(path, value)` | `writeString(path, JSON.stringify(value))` |
| `writeData(path, base64)` | Atomic binary write from Base64 |
| `appendString(path, content)` | Appends text, creating the file if needed |

### Metadata and manipulation

| Method | Returns / effect |
| --- | --- |
| `fileExists(path)` | `boolean` |
| `isDirectory(path)` | `boolean` |
| `fileSize(path)` | `number` (bytes; `0` when unavailable) |
| `modificationDate(path)` | `Date \| null` |
| `creationDate(path)` | `Date \| null` |
| `remove(path)` | Deletes a file or directory; missing paths are ignored |
| `move(from, to)` | Moves/renames within the sandbox |
| `copy(from, to)` | Copies within the sandbox |
| `createDirectory(path)` | Creates a directory and intermediates |
| `downloadFile(url, path)` | `Promise<string>` — downloads to a relative path |

`remove` on a directory removes it recursively. `move`/`copy` create the
destination's parent directory first.

---

## `Pasteboard`

Uses `UIPasteboard.general`.

| Method | Description |
| --- | --- |
| `copy(value)` | Writes `stringify(value)` (objects become JSON) |
| `copyString(value)` / `setString(value)` | Writes `String(value)` |
| `paste()` / `pasteString()` | Returns the string or `null` |
| `copyImage(base64)` | Writes a PNG/JPEG image from Base64 |
| `pasteImage()` | Returns PNG Base64 or `null` |
| `clear()` | Removes all pasteboard items |

Inside a widget extension the call is still forwarded to UIKit, but iOS may
ignore pasteboard access from an extension. Do not rely on it in widgets.

---

## `Keychain`

Generic-password storage with a **per-script namespace**
(`com.scriptablex.scripts.<script UUID>`). Keys are isolated between scripts.

| Method | Description |
| --- | --- |
| `Keychain.set(key, value)` | Stores `stringify(value)` |
| `Keychain.get(key)` | Returns `string \| null` |
| `Keychain.contains(key)` | `boolean` |
| `Keychain.remove(key)` | Deletes one item |
| `Keychain.allKeys()` | Sorted array of keys in this script's namespace |
| `Keychain.removeAll()` | Deletes every item in this script's namespace |

Items use `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. Renaming or moving
a script preserves its secrets because the ID is stable. Deleting a script does
not automatically purge its namespace; use the script's `removeAll()`, or
*Settings → Security → Remove All Keychain Secrets*.

```js
if (!Keychain.contains("apiToken")) {
  Keychain.set("apiToken", "paste-your-token");
}
```

---

## `Device`

Read-only device and environment information. Values are intentionally limited
to what iOS exposes without extra entitlements.

| Method | Returns |
| --- | --- |
| `batteryLevel()` | `number \| null` (0–1; `null` when unknown) |
| `batteryState()` | `"charging" \| "full" \| "unplugged" \| "unknown"` |
| `isCharging()` | `boolean` |
| `isFullyCharged()` | `boolean` |
| `name()` | Device name (`"iPhone"` when iOS withholds it) |
| `systemName()` | e.g. `"iOS"` |
| `systemVersion()` | e.g. `"16.7.15"` |
| `model()` | e.g. `"iPhone"` |
| `localizedModel()` | Localised model |
| `identifier()` | `identifierForVendor` UUID or `"unknown"` |
| `screenWidth()` / `screenHeight()` | Screen points |
| `screenScale()` | Screen scale |
| `brightness()` | `0`–`1` |
| `isDarkMode()` | `boolean` (widget uses the extension's traits) |
| `language()` | Preferred language code |
| `locale()` | Locale identifier |
| `timeZone()` | Time zone identifier |
| `info()` | Object with name, system, model, battery, dark mode, screen, language, locale and time zone |

```js
console.log(Device.info());
```

---

## `Notification`

Local notifications only. There is no remote push support.

| Method | Returns | Description |
| --- | --- | --- |
| `authorizationStatus()` | `Promise<"authorized" \| "denied" \| "provisional" \| "ephemeral" \| "notDetermined">` | Current permission |
| `requestAuthorization()` | `Promise<boolean>` | Requests alert/badge/sound permission |
| `schedule(...)` | `Promise<{ id: string }>` | Schedules a notification |
| `cancel(identifier)` | `Promise<boolean>` | Removes pending and delivered items with that ID |
| `cancelAll()` | `Promise<boolean>` | Removes all pending and delivered items |
| `pending()` | `Promise<Array<{id, title, body, userInfo}>>` | Pending requests |
| `removeDelivered(identifier)` | `Promise<boolean>` | Alias for `cancel(identifier)` |

### `schedule` forms

```js
await Notification.schedule("Title", "Body", 5);
```

```js
await Notification.schedule({
  id: "daily",
  title: "Daily check",
  body: "Open Scriptable X",
  seconds: 60,
  repeats: true,
  sound: "default",
  badge: 1,
  url: "scriptablex://run?name=Check",
  userInfo: { kind: "daily" },
});
```

Options: `id`, `title`, `body`, `subtitle`, `seconds`, `repeats`, `sound`
(a sound name or `"none"`), `silent`, `badge`, `url`, `userInfo`.
`URL` values in `userInfo` are routed back through the app's URL handler when
the notification is tapped.

`schedule` asks for authorization itself. For repeating notifications, use an
interval of at least 60 seconds; `UNTimeIntervalNotificationTrigger` requires
this for repeats. Permission prompts cannot be shown from a widget extension,
so request authorization in the app first.

---

## `Location`

| Method | Returns | Description |
| --- | --- | --- |
| `Location.current()` | `Promise<LocationInfo>` | One-shot current location |
| `Location.getLocation()` | `Promise<LocationInfo>` | Alias |
| `Location.reverseGeocode(location)` | `Promise<Placemark \| null>` | Reverse geocode |

`LocationInfo`:

```ts
{
  latitude: number;
  longitude: number;
  altitude: number;
  horizontalAccuracy: number;
  verticalAccuracy: number;
  speed: number;
  course: number;
  timestamp: Date;
  coordinate: { latitude: number; longitude: number };
}
```

`reverseGeocode` accepts an object with `latitude`/`longitude`, or an object
with a `coordinate` property:

```js
const place = await Location.reverseGeocode({ latitude: 52.52, longitude: 13.405 });
console.log(place.locality, place.country);
```

`Placemark`: `name`, `thoroughfare`, `locality`, `subLocality`,
`administrativeArea`, `postalCode`, `country`, `isoCountryCode`, `timeZone`.

The lookup times out after 15 seconds. Widget scripts can use location only if
permission was already granted in the app; otherwise the promise rejects with
`AuthorizationError`.

---

## `Calendar`

EventKit-backed calendar access. Read and write are supported after permission.

| Method | Returns | Description |
| --- | --- | --- |
| `calendars()` | `Promise<CalendarInfo[]>` | Available event calendars |
| `defaultCalendar()` | `Promise<{id,title} \| null>` | Default calendar for new events |
| `events(startDate?, endDate?)` | `Promise<EventInfo[]>` | Events in a range (defaults: now + 7 days) |
| `eventsInRange(startDate, endDate)` | `Promise<EventInfo[]>` | Alias |
| `today()` | `Promise<EventInfo[]>` | Events from local midnight to next midnight |
| `createEvent(title, startDate?, endDate?, options?)` | `Promise<EventInfo>` | Create an event |
| `createEvent(options)` | `Promise<EventInfo>` | Object form |
| `removeEvent(identifier)` | `Promise<boolean>` | Remove an event |

`CalendarInfo`: `{ id, title, source, allowsModifications, color, isImmutable }`.

`EventInfo`: `{ id, title, startDate, endDate, isAllDay, location, notes,
calendar, calendarID, hasAlarms, url, isDetached }`. `startDate` and `endDate`
are JavaScript `Date` objects.

`createEvent` options: `title`, `startDate`, `endDate`, `allDay`, `location`,
`notes`, `url`, `calendar` (title), `alarms` (array of minutes before start).
When `endDate` is omitted, the event lasts one hour, or one day when `allDay` is
true. If no matching calendar is supplied, the default calendar is used.

```js
await Calendar.createEvent("Design review", new Date(), null, {
  location: "Studio",
  alarms: [10],
});
```

Permission prompts cannot be shown in a widget extension; grant access in the
app first.

---

## `Reminders`

| Method | Returns | Description |
| --- | --- | --- |
| `calendars()` | `Promise<ReminderList[]>` | Reminder lists |
| `reminders(options?)` | `Promise<ReminderInfo[]>` | Incomplete reminders by default |
| `all(options?)` | `Promise<ReminderInfo[]>` | Includes completed reminders |
| `createReminder(title, dueDate?, options?)` | `Promise<ReminderInfo>` | Create a reminder |
| `createReminder(options)` | `Promise<ReminderInfo>` | Object form |
| `complete(identifier, completed?)` | `Promise<ReminderInfo>` | Toggle completion (default `true`) |
| `remove(identifier)` | `Promise<boolean>` | Delete a reminder |

`ReminderList`: `{ id, title, source, allowsModifications }`.

`ReminderInfo`: `{ id, title, notes, isCompleted, priority, list, listID,
dueDate?, completionDate? }`. Dates are JavaScript `Date` objects when present.

Options: `includeCompleted`, `listNames` (array of list titles).

`createReminder` options: `title`, `notes`, `priority` (0–9 EventKit scale),
`dueDate`, `list` (title).

```
const list = await Reminders.reminders({ listNames: ["Groceries"] });
await Reminders.createReminder("Milk", new Date(Date.now() + 3600000), {
  list: "Groceries",
  priority: 5,
});
```

Permission prompts cannot be shown in a widget extension.

---

## `Photos`

| Method | Returns | Description |
| --- | --- | --- |
| `pick()` | `Promise<ImageInfo \| null>` | Present the system photo picker |
| `save(image)` | `Promise<{id: string}>` | Save an image to the library |
| `latest()` | `Promise<ImageInfo \| null>` | Most recent image |
| `count()` | `Promise<number>` | Number of image assets |

`ImageInfo` from `pick()`: `{ base64, width, height, scale, dataURL }`.

`ImageInfo` from `latest()`: `{ base64, width, height, createdAt, favorite,
dataURL }`.

`save(image)` accepts:

- a Base64 string;
- an object with a `base64` property;
- an object with a `path` property relative to the shared Documents directory.

```js
const photo = await Photos.pick();
if (photo) {
  FileManager.writeData("last-photo.png", photo.base64);
}

await Photos.save({ path: "last-photo.png" });
```

`pick()` is unavailable in widget scripts. Reading and saving use the photo
library permission; prompts cannot be shown from a widget extension.

---

## Widgets

Widgets are built from JavaScript objects and rendered natively by the widget
extension or the in-app preview.

```js
const widget = new ListWidget();
const stack = widget.addStack();
stack.layoutHorizontally();
stack.addText("Left");
stack.addSpacer();
stack.addText("Right");
Script.setWidget(widget);
```

### `Color`

```js
new Color("#8B7CFF");
new Color("#8B7CFF", 0.5);
new Color(0x8B7CFF);
Color.rgb(139, 124, 255);
Color.hex("#8B7CFF");
```

| Member | Description |
| --- | --- |
| `new Color(hex, alpha?)` | Hex string, a `Color`, or a 24-bit number |
| `Color.hex(value, alpha?)` | Factory |
| `Color.rgb(r, g, b, alpha?)` | Factory with clamped 0–255 channels |
| `Color.dynamic(color)` | Compatibility helper; returns a normal colour (not a true light/dark pair) |
| `color.css()` / `color.toString()` | `#rrggbb`, or `#rrggbbaa` when alpha < 1 |
| `Color.clear`, `black`, `white`, `gray`, `red`, `green`, `blue`, `orange`, `yellow`, `purple`, `pink` | Constants |

The renderer accepts `#rgb`, `#rrggbb`, `#rrggbbaa`, `rgb(...)`, `rgba(...)`,
named SwiftUI colours, and the theme names `primary`, `secondary`, `accent`,
`background`, `clear`/`transparent`.

### `Font`

| Factory | Description |
| --- | --- |
| `Font.systemFont(size[, weight])` | System font |
| `Font.boldSystemFont(size)` | Bold |
| `Font.semiboldSystemFont(size)` | Semibold |
| `Font.mediumSystemFont(size)` | Medium |
| `Font.lightSystemFont(size)` | Light |
| `Font.monospacedSystemFont(size)` | Monospaced design |
| `Font.customFont(name, size)` | Named font |

Weights: `ultralight`, `thin`, `light`, `regular`, `medium`, `semibold`,
`bold`, `heavy`, `black`. Set `font.italic = true` for italics.

### `Size`

`new Size(width, height)` — used by `WidgetImage.imageSize`.

### `WidgetComponent` (base)

Available on every widget component:

| Property | Type | Description |
| --- | --- | --- |
| `backgroundColor` | colour | Fill |
| `cornerRadius` | `number` | Rounded corners |
| `borderWidth` | `number` | Border width |
| `borderColor` | colour | Border |
| `opacity` | `number` | 0–1 |
| `padding` | `number \| {top,leading,bottom,trailing}` | Insets |
| `url` | `string` | Makes the component a tappable link |
| `setPadding(top[, leading, bottom, trailing])` | `this` | Convenience setter |

### `WidgetText`

```js
const text = widget.addText("Hello");
text.textColor = new Color("#FFFFFF");
text.font = Font.boldSystemFont(18);
text.textOpacity = 0.9;
text.lineLimit = 2;
text.minimumScaleFactor = 0.6;
text.centerAlignText();
```

| Member | Description |
| --- | --- |
| `new WidgetText(text)` | Create standalone text |
| `text` | String content |
| `setText(value)` | Replaces content, returns `this` |
| `textColor` | Colour |
| `font` | `Font` or number |
| `textOpacity` | 0–1 |
| `lineLimit` | Number of lines |
| `minimumScaleFactor` | Shrink factor (renderer default 0.5) |
| `leftAlignText()` / `centerAlignText()` / `rightAlignText()` | Alignment, returns `this` |

### `WidgetImage`

```js
const image = widget.addImage("sf-symbol:cloud.sun.fill");
image.imageSize = new Size(36, 36);
image.tintColor = new Color("#8B7CFF");
```

| Member | Description |
| --- | --- |
| `new WidgetImage(image)` | Create standalone image |
| `image` | See accepted forms below |
| `imageSize` | `Size`; sets width/height |
| `tintColor` | Colour for template images and SF Symbols |
| `resizable` | Accepted for compatibility; images are always rendered resizable and scaled to fit |

Accepted `image` forms:

- `data:image/png;base64,...` or any data URL beginning with `data:image`;
- `base64:...`;
- a relative path to a PNG/JPEG in the shared Documents directory;
- `sf-symbol:name` or `symbol:name`;
- a bare SF Symbol name (for example `"cloud.sun.fill"`).

### `WidgetSpacer`

| Member | Description |
| --- | --- |
| `new WidgetSpacer(length?)` | Flexible spacer; `length` is a minimum length |

### `WidgetDate`

| Member | Description |
| --- | --- |
| `new WidgetDate(date?)` | Defaults to now |
| `applyTimeStyle()` | Time (default) |
| `applyDateStyle()` | Date |
| `applyRelativeStyle()` | Relative |
| `applyTimerStyle()` | Timer |

Each style method returns `this`.

### `WidgetStack`

| Member | Description |
| --- | --- |
| `new WidgetStack(children?)` | Container |
| `children` | Array of components |
| `layout` | `"vertical"` (default) or `"horizontal"` |
| `spacing` | Number |
| `alignment` | `"leading"`, `"center"` or `"trailing"` |
| `addText(text)` | Appends and returns a `WidgetText` |
| `addImage(image)` | Appends and returns a `WidgetImage` |
| `addSpacer(length?)` | Appends and returns a `WidgetSpacer` |
| `addDate(date?)` | Appends and returns a `WidgetDate` |
| `addStack(stack?)` | Appends and returns a `WidgetStack` |
| `layoutHorizontally()` / `layoutVertically()` | Layout, returns `this` |
| `centerAlignContent()` / `topAlignContent()` / `bottomAlignContent()` | Alignment, returns `this` |

> The alignment helpers use Scriptable's names. For a vertical stack,
> `topAlignContent()` means leading, `centerAlignContent()` means centre and
> `bottomAlignContent()` means trailing.

### `ListWidget`

A `WidgetStack` subclass that becomes the widget root.

```js
const widget = new ListWidget();
widget.backgroundColor = new Color("#171A21");
widget.setPadding(12);
widget.spacing = 8;
```

Defaults: background `#171A21`, padding `12`, vertical layout. Set
`widget.refreshAfterDate = new Date(...)` to request an earlier timeline
refresh. Requests sooner than 60 seconds are clamped to 60 seconds, and the
host never schedules later than the configured refresh interval.

Set `widget.timeline = [{ date, widget }]` to precompute future states. The
extension keeps up to 24 future entries and renders each tree at its date
without running the script again. This is the reliable way to change a widget
exactly at a known time, such as the start of a lesson, even when WidgetKit
delays a provider refresh. The current `root` is still the first entry, and the
in-app preview ignores the timeline.

### Widget size

The same widget tree renders in every family. The preview and the extension use
the available space; `Spacer` absorbs leftover room. Use `lineLimit` and
`minimumScaleFactor` when text must fit a small family.

### Refreshing widgets

Timed updates use `widget.refreshAfterDate`:

```js
const widget = new ListWidget();
widget.refreshAfterDate = new Date(Date.now() + 60 * 1000);
Script.setWidget(widget);
```

WidgetKit treats this as the earliest time it may rebuild the timeline. The
host clamps requests sooner than 60 seconds to 60 seconds and never schedules
later than the configured refresh interval. iOS may delay the actual refresh.

#### Precomputed timelines

A request is not a guarantee. When a widget must change at a known moment, give
WidgetKit the states in advance:

```js
const widget = new ListWidget();
const later = new ListWidget(); // build this for the state after 10 minutes
widget.timeline = [
  { date: new Date(Date.now() + 10 * 60 * 1000), widget: later },
];
Script.setWidget(widget);
```

The extension drops past entries, sorts them by date, ignores duplicates and
keeps at most **24** future entries. WidgetKit renders each tree at its date
without waking the extension, so the visible state changes on time even if the
provider is throttled. When the entries run out, the extension asks for a new
timeline. `widget.refreshAfterDate` still controls the single-entry fallback
and is the right choice when the next change is unknown.

To request an immediate rebuild, call:

```js
Widget.reloadAllTimelines();
Widget.reloadTimelines("ScriptableXWidget"); // optional kind
```

Running a script in the app or from a shortcut also reloads timelines when the
script calls `Script.setWidget()`. Calls made while the script is running inside
the widget extension are ignored to avoid a reload loop.

> `Widget.reloadAllTimelines()` is a Scriptable X extension. It maps to
> `WidgetCenter.shared.reloadAllTimelines()`; WidgetKit still applies its own
> throttling.

---

## Runtime modes

`RuntimeMode` is chosen by the host:

| Capability | App / Shortcut | Widget |
| --- | --- | --- |
| `console`, `Script`, widget classes | yes | yes |
| `Request` (when network enabled) | yes | yes |
| `FileManager`, `Keychain`, `Device` | yes | yes |
| `Pasteboard` | yes | forwarded; iOS may ignore extension access |
| `Notification` | yes, can prompt | only if already authorized; cannot prompt |
| `Location.current()` | yes, can prompt | only if already authorized |
| `Calendar` / `Reminders` | yes, can prompt | only if already authorized |
| `Photos.pick()` | yes | rejected with `UnsupportedInWidgetError` |
| `Photos.save/latest/count` | yes, can prompt | only if already authorized |
| URL-linked components (`widget.url`) | open the link | open the link |

Widget scripts run under WidgetKit's CPU, memory and wall-clock budget in
addition to the app's time limit.

---

## Not part of this API

The following Scriptable APIs are intentionally absent in `0.1.0`:
`UITable`, `WebView`, `Safari`, `Mail`, `Message`, `Alert`, `DocumentPicker`,
`Data`, `URLScheme`, `ShareSheet`, `QuickLook`, `Photos.fromLibrary` (use
`Photos.pick`), `Calendar.presentPicker`, `Request` multipart helpers, and
JavaScript module loading (`require`/`import` of local modules). See
[LIMITATIONS.md](LIMITATIONS.md).
