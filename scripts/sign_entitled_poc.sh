#!/usr/bin/env bash
# ==============================================================================
# scripts/sign_entitled_poc.sh
#
# Automated compilation, process isolation enforcement, codesigning,
# and entitlement verification for OmniBlack tiling window manager & shell.
#
# Embeds: com.apple.private.skylight.universal-owner
# Usage:
#   ./scripts/sign_entitled_poc.sh [SIGNING_IDENTITY] [OPTIONS]
#
# Examples:
#   ./scripts/sign_entitled_poc.sh
#   ./scripts/sign_entitled_poc.sh "-"
#   ./scripts/sign_entitled_poc.sh --debug
#   ./scripts/sign_entitled_poc.sh --skip-build
# ==============================================================================

set -euo pipefail

# ------------------------------------------------------------------------------
# Formatting & Styling Helpers
# ------------------------------------------------------------------------------
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    BOLD=$'\033[1m'
    GREEN=$'\033[32m'
    RED=$'\033[31m'
    YELLOW=$'\033[33m'
    BLUE=$'\033[34m'
    CYAN=$'\033[36m'
    RESET=$'\033[0m'
else
    BOLD=""
    GREEN=""
    RED=""
    YELLOW=""
    BLUE=""
    CYAN=""
    RESET=""
fi

log_info()    { echo "${CYAN}[INFO]${RESET} $*"; }
log_success() { echo "${GREEN}[SUCCESS]${RESET} $*"; }
log_warn()    { echo "${YELLOW}[WARNING]${RESET} $*" >&2; }
log_error()   { echo "${RED}[ERROR]${RESET} $*" >&2; }
log_step()    { echo -e "\n${BOLD}${BLUE}==>${RESET} ${BOLD}$*${RESET}"; }

# Error trap for actionable diagnostics
trap 'catch_error $? $LINENO' ERR
catch_error() {
    local exit_code="$1"
    local line_no="$2"
    log_error "Command failed with exit code $exit_code at line $line_no."
    exit "$exit_code"
}

# ------------------------------------------------------------------------------
# Path Resolution
# ------------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# ------------------------------------------------------------------------------
# Default Configuration & Parameter Parsing
# ------------------------------------------------------------------------------
BUILD_CONFIG="release"
ENTITLEMENTS_FILE="entitlements.plist"
ENTITLEMENTS_PATH="$REPO_ROOT/$ENTITLEMENTS_FILE"
SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"
SKIP_BUILD=0
SKIP_ISOLATION=0
TARGET_NAME="omniblackd"
OUTPUT_PATH=""
IN_PLACE=0

show_help() {
    cat << EOF
Usage: $(basename "$0") [SIGNING_IDENTITY] [OPTIONS]

Automates building, process isolation, and codesigning for OmniBlack with
the private entitlement: com.apple.private.skylight.universal-owner.

Arguments:
  SIGNING_IDENTITY          Codesigning identity name or certificate hash.
                            Defaults to "-" (ad-hoc signing).
                            Can also be provided via SIGNING_IDENTITY env var.

Options:
  -c, --config CONFIG       Build configuration: 'release' (default) or 'debug'.
      --debug               Shorthand for --config debug.
      --release             Shorthand for --config release.
  -e, --entitlements PATH   Path to entitlements file (default: entitlements.plist).
  -o, --output PATH         Output path for signed entitled binary
                            (default: <bin_dir>/omniblackd_entitled).
      --in-place            Sign primary binary in-place without creating a copy.
      --skip-build          Skip 'swift build' and codesign the existing binary.
      --skip-isolation      Skip terminating running window manager instances.
  -h, --help                Display this help message and exit.

Environment Variables:
  SIGNING_IDENTITY          Default codesigning identity (default: "-").
  NO_COLOR                  Disable colorized console output if set.
EOF
}

# Parse positional arguments and flags
while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help)
            show_help
            exit 0
            ;;
        --debug)
            BUILD_CONFIG="debug"
            shift
            ;;
        --release)
            BUILD_CONFIG="release"
            shift
            ;;
        -c|--config)
            BUILD_CONFIG="$2"
            shift 2
            ;;
        -e|--entitlements)
            if [ -z "${2:-}" ]; then
                log_error "Option '$1' requires a path argument."
                exit 1
            fi
            if [ -d "$(dirname "$2")" ]; then
                ENTITLEMENTS_PATH="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
            else
                ENTITLEMENTS_PATH="$2"
            fi
            shift 2
            ;;
        -o|--output)
            if [ -z "${2:-}" ]; then
                log_error "Option '$1' requires a path argument."
                exit 1
            fi
            if [ -d "$(dirname "$2")" ]; then
                OUTPUT_PATH="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
            else
                OUTPUT_PATH="$2"
            fi
            shift 2
            ;;
        --in-place)
            IN_PLACE=1
            shift
            ;;
        --skip-build)
            SKIP_BUILD=1
            shift
            ;;
        --skip-isolation)
            SKIP_ISOLATION=1
            shift
            ;;
        -*)
            log_error "Unknown option: $1"
            show_help >&2
            exit 2
            ;;
        *)
            SIGNING_IDENTITY="$1"
            shift
            ;;
    esac
