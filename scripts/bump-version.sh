#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION_SWIFT="$ROOT_DIR/Sources/BakerCalcCore/AppVersion.swift"

if [[ ! -f "$VERSION_SWIFT" ]]; then
    echo "Error: $VERSION_SWIFT not found." >&2
    exit 1
fi

read_current_version() {
    sed -n 's/^[[:space:]]*public static let current: String = "\([^"]*\)".*/\1/p' "$VERSION_SWIFT" | head -n 1
}

read_current_build() {
    sed -n 's/^[[:space:]]*public static let build: Int = \([0-9][0-9]*\).*/\1/p' "$VERSION_SWIFT" | head -n 1
}

write_version_swift() {
    local short_ver="$1"
    local build_num="$2"
    python3 - "$VERSION_SWIFT" "$short_ver" "$build_num" <<'PY'
import re, sys

path, short_ver, build_num = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

text, n1 = re.subn(
    r'(public static let current: String = ")[^"]*(")',
    rf'\g<1>{short_ver}\g<2>',
    text,
    count=1,
)
text, n2 = re.subn(
    r'(public static let build: Int = )[0-9]+',
    rf'\g<1>{build_num}',
    text,
    count=1,
)
if n1 != 1 or n2 != 1:
    sys.stderr.write("Error: failed to update version constants in AppVersion.swift\n")
    sys.exit(1)

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PY
}

usage() {
    cat <<'EOF'
Usage: scripts/bump-version.sh <command>

Commands:
  show                    Print current marketing version and build number
  version                 Print current marketing version only
  build-number            Print current build number only
  build                   Increment build number only
  patch                   Bump patch version (X.Y.Z -> X.Y.(Z+1)) and increment build
  minor                   Bump minor version (X.Y.Z -> X.(Y+1).0) and increment build
  major                   Bump major version (X.Y.Z -> (X+1).0.0) and increment build
  set <X.Y[.Z][-pre]>     Set explicit marketing version and increment build
EOF
}

if [[ $# -lt 1 ]]; then
    usage >&2
    exit 1
fi

current_short="$(read_current_version)"
current_build="$(read_current_build)"

if [[ -z "$current_short" || ! "$current_build" =~ ^[0-9]+$ ]]; then
    echo "Error: could not parse current version ('$current_short') or build ('$current_build') from $VERSION_SWIFT." >&2
    exit 1
fi

core_part="${current_short%%-*}"
IFS='.' read -r major minor patch <<< "$core_part"
major="${major:-0}"
minor="${minor:-0}"
patch="${patch:-0}"

if ! [[ "$major" =~ ^[0-9]+$ && "$minor" =~ ^[0-9]+$ && "$patch" =~ ^[0-9]+$ ]]; then
    echo "Error: version '$current_short' does not start with numeric SemVer components." >&2
    exit 1
fi

cmd="$1"
case "$cmd" in
    show)
        echo "$current_short ($current_build)"
        exit 0
        ;;
    version)
        echo "$current_short"
        exit 0
        ;;
    build-number)
        echo "$current_build"
        exit 0
        ;;
    build)
        new_short="$current_short"
        ;;
    patch)
        new_short="${major}.${minor}.$((patch + 1))"
        ;;
    minor)
        new_short="${major}.$((minor + 1)).0"
        ;;
    major)
        new_short="$((major + 1)).0.0"
        ;;
    set)
        if [[ $# -ne 2 ]]; then
            usage >&2
            exit 1
        fi
        new_short="$2"
        if ! [[ "$new_short" =~ ^[0-9]+(\.[0-9]+){1,2}(-[0-9A-Za-z.-]+)?$ ]]; then
            echo "Error: version '$new_short' must match X.Y, X.Y.Z, or X.Y.Z-prerelease." >&2
            exit 1
        fi
        ;;
    -h|--help)
        usage
        exit 0
        ;;
    *)
        echo "Error: unknown command '$cmd'." >&2
        usage >&2
        exit 1
        ;;
esac

new_build=$((current_build + 1))
write_version_swift "$new_short" "$new_build"
echo "BakerCalc version: $current_short ($current_build) -> $new_short ($new_build)"
