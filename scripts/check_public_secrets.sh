#!/usr/bin/env bash

set -Eeuo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
repo_root="$(cd -- "$script_dir/.." && pwd -P)"

if [[ "$#" -eq 0 ]]; then
  scan_root="$repo_root"
elif [[ "$#" -eq 2 && "$1" == '--root' ]]; then
  scan_root="$2"
else
  printf 'Usage: scripts/check_public_secrets.sh [--root GIT_CHECKOUT]\n' >&2
  exit 2
fi

if [[ ! -d "$scan_root" ]]; then
  printf 'Secret scan error: scan root is not a directory.\n' >&2
  exit 2
fi

scan_root="$(cd -- "$scan_root" && pwd -P)"

python3 - "$scan_root" <<'PY'
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys

root = Path(sys.argv[1])
try:
    listed = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-z"],
        check=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    ).stdout
except (OSError, subprocess.CalledProcessError):
    print("Secret scan error: scan root must be a Git checkout.", file=sys.stderr)
    raise SystemExit(2)

tracked = [entry.decode("utf-8", errors="surrogateescape") for entry in listed.split(b"\0") if entry]

def is_example(path: str) -> bool:
    name = PurePosixPath(path).name
    return name == ".env.example" or name.endswith(".example") or ".example." in name

def is_public_scope(path: str) -> bool:
    parts = PurePosixPath(path).parts
    return bool(parts) and parts[0] in {"apps", "services", "config", ".github"}

files = {path for path in tracked if is_public_scope(path) or is_example(path)}
if (root / ".env.example").is_file():
    files.add(".env.example")

credential_key = (
    r"[A-Za-z0-9_.-]*(?:API[_-]?KEY|ACCESS[_-]?(?:KEY|TOKEN)|"
    r"CLIENT[_-]?SECRET|DATABASE[_-]?URL|DB[_-]?PASSWORD|PASSWORD|PASSWD|"
    r"PRIVATE[_-]?KEY|SECRET(?:[_-]?KEY)?|TOKEN)[A-Za-z0-9_.-]*"
)
credential_assignment = re.compile(
    rf"(?im)\b{credential_key}\b"
    r"\s*[:=]\s*(?:\"([^\"\r\n]*)\"|'([^'\r\n]*)'|([^\s,;#]+))"
)
identifier = r"[A-Za-z_$][A-Za-z0-9_$]*"
source_reference_value = (
    rf"(?:{identifier}(?:\.{identifier})*|"
    rf"{identifier}\[\s*['\"][A-Za-z_][A-Za-z0-9_]*['\"]\s*\]|"
    rf"_requiredSetting\(\s*{identifier}\s*,\s*['\"]PG[A-Z0-9_]+['\"]\s*\))"
)
source_reference_assignment = re.compile(
    rf"(?im)\b{credential_key}\b\s*[:=]\s*{source_reference_value}!?"
    r"\s*[,;]?\s*(?://[^\r\n]*)?$"
)
source_expression_assignment = re.compile(
    rf"(?im)\b{credential_key}\b\s*[:=]\s*(?:await\s+)?"
    rf"{identifier}(?:\.{identifier})*\s*\("
)
source_code_extensions = {
    ".c",
    ".cc",
    ".cpp",
    ".dart",
    ".go",
    ".h",
    ".hh",
    ".hpp",
    ".java",
    ".js",
    ".jsx",
    ".kt",
    ".kts",
    ".m",
    ".mm",
    ".php",
    ".py",
    ".rb",
    ".rs",
    ".swift",
    ".ts",
    ".tsx",
}
private_key_material = re.compile(
    r"-----BEGIN (?:RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----"
)
provider_token = re.compile(
    r"\b(?:AKIA[0-9A-Z]{16}|ASIA[0-9A-Z]{16}|"
    r"gh[pousr]_[A-Za-z0-9_]{20,}|github_pat_[A-Za-z0-9_]{20,}|"
    r"xox[baprs]-[A-Za-z0-9-]{20,})\b"
)
url_credentials = re.compile(r"\bhttps?://[^/\s:@]+:[^@\s/]{6,}@")
jwt_token = re.compile(
    r"\beyJ[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{8,}\b"
)

placeholder_markers = (
    "placeholder",
    "change_me",
    "change-me",
    "changeme",
    "replace_me",
    "replace-me",
    "replaceme",
    "your_api_key",
    "your_key",
    "your_secret",
    "your_token",
    "your_password",
    "example_value",
    "example-value",
    "redacted",
    "dummy",
)

def is_placeholder(value: str) -> bool:
    normalized = value.strip().strip("\"'").casefold()
    return (
        not normalized
        or normalized.startswith(("${", "{{", "<"))
        or any(marker in normalized for marker in placeholder_markers)
    )

def categories_for(content: str, relative: str) -> set[str]:
    categories: set[str] = set()
    if private_key_material.search(content):
        categories.add("private-key-material")
    if provider_token.search(content) or jwt_token.search(content):
        categories.add("provider-token")
    if url_credentials.search(content):
        categories.add("credential-url")
    source_reference_spans = []
    if PurePosixPath(relative).suffix.casefold() in source_code_extensions:
        source_reference_spans = [
            match.span() for match in source_reference_assignment.finditer(content)
        ]
        source_reference_spans.extend(
            match.span() for match in source_expression_assignment.finditer(content)
        )
    for match in credential_assignment.finditer(content):
        if any(start <= match.start() < end for start, end in source_reference_spans):
            continue
        value = next((group for group in match.groups()[-3:] if group is not None), "")
        if not is_placeholder(value):
            categories.add("credential-assignment")
            break
    return categories

findings: list[tuple[str, str]] = []
scanned = 0
for relative in sorted(files):
    path = root / relative
    if not path.is_file() or path.is_symlink():
        continue
    try:
        data = path.read_bytes()
    except OSError:
        print("Secret scan error: a selected public file could not be read.", file=sys.stderr)
        raise SystemExit(2)
    if b"\0" in data:
        continue
    content = data.decode("utf-8", errors="replace")
    scanned += 1
    for category in sorted(categories_for(content, relative)):
        findings.append((relative, category))

if findings:
    for relative, category in findings:
        print(f"Potential secret [{category}] in {relative}", file=sys.stderr)
    print(f"Secret scan failed: {len(findings)} redacted finding(s) across public files.", file=sys.stderr)
    raise SystemExit(1)

print(f"Secret scan passed ({scanned} public/example file(s) scanned).")
PY
