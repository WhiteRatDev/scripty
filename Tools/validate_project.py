#!/usr/bin/env python3
"""Validate the generated Xcode project without Xcode.

This is deliberately dependency free so it can run on Linux, Windows and macOS.
It checks the invariants that are easy to break when files are moved:

* every file reference points at a file that exists
* every build file references a known file or product
* every source file in a target directory is in that target's Sources phase
* every JS/resource needed by a target is in its Resources phase
* the shared scheme references real target ids
* Info.plist, entitlements and the deployment target agree with the docs

Run it after ``python Tools/generate_xcodeproj.py``.
"""

from __future__ import annotations

import json
import plistlib
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJECT_DIR = ROOT / "ScriptableX.xcodeproj"
PBXPROJ = PROJECT_DIR / "project.pbxproj"
SCHEME = PROJECT_DIR / "xcshareddata" / "xcschemes" / "ScriptableX.xcscheme"

TARGET_DIRS = {
    "ScriptableXCore": "ScriptableXCore",
    "ScriptableX": "ScriptableX",
    "ScriptWidgetExtension": "WidgetExtension",
    "ScriptableXCoreTests": "Tests",
}

SKIP_DIRS = {".git", "build", "DerivedData", ".build", ".swiftpm", "node_modules"}

errors: list[str] = []
warnings: list[str] = []


def fail(message: str) -> None:
    errors.append(message)


def warn(message: str) -> None:
    warnings.append(message)


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def strip_comments(text: str) -> str:
    """Remove /* ... */ comments while leaving string literals alone."""
    out: list[str] = []
    index = 0
    in_string = False
    escaped = False
    while index < len(text):
        if in_string:
            char = text[index]
            out.append(char)
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                in_string = False
            index += 1
            continue
        if text.startswith("/*", index):
            end = text.find("*/", index + 2)
            if end == -1:
                break
            index = end + 2
            continue
        if text.startswith("//", index):
            end = text.find("\n", index)
            if end == -1:
                break
            index = end
            continue
        if text[index] == '"':
            in_string = True
        out.append(text[index])
        index += 1
    return "".join(out)


def check_unquoted_tokens(text: str) -> None:
    """Reject unquoted values that Xcode's plist parser cannot read.

    Xcode opens ``project.pbxproj`` with an old-style plist parser whose
    unquoted alphabet is limited. A value such as ``gnu++20`` written without
    quotes makes the whole project unreadable with "Unable to read project".
    """
    allowed = re.compile(r"^[A-Za-z0-9_$/:.\-]+$")
    body = strip_comments(text)
    for number, line in enumerate(body.splitlines(), start=1):
        match = re.match(r"^\s*([A-Za-z0-9_]+)\s*=\s*(.*?)\s*;$", line)
        if not match:
            continue
        value = match.group(2)
        if not value or value[0] in '"{(':
            continue
        if not allowed.match(value):
            fail(
                f"project.pbxproj line {number}: {match.group(1)} is unquoted "
                f"but contains characters Xcode rejects: {value!r}"
            )


def match_brace(text: str, start: int) -> int:
    """Return the index of the brace matching text[start] (which is '{')."""
    depth = 0
    in_string = False
    escaped = False
    index = start
    while index < len(text):
        char = text[index]
        if in_string:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                in_string = False
        elif char == '"':
            in_string = True
        elif char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return index
        index += 1
    return -1


def parse_objects(text: str) -> dict[str, dict[str, object]]:
    objects: dict[str, dict[str, object]] = {}
    body = strip_comments(text)
    for match in re.finditer(r"(?m)^\t\t([0-9A-F]{24})\s*= \{", body):
        object_id = match.group(1)
        open_index = body.find("{", match.start())
        close_index = match_brace(body, open_index)
        if close_index == -1:
            fail(f"Unbalanced object {object_id}")
            continue
        raw = body[open_index + 1 : close_index]
        isa_match = re.search(r"isa = ([A-Za-z]+);", raw)
        if not isa_match:
            continue
        objects[object_id] = {"isa": isa_match.group(1), "raw": raw}
    return objects


def ids_in(raw: str) -> list[str]:
    return re.findall(r"\b([0-9A-F]{24})\b", raw)


def first_match(pattern: str, raw: str, default: str = "") -> str:
    match = re.search(pattern, raw, re.S)
    return match.group(1) if match else default


def collect_group_files(
    groups: dict[str, dict[str, object]],
    group_id: str,
    seen: set[str],
) -> set[str]:
    files: set[str] = set()
    if group_id in seen:
        return files
    seen.add(group_id)
    group = groups.get(group_id)
    if not group:
        fail(f"Group {group_id} is referenced but missing")
        return files
    children = first_match(r"children = \((.*?)\);", group["raw"], "")
    for child_id in ids_in(children):
        if child_id in groups:
            files |= collect_group_files(groups, child_id, seen)
        else:
            files.add(child_id)
    return files