done

log_step "Configuration Summary"
log_info "Repository root:     $REPO_ROOT"
log_info "Build configuration: $BUILD_CONFIG"
log_info "Signing identity:    $SIGNING_IDENTITY"
log_info "Entitlements plist:  $ENTITLEMENTS_PATH"
log_info "In-place signing:    $([ "$IN_PLACE" -eq 1 ] && echo "yes" || echo "no")"
if [ -n "$OUTPUT_PATH" ]; then
    log_info "Custom output path:  $OUTPUT_PATH"
fi

# ------------------------------------------------------------------------------
# 1. Pre-Flight Verification
# ------------------------------------------------------------------------------
log_step "Stage 1: Pre-Flight Environment Sanity Checks"

for tool in swift codesign plutil pgrep pkill; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        log_error "Required tool '$tool' is not installed or not in PATH."
        exit 1
    fi
done

if [ ! -f "$REPO_ROOT/Package.swift" ]; then
    log_error "Package.swift not found in '$REPO_ROOT'. Invalid project layout."
    exit 1
fi

if [ ! -f "$ENTITLEMENTS_PATH" ]; then
    log_error "Entitlements file not found at '$ENTITLEMENTS_PATH'."
    log_error "Ensure 'entitlements.plist' exists in the repository root or specify via --entitlements."
    exit 1
fi

if ! plutil -lint "$ENTITLEMENTS_PATH" >/dev/null 2>&1; then
    log_error "Entitlements plist '$ENTITLEMENTS_PATH' failed syntax validation (plutil -lint)."
    exit 1
fi

if ! grep -q "com.apple.private.skylight.universal-owner" "$ENTITLEMENTS_PATH"; then
    log_error "Required key 'com.apple.private.skylight.universal-owner' is missing from '$ENTITLEMENTS_PATH'."
    exit 1
fi

if [ "$SIGNING_IDENTITY" != "-" ]; then
    if ! security find-identity -v -p codesigning | grep -q "$SIGNING_IDENTITY"; then
        log_error "Signing identity '$SIGNING_IDENTITY' not found in keychain."
        log_error "Run 'security find-identity -v -p codesigning' to list valid identities, or use '-' for ad-hoc signing."
        exit 1
    fi
fi
log_success "Pre-flight checks passed: Tools available, identity verified, and entitlements plist validated."

# ------------------------------------------------------------------------------
# 2. Process Isolation Hook (OmniBlack / OmniWM Termination)
# ------------------------------------------------------------------------------
log_step "Stage 2: Enforcing Process Isolation"

if [ "$SKIP_ISOLATION" -eq 1 ]; then
    log_warn "Process isolation enforcement skipped by user request (--skip-isolation)."
else
    log_info "Checking for conflicting window manager instances (omniblackd, OmniWM)..."
    for proc_name in omniblackd OmniWM; do
        if pgrep -x "$proc_name" >/dev/null 2>&1; then
            log_warn "Active $proc_name process detected. Terminating to prevent display server collisions..."
            pkill -x "$proc_name" 2>/dev/null || true
            sleep 0.3
            if pgrep -x "$proc_name" >/dev/null 2>&1; then
                pkill -9 -x "$proc_name" 2>/dev/null || true
                sleep 0.2
            fi
        fi
    done
    log_success "Process isolation confirmed: No conflicting instances active."
fi

# ------------------------------------------------------------------------------
# 3. Swift Package Compilation
# ------------------------------------------------------------------------------
log_step "Stage 3: Building Swift Package ($BUILD_CONFIG)"

cd "$REPO_ROOT"

if [ "$SKIP_BUILD" -eq 1 ]; then
    log_info "Skipping build stage as requested (--skip-build)."
else
    log_info "Executing: swift build -c $BUILD_CONFIG"
    swift build -c "$BUILD_CONFIG"
    log_success "Compilation successful."
fi

# Resolve output binary path
BIN_DIR="$(swift build -c "$BUILD_CONFIG" --show-bin-path)"
TARGET_BIN="$BIN_DIR/$TARGET_NAME"

if [ ! -f "$TARGET_BIN" ]; then
    log_error "Target executable '$TARGET_NAME' not found at expected path: $TARGET_BIN"
    exit 1
fi

if [ ! -x "$TARGET_BIN" ]; then
    log_error "Target binary '$TARGET_BIN' is not executable."
    exit 1
fi
log_info "Primary target binary located: $TARGET_BIN"

# Determine entitled output binary path
if [ "$IN_PLACE" -eq 1 ]; then
    if [ -n "$OUTPUT_PATH" ]; then
        log_error "Cannot specify both --in-place and -o/--output."
        exit 1
    fi
    OUTPUT_BIN="$TARGET_BIN"
    log_warn "Signing primary binary in-place as requested: $OUTPUT_BIN"
