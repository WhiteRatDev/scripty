#!/usr/bin/env node
/**
 * Lightweight Swift source sanity checker.
 *
 * This is not a compiler. It catches the mistakes a compiler would otherwise
 * charge a full macOS/iOS build to discover:
 *
 *  - unbalanced (), [] and {} after comments and strings are removed
 *  - unbalanced #if / #elseif / #else / #endif
 *  - Unicode replacement characters (broken Windows writes)
 *  - files that do not end with a newline
 *
 * It also parses Shared/prelude.js with Node's VM so a syntax error in the
 * JavaScript API surface fails in seconds instead of inside Xcode.
 */

import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const root = path.resolve(__dirname, "..");
const skip = new Set([
  ".git",
  "build",
  "DerivedData",
  ".build",
  ".swiftpm",
  "node_modules",
  "ScriptableX.xcodeproj",
]);

const swiftFiles = [];
const jsFiles = [];

function walk(directory) {
  for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
    if (entry.name.startsWith(".") && entry.name !== ".github") continue;
    if (skip.has(entry.name)) continue;
    const full = path.join(directory, entry.name);
    if (entry.isDirectory()) {
      walk(full);
    } else if (entry.isFile()) {
      if (full.endsWith(".swift")) swiftFiles.push(full);
      if (full.endsWith(".js")) jsFiles.push(full);
    }
  }
}

walk(root);

const problems = [];
const warnings = [];

function relative(file) {
  return path.relative(root, file).split(path.sep).join("/");
}

function lineAt(text, index) {
  return text.slice(0, index).split("\n").length;
}

/**
 * Replace comments and string literals with spaces while keeping newlines, so
 * bracket positions and line numbers stay meaningful.
 */
function stripSwift(text, name) {
  const output = Array.from(text);
  let index = 0;

  function blank(start, end) {
    for (let i = start; i < end && i < output.length; i += 1) {
      if (output[i] !== "\n" && output[i] !== "\r") output[i] = " ";
    }
  }

  function rawStringStart(position) {
    let cursor = position;
    let hashes = 0;
    while (text[cursor] === "#") {
      hashes += 1;
      cursor += 1;
    }
    if (text[cursor] !== '"') return null;
    if (hashes === 0) return null;
    let quotes = 0;
    while (text[cursor + quotes] === '"') quotes += 1;
    if (quotes > 3) quotes = 3;
    return { hashes, quotes, contentStart: cursor + quotes };
  }

  while (index < text.length) {
    if (text.startsWith("//", index)) {
      const end = text.indexOf("\n", index);
      const stop = end === -1 ? text.length : end;
      blank(index, stop);
      index = stop;
      continue;
    }
    if (text.startsWith("/*", index)) {
      let depth = 0;
      let cursor = index;
      while (cursor < text.length) {
        if (text.startsWith("/*", cursor)) {
          depth += 1;
          cursor += 2;
        } else if (text.startsWith("*/", cursor)) {
          depth -= 1;
          cursor += 2;
          if (depth === 0) break;
        } else {
          cursor += 1;
        }
      }
      blank(index, cursor);
      index = cursor;
      continue;
    }

    const raw = rawStringStart(index);
    if (raw) {
      const terminator = '"'.repeat(raw.quotes) + "#".repeat(raw.hashes);
      const end = text.indexOf(terminator, raw.contentStart);
      const stop = end === -1 ? text.length : end + terminator.length;
      if (end === -1) {
        problems.push(`${name} has an unterminated raw string`);
      }
      blank(index, stop);
      index = stop;
      continue;
    }

    if (text[index] === '"') {
      const triple = text.startsWith('"""', index);
      const terminator = triple ? '"""' : '"';
      let cursor = index + terminator.length;
      let escaped = false;
      while (cursor < text.length) {
        const char = text[cursor];
        if (!triple && escaped) {
          escaped = false;
          cursor += 1;
          continue;
        }
        if (!triple && char === "\\") {
          escaped = true;
          cursor += 1;
          continue;
        }
        if (text.startsWith(terminator, cursor)) {
          cursor += terminator.length;
          break;
        }
        cursor += 1;
      }
      blank(index, cursor);
      index = cursor;
      continue;
    }

    index += 1;
  }

  return output.join("");
}

