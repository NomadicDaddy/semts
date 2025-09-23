#!/bin/bash
#
# set-semts.sh: Applies a Semantic Timestamp to a release artifact.
# Conforms to SemTS v1.0.0 specification.
#
# This script converts a semantic version string into a timestamp and applies
# it to a file's modification time, enabling chronological sorting of releases.
#
# Usage:
#   ./set-semts.sh --version <semver> --file <path> [--release-date YYYY-MM-DD] [--quiet] [--verbose]
#   ./set-semts.sh <semver> <path>   # positional fallback
#   ./set-semts.sh <semver> <release-date> <path>   # positional fallback with date
# Examples:
#   ./set-semts.sh --version "v2.3.1" --release-date 2025-09-23 --file my-app.dist
#   ./set-semts.sh --version "v2.3.1-rc.2" --release-date 2025-09-23 --file my-app.dist
#   ./set-semts.sh --version "1.0.0-alpha.1+build.123" --release-date 2025-09-23 --file my-app.dist --quiet

set -euo pipefail

# Flags and defaults
VERBOSE=0
QUIET=0
VERSION=""
FILE=""
RELEASE_DATE=""

vlog() { if [ "$VERBOSE" -eq 1 ]; then echo "$@"; fi; }

# Display usage information
usage() {
	cat >&2 <<'EOF'
Usage:
	./set-semts.sh --version <semver> --file <path> [--release-date YYYY-MM-DD] [--quiet] [--verbose]
	./set-semts.sh <semver> <path>           # positional fallback
	./set-semts.sh <semver> <release-date> <path>   # positional fallback with date

Applies a Semantic Timestamp (SemTS) to a file based on semantic version.

Examples:
	./set-semts.sh --version "v2.3.1" --release-date 2025-09-23 --file my-app.dist
	./set-semts.sh --version "v2.3.1-rc.2" --release-date 2025-09-23 --file my-app.dist
	./set-semts.sh --version "1.0.0-alpha.1+build.123" --release-date 2025-09-23 --file my-app.dist --quiet

Notes:
- Supported pre-release tags: alpha, beta, rc
- Timestamps are applied in UTC. GNU coreutils 'touch' is required for millisecond precision.
- For --release-date, this script prefers GNU 'date'. If on macOS/BSD, 'gdate' will be used if available; otherwise, YYYY-MM-DD format is supported via BSD 'date'.
EOF
	exit 1
}

# Parse arguments (long options + positional fallback)
POSITIONAL=()
while [ "$#" -gt 0 ]; do
	case "$1" in
		--version)
			VERSION="${2:-}"; shift 2 ;;
		--release-date)
			RELEASE_DATE="${2:-}"; shift 2 ;;
		--file)
			FILE="${2:-}"; shift 2 ;;
		--quiet|-q)
			QUIET=1; shift ;;
		--verbose|-v)
			VERBOSE=1; shift ;;
		-h|--help)
			usage ;;
		--)
			shift; break ;;
		-*)
			echo "Error: Unknown option: $1" >&2
			usage ;;
		*)
			POSITIONAL+=("$1"); shift ;;
	esac
done

# Positional fallback: <version> <file>
if [ -z "$VERSION" ] && [ -z "$FILE" ] && [ "${#POSITIONAL[@]}" -eq 2 ]; then
	VERSION="${POSITIONAL[0]}"
	FILE="${POSITIONAL[1]}"
elif [ -z "$VERSION" ] && [ -z "$FILE" ] && [ "${#POSITIONAL[@]}" -eq 3 ]; then
	VERSION="${POSITIONAL[0]}"
	RELEASE_DATE="${POSITIONAL[1]}"
	FILE="${POSITIONAL[2]}"
fi

if [ -z "$VERSION" ] || [ -z "$FILE" ]; then
	echo "Error: --version and --file are required." >&2
	usage
fi

# Check if file exists
if [ ! -f "$FILE" ]; then
	echo "Error: File '$FILE' does not exist." >&2
	exit 1
fi

vlog "Processing version: $VERSION"
vlog "Target file: $FILE"

# --- Parse the SemVer string ---
# Remove leading 'v' and build metadata (+anything)
VERSION_CLEAN=$(echo "$VERSION" | sed -e 's/^v//' -e 's/\+.*//')
vlog "Cleaned version: $VERSION_CLEAN"

# Split core version from pre-release part
IFS='-' read -r CORE_VERSION PRE_RELEASE <<< "$VERSION_CLEAN"

# Split core into major/minor/patch
IFS='.' read -r MAJOR MINOR PATCH <<< "$CORE_VERSION"

# Handle pre-release parsing
if [ -n "${PRE_RELEASE:-}" ]; then
	# Split pre-release into tag and number
	IFS='.' read -r TAG TAG_NUM <<< "$PRE_RELEASE"
	TAG_NUM=${TAG_NUM:-0}
else
	TAG=""
	TAG_NUM=0
fi

# Assign default values if they are empty
MAJOR=${MAJOR:-0}
MINOR=${MINOR:-0}
PATCH=${PATCH:-0}

