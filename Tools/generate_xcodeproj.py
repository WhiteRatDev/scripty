#!/usr/bin/env python3
"""Generate ScriptableX.xcodeproj from the repository layout.

The repository is the source of truth. Run this after adding or removing files:

    python Tools/generate_xcodeproj.py

The generator is deterministic: every UUID is derived from a stable key, so
regenerating the project does not reshuffle the project file.
"""

from __future__ import annotations

import hashlib
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJECT_NAME = "ScriptableX"
PROJECT_DIR = ROOT / f"{PROJECT_NAME}.xcodeproj"
OBJECT_VERSION = "56"
COMPATIBILITY = "Xcode 14.0"

PACKAGES = {
    "Runestone": {
        "url": "https://github.com/simonbs/Runestone",
        "version": "0.5.2",
        "product": "Runestone",
    },
    "TreeSitterJavaScript": {
        "url": "https://github.com/simonbs/TreeSitterLanguages",
        "version": "0.1.10",
        "product": "TreeSitterJavaScriptRunestone",
    },
}

TARGETS = [
    {
        "name": "ScriptableXCore",
        "product": "ScriptableXCore",
        "type": "framework",
        "dir": "ScriptableXCore",
        "xcconfig": "Core.xcconfig",
        "deps": [],
        "link": [],
        "packages": [],
        "embed": [],
        "extra_resources": [],
    },
    {
        "name": "ScriptableX",
        "product": "ScriptableX",
        "type": "application",
        "dir": "ScriptableX",
        "xcconfig": "App.xcconfig",
        "deps": ["ScriptableXCore", "ScriptWidgetExtension"],
        "link": ["ScriptableXCore"],
        "packages": ["Runestone", "TreeSitterJavaScript"],
        "embed": ["ScriptWidgetExtension"],
        "extra_resources": ["Shared/prelude.js"],
    },
    {
        "name": "ScriptWidgetExtension",
        "product": "ScriptWidgetExtension",
        "type": "app-extension",
        "dir": "WidgetExtension",
        "xcconfig": "Widget.xcconfig",
        "deps": ["ScriptableXCore"],
        "link": ["ScriptableXCore"],
        "packages": [],
        "embed": [],
        "extra_resources": ["Shared/prelude.js"],
    },
    {
        "name": "ScriptableXCoreTests",
        "product": "ScriptableXCoreTests",
        "type": "unit-test",
        "dir": "Tests",
        "xcconfig": "Tests.xcconfig",
        "deps": ["ScriptableXCore", "ScriptableX"],
        "link": ["ScriptableXCore"],
        "packages": [],
        "embed": [],
        "extra_resources": ["Shared/prelude.js"],
    },
]

PRODUCT_TYPES = {
    "application": "com.apple.product-type.application",
    "framework": "com.apple.product-type.framework",
    "app-extension": "com.apple.product-type.app-extension",
    "unit-test": "com.apple.product-type.bundle.unit-test",
}

PRODUCT_FILE_TYPES = {
    "application": ("wrapper.application", ".app"),
    "framework": ("wrapper.framework", ".framework"),
    "app-extension": ("wrapper.app-extension", ".appex"),
    "unit-test": ("wrapper.cfbundle", ".xctest"),
}

FILE_TYPES = {
    ".swift": "sourcecode.swift",
    ".js": "sourcecode.javascript",
    ".mjs": "sourcecode.javascript",
    ".json": "text.json",
    ".plist": "text.plist.xml",
    ".entitlements": "text.plist.entitlements",
    ".xcassets": "folder.assetcatalog",
    ".xcconfig": "text.xcconfig",
    ".md": "net.daringfireball.markdown",
    ".yml": "text.yaml",
    ".yaml": "text.yaml",
    ".py": "text.script.python",
    ".sh": "text.script.sh",
    ".pbxproj": "text.pbxproject",
    ".xcscheme": "text.xml",
    ".xcprivacy": "text.xml",
}

SOURCE_EXTENSIONS = {".swift", ".m", ".mm", ".c"}
RESOURCE_EXTENSIONS = {".xcassets", ".js", ".json", ".xcprivacy"}
SKIP_DIR_NAMES = {
    ".git",
    "node_modules",
    "__pycache__",
    "build",
    "DerivedData",
    f"{PROJECT_NAME}.xcodeproj",
    ".build",
    ".swiftpm",
    "out",
}
ROOT_FILES = [
    "README.md",
    "ARCHITECTURE.md",
    "API_REFERENCE.md",
    "BUILD.md",
    "CHANGELOG.md",
    "ROADMAP.md",
    "LIMITATIONS.md",
    "LICENSE",
]


