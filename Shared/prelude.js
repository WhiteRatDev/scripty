/*
 * Scriptable X JavaScript prelude.
 *
 * This file is evaluated in every JavaScriptCore context before the user's
 * script. It exposes a Scriptable-compatible surface on top of the native
 * bridge installed by ScriptableXCore.
 *
 * The prelude is data: everything it exposes is a normal JavaScript API.
 */

(function () {
  'use strict';

  const native = globalThis.__native;
  const meta = (function () {
    try {
      return JSON.parse(globalThis.__sxScriptJSON || '{}');
    } catch (error) {
      return {};
    }
  })();

  // ---------------------------------------------------------------- helpers

  function makeError(payload) {
    const info = payload || {};
    const error = new Error(info.message || 'Unknown native error.');
    error.name = info.name || 'NativeError';
    if (info.stack) {
      error.stack = info.stack;
    }
    if (info.line) {
      error.line = info.line;
    }
    if (info.column) {
      error.column = info.column;
    }
    return error;
  }

  function unwrap(raw) {
    let envelope = raw;
    if (typeof raw === 'string') {
      try {
        envelope = JSON.parse(raw);
      } catch (error) {
        throw new Error('The native bridge returned invalid JSON.');
      }
    }
    if (!envelope || envelope.ok !== true) {
      throw makeError(envelope && envelope.error);
    }
    return envelope.value;
  }

  function sync(service, op, payload) {
    if (!native) {
      throw new Error('The native bridge is not available.');
    }
    return unwrap(native.sync(service, JSON.stringify(Object.assign({ op: op }, payload || {}))));
  }

  async function asyncCall(service, op, payload) {
    if (!native) {
      throw new Error('The native bridge is not available.');
    }
    const raw = await Promise.resolve(
      native.async(service, JSON.stringify(Object.assign({ op: op }, payload || {})))
    );
    return unwrap(raw);
  }

  function stringify(value) {
    if (value === undefined) {
      return 'undefined';
    }
    if (value === null) {
      return 'null';
    }
    if (value instanceof Error) {
      return value.stack || (value.name + ': ' + value.message);
    }
    if (typeof value === 'string') {
      return value;
    }
    if (typeof value === 'function') {
      return '[Function ' + (value.name || 'anonymous') + ']';
    }
    if (typeof value === 'object') {
      try {
        return JSON.stringify(value);
      } catch (error) {
        return String(value);
      }
    }
    return String(value);
  }

  function formatArgs(values) {
    return values.map(stringify).join(' ');
  }

  function optionalIso(value) {
    if (value === undefined || value === null) {
      return undefined;
    }
    const date = value instanceof Date ? value : new Date(value);
    return isNaN(date.getTime()) ? undefined : date.toISOString();
  }

  function dataURL(base64, mimeType) {
    return 'data:' + (mimeType || 'application/octet-stream') + ';base64,' + base64;
  }

  // Minimal Base64 helpers for ASCII strings. Useful for HTTP basic auth.
  const BASE64_CHARS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  globalThis.btoa = function (input) {
    let result = '';
    const text = String(input);
    for (let i = 0; i < text.length; i += 3) {
      const a = text.charCodeAt(i) & 0xff;
      const b = i + 1 < text.length ? text.charCodeAt(i + 1) & 0xff : NaN;
      const c = i + 2 < text.length ? text.charCodeAt(i + 2) & 0xff : NaN;
      result += BASE64_CHARS[a >> 2];
      result += BASE64_CHARS[((a & 3) << 4) | (isNaN(b) ? 0 : b >> 4)];
      result += isNaN(b) ? '=' : BASE64_CHARS[((b & 15) << 2) | (isNaN(c) ? 0 : c >> 6)];
      result += isNaN(c) ? '=' : BASE64_CHARS[c & 63];
    }
    return result;
  };
  globalThis.atob = function (input) {
    const text = String(input).replace(/[^A-Za-z0-9+/=]/g, '');
    let result = '';
    for (let i = 0; i < text.length; i += 4) {
      const a = BASE64_CHARS.indexOf(text[i]);
      const b = BASE64_CHARS.indexOf(text[i + 1]);
      const c = BASE64_CHARS.indexOf(text[i + 2]);
      const d = BASE64_CHARS.indexOf(text[i + 3]);
      result += String.fromCharCode((a << 2) | (b >> 4));
      if (c !== -1 && text[i + 2] !== '=') {
        result += String.fromCharCode(((b & 15) << 4) | (c >> 2));
      }
      if (d !== -1 && text[i + 3] !== '=') {
        result += String.fromCharCode(((c & 3) << 6) | d);
      }
    }
    return result;
  };

  // ---------------------------------------------------------------- console

  const console = {
    log: function () {
      native.log('log', formatArgs(Array.prototype.slice.call(arguments)));
    },
    info: function () {
      native.log('info', formatArgs(Array.prototype.slice.call(arguments)));
    },
    warn: function () {
      native.log('warning', formatArgs(Array.prototype.slice.call(arguments)));
    },
    error: function () {
      native.log('error', formatArgs(Array.prototype.slice.call(arguments)));
    },
    debug: function () {
      native.log('log', formatArgs(Array.prototype.slice.call(arguments)));
    },
    system: function () {
      native.log('system', formatArgs(Array.prototype.slice.call(arguments)));
    },
  };
  globalThis.console = console;

  // ---------------------------------------------------------------- arguments

  const rawArgs = meta.args || {};
  const args = {
    queryParameters: rawArgs.queryParameters || {},
    text: rawArgs.text === null ? undefined : rawArgs.text,
    shortcutName: rawArgs.shortcutName === null ? undefined : rawArgs.shortcutName,
    plainTexts: rawArgs.text ? [rawArgs.text] : [],
    urls: [],
  };
  Object.defineProperty(args, 'shortcutParameter', {
    enumerable: true,
    get: function () {
      return args.text;
    },
  });
  globalThis.args = args;

  // ---------------------------------------------------------------- config

  // Scriptable scripts branch on where they run. `preview` is the in-app
  // widget gallery; only a placed home-screen widget reports `runsInWidget`.
  const config = {
    runsInWidget: meta.mode === 'widget',
    runsInApp: meta.mode === 'app',
    runsInShortcut: meta.mode === 'shortcut',
    runsInPreview: meta.mode === 'preview',
  };
  globalThis.config = config;

  // ---------------------------------------------------------------- Script

  const Script = {
    name: function () {
      return meta.name || 'Script';
    },
    scriptName: meta.name || 'Script',
    setWidget: function (widget) {
      if (!widget) {
        throw new Error('Script.setWidget() requires a widget.');
      }
      const spec = widget.__toSpec();
      native.setWidget(JSON.stringify(spec));
    },
    setShortcutOutput: function (value) {
      native.setShortcutOutput(stringify(value));
    },
    complete: function (value) {
      if (value !== undefined) {
        native.setShortcutOutput(stringify(value));
      }
      native.complete();
    },
    exit: function () {
      native.complete();
    },
  };
  globalThis.Script = Script;

  // ---------------------------------------------------------------- Widget

  // Timed updates: set `widget.refreshAfterDate`. iOS treats it as the
  // earliest moment it may rebuild the timeline; the app refresh interval and
  // system policy can delay it. These calls ask WidgetKit to reload now.
  const Widget = {
    reloadAllTimelines: function () {
      sync('widget', 'reloadAllTimelines', {});
    },
    reloadTimelines: function (kind) {
      sync('widget', 'reloadTimelines', { kind: kind });
    },
  };
  globalThis.Widget = Widget;

  // ---------------------------------------------------------------- widgets

  class Size {
    constructor(width, height) {
      this.width = Number(width) || 0;
      this.height = Number(height) || 0;
    }
  }

  class Color {
    constructor(hex, alpha) {
      if (hex instanceof Color) {
        this.hex = hex.hex;
        this.alpha = alpha === undefined ? hex.alpha : alpha;
      } else if (typeof hex === 'number') {
        this.hex = '#' + (hex & 0xffffff).toString(16).padStart(6, '0');
        this.alpha = alpha === undefined ? 1 : alpha;
      } else {
        this.hex = normalizeHex(hex || '#000000');
        this.alpha = alpha === undefined ? 1 : alpha;
      }
    }
    css() {
      return this.alpha >= 1 ? this.hex : this.hex + alphaHex(this.alpha);
    }
    toString() {
      return this.css();
    }
    static hex(value, alpha) {
      return new Color(value, alpha);
    }
    static rgb(red, green, blue, alpha) {
      const clamp = (v) => Math.max(0, Math.min(255, Math.round(Number(v) || 0)));
      return new Color(
        '#' +
          clamp(red).toString(16).padStart(2, '0') +
          clamp(green).toString(16).padStart(2, '0') +
          clamp(blue).toString(16).padStart(2, '0'),
        alpha === undefined ? 1 : alpha
      );
    }
    static dynamic(light) {
      return light instanceof Color ? light : new Color(light);
    }
  }

  function normalizeHex(value) {
    let text = String(value || '#000000').trim();
    if (text.charAt(0) !== '#') {
      text = '#' + text;
    }
    if (text.length === 4) {
      return ('#' + text[1] + text[1] + text[2] + text[2] + text[3] + text[3]).toLowerCase();
    }
    return text.toLowerCase();
  }

  function alphaHex(alpha) {
    const value = Math.max(0, Math.min(1, Number(alpha) || 0));
    return Math.round(value * 255).toString(16).padStart(2, '0');
  }

  Color.clear = new Color('#000000', 0);
  Color.black = new Color('#000000');
  Color.white = new Color('#FFFFFF');
  Color.gray = new Color('#8E8E93');
  Color.red = new Color('#FF3B30');
  Color.green = new Color('#34C759');
  Color.blue = new Color('#007AFF');
  Color.orange = new Color('#FF9500');
  Color.yellow = new Color('#FFCC00');
  Color.purple = new Color('#AF52DE');
  Color.pink = new Color('#FF2D55');

  class Font {
    constructor(size, weight, design, name) {
      this.size = Number(size) || 14;
      this.weight = weight || 'regular';
      this.design = design || 'default';
      this.name = name || null;
      this.italic = false;
    }
    static systemFont(size) {
      return new Font(size, 'regular');
    }
    static boldSystemFont(size) {
      return new Font(size, 'bold');
    }
    static semiboldSystemFont(size) {
      return new Font(size, 'semibold');
    }
    static mediumSystemFont(size) {
      return new Font(size, 'medium');
    }
    static lightSystemFont(size) {
      return new Font(size, 'light');
    }
    static monospacedSystemFont(size) {
      return new Font(size, 'regular', 'monospaced');
    }
    static systemFont(size, weight) {
      return new Font(size, weight);
    }
    static customFont(name, size) {
      return new Font(size, 'regular', 'default', name);
    }
  }

  function encodeFont(font) {
    if (!font) {
      return undefined;
    }
    if (typeof font === 'number') {
      return { size: font, weight: 'regular', design: 'default', italic: false };
    }
    return {
      name: font.name || undefined,
      size: Number(font.size) || 14,
      weight: font.weight || 'regular',
      design: font.design || 'default',
      italic: !!font.italic,
    };
  }

  function encodeColor(value) {
    if (value === undefined || value === null) {
      return undefined;
    }
    if (value instanceof Color) {
      return value.css();
    }
    if (typeof value === 'string') {
      return value;
    }
    return String(value);
  }

  function encodePadding(value) {
    if (value === undefined || value === null) {
      return undefined;
    }
    if (typeof value === 'number') {
      return { top: value, leading: value, bottom: value, trailing: value };
    }
    return {
      top: Number(value.top) || 0,
      leading: Number(value.leading) || 0,
      bottom: Number(value.bottom) || 0,
      trailing: Number(value.trailing) || 0,
    };
  }

  class WidgetComponent {
    constructor() {
      this.url = undefined;
    }
    __style() {
      const style = {};
      if (this.backgroundColor !== undefined) {
        style.backgroundColor = encodeColor(this.backgroundColor);
      }
      if (this.cornerRadius !== undefined) {
        style.cornerRadius = Number(this.cornerRadius) || 0;
      }
      if (this.borderWidth !== undefined) {
        style.borderWidth = Number(this.borderWidth) || 0;
      }
      if (this.borderColor !== undefined) {
        style.borderColor = encodeColor(this.borderColor);
      }
      if (this.opacity !== undefined) {
        style.opacity = Number(this.opacity);
      }
      if (this.padding !== undefined) {
        style.padding = encodePadding(this.padding);
      }
      if (this.url !== undefined) {
        style.url = String(this.url);
      }
      return style;
    }
    setPadding(top, leading, bottom, trailing) {
      if (typeof top === 'object' && top !== null) {
        this.padding = top;
      } else if (arguments.length === 1) {
        this.padding = Number(top) || 0;
      } else {
        this.padding = {
          top: Number(top) || 0,
          leading: Number(leading) || 0,
          bottom: Number(bottom) || 0,
          trailing: Number(trailing) || 0,
        };
      }
      return this;
    }
  }

  class WidgetText extends WidgetComponent {
    constructor(text) {
      super();
      this.text = text === undefined ? '' : String(text);
      this.textColor = undefined;
      this.font = undefined;
      this.textOpacity = undefined;
      this.lineLimit = undefined;
      this.minimumScaleFactor = undefined;
      this.textAlignment = 'left';
    }
    setText(text) {
      this.text = String(text);
      return this;
    }
    leftAlignText() {
      this.textAlignment = 'left';
      return this;
    }
    centerAlignText() {
      this.textAlignment = 'center';
      return this;
    }
    rightAlignText() {
      this.textAlignment = 'right';
      return this;
    }
    __node() {
      const node = Object.assign(
        {
          kind: 'text',
          text: this.text,
        },
        this.__style()
      );
      const color = encodeColor(this.textColor);
      if (color !== undefined) {
        node.color = color;
      }
      const font = encodeFont(this.font);
      if (font !== undefined) {
        node.font = font;
      }
      if (this.textOpacity !== undefined) {
        node.textOpacity = Number(this.textOpacity);
      }
      if (this.lineLimit !== undefined) {
        node.lineLimit = Number(this.lineLimit);
      }
      if (this.minimumScaleFactor !== undefined) {
        node.minimumScaleFactor = Number(this.minimumScaleFactor);
      }
      if (this.textAlignment !== 'left') {
        node.alignment = this.textAlignment;
      }
      return node;
    }
  }

  class WidgetImage extends WidgetComponent {
    constructor(image) {
      super();
      this.image = image;
      this.imageSize = undefined;
      this.resizable = true;
      this.tintColor = undefined;
    }
    __node() {
      const node = Object.assign({ kind: 'image' }, this.__style());
      if (this.image !== undefined && this.image !== null) {
        node.image = String(this.image);
      }
      if (this.imageSize) {
        node.imageWidth = Number(this.imageSize.width) || undefined;
        node.imageHeight = Number(this.imageSize.height) || undefined;
      }
      const tint = encodeColor(this.tintColor);
      if (tint !== undefined) {
        node.tintColor = tint;
      }
      return node;
    }
  }

  class WidgetSpacer extends WidgetComponent {
    constructor(length) {
      super();
      this.length = length === undefined ? null : Number(length);
    }
    __node() {
      const node = Object.assign({ kind: 'spacer' }, this.__style());
      if (this.length !== null && this.length !== undefined) {
        node.length = this.length;
      }
      return node;
    }
  }

  class WidgetDate extends WidgetComponent {
    constructor(date) {
      super();
      this.date = date instanceof Date ? date : new Date(date === undefined ? Date.now() : date);
      this.dateStyle = 'time';
    }
    applyTimeStyle() {
      this.dateStyle = 'time';
      return this;
    }
    applyDateStyle() {
      this.dateStyle = 'date';
      return this;
    }
    applyRelativeStyle() {
      this.dateStyle = 'relative';
      return this;
    }
    applyTimerStyle() {
      this.dateStyle = 'timer';
      return this;
    }
    __node() {
      const node = Object.assign({ kind: 'date' }, this.__style());
      node.date = optionalIso(this.date);
      node.dateStyle = this.dateStyle;
      return node;
    }
  }

  class WidgetStack extends WidgetComponent {
    constructor(children) {
      super();
      this.children = children ? children.slice() : [];
      this.layout = 'vertical';
      this.spacing = 0;
    }
    addText(text) {
      const item = text instanceof WidgetText ? text : new WidgetText(text);
      this.children.push(item);
      return item;
    }
    addImage(image) {
      const item = image instanceof WidgetImage ? image : new WidgetImage(image);
      this.children.push(item);
      return item;
    }
    addSpacer(length) {
      const item = new WidgetSpacer(length);
      this.children.push(item);
      return item;
    }
    addDate(date) {
      const item = date instanceof WidgetDate ? date : new WidgetDate(date);
      this.children.push(item);
      return item;
    }
    addStack(stack) {
      const item = stack instanceof WidgetStack ? stack : new WidgetStack();
      this.children.push(item);
      return item;
    }
    layoutHorizontally() {
      this.layout = 'horizontal';
      return this;
    }
    layoutVertically() {
      this.layout = 'vertical';
      return this;
    }
    centerAlignContent() {
      this.alignment = 'center';
      return this;
    }
    topAlignContent() {
      this.alignment = 'leading';
      return this;
    }
    bottomAlignContent() {
      this.alignment = 'trailing';
      return this;
    }
    __node() {
      const node = Object.assign(
        {
          kind: 'stack',
          layout: this.layout,
          children: this.children.map(function (child) {
            return child.__node();
          }),
        },
        this.__style()
      );
      node.spacing = Number(this.spacing) || 0;
      if (this.alignment !== undefined) {
        node.alignment = this.alignment;
      }
      return node;
    }
  }

  class ListWidget extends WidgetStack {
    constructor() {
      super();
      this.refreshAfterDate = undefined;
      // Optional precomputed states: [{ date: Date, widget: ListWidget }].
      // WidgetKit renders each entry at its date without waking the extension,
      // which is the only way a lesson boundary can appear exactly on time.
      this.timeline = undefined;
      this.backgroundColor = new Color('#171A21');
      this.padding = 12;
    }
    __node() {
      const node = super.__node();
      node.kind = 'list';
      return node;
    }
    __toSpec() {
      const spec = {
        scriptName: meta.name || 'Script',
        root: this.__node(),
        updatedAt: new Date().toISOString(),
      };
      if (meta.id) {
        spec.scriptID = meta.id;
      }
      const refresh = optionalIso(this.refreshAfterDate);
      if (refresh) {
        spec.refreshAfter = refresh;
      }
      if (Array.isArray(this.timeline) && this.timeline.length) {
        const entries = [];
        for (const entry of this.timeline) {
          if (!entry || !entry.date || !entry.widget) continue;
          if (typeof entry.widget.__node !== 'function') continue;
          const date = optionalIso(entry.date);
          if (!date) continue;
          entries.push({ date: date, root: entry.widget.__node() });
        }
        if (entries.length) {
          entries.sort(function (a, b) {
            return new Date(a.date).getTime() - new Date(b.date).getTime();
          });
          spec.timeline = entries;
        }
      }
      return spec;
    }
  }

  globalThis.ListWidget = ListWidget;
  globalThis.WidgetStack = WidgetStack;
  globalThis.WidgetText = WidgetText;
  globalThis.WidgetImage = WidgetImage;
  globalThis.WidgetSpacer = WidgetSpacer;
  globalThis.WidgetDate = WidgetDate;
  globalThis.Font = Font;
  globalThis.Color = Color;
  globalThis.Size = Size;

  // ---------------------------------------------------------------- Request

  class Request {
    constructor(url) {
      this.url = String(url || '');
      this.method = 'GET';
      this.headers = {};
      this.body = undefined;
      this.timeout = undefined;
      this.params = {};
      this.response = undefined;
    }
    addParameterToUrl(key, value) {
      this.params[String(key)] = value;
      return this;
    }
    addParameter(key, value) {
      this.params[String(key)] = value;
      return this;
    }
    setHeader(key, value) {
      this.headers[String(key)] = String(value);
      return this;
    }
    addHeader(key, value) {
      return this.setHeader(key, value);
    }
    async send() {
      const payload = {
        url: this.url,
        method: this.method,
        headers: this.headers,
        params: this.params,
        timeout: this.timeout,
      };
      if (this.body !== undefined && this.body !== null) {
        if (typeof this.body === 'string') {
          payload.body = this.body;
        } else if (this.body instanceof ArrayBuffer || ArrayBuffer.isView(this.body)) {
          payload.bodyBase64 = btoa(String.fromCharCode.apply(null, new Uint8Array(this.body)));
        } else {
          payload.body = JSON.stringify(this.body);
          if (!this.headers['Content-Type'] && !this.headers['content-type']) {
            this.headers['Content-Type'] = 'application/json';
          }
        }
      }
      const response = await asyncCall('request', 'load', payload);
      this.response = response;
      return response;
    }
    async loadString() {
      const response = await this.send();
      return response.text === undefined ? '' : response.text;
    }
    async loadJSON() {
      const text = await this.loadString();
      return JSON.parse(text);
    }
    async loadImage() {
      const response = await asyncCall('request', 'load', {
        url: this.url,
        method: this.method,
        headers: this.headers,
        params: this.params,
        timeout: this.timeout,
        binary: true,
      });
      this.response = response;
      return {
        base64: response.base64 || '',
        mimeType: response.mimeType || 'image/png',
        dataURL: dataURL(response.base64 || '', response.mimeType || 'image/png'),
      };
    }
    async load() {
      return this.loadString();
    }
    getResponseHeader(name) {
      if (!this.response || !this.response.headers) {
        return null;
      }
      const wanted = String(name).toLowerCase();
      const headers = this.response.headers;
      for (const key of Object.keys(headers)) {
        if (key.toLowerCase() === wanted) {
          return headers[key];
        }
      }
      return null;
    }
  }
  globalThis.Request = Request;

  // ---------------------------------------------------------------- FileManager

  let cachedDocumentsPath;

  function documentsPath() {
    if (cachedDocumentsPath === undefined) {
      cachedDocumentsPath = sync('fm', 'documentsPath', {});
    }
    return cachedDocumentsPath;
  }

  const FileManager = {
    documentsDirectory: documentsPath,
    iCloud: function () {
      // Scriptable X has a single sandbox, so both storage locations
      // resolve to the same manager. This keeps scripts written for
      // Scriptable working without a separate iCloud container.
      return FileManager;
    },
    local: function () {
      return FileManager;
    },
    readString: function (path) {
      return sync('fm', 'readString', { path: path });
    },
    readJSON: function (path) {
      return JSON.parse(FileManager.readString(path));
    },
    writeString: function (path, content) {
      sync('fm', 'writeString', { path: path, content: String(content) });
    },
    writeJSON: function (path, value) {
      FileManager.writeString(path, JSON.stringify(value));
    },
    appendString: function (path, content) {
      sync('fm', 'appendString', { path: path, content: String(content) });
    },
    readData: function (path) {
      return sync('fm', 'readData', { path: path });
    },
    writeData: function (path, base64) {
      sync('fm', 'writeData', { path: path, content: String(base64) });
    },
    fileExists: function (path) {
      return sync('fm', 'exists', { path: path });
    },
    isFileDownloaded: function (path) {
      // Everything in the app sandbox is local.
      return FileManager.fileExists(path);
    },
    isFileStoredIniCloud: function () {
      return false;
    },
    async downloadFileFromiCloud(path) {
      // The sandbox is local; there is nothing to download.
      return;
    },
    isDirectory: function (path) {
      return sync('fm', 'isDirectory', { path: path });
    },
    listDirectory: function (path) {
      const items = sync('fm', 'list', { path: path || '' });
      return items.map(function (item) {
        return item.name;
      });
    },
    listDirectoryDetailed: function (path) {
      return sync('fm', 'list', { path: path || '' });
    },
    remove: function (path) {
      sync('fm', 'remove', { path: path });
    },
    move: function (from, to) {
      sync('fm', 'move', { from: from, to: to });
    },
    copy: function (from, to) {
      sync('fm', 'copy', { from: from, to: to });
    },
    createDirectory: function (path) {
      sync('fm', 'createDirectory', { path: path });
    },
    fileSize: function (path) {
      return sync('fm', 'fileSize', { path: path });
    },
    modificationDate: function (path) {
      const value = sync('fm', 'modificationDate', { path: path });
      return value === null ? null : new Date(value);
    },
    creationDate: function (path) {
      const value = sync('fm', 'creationDate', { path: path });
      return value === null ? null : new Date(value);
    },
    joinPath: function () {
      const docs = String(documentsPath() || '').replace(/^\/+|\/+$/g, '');
      const parts = Array.prototype.slice.call(arguments).map(function (part) {
        return String(part).replace(/^\/+|\/+$/g, '');
      });
      if (docs && parts.length > 0) {
        if (parts[0] === docs) {
          parts[0] = '';
        } else if (parts[0].indexOf(docs + '/') === 0) {
          parts[0] = parts[0].slice(docs.length + 1);
        }
      }
      return parts
        .filter(function (part) {
          return part.length > 0;
        })
        .join('/');
    },
    async downloadFile(url, path) {
      const response = await asyncCall('request', 'download', {
        url: url,
        path: path,
        binary: true,
      });
      return response.path || path;
    },
  };
  globalThis.FileManager = FileManager;

  // ---------------------------------------------------------------- Pasteboard

  const Pasteboard = {
    copy: function (value) {
      sync('pasteboard', 'copy', { value: stringify(value) });
    },
    copyString: function (value) {
      sync('pasteboard', 'copy', { value: String(value) });
    },
    setString: function (value) {
      sync('pasteboard', 'copy', { value: String(value) });
    },
    paste: function () {
      const value = sync('pasteboard', 'paste', {});
      return value === null ? null : value;
    },
    pasteString: function () {
      return Pasteboard.paste();
    },
    copyImage: function (base64) {
      sync('pasteboard', 'copyImage', { image: String(base64) });
    },
    pasteImage: function () {
      const value = sync('pasteboard', 'pasteImage', {});
      return value === null ? null : value;
    },
    clear: function () {
      sync('pasteboard', 'clear', {});
    },
  };
  globalThis.Pasteboard = Pasteboard;

  // ---------------------------------------------------------------- Keychain

  const Keychain = {
    set: function (key, value) {
      sync('keychain', 'set', { key: String(key), value: stringify(value) });
    },
    get: function (key) {
      const value = sync('keychain', 'get', { key: String(key) });
      return value === null ? null : value;
    },
    contains: function (key) {
      return sync('keychain', 'contains', { key: String(key) });
    },
    remove: function (key) {
      sync('keychain', 'remove', { key: String(key) });
    },
    allKeys: function () {
      return sync('keychain', 'allKeys', {});
    },
    removeAll: function () {
      sync('keychain', 'removeAll', {});
    },
  };
  globalThis.Keychain = Keychain;

  // ---------------------------------------------------------------- Device

  const Device = {
    batteryLevel: function () {
      return sync('device', 'batteryLevel', {});
    },
    batteryState: function () {
      return sync('device', 'batteryState', {});
    },
    isCharging: function () {
      return sync('device', 'isCharging', {});
    },
    isFullyCharged: function () {
      return sync('device', 'isFullyCharged', {});
    },
    name: function () {
      return sync('device', 'name', {});
    },
    systemName: function () {
      return sync('device', 'systemName', {});
    },
    systemVersion: function () {
      return sync('device', 'systemVersion', {});
    },
    model: function () {
      return sync('device', 'model', {});
    },
    localizedModel: function () {
      return sync('device', 'localizedModel', {});
    },
    identifier: function () {
      return sync('device', 'identifier', {});
    },
    screenWidth: function () {
      return sync('device', 'screen', {}).width;
    },
    screenHeight: function () {
      return sync('device', 'screen', {}).height;
    },
    screenScale: function () {
      return sync('device', 'screen', {}).scale;
    },
    brightness: function () {
      return sync('device', 'brightness', {});
    },
    isDarkMode: function () {
      return sync('device', 'isDarkMode', {});
    },
    language: function () {
      return sync('device', 'language', {});
    },
    locale: function () {
      return sync('device', 'locale', {});
    },
    timeZone: function () {
      return sync('device', 'timeZone', {});
    },
    info: function () {
      return sync('device', 'deviceInfo', {});
    },
  };
  globalThis.Device = Device;

  // ---------------------------------------------------------------- Notification

  const Notification = {
    async authorizationStatus() {
      return asyncCall('notification', 'authorizationStatus', {});
    },
    async requestAuthorization() {
      return asyncCall('notification', 'requestAuthorization', {});
    },
    async schedule(title, body, seconds, options) {
      if (typeof title === 'object' && title !== null) {
        const options = title;
        return asyncCall('notification', 'schedule', options);
      }
      const payload = Object.assign(
        {
          title: String(title === undefined ? '' : title),
          body: String(body === undefined ? '' : body),
          seconds: seconds === undefined ? 1 : Number(seconds),
        },
        options || {}
      );
      return asyncCall('notification', 'schedule', payload);
    },
    async cancel(identifier) {
      return asyncCall('notification', 'cancel', { id: String(identifier) });
    },
    async cancelAll() {
      return asyncCall('notification', 'cancelAll', {});
    },
    async pending() {
      return asyncCall('notification', 'pending', {});
    },
    async removeDelivered(identifier) {
      return Notification.cancel(identifier);
    },
  };
  globalThis.Notification = Notification;

  // ---------------------------------------------------------------- Location

  async function currentLocation() {
    const location = await asyncCall('location', 'current', {});
    return {
      latitude: location.latitude,
      longitude: location.longitude,
      altitude: location.altitude,
      horizontalAccuracy: location.horizontalAccuracy,
      verticalAccuracy: location.verticalAccuracy,
      speed: location.speed,
      course: location.course,
      timestamp: new Date(location.timestamp),
      coordinate: location.coordinate,
    };
  }

  const Location = {
    current: currentLocation,
    getLocation: currentLocation,
    async reverseGeocode(location) {
      const latitude = location && location.latitude !== undefined
        ? location.latitude
        : location && location.coordinate
        ? location.coordinate.latitude
        : location;
      const longitude = location && location.longitude !== undefined
        ? location.longitude
        : location && location.coordinate
        ? location.coordinate.longitude
        : undefined;
      if (latitude === undefined || longitude === undefined) {
        throw new Error('reverseGeocode() needs latitude and longitude.');
      }
      return asyncCall('location', 'reverse', {
        latitude: Number(latitude),
        longitude: Number(longitude),
      });
    },
  };
  globalThis.Location = Location;

  // ---------------------------------------------------------------- Calendar

  const Calendar = {
    async calendars() {
      return asyncCall('calendar', 'calendars', {});
    },
    async defaultCalendar() {
      return asyncCall('calendar', 'defaultCalendar', {});
    },
    async events(startDate, endDate) {
      const payload = {};
      if (startDate instanceof Date) {
        payload.startDate = startDate.toISOString();
      } else if (typeof startDate === 'string' || typeof startDate === 'number') {
        payload.startDate = new Date(startDate).toISOString();
      }
      if (endDate instanceof Date) {
        payload.endDate = endDate.toISOString();
      } else if (typeof endDate === 'string' || typeof endDate === 'number') {
        payload.endDate = new Date(endDate).toISOString();
      }
      const events = await asyncCall('calendar', 'events', payload);
      return events.map(function (event) {
        event.startDate = new Date(event.startDate);
        event.endDate = new Date(event.endDate);
        return event;
      });
    },
    async eventsInRange(startDate, endDate) {
      return Calendar.events(startDate, endDate);
    },
    async today() {
      const start = new Date();
      start.setHours(0, 0, 0, 0);
      const end = new Date(start.getTime() + 24 * 60 * 60 * 1000);
      return Calendar.events(start, end);
    },
    async createEvent(title, startDate, endDate, options) {
      let payload;
      if (typeof title === 'object' && title !== null) {
        payload = Object.assign({}, title);
      } else {
        payload = Object.assign(
          {
            title: String(title === undefined ? '' : title),
            startDate: optionalIso(startDate),
            endDate: optionalIso(endDate),
          },
          options || {}
        );
      }
      const event = await asyncCall('calendar', 'createEvent', payload);
      event.startDate = new Date(event.startDate);
      event.endDate = new Date(event.endDate);
      return event;
    },
    async removeEvent(identifier) {
      return asyncCall('calendar', 'removeEvent', {
        id: typeof identifier === 'object' ? identifier.id : String(identifier),
      });
    },
  };
  globalThis.Calendar = Calendar;

  // ---------------------------------------------------------------- Reminders

  const Reminders = {
    async calendars() {
      return asyncCall('reminders', 'calendars', {});
    },
    async reminders(options) {
      const payload = Object.assign({ includeCompleted: false }, options || {});
      const reminders = await asyncCall('reminders', 'reminders', payload);
      return reminders.map(function (reminder) {
        if (reminder.dueDate) {
          reminder.dueDate = new Date(reminder.dueDate);
        }
        return reminder;
      });
    },
    async all(options) {
      return Reminders.reminders(Object.assign({ includeCompleted: true }, options || {}));
    },
    async createReminder(title, dueDate, options) {
      let payload;
      if (typeof title === 'object' && title !== null) {
        payload = Object.assign({}, title);
      } else {
        payload = Object.assign(
          {
            title: String(title === undefined ? '' : title),
            dueDate: optionalIso(dueDate),
          },
          options || {}
        );
      }
      const reminder = await asyncCall('reminders', 'createReminder', payload);
      if (reminder.dueDate) {
        reminder.dueDate = new Date(reminder.dueDate);
      }
      return reminder;
    },
    async complete(identifier, completed) {
      const id = typeof identifier === 'object' ? identifier.id : String(identifier);
      return asyncCall('reminders', 'complete', {
        id: id,
        completed: completed === undefined ? true : !!completed,
      });
    },
    async remove(identifier) {
      return asyncCall('reminders', 'remove', {
        id: typeof identifier === 'object' ? identifier.id : String(identifier),
      });
    },
  };
  globalThis.Reminders = Reminders;

  // ---------------------------------------------------------------- Photos

  const Photos = {
    async pick() {
      const value = await asyncCall('photos', 'pick', {});
      if (!value) {
        return null;
      }
      value.dataURL = dataURL(value.base64, 'image/png');
      return value;
    },
    async save(image) {
      let payload;
      if (typeof image === 'string') {
        payload = { image: image };
      } else if (image && image.base64) {
        payload = { image: image.base64 };
      } else if (image && image.path) {
        payload = { path: image.path };
      } else {
        throw new Error('Photos.save() needs an image, a Base64 string or a path.');
      }
      return asyncCall('photos', 'save', payload);
    },
    async latest() {
      const value = await asyncCall('photos', 'latest', {});
      if (!value) {
        return null;
      }
      value.dataURL = dataURL(value.base64, 'image/png');
      return value;
    },
    async count() {
      return asyncCall('photos', 'count', {});
    },
  };
  globalThis.Photos = Photos;

  // ---------------------------------------------------------------- misc

  globalThis.device = Device;
  globalThis.fileManager = FileManager;

  globalThis.$ = function (value) {
    return value;
  };
})();