# Validate numeric values
if ! [[ "$MAJOR" =~ ^[0-9]+$ ]] || ! [[ "$MINOR" =~ ^[0-9]+$ ]] || ! [[ "$PATCH" =~ ^[0-9]+$ ]]; then
	echo "Error: Invalid version format. Major, minor, and patch must be numeric." >&2
	exit 1
fi

if ! [[ "$TAG_NUM" =~ ^[0-9]+$ ]]; then
	echo "Error: Pre-release number must be numeric." >&2
	exit 1
fi

# Check for overflow (max 23:59:59)
if [ "$MAJOR" -gt 23 ] || [ "$MINOR" -gt 59 ] || [ "$PATCH" -gt 59 ]; then
	echo "Error: Version numbers too large for timestamp format (max: 23.59.59)." >&2
	exit 1
fi

# Enforce pre-release number bounds per spec (0-99 inclusive)
if [ -n "${TAG:-}" ]; then
	if [ "$TAG_NUM" -lt 0 ] || [ "$TAG_NUM" -gt 99 ]; then
		echo "Error: Pre-release number must be between 0 and 99." >&2
		exit 1
	fi
fi

vlog "Parsed version components:"
vlog "  Major: $MAJOR, Minor: $MINOR, Patch: $PATCH"
vlog "  Pre-release tag: ${TAG:-none}, Number: $TAG_NUM"

HH=$(printf "%02d" $MAJOR)
MM=$(printf "%02d" $MINOR)
SS=$(printf "%02d" $PATCH)

# --- Determine millisecond value from pre-release tag ---
MS="999" # Default for final release per spec
if [ -n "${TAG:-}" ]; then
	BASE=0
	case "$TAG" in
		alpha) BASE=100 ;;
		beta)  BASE=200 ;;
		rc)    BASE=300 ;;
		*)
			echo "Warning: Unknown pre-release tag '$TAG'. Using base 900." >&2
			BASE=900
			;;
	esac
	MS=$(printf "%03d" $((BASE + TAG_NUM)))
fi

# --- Generate timestamp (using UTC for consistency) ---
# Prefer GNU date (or gdate on macOS), fall back to BSD date if needed
DATE_BIN="date"
if command -v gdate >/dev/null 2>&1; then
    DATE_BIN="gdate"
fi

if [ -n "${RELEASE_DATE}" ]; then
	if DATE_STR=$($DATE_BIN -u -d "${RELEASE_DATE}" +"%Y-%m-%d" 2>/dev/null); then
		:
	else
		# Try BSD date if format is exactly YYYY-MM-DD
		if [[ "${RELEASE_DATE}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && DATE_STR=$(date -u -j -f "%Y-%m-%d" "${RELEASE_DATE}" +"%Y-%m-%d" 2>/dev/null); then
			:
		else
			echo "Warning: Unable to parse --release-date '${RELEASE_DATE}'; defaulting to today's UTC date." >&2
			DATE_STR=$($DATE_BIN -u +"%Y-%m-%d")
		fi
	fi
else
	DATE_STR=$($DATE_BIN -u +"%Y-%m-%d")
fi
TIMESTAMP="${DATE_STR} ${HH}:${MM}:${SS}.${MS}"

vlog ""
vlog "Applying SemTS timestamp:"
vlog "  Version: $VERSION_CLEAN"
vlog "  Timestamp: $TIMESTAMP UTC"
vlog "  Target: $FILE"

# Apply timestamp using GNU touch
# Note: BSD/macOS touch has different syntax for sub-second precision
# Prefer gtouch if available (macOS with coreutils)
TOUCH_BIN="touch"
if command -v gtouch >/dev/null 2>&1; then
	TOUCH_BIN="gtouch"
fi
if ! "$TOUCH_BIN" -d "${TIMESTAMP} UTC" "$FILE" 2>/dev/null; then
	echo "Error: Failed to set timestamp. Ensure you're using GNU coreutils." >&2
	echo "On macOS, install with: brew install coreutils" >&2
	exit 1
fi
vlog "✓ Timestamp applied successfully!"

if [ "$VERBOSE" -eq 1 ]; then
	echo ""
	echo "Verification:"
	if command -v ls >/dev/null 2>&1; then
		ls --full-time "$FILE" 2>/dev/null || ls -la "$FILE"
	else
		stat "$FILE" 2>/dev/null || echo "File timestamp updated (verification unavailable)"
	fi
	echo ""
	echo "SemTS mapping summary:"
	echo "  ${MAJOR}.${MINOR}.${PATCH}${PRE_RELEASE:+-$PRE_RELEASE} → ${HH}:${MM}:${SS}.${MS}"
fi

if [ "$QUIET" -eq 0 ]; then
	BASENAME=$(basename "$FILE")
	echo "${BASENAME}: ${MAJOR}.${MINOR}.${PATCH}${PRE_RELEASE:+-$PRE_RELEASE} → ${HH}:${MM}:${SS}.${MS} → ${TIMESTAMP} UTC"
fi
