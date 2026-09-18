#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# analyze_binary.sh
# Headless Ghidra Analyzer for arbitrary macOS system frameworks and binaries
# ==============================================================================

if [ $# -lt 1 ]; then
    cat << EOF
Usage: $(basename "$0") <path_to_binary_or_framework> [OUTPUT_DIR]

Examples:
  $(basename "$0") /System/Library/CoreServices/Dock.app/Contents/MacOS/Dock
  $(basename "$0") /System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight
  $(basename "$0") /System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager
EOF
    exit 1
fi

TARGET_BINARY="$1"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUTPUT_DIR="${2:-$SCRIPT_DIR/output_$(basename "$TARGET_BINARY")}"

# Toolchain paths
GHIDRA_HEADLESS="${GHIDRA_HEADLESS:-/Applications/ghidra_12.1.2_PUBLIC/support/analyzeHeadless}"
JAVA_HOME_DIR="${JAVA_HOME:-/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home}"

if [ ! -x "$GHIDRA_HEADLESS" ]; then
    echo "[!] Error: Ghidra headless runner not found at: $GHIDRA_HEADLESS" >&2
    exit 1
fi

if [ ! -f "$TARGET_BINARY" ]; then
    echo "[!] Error: Target binary not found at: $TARGET_BINARY" >&2
    exit 1
fi

TEMP_PROJ_DIR="/tmp/ghidra_proj_$$"
TEMP_PROJ_NAME="OmniBlackAnalysis_$$"

cleanup() {
    rm -rf "$TEMP_PROJ_DIR" 2>/dev/null || true
}
trap cleanup EXIT

mkdir -p "$TEMP_PROJ_DIR"
mkdir -p "$OUTPUT_DIR"

export JAVA_HOME="$JAVA_HOME_DIR"
export PATH="$JAVA_HOME_DIR/bin:$PATH"

echo "=== OmniBlack Headless Binary Analyzer ==="
echo "Target Binary:   $TARGET_BINARY"
echo "Output Dir:      $OUTPUT_DIR"
echo "Ghidra Headless: $GHIDRA_HEADLESS"
echo "Java Home:       $JAVA_HOME_DIR"

OUTPUT_JSON="${OUTPUT_DIR}/analysis_summary.json"
OUTPUT_MD="${OUTPUT_DIR}/analysis_summary.md"

"$GHIDRA_HEADLESS" \
    "$TEMP_PROJ_DIR" "$TEMP_PROJ_NAME" \
    -import "$TARGET_BINARY" \
    -scriptPath "$SCRIPT_DIR" \
    -postScript "DockExtractAutomation.java" "$OUTPUT_JSON" "$OUTPUT_MD" \
    -noanalysis \
    -deleteProject

echo "=== Extraction Completed Successfully ==="
echo "Results written to: $OUTPUT_DIR"