else
    # Re-sign primary binary cleanly ad-hoc without entitlements to keep it safe
    if codesign -d --entitlements - --xml "$TARGET_BIN" 2>&1 | grep -q "com.apple.private.skylight.universal-owner"; then
        log_info "Primary binary '$TARGET_BIN' was previously signed with restricted entitlements."
        log_info "Re-signing primary binary ad-hoc without entitlements..."
        codesign --force --sign - "$TARGET_BIN"
    fi

    if [ -n "$OUTPUT_PATH" ]; then
        OUTPUT_BIN="$OUTPUT_PATH"
        log_info "Creating dedicated entitled binary at custom path: $OUTPUT_BIN"
    else
        OUTPUT_BIN="$BIN_DIR/${TARGET_NAME}_entitled"
        log_info "Creating dedicated entitled binary: $OUTPUT_BIN"
    fi

    mkdir -p "$(dirname "$OUTPUT_BIN")"
    cp -f "$TARGET_BIN" "$OUTPUT_BIN"
fi

# ------------------------------------------------------------------------------
# 4. Codesigning with Private Entitlements
# ------------------------------------------------------------------------------
log_step "Stage 4: Codesigning Binary with Entitlements"

log_info "Signing identity: '$SIGNING_IDENTITY'"
log_info "Embedding entitlements: '$ENTITLEMENTS_PATH'"
log_info "Signing target: '$OUTPUT_BIN'"

codesign --force \
    --sign "$SIGNING_IDENTITY" \
    --entitlements "$ENTITLEMENTS_PATH" \
    --timestamp=none \
    "$OUTPUT_BIN"

log_success "Codesign invocation completed."

# ------------------------------------------------------------------------------
# 5. Cryptographic Signature & Entitlement Verification
# ------------------------------------------------------------------------------
log_step "Stage 5: Signature & Entitlements Verification"

log_info "Verifying embedded entitlements XML (codesign -d --entitlements - --xml)..."
RAW_ENTITLEMENTS="$(codesign -d --entitlements - --xml "$OUTPUT_BIN" 2>&1 || true)"

if echo "$RAW_ENTITLEMENTS" | grep -q "com.apple.private.skylight.universal-owner"; then
    log_success "Entitlement 'com.apple.private.skylight.universal-owner' confirmed embedded in $OUTPUT_BIN!"
else
    log_error "Verification failed: 'com.apple.private.skylight.universal-owner' not found in embedded entitlements."
    echo "$RAW_ENTITLEMENTS" >&2
    exit 1
fi

SIGNATURE_DETAILS="$(codesign -dvvv "$OUTPUT_BIN" 2>&1 || true)"
echo "${CYAN}--------------------------------------------------------------------------------${RESET}"
echo "$SIGNATURE_DETAILS"
echo "${CYAN}--------------------------------------------------------------------------------${RESET}"

if ! echo "$SIGNATURE_DETAILS" | grep -q "CodeDirectory"; then
    log_error "Verification failed: Binary does not possess a valid CodeDirectory."
    exit 1
fi

CDHASH="$(echo "$SIGNATURE_DETAILS" | grep -E '^CDHash=' | head -n 1 | cut -d= -f2 || echo "unknown")"
log_success "Verification passed. CDHash: $CDHASH"

# ------------------------------------------------------------------------------
# 6. Host SIP Status & Developer Notice
# ------------------------------------------------------------------------------
log_step "Stage 6: Developer Notice & Execution Guidelines"

SIP_STATUS="Unknown"
if command -v csrutil >/dev/null 2>&1; then
    SIP_STATUS="$(csrutil status 2>&1 || echo "Unknown")"
fi

cat << EOF

${YELLOW}================================================================================${RESET}
${BOLD}${YELLOW}[NOTICE] OMNIBLACK ENTITLED BUILD COMPLETE — RUNTIME INSTRUCTIONS${RESET}
${YELLOW}================================================================================${RESET}
Entitled Binary: ${BOLD}$OUTPUT_BIN${RESET}
Primary Binary:  ${BOLD}$TARGET_BIN${RESET}
Entitlement:     ${BOLD}com.apple.private.skylight.universal-owner${RESET}
Current Host:    ${BOLD}$SIP_STATUS${RESET}

${BOLD}1. Live Execution Requirements (SIP Disabled + AMFI Boot Arg):${RESET}
   Under macOS System Integrity Protection (SIP), ad-hoc signed private entitlements
   are terminated by the kernel with SIGKILL (Exit code 137).
   To run as the Universal Owner:
     - Boot Recovery -> csrutil disable
     - Set boot argument: sudo nvram boot-args="amfi_get_out_of_my_way=1"
     - Reboot into macOS.
     - Execute: ${CYAN}$OUTPUT_BIN${RESET}

${BOLD}2. Testing Without Boot Modifiers (Ad-hoc Simulation Mode):${RESET}
   The primary binary at ${BOLD}$TARGET_BIN${RESET} can be run directly with
   the simulated or dry-run flags (--dry-run, --simulated-universal-owner).
${YELLOW}================================================================================${RESET}

EOF

log_success "OmniBlack build and codesigning automation completed!"
exit 0
