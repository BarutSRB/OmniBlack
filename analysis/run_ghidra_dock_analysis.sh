#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# run_ghidra_dock_analysis.sh
# Automated Headless Ghidra Analyzer Runner for macOS Dock.app
# Milestone 1: Automated Headless Ghidra Decompilation & Symbol Extraction
# ==============================================================================

TARGET_BINARY="/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock"
GHIDRA_HEADLESS="/Applications/ghidra_12.1.2_PUBLIC/support/analyzeHeadless"
JAVA_HOME_DIR="/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="DockExtractAutomation.java"

OUTPUT_DIR="${1:-$SCRIPT_DIR}"
OUTPUT_JSON="${OUTPUT_DIR}/dock_analysis.json"
OUTPUT_MD="${OUTPUT_DIR}/dock_analysis.md"

TEMP_PROJ_DIR="/tmp/ghidra_dock_proj_$$"
TEMP_PROJ_NAME="DockAnalysis_$$"

echo "=== Headless Ghidra Analysis for Dock.app ==="
echo "Target Binary:   $TARGET_BINARY"
echo "Ghidra Headless: $GHIDRA_HEADLESS"
echo "Java Home:       $JAVA_HOME_DIR"
echo "Script:          $SCRIPT_DIR/$SCRIPT_NAME"
echo "Output Dir:      $OUTPUT_DIR"
echo "Temp Project:    $TEMP_PROJ_DIR"

cleanup() {
    rm -rf "$TEMP_PROJ_DIR" 2>/dev/null || true
}
trap cleanup EXIT

mkdir -p "$TEMP_PROJ_DIR"
mkdir -p "$OUTPUT_DIR"

export JAVA_HOME="$JAVA_HOME_DIR"
export PATH="/opt/homebrew/opt/openjdk/bin:$PATH"

# Run Ghidra headless analysis non-interactively
"$GHIDRA_HEADLESS" \
    "$TEMP_PROJ_DIR" "$TEMP_PROJ_NAME" \
    -import "$TARGET_BINARY" \
    -scriptPath "$SCRIPT_DIR" \
    -postScript "$SCRIPT_NAME" "$OUTPUT_JSON" "$OUTPUT_MD" \
    -noanalysis \
    -deleteProject

echo "=== Ghidra Symbol Extraction Completed ==="

# Synthesize catalogs
echo "=== Synthesizing Mach IPC and SkyLight Catalogs ==="
python3 "${SCRIPT_DIR}/generate_catalogs.py"

# Validate JSON outputs
echo "=== Validating Machine-Readable JSON Catalogs ==="
python3 -m json.tool "${OUTPUT_DIR}/mach_ipc_catalog.json" > /dev/null
echo "✓ mach_ipc_catalog.json validated"

python3 -m json.tool "${OUTPUT_DIR}/skylight_api_catalog.json" > /dev/null
echo "✓ skylight_api_catalog.json validated"

echo "=== Analysis Finished Successfully ==="
echo "Generated Artifacts:"
ls -lh "${OUTPUT_DIR}/mach_ipc_catalog.json" \
       "${OUTPUT_DIR}/mach_ipc_catalog.md" \
       "${OUTPUT_DIR}/skylight_api_catalog.json" \
       "${OUTPUT_DIR}/skylight_api_catalog.md" \
       "${OUTPUT_DIR}/spaces_architecture.md" \
       "${OUTPUT_DIR}/README.md"