def uid(*parts: str) -> str:
    return hashlib.md5("|".join(parts).encode("utf-8")).hexdigest()[:24].upper()


# Characters Xcode's old-style plist parser accepts in an unquoted token.
# Anything else (for example the `+` in `gnu++20`) must be quoted or the
# project is reported as damaged and cannot be opened.
UNQUOTED_OK = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_./]*")


def q(value: str) -> str:
    if value == "":
        return '""'
    if UNQUOTED_OK.fullmatch(value) and not value.startswith("//"):
        return value
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def file_type(path: str) -> str:
    return FILE_TYPES.get(Path(path).suffix.lower(), "text")


def walk_target(target: dict) -> list[str]:
    base = ROOT / target["dir"]
    files: list[str] = []
    if base.exists():
        for dirpath, dirnames, filenames in os.walk(base):
            current = Path(dirpath)
            for name in sorted(dirnames):
                if name.endswith(".xcassets"):
                    files.append((current / name).relative_to(ROOT).as_posix())
            dirnames[:] = sorted(
                name
                for name in dirnames
                if name not in SKIP_DIR_NAMES and not name.endswith(".xcassets")
            )
            for name in sorted(filenames):
                if name == ".DS_Store":
                    continue
                files.append((current / name).relative_to(ROOT).as_posix())
    files.extend(target.get("extra_resources", []))
    seen: set[str] = set()
    unique = []
    for rel in files:
        if rel not in seen:
            seen.add(rel)
            unique.append(rel)
    return sorted(unique)


def project_files() -> list[str]:
    files: set[str] = set()
    for target in TARGETS:
        files.update(walk_target(target))
    for rel in ROOT_FILES:
        if (ROOT / rel).exists():
            files.add(rel)
    for folder in ("Config", "Docs", "Tools", "Shared"):
        base = ROOT / folder
        if base.exists():
            for path in sorted(base.rglob("*")):
                if not path.is_file() or path.name == ".DS_Store":
                    continue
                relative = path.relative_to(ROOT)
                if any(part in SKIP_DIR_NAMES for part in relative.parts):
                    continue
                if path.suffix in {".pyc", ".pyo"}:
                    continue
                files.add(relative.as_posix())
    return sorted(files)


class Group:
    def __init__(self, name: str, path: str) -> None:
        self.name = name
        self.path = path
        self.children: dict[str, Group] = {}
        self.files: list[str] = []

    def subgroup(self, name: str) -> "Group":
        if name not in self.children:
            self.children[name] = Group(name, name)
        return self.children[name]


def build_group_tree(files: list[str]) -> Group:
    root = Group("", "")
    for rel in files:
        parts = rel.split("/")
        group = root
        for part in parts[:-1]:
            group = group.subgroup(part)
        group.files.append(rel)
    return root


