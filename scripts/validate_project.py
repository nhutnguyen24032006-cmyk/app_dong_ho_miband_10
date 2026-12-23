import json
import os
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def strip_swift_comments_and_strings(text: str) -> str:
    """Removes Swift line/block comments and string literals so bracket counting is accurate."""
    out = []
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        # Line comment
        if c == "/" and nxt == "/":
            i += 2
            while i < n and text[i] != "\n":
                i += 1
            out.append("\n")
            continue
        # Block comment
        if c == "/" and nxt == "*":
            i += 2
            depth = 1
            while i < n and depth > 0:
                if text[i] == "/" and i + 1 < n and text[i + 1] == "*":
                    depth += 1
                    i += 2
                elif text[i] == "*" and i + 1 < n and text[i + 1] == "/":
                    depth -= 1
                    i += 2
                else:
                    if text[i] == "\n":
                        out.append("\n")
                    i += 1
            continue
        # String literal
        if c == '"':
            if i + 2 < n and text[i : i + 3] == '"""':
                i += 3
                while i < n and text[i : i + 3] != '"""':
                    if text[i] == "\n":
                        out.append("\n")
                    i += 1
                i += 3
                continue
            i += 1
            while i < n:
                ch = text[i]
                if ch == "\\":
                    i += 2
                    continue
                if ch == '"':
                    i += 1
                    break
                if ch == "\n":
                    out.append("\n")
                i += 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


def check_swift_files() -> list[str]:
    errors = []
    swift_files = sorted(ROOT.rglob("*.swift"))
    if not swift_files:
        return ["No .swift files found."]

    top_level_types: dict[str, str] = {}
    type_decl_re = re.compile(r"^(?:public |internal |final )*(?:struct|class|enum|actor|protocol)\s+([A-Za-z_][A-Za-z0-9_]*)\b", re.MULTILINE)
    pairs = {"{": "}", "(": ")", "[": "]"}
    closing = {"}": "{", ")": "(", "]": "["}

    for path in swift_files:
        rel = path.relative_to(ROOT).as_posix()
        content = path.read_text(encoding="utf-8")
        if not content.strip():
            errors.append(f"{rel}: empty Swift file")
            continue

        stripped = strip_swift_comments_and_strings(content)
        stack: list[tuple[str, int]] = []
        line = 1
        for ch in stripped:
            if ch == "\n":
                line += 1
            elif ch in pairs:
                stack.append((ch, line))
            elif ch in closing:
                if not stack or stack[-1][0] != closing[ch]:
                    errors.append(f"{rel}:{line}: unmatched '{ch}'")
                    break
                stack.pop()
        if stack:
            ch, lnum = stack[-1]
            errors.append(f"{rel}:{lnum}: unclosed '{ch}'")

        # Check top-level duplicate type declarations (non-private)
        for m in type_decl_re.finditer(stripped):
            name = m.group(1)
            prefix = stripped[: m.start()].splitlines()
            last_line = stripped[stripped.rfind("\n", 0, m.start()) + 1 : m.start()]
            if last_line.strip().startswith("private"):
                continue
            # Only check top-level (indent == 0)
            if last_line == "":
                if name in top_level_types:
                    errors.append(f"{rel}: duplicate top-level type '{name}' (also in {top_level_types[name]})")
                else:
                    top_level_types[name] = rel

    print(f"Checked {len(swift_files)} Swift files, {len(top_level_types)} top-level types.")
    return errors


def check_plists() -> list[str]:
    errors = []
    plist_files = [
        ROOT / "MiBand10Controller" / "Resources" / "Info.plist",
        ROOT / "MiBand10Controller" / "Resources" / "MiBand10Controller.entitlements",
    ]
    for path in plist_files:
        rel = path.relative_to(ROOT).as_posix()
        if not path.exists():
            errors.append(f"Missing plist file: {rel}")
            continue
        try:
            with path.open("rb") as f:
                data = plistlib.load(f)
            if not isinstance(data, dict):
                errors.append(f"{rel}: root plist object is not a dict")
        except Exception as exc:
            errors.append(f"{rel}: invalid plist ({exc})")
    print(f"Checked {len(plist_files)} plist/entitlements files.")
    return errors


def check_json_files() -> list[str]:
    errors = []
    json_files = sorted(ROOT.rglob("*.json"))
    for path in json_files:
        rel = path.relative_to(ROOT).as_posix()
        try:
            json.loads(path.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"{rel}: invalid JSON ({exc})")
    print(f"Checked {len(json_files)} JSON files.")
    return errors


def check_yaml_files() -> list[str]:
    errors = []
    yaml_files = [
        ROOT / "project.yml",
        ROOT / ".github" / "workflows" / "ios-build.yml",
    ]
    try:
        import yaml  # type: ignore
        has_pyyaml = True
    except ImportError:
        has_pyyaml = False

    for path in yaml_files:
        rel = path.relative_to(ROOT).as_posix()
        if not path.exists():
            errors.append(f"Missing YAML file: {rel}")
            continue
        raw = path.read_text(encoding="utf-8")
        if "\t" in raw:
            errors.append(f"{rel}: contains tab characters in YAML")
        if has_pyyaml:
            try:
                yaml.safe_load(raw)
            except Exception as exc:
                errors.append(f"{rel}: invalid YAML ({exc})")
    mode = "PyYAML" if has_pyyaml else "basic syntax"
    print(f"Checked {len(yaml_files)} YAML files ({mode}).")
    return errors


def main() -> int:
    errors: list[str] = []
    errors.extend(check_swift_files())
    errors.extend(check_plists())
    errors.extend(check_json_files())
    errors.extend(check_yaml_files())

    if errors:
        print("\nValidation FAILED:")
        for err in errors:
            print(f"  - {err}")
        return 1

    print("\nValidation PASSED with 0 errors.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