const pairs = { ")": "(", "]": "[", "}": "{" };
const openers = new Set(["(", "[", "{"]);

for (const file of swiftFiles) {
  const name = relative(file);
  const text = fs.readFileSync(file, "utf8");
  if (text.includes("\uFFFD")) {
    problems.push(`${name} contains U+FFFD (a corrupted character)`);
  }
  if (!text.endsWith("\n")) {
    warnings.push(`${name} does not end with a newline`);
  }

  const stripped = stripSwift(text, name);
  const stack = [];
  for (let i = 0; i < stripped.length; i += 1) {
    const char = stripped[i];
    if (openers.has(char)) {
      stack.push({ char, index: i });
    } else if (pairs[char]) {
      const top = stack.pop();
      if (!top || top.char !== pairs[char]) {
        problems.push(`${name}:${lineAt(stripped, i)} has an unmatched '${char}'`);
        break;
      }
    }
  }
  if (stack.length > 0) {
    const top = stack[stack.length - 1];
    problems.push(`${name}:${lineAt(stripped, top.index)} has an unclosed '${top.char}'`);
  }

  const directives = [];
  const directivePattern = /^[ \t]*#(if|elseif|else|endif)\b/gm;
  let match;
  while ((match = directivePattern.exec(stripped)) !== null) {
    directives.push({ kind: match[1], index: match.index });
  }
  let depth = 0;
  for (const directive of directives) {
    if (directive.kind === "if") {
      depth += 1;
    } else if (directive.kind === "endif") {
      depth -= 1;
      if (depth < 0) {
        problems.push(`${name}:${lineAt(stripped, directive.index)} has #endif without #if`);
        depth = 0;
      }
    } else if (depth === 0) {
      problems.push(`${name}:${lineAt(stripped, directive.index)} has #${directive.kind} outside #if`);
    }
  }
  if (depth !== 0) {
    problems.push(`${name} has ${depth} unterminated #if block(s)`);
  }

  // iOS 17-only widget APIs must at least mention an availability check in the
  // same file. The real compiler enforces the exact placement.
  if (
    /AppIntentConfiguration|containerBackground\(for: \.widget\)|WidgetConfigurationIntent/.test(text) &&
    !/#available\(iOS(ApplicationExtension)? 17|@available\(iOS(ApplicationExtension)? 17/.test(text)
  ) {
    warnings.push(`${name} uses an iOS 17 API without an obvious availability guard`);
  }
}

let prelude = null;
for (const file of jsFiles) {
  const name = relative(file);
  const source = fs.readFileSync(file, "utf8");
  try {
    new vm.Script(source, { filename: name });
    if (name === "Shared/prelude.js") prelude = source;
  } catch (error) {
    problems.push(`${name} is not valid JavaScript: ${error.message}`);
  }
}

if (!prelude) {
  problems.push("Shared/prelude.js is missing");
} else {
  const required = [
    "ListWidget",
    "WidgetStack",
    "WidgetText",
    "WidgetImage",
    "WidgetSpacer",
    "WidgetDate",
    "Request",
    "FileManager",
    "Pasteboard",
    "Keychain",
    "Device",
    "Notification",
    "Location",
    "Calendar",
    "Reminders",
    "Photos",
    "btoa",
    "atob",
  ];
  for (const symbol of required) {
    if (!new RegExp(`\\b${symbol}\\b`).test(prelude)) {
      problems.push(`Shared/prelude.js does not define ${symbol}`);
    }
  }
}

for (const warning of warnings) console.warn(`warning: ${warning}`);
for (const problem of problems) console.error(`error: ${problem}`);

if (problems.length > 0) {
  console.error(`\n${problems.length} problem(s) across ${swiftFiles.length} Swift file(s)`);
  process.exit(1);
}
console.log(
  `Swift/JavaScript syntax checks passed: ${swiftFiles.length} Swift file(s), ${jsFiles.length} JavaScript file(s), ${warnings.length} warning(s)`
);