def main() -> int:
    if not PBXPROJ.exists():
        fail("ScriptableX.xcodeproj/project.pbxproj is missing; run Tools/generate_xcodeproj.py")
        return report()

    text = read(PBXPROJ)
    check_unquoted_tokens(text)
    objects = parse_objects(text)

    file_refs = {i: o for i, o in objects.items() if o["isa"] == "PBXFileReference"}
    build_files = {i: o for i, o in objects.items() if o["isa"] == "PBXBuildFile"}
    groups = {i: o for i, o in objects.items() if o["isa"] == "PBXGroup"}
    phases = {i: o for i, o in objects.items() if o["isa"].endswith("BuildPhase")}
    targets = {i: o for i, o in objects.items() if o["isa"] == "PBXNativeTarget"}

    # ---- file references -------------------------------------------------
    for object_id, ref in file_refs.items():
        raw = ref["raw"]
        if "BUILT_PRODUCTS_DIR" in raw:
            continue
        path = first_match(r'path = ("[^"]*"|[^;]+);', raw)
        if not path:
            fail(f"File reference {object_id} has no path")
            continue
        if path.startswith('"'):
            path = path[1:-1]
        elif path == "''":
            path = ""
        candidate = ROOT / path
        if not candidate.exists():
            fail(f"File reference points at a missing file: {path}")

    # ---- build files -----------------------------------------------------
    for object_id, build in build_files.items():
        raw = build["raw"]
        file_ref = first_match(r"fileRef = ([0-9A-F]{24})", raw)
        product_ref = first_match(r"productRef = ([0-9A-F]{24})", raw)
        if file_ref and file_ref not in file_refs:
            fail(f"Build file {object_id} references unknown file {file_ref}")
        if product_ref and product_ref not in file_refs and product_ref not in {
            i for i, o in objects.items() if o["isa"] == "XCSwiftPackageProductDependency"
        }:
            fail(f"Build file {object_id} references unknown product {product_ref}")
        if not file_ref and not product_ref:
            fail(f"Build file {object_id} has neither fileRef nor productRef")

    # ---- groups ----------------------------------------------------------
    project = next((o for o in objects.values() if o["isa"] == "PBXProject"), None)
    if project is None:
        fail("No PBXProject object")
    else:
        main_group = first_match(r"mainGroup = ([0-9A-F]{24})", project["raw"])
        file_ids = set(file_refs)
        reached = collect_group_files(groups, main_group, set())
        missing = file_ids - reached
        if missing:
            fail(f"{len(missing)} file reference(s) are not reachable from the main group")

    # ---- target build phases --------------------------------------------
    phase_outputs: dict[str, tuple[str, set[str]]] = {}
    for object_id, phase in phases.items():
        raw = phase["raw"]
        files = set(ids_in(first_match(r"files = \((.*?)\);", raw)))
        phase_outputs[object_id] = (phase["isa"], files)

    expected_swift = {
        name: {
            path.relative_to(ROOT).as_posix()
            for path in (ROOT / directory).rglob("*.swift")
            if not any(part in SKIP_DIRS for part in path.parts)
        }
        for name, directory in TARGET_DIRS.items()
    }

    target_names: set[str] = set()
    for object_id, target in targets.items():
        raw = target["raw"]
        name = first_match(r"(?m)^\s*name = ([^;]+);", raw)
        if name.startswith('"'):
            name = name[1:-1]
        target_names.add(name)
        phases_ids = ids_in(first_match(r"buildPhases = \((.*?)\);", raw))
        sources: set[str] = set()
        resources: set[str] = set()
        for phase_id in phases_ids:
            phase = phases.get(phase_id)
            if phase is None:
                fail(f"Target {name} references missing build phase {phase_id}")
                continue
            files = set(ids_in(first_match(r"files = \((.*?)\);", phase["raw"])))
            for build_id in files:
                build = build_files.get(build_id)
                if build is None:
                    fail(f"Phase in {name} references missing build file {build_id}")
                    continue
                ref_id = first_match(r"fileRef = ([0-9A-F]{24})", build["raw"])
                ref = file_refs.get(ref_id)
                if ref is None:
                    continue
                path = first_match(r'path = ("[^"]*"|[^;]+);', ref["raw"])
                if path.startswith('"'):
                    path = path[1:-1]
                if phase["isa"] == "PBXSourcesBuildPhase":
                    sources.add(path)
                elif phase["isa"] == "PBXResourcesBuildPhase":
                    resources.add(path)

        if name in expected_swift:
            missing_sources = expected_swift[name] - sources
            if missing_sources:
                for path in sorted(missing_sources):
                    fail(f"{name} does not compile {path}")

        if name in {"ScriptableX", "ScriptWidgetExtension", "ScriptableXCoreTests"}:
            if "Shared/prelude.js" not in resources:
                fail(f"{name} does not bundle Shared/prelude.js")
        if name == "ScriptableX":
            if "ScriptableX/Resources/Assets.xcassets" not in resources:
                fail("ScriptableX does not bundle Assets.xcassets")

    if target_names != set(TARGET_DIRS):
        fail(f"Targets are {sorted(target_names)}, expected {sorted(TARGET_DIRS)}")

    # ---- scheme ----------------------------------------------------------
    if not SCHEME.exists():
        fail("Shared scheme is missing")
    else:
        try:
            scheme = ET.parse(SCHEME).getroot()
            blueprint_ids = {
                element.get("BlueprintIdentifier")
                for element in scheme.iter("BuildableReference")
                if element.get("BlueprintIdentifier")
            }
            unknown = blueprint_ids - set(targets)
            if unknown:
                fail(f"Scheme references unknown targets: {sorted(unknown)}")
            testables = scheme.findall(".//TestableReference")
            if not testables:
                fail("Scheme has no testables")
        except ET.ParseError as error:
            fail(f"Scheme is not valid XML: {error}")

    # ---- plist, entitlements, config ------------------------------------
    app_plist_path = ROOT / "ScriptableX/Resources/Info.plist"
    widget_plist_path = ROOT / "WidgetExtension/Resources/Info.plist"
    for path in (app_plist_path, widget_plist_path):
        try:
            with path.open("rb") as handle:
                plistlib.load(handle)
        except Exception as error:  # noqa: BLE001 - report every parse failure
            fail(f"{path.relative_to(ROOT)} is not a valid plist: {error}")

    app_plist = plistlib.load(app_plist_path.open("rb"))
    schemes = [
        item
        for group in app_plist.get("CFBundleURLTypes", [])
        for item in group.get("CFBundleURLSchemes", [])
    ]
    if "scriptablex" not in schemes:
        fail("The app Info.plist does not register the scriptablex:// scheme")

    widget_plist = plistlib.load(widget_plist_path.open("rb"))
    extension = widget_plist.get("NSExtension", {})
    if extension.get("NSExtensionPointIdentifier") != "com.apple.widgetkit-extension":
        fail("Widget Info.plist does not declare the WidgetKit extension point")
    if "NSExtensionPrincipalClass" in extension:
        warn("Widget target declares NSExtensionPrincipalClass; WidgetKit @main usually omits it")

    group_values: dict[str, set[str]] = {}
    for name in ("ScriptableX.entitlements", "Widget.entitlements"):
        path = None
        for candidate in (
            ROOT / "ScriptableX/Resources" / name,
            ROOT / "WidgetExtension/Resources" / name,
        ):
            if candidate.exists():
                path = candidate
                break
        if path is None:
            continue
        try:
            with path.open("rb") as handle:
                data = plistlib.load(handle)
            group_values[name] = set(data.get("com.apple.security.application-groups", []))
        except Exception as error:  # noqa: BLE001
            fail(f"{path.relative_to(ROOT)} is not a valid entitlements plist: {error}")
    if len(group_values) == 2 and group_values["ScriptableX.entitlements"] != group_values[
        "Widget.entitlements"
    ]:
        fail("App and widget entitlements use different App Groups")

    base_config = (ROOT / "Config/Base.xcconfig").read_text(encoding="utf-8")
    if "IPHONEOS_DEPLOYMENT_TARGET = 16.0" not in base_config:
        fail("Config/Base.xcconfig must keep IPHONEOS_DEPLOYMENT_TARGET = 16.0")

    # ---- JavaScript surface ---------------------------------------------
    prelude = (ROOT / "Shared/prelude.js").read_text(encoding="utf-8")
    for symbol in (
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
    ):
        if f"globalThis.{symbol}" not in prelude and re.search(
            rf"\b(?:class|function|const)\s+{symbol}\b", prelude
        ) is None:
            fail(f"prelude.js does not expose {symbol}")

    return report()


def report() -> int:
    for message in warnings:
        print(f"warning: {message}")
    for message in errors:
        print(f"error: {message}")
    if errors:
        print(f"\n{len(errors)} validation error(s)")
        return 1
    print(f"Project validation passed ({len(warnings)} warning(s))")
    return 0


if __name__ == "__main__":
    sys.exit(main())