class Project:
    def __init__(self) -> None:
        self.files = project_files()
        self.groups = build_group_tree(self.files)
        self.file_refs: dict[str, str] = {}
        self.build_files: dict[tuple[str, str], str] = {}
        self.target_ids = {t["name"]: uid("target", t["name"]) for t in TARGETS}
        self.product_refs: dict[str, str] = {}
        self.project_id = uid("project", PROJECT_NAME)
        self.main_group_id = uid("group", "<root>")
        self.products_group_id = uid("group", "Products")
        self.config_refs = {
            p.name: uid("fileref", p.relative_to(ROOT).as_posix())
            for p in (ROOT / "Config").glob("*.xcconfig")
        }
        for target in TARGETS:
            self.product_refs[target["name"]] = uid("productref", target["name"])

    def file_ref(self, rel: str) -> str:
        if rel not in self.file_refs:
            self.file_refs[rel] = uid("fileref", rel)
        return self.file_refs[rel]

    def build_file(self, target_name: str, rel: str) -> str:
        key = (target_name, rel)
        if key not in self.build_files:
            self.build_files[key] = uid("buildfile", target_name, rel)
        return self.build_files[key]

    def sources(self, target: dict) -> list[str]:
        return [
            rel
            for rel in walk_target(target)
            if Path(rel).suffix.lower() in SOURCE_EXTENSIONS
        ]

    def resources(self, target: dict) -> list[str]:
        return [
            rel
            for rel in walk_target(target)
            if Path(rel).suffix.lower() in RESOURCE_EXTENSIONS
            and Path(rel).name != "Info.plist"
        ]

    # ------------------------------------------------------------------ emit

    def emit(self) -> str:
        lines: list[str] = []
        add = lines.append
        add("// !$*UTF8*$!")
        add("{")
        add("\tarchiveVersion = 1;")
        add("\tclasses = {")
        add("\t};")
        add(f"\tobjectVersion = {OBJECT_VERSION};")
        add("\tobjects = {")

        self.emit_build_files(add)
        self.emit_file_references(add)
        self.emit_groups(add)
        self.emit_build_phases(add)
        self.emit_targets(add)
        self.emit_project(add)
        self.emit_target_dependencies(add)
        self.emit_configurations(add)
        self.emit_package_sections(add)

        add("\t};")
        add(f"\trootObject = {self.project_id} /* Project object */;")
        add("}")
        add("")
        return "\n".join(lines)

    def all_build_files(self) -> list[tuple[str, str, str]]:
        """(uuid, body, comment) for every PBXBuildFile in the project."""
        entries: list[tuple[str, str, str]] = []
        for target in TARGETS:
            for rel in self.sources(target):
                entries.append(
                    (
                        self.build_file(target["name"], rel),
                        f"fileRef = {self.file_ref(rel)}",
                        f"{Path(rel).name} in Sources",
                    )
                )
            for rel in self.resources(target):
                entries.append(
                    (
                        self.build_file(target["name"], rel),
                        f"fileRef = {self.file_ref(rel)}",
                        f"{Path(rel).name} in Resources",
                    )
                )
            for dep in target["link"]:
                entries.append(
                    (
                        uid("linkfile", target["name"], dep),
                        f"fileRef = {self.product_refs[dep]}",
                        f"{dep} in Frameworks",
                    )
                )
            for package_key in target["packages"]:
                product = PACKAGES[package_key]["product"]
                entries.append(
                    (
                        uid("linkfile", target["name"], product),
                        f"productRef = {uid('pkgproduct', product)}",
                        f"{product} in Frameworks",
                    )
                )
            for dep in target["embed"]:
                entries.append(
                    (
                        self.build_file(target["name"], f"embed:{dep}"),
                        f"fileRef = {self.product_refs[dep]}",
                        f"{dep}.appex in Embed Foundation Extensions",
                    )
                )
        entries.sort(key=lambda item: item[2])
        return entries

    def emit_build_files(self, add) -> None:
        add("/* Begin PBXBuildFile section */")
        for build_id, body, comment in self.all_build_files():
            add(f"\t\t{build_id} /* {comment} */ = {{isa = PBXBuildFile; {body}; }};")
        add("/* End PBXBuildFile section */")
        add("")

    def emit_file_references(self, add) -> None:
        add("/* Begin PBXFileReference section */")
        refs: list[tuple[str, str, str]] = []
        for rel in self.files:
            refs.append((self.file_ref(rel), rel, file_type(rel)))
        refs.sort(key=lambda item: Path(item[1]).name)
        for ref, path, ftype in refs:
            add(
                f"\t\t{ref} /* {Path(path).name} */ = {{isa = PBXFileReference; "
                f"lastKnownFileType = {ftype}; path = {q(path)}; "
                f'sourceTree = "<group>"; }};'
            )
        for target in TARGETS:
            ftype, ext = PRODUCT_FILE_TYPES[target["type"]]
            product = target["product"] + ext
            add(
                f"\t\t{self.product_refs[target['name']]} /* {product} */ = {{isa = PBXFileReference; "
                f"explicitFileType = {ftype}; includeInIndex = 0; path = {q(product)}; "
                f"sourceTree = BUILT_PRODUCTS_DIR; }};"
            )
        add("/* End PBXFileReference section */")
        add("")

    def emit_groups(self, add) -> None:
        add("/* Begin PBXGroup section */")
        root_children: list[str] = []
        for name in sorted(self.groups.children):
            root_children.append(f"{uid('group', name)} /* {name} */")
        for rel in sorted(self.groups.files, key=lambda item: Path(item).name):
            root_children.append(f"{self.file_ref(rel)} /* {Path(rel).name} */")
        root_children.append(f"{self.products_group_id} /* Products */")

        add(f"\t\t{self.main_group_id} = {{")
        add("\t\t\tisa = PBXGroup;")
        add("\t\t\tchildren = (")
        for child in root_children:
            add(f"\t\t\t\t{child},")
        add("\t\t\t);")
        add('\t\t\tsourceTree = "<group>";')
        add("\t\t};")

        def emit_group(group: Group, key: str) -> None:
            group_id = uid("group", key)
            children: list[str] = []
            for name in sorted(group.children):
                children.append(f"{uid('group', f'{key}/{name}')} /* {name} */")
            for rel in sorted(group.files, key=lambda item: Path(item).name):
                children.append(f"{self.file_ref(rel)} /* {Path(rel).name} */")
            add(f"\t\t{group_id} /* {group.name} */ = {{")
            add("\t\t\tisa = PBXGroup;")
            add("\t\t\tchildren = (")
            for child in children:
                add(f"\t\t\t\t{child},")
            add("\t\t\t);")
            # Logical groups: file references carry project-relative paths, so
            # no group owns a filesystem path. This keeps one path per file and
            # avoids a nested group silently doubling the directory prefix.
            add(f"\t\t\tname = {q(group.name)};")
            add('\t\t\tsourceTree = "<group>";')
            add("\t\t};")
            for name, child in group.children.items():
                emit_group(child, f"{key}/{name}")

        for name, group in self.groups.children.items():
            emit_group(group, name)

        add(f"\t\t{self.products_group_id} /* Products */ = {{")
        add("\t\t\tisa = PBXGroup;")
        add("\t\t\tchildren = (")
        for target in TARGETS:
            _, ext = PRODUCT_FILE_TYPES[target["type"]]
            product = target["product"] + ext
            add(f"\t\t\t\t{self.product_refs[target['name']]} /* {product} */,")
        add("\t\t\t);")
        add("\t\t\tname = Products;")
        add('\t\t\tsourceTree = "<group>";')
        add("\t\t};")
        add("/* End PBXGroup section */")
        add("")

    def emit_build_phases(self, add) -> None:
        add("/* Begin PBXFrameworksBuildPhase section */")
        for target in TARGETS:
            phase_id = uid("frameworks", target["name"])
            add(f"\t\t{phase_id} /* Frameworks */ = {{")
            add("\t\t\tisa = PBXFrameworksBuildPhase;")
            add("\t\t\tbuildActionMask = 2147483647;")
            add("\t\t\tfiles = (")
            for dep in target["link"]:
                add(
                    f"\t\t\t\t{uid('linkfile', target['name'], dep)} /* {dep} in Frameworks */,"
                )
            for package_key in target["packages"]:
                product = PACKAGES[package_key]["product"]
                add(
                    f"\t\t\t\t{uid('linkfile', target['name'], product)} /* {product} in Frameworks */,"
                )
            add("\t\t\t);")
            add("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
            add("\t\t};")
        add("/* End PBXFrameworksBuildPhase section */")
        add("")

        add("/* Begin PBXResourcesBuildPhase section */")
        for target in TARGETS:
            phase_id = uid("resources", target["name"])
            add(f"\t\t{phase_id} /* Resources */ = {{")
            add("\t\t\tisa = PBXResourcesBuildPhase;")
            add("\t\t\tbuildActionMask = 2147483647;")
            add("\t\t\tfiles = (")
            for rel in self.resources(target):
                add(
                    f"\t\t\t\t{self.build_file(target['name'], rel)} /* {Path(rel).name} in Resources */,"
                )
            add("\t\t\t);")
            add("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
            add("\t\t};")
        add("/* End PBXResourcesBuildPhase section */")
        add("")

        add("/* Begin PBXSourcesBuildPhase section */")
        for target in TARGETS:
            phase_id = uid("sources", target["name"])
            add(f"\t\t{phase_id} /* Sources */ = {{")
            add("\t\t\tisa = PBXSourcesBuildPhase;")
            add("\t\t\tbuildActionMask = 2147483647;")
            add("\t\t\tfiles = (")
            for rel in self.sources(target):
                add(
                    f"\t\t\t\t{self.build_file(target['name'], rel)} /* {Path(rel).name} in Sources */,"
                )
            add("\t\t\t);")
            add("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
            add("\t\t};")
        add("/* End PBXSourcesBuildPhase section */")
        add("")

        app = next(t for t in TARGETS if t["name"] == "ScriptableX")
        if app["embed"]:
            add("/* Begin PBXCopyFilesBuildPhase section */")
            embed_id = uid("embed", app["name"])
            add(f"\t\t{embed_id} /* Embed Foundation Extensions */ = {{")
            add("\t\t\tisa = PBXCopyFilesBuildPhase;")
            add("\t\t\tbuildActionMask = 2147483647;")
            add('\t\t\tdstPath = "";')
            add("\t\t\tdstSubfolderSpec = 13;")
            add("\t\t\tfiles = (")
            for dep in app["embed"]:
                add(
                    f"\t\t\t\t{self.build_file(app['name'], f'embed:{dep}')} /* {dep}.appex in Embed Foundation Extensions */,"
                )
            add("\t\t\t);")
            add('\t\t\tname = "Embed Foundation Extensions";')
            add("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
            add("\t\t};")
            add("/* End PBXCopyFilesBuildPhase section */")
            add("")

    def emit_targets(self, add) -> None:
        add("/* Begin PBXNativeTarget section */")
        for target in TARGETS:
            target_id = self.target_ids[target["name"]]
            add(f"\t\t{target_id} /* {target['name']} */ = {{")
            add("\t\t\tisa = PBXNativeTarget;")
            add(
                f"\t\t\tbuildConfigurationList = {uid('configlist', target['name'])};"
            )
            add("\t\t\tbuildPhases = (")
            add(f"\t\t\t\t{uid('sources', target['name'])} /* Sources */,")
            add(f"\t\t\t\t{uid('frameworks', target['name'])} /* Frameworks */,")
            add(f"\t\t\t\t{uid('resources', target['name'])} /* Resources */,")
            if target["name"] == "ScriptableX" and target["embed"]:
                add(f"\t\t\t\t{uid('embed', target['name'])} /* Embed Foundation Extensions */,")
            add("\t\t\t);")
            add("\t\t\tbuildRules = (")
            add("\t\t\t);")
            add("\t\t\tdependencies = (")
            for dep in target["deps"]:
                add(f"\t\t\t\t{uid('targetdep', target['name'], dep)} /* PBXTargetDependency */,")
            add("\t\t\t);")
            add(f"\t\t\tname = {q(target['name'])};")
            if target["packages"]:
                add("\t\t\tpackageProductDependencies = (")
                for package_key in target["packages"]:
                    product = PACKAGES[package_key]["product"]
                    add(f"\t\t\t\t{uid('pkgproduct', product)} /* {product} */,")
                add("\t\t\t);")
            add(f"\t\t\tproductName = {q(target['product'])};")
            _, ext = PRODUCT_FILE_TYPES[target["type"]]
            add(
                f"\t\t\tproductReference = {self.product_refs[target['name']]} /* {target['product']}{ext} */;"
            )
            add(f"\t\t\tproductType = {q(PRODUCT_TYPES[target['type']])};")
            add("\t\t};")
        add("/* End PBXNativeTarget section */")
        add("")

    def emit_project(self, add) -> None:
        add("/* Begin PBXProject section */")
        add(f"\t\t{self.project_id} /* Project object */ = {{")
        add("\t\t\tisa = PBXProject;")
        add("\t\t\tattributes = {")
        add("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
        add("\t\t\t\tLastSwiftUpdateCheck = 1600;")
        add("\t\t\t\tLastUpgradeCheck = 1600;")
        add("\t\t\t\tTargetAttributes = {")
        for target in TARGETS:
            add(f"\t\t\t\t\t{self.target_ids[target['name']]} = {{")
            add("\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;")
            add("\t\t\t\t\t\tProvisioningStyle = Automatic;")
            add("\t\t\t\t\t};")
        add("\t\t\t\t};")
        add("\t\t\t};")
        add(
            f"\t\t\tbuildConfigurationList = {uid('configlist', 'project')};"
        )
        add(f"\t\t\tcompatibilityVersion = {q(COMPATIBILITY)};")
        add("\t\t\tdevelopmentRegion = en;")
        add("\t\t\thasScannedForEncodings = 0;")
        add("\t\t\tknownRegions = (")
        add("\t\t\t\ten,")
        add("\t\t\t\tBase,")
        add("\t\t\t);")
        add(f"\t\t\tmainGroup = {self.main_group_id};")
        add(f"\t\t\tproductRefGroup = {self.products_group_id} /* Products */;")
        add('\t\t\tprojectDirPath = "";')
        add('\t\t\tprojectRoot = "";')
        add("\t\t\ttargets = (")
        for target in TARGETS:
            add(f"\t\t\t\t{self.target_ids[target['name']]} /* {target['name']} */,")
        add("\t\t\t);")
        if any(t["packages"] for t in TARGETS):
            add("\t\t\tpackageReferences = (")
            emitted = set()
            for target in TARGETS:
                for package_key in target["packages"]:
                    url = PACKAGES[package_key]["url"]
                    if url in emitted:
                        continue
                    emitted.add(url)
                    add(
                        f"\t\t\t\t{uid('pkgref', url)} /* XCRemoteSwiftPackageReference \"{package_key}\" */,"
                    )
            add("\t\t\t);")
        add("\t\t};")
        add("/* End PBXProject section */")
        add("")

    def emit_target_dependencies(self, add) -> None:
        add("/* Begin PBXTargetDependency section */")
        for target in TARGETS:
            for dep in target["deps"]:
                dep_id = uid("targetdep", target["name"], dep)
                add(f"\t\t{dep_id} /* PBXTargetDependency */ = {{")
                add("\t\t\tisa = PBXTargetDependency;")
                add(f"\t\t\ttarget = {self.target_ids[dep]} /* {dep} */;")
                add(
                    f"\t\t\ttargetProxy = {uid('proxy', target['name'], dep)} /* PBXContainerItemProxy */;"
                )
                add("\t\t};")
        add("/* End PBXTargetDependency section */")
        add("")

        add("/* Begin PBXContainerItemProxy section */")
        for target in TARGETS:
            for dep in target["deps"]:
                proxy_id = uid("proxy", target["name"], dep)
                add(f"\t\t{proxy_id} /* PBXContainerItemProxy */ = {{")
                add("\t\t\tisa = PBXContainerItemProxy;")
                add(f"\t\t\tcontainerPortal = {self.project_id} /* Project object */;")
                add("\t\t\tproxyType = 1;")
                add(f"\t\t\tremoteGlobalIDString = {self.target_ids[dep]};")
                add(f"\t\t\tremoteInfo = {dep};")
                add("\t\t};")
        add("/* End PBXContainerItemProxy section */")
        add("")

    def emit_configurations(self, add) -> None:
        add("/* Begin XCBuildConfiguration section */")
        project_settings = {
            "Debug": {
                "ALWAYS_SEARCH_USER_PATHS": "NO",
                "CLANG_ANALYZER_NONNULL": "YES",
                "CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION": "YES_AGGRESSIVE",
                "CLANG_CXX_LANGUAGE_STANDARD": "gnu++20",
                "CLANG_ENABLE_MODULES": "YES",
                "CLANG_ENABLE_OBJC_ARC": "YES",
                "CLANG_ENABLE_OBJC_WEAK": "YES",
                "CLANG_WARN_BOOL_CONVERSION": "YES",
                "CLANG_WARN_CONSTANT_CONVERSION": "YES",
                "CLANG_WARN_EMPTY_BODY": "YES",
                "CLANG_WARN_ENUM_CONVERSION": "YES",
                "CLANG_WARN_INFINITE_RECURSION": "YES",
                "CLANG_WARN_INT_CONVERSION": "YES",
                "CLANG_WARN_OBJC_ROOT_CLASS": "YES_ERROR",
                "CLANG_WARN_UNREACHABLE_CODE": "YES",
                "COPY_PHASE_STRIP": "NO",
                "DEBUG_INFORMATION_FORMAT": "dwarf",
                "ENABLE_STRICT_OBJC_MSGSEND": "YES",
                "ENABLE_TESTABILITY": "YES",
                "GCC_C_LANGUAGE_STANDARD": "gnu17",
                "GCC_DYNAMIC_NO_PIC": "NO",
                "GCC_NO_COMMON_BLOCKS": "YES",
                "GCC_OPTIMIZATION_LEVEL": "0",
                "GCC_PREPROCESSOR_DEFINITIONS": "DEBUG=1",
                "GCC_WARN_64_TO_32_BIT_CONVERSION": "YES",
                "GCC_WARN_ABOUT_RETURN_TYPE": "YES_ERROR",
                "GCC_WARN_UNDECLARED_SELECTOR": "YES",
                "GCC_WARN_UNINITIALIZED_AUTOS": "YES_AGGRESSIVE",
                "GCC_WARN_UNUSED_FUNCTION": "YES",
                "GCC_WARN_UNUSED_VARIABLE": "YES",
                "IPHONEOS_DEPLOYMENT_TARGET": "16.0",
                "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE",
                "MTL_FAST_MATH": "YES",
                "ONLY_ACTIVE_ARCH": "YES",
                "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)",
                "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
            },
            "Release": {
                "ALWAYS_SEARCH_USER_PATHS": "NO",
                "CLANG_ENABLE_MODULES": "YES",
                "CLANG_ENABLE_OBJC_ARC": "YES",
                "CLANG_ENABLE_OBJC_WEAK": "YES",
                "CLANG_WARN_BOOL_CONVERSION": "YES",
                "CLANG_WARN_CONSTANT_CONVERSION": "YES",
                "CLANG_WARN_EMPTY_BODY": "YES",
                "CLANG_WARN_ENUM_CONVERSION": "YES",
                "CLANG_WARN_INT_CONVERSION": "YES",
                "CLANG_WARN_OBJC_ROOT_CLASS": "YES_ERROR",
                "CLANG_WARN_UNREACHABLE_CODE": "YES",
                "COPY_PHASE_STRIP": "NO",
                "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
                "ENABLE_NS_ASSERTIONS": "NO",
                "ENABLE_STRICT_OBJC_MSGSEND": "YES",
                "GCC_C_LANGUAGE_STANDARD": "gnu17",
                "GCC_NO_COMMON_BLOCKS": "YES",
                "IPHONEOS_DEPLOYMENT_TARGET": "16.0",
                "MTL_ENABLE_DEBUG_INFO": "NO",
                "MTL_FAST_MATH": "YES",
                "SWIFT_COMPILATION_MODE": "wholemodule",
                "SWIFT_OPTIMIZATION_LEVEL": "-O",
                "VALIDATE_PRODUCT": "YES",
            },
        }
        for config_name, settings in project_settings.items():
            config_id = uid("config", "project", config_name)
            add(f"\t\t{config_id} /* {config_name} */ = {{")
            add("\t\t\tisa = XCBuildConfiguration;")
            add(f"\t\t\tbaseConfigurationReference = {self.config_refs['Base.xcconfig']} /* Base.xcconfig */;")
            add("\t\t\tbuildSettings = {")
            for key, value in settings.items():
                add(f"\t\t\t\t{q(key)} = {q(value)};")
            add("\t\t\t};")
            add(f"\t\t\tname = {config_name};")
            add("\t\t};")

        target_extra = {
            "ScriptableX": {
                "INFOPLIST_KEY_CFBundleDisplayName": "Scriptable X",
                "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.developer-tools",
            },
            "ScriptableXCoreTests": {
                "BUNDLE_LOADER": "$(TEST_HOST)",
                "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/ScriptableX.app/ScriptableX",
                "TEST_TARGET_NAME": "ScriptableX",
            },
        }

        for target in TARGETS:
            for config_name in ("Debug", "Release"):
                config_id = uid("config", target["name"], config_name)
                add(f"\t\t{config_id} /* {config_name} */ = {{")
                add("\t\t\tisa = XCBuildConfiguration;")
                add(
                    f"\t\t\tbaseConfigurationReference = {self.config_refs[target['xcconfig']]} /* {target['xcconfig']} */;"
                )
                add("\t\t\tbuildSettings = {")
                for key, value in target_extra.get(target["name"], {}).items():
                    add(f"\t\t\t\t{q(key)} = {q(value)};")
                add("\t\t\t};")
                add(f"\t\t\tname = {config_name};")
                add("\t\t};")
        add("/* End XCBuildConfiguration section */")
        add("")

        add("/* Begin XCConfigurationList section */")
        add(f"\t\t{uid('configlist', 'project')} /* Build configuration list for PBXProject \"{PROJECT_NAME}\" */ = {{")
        add("\t\t\tisa = XCConfigurationList;")
        add("\t\t\tbuildConfigurations = (")
        for config_name in ("Debug", "Release"):
            add(f"\t\t\t\t{uid('config', 'project', config_name)} /* {config_name} */,")
        add("\t\t\t);")
        add("\t\t\tdefaultConfigurationIsVisible = 0;")
        add("\t\t\tdefaultConfigurationName = Release;")
        add("\t\t};")
        for target in TARGETS:
            add(
                f"\t\t{uid('configlist', target['name'])} /* Build configuration list for PBXNativeTarget \"{target['name']}\" */ = {{"
            )
            add("\t\t\tisa = XCConfigurationList;")
            add("\t\t\tbuildConfigurations = (")
            for config_name in ("Debug", "Release"):
                add(f"\t\t\t\t{uid('config', target['name'], config_name)} /* {config_name} */,")
            add("\t\t\t);")
            add("\t\t\tdefaultConfigurationIsVisible = 0;")
            add("\t\t\tdefaultConfigurationName = Release;")
            add("\t\t};")
        add("/* End XCConfigurationList section */")
        add("")

    def emit_package_sections(self, add) -> None:
        add("/* Begin XCRemoteSwiftPackageReference section */")
        for package_key, package in PACKAGES.items():
            ref_id = uid("pkgref", package["url"])
            add(f"\t\t{ref_id} /* XCRemoteSwiftPackageReference \"{package_key}\" */ = {{")
            add("\t\t\tisa = XCRemoteSwiftPackageReference;")
            add(f"\t\t\trepositoryURL = {q(package['url'])};")
            add("\t\t\trequirement = {")
            add("\t\t\t\tkind = upToNextMajorVersion;")
            add(f"\t\t\t\tminimumVersion = {package['version']};")
            add("\t\t\t};")
            add("\t\t};")
        add("/* End XCRemoteSwiftPackageReference section */")
        add("")

        add("/* Begin XCSwiftPackageProductDependency section */")
        for package_key, package in PACKAGES.items():
            product = package["product"]
            add(f"\t\t{uid('pkgproduct', product)} /* {product} */ = {{")
            add("\t\t\tisa = XCSwiftPackageProductDependency;")
            add(
                f"\t\t\tpackage = {uid('pkgref', package['url'])} /* XCRemoteSwiftPackageReference \"{package_key}\" */;"
            )
            add(f"\t\t\tproductName = {q(product)};")
            add("\t\t};")
        add("/* End XCSwiftPackageProductDependency section */")
        add("")


def scheme(p: Project) -> str:
    app = p.target_ids["ScriptableX"]
    tests = p.target_ids["ScriptableXCoreTests"]
    app_ref = (
        f'BuildableIdentifier = "primary" BlueprintIdentifier = "{app}" '
        'BuildableName = "ScriptableX.app" BlueprintName = "ScriptableX" '
        'ReferencedContainer = "container:ScriptableX.xcodeproj"'
    )
    tests_ref = (
        f'BuildableIdentifier = "primary" BlueprintIdentifier = "{tests}" '
        'BuildableName = "ScriptableXCoreTests.xctest" BlueprintName = "ScriptableXCoreTests" '
        'ReferencedContainer = "container:ScriptableX.xcodeproj"'
    )
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               {app_ref}/>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               {tests_ref}/>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            {app_ref}/>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            {app_ref}/>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
'''


def main() -> int:
    project = Project()
    contents = project.emit()
    scheme_dir = PROJECT_DIR / "xcshareddata" / "xcschemes"
    scheme_dir.mkdir(parents=True, exist_ok=True)
    (scheme_dir / f"{PROJECT_NAME}.xcscheme").write_text(
        scheme(project), encoding="utf-8", newline="\n"
    )
    (PROJECT_DIR / "project.pbxproj").write_text(
        contents, encoding="utf-8", newline="\n"
    )
    workspace = PROJECT_DIR / "project.xcworkspace"
    workspace.mkdir(exist_ok=True)
    (workspace / "contents.xcworkspacedata").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<Workspace version = "1.0">\n'
        '   <FileRef location = "self:">\n'
        "   </FileRef>\n"
        "</Workspace>\n",
        encoding="utf-8",
        newline="\n",
    )
    print(f"Wrote {PROJECT_DIR.relative_to(ROOT)}")
    print(f"  files: {len(project.files)}")
    for target in TARGETS:
        print(
            f"  {target['name']}: {len(project.sources(target))} sources, "
            f"{len(project.resources(target))} resources, "
            f"{len(target['link'])} linked products"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
