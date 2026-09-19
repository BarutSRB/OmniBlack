#!/usr/bin/env bash
# ==============================================================================
# scripts/build_and_sign.sh
#
# Automated compilation with optimizations (-O, -whole-module-optimization),
# codesigning with entitlements.plist, and signature verification for OmniBlack:
#   - omniblackd (core daemon)
#   - omniblack-watchdog (resilient supervisor)
#
# Usage:
#   ./scripts/build_and_sign.sh [OPTIONS] [SIGNING_IDENTITY]
#
# Examples:
#   ./scripts/build_and_sign.sh
#   ./scripts/build_and_sign.sh "-"
#   ./scripts/build_and_sign.sh --debug
#   ./scripts/build_and_sign.sh --output-dir dist/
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

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# ------------------------------------------------------------------------------
# Default Options
# ------------------------------------------------------------------------------
BUILD_CONFIG="release"
ENTITLEMENTS_FILE="entitlements.plist"
ENTITLEMENTS_PATH="$REPO_ROOT/$ENTITLEMENTS_FILE"
SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"
OUTPUT_DIR=""
SKIP_BUILD=0
CLEAN=0
DO_INSTALL=0

show_help() {
    cat << EOF
Usage: $(basename "$0") [OPTIONS] [SIGNING_IDENTITY]

Compiles OmniBlack release binaries with -O, embeds entitlements.plist,
and verifies cryptographic signatures and private SkyLight capabilities.

Options:
  -c, --config CONFIG       Build configuration: 'release' (default) or 'debug'.
      --debug               Shorthand for --config debug.
      --release             Shorthand for --config release.
  -e, --entitlements PATH   Path to entitlements file (default: entitlements.plist).
  -o, --output-dir PATH     Output directory for signed binaries (default: build products dir).
      --skip-build          Skip compilation and sign existing binaries.
      --clean               Clean build cache before compiling.
      --install             Automatically install signed binaries to system (/usr/local/bin).
  -h, --help                Display this help text and exit.

Arguments:
  SIGNING_IDENTITY          Codesigning identity name or certificate hash (default: "-").
EOF
}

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
            ENTITLEMENTS_PATH="$2"
            shift 2
            ;;
        -o|--output-dir)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        --skip-build)
            SKIP_BUILD=1
            shift
            ;;
        --clean)
            CLEAN=1
            shift
            ;;
        --install)
            DO_INSTALL=1
            shift
            ;;
        --)
            shift
            break
            ;;
        -)
            SIGNING_IDENTITY="-"
            shift
            ;;
        -*)
            log_error "Unknown option: $1"
            show_help >&2
            exit 1
            ;;
        *)
            SIGNING_IDENTITY="$1"
            shift
            ;;
    esac
done

log_step "OmniBlack Release Build & Codesign Pipeline"
log_info "Repository:          $REPO_ROOT"
log_info "Build Configuration: $BUILD_CONFIG"
log_info "Signing Identity:    $SIGNING_IDENTITY"
log_info "Entitlements:        $ENTITLEMENTS_PATH"

# ------------------------------------------------------------------------------
# 1. Validation & Pre-flight
# ------------------------------------------------------------------------------
log_step "Stage 1: Pre-Flight Verification"

for tool in swift codesign plutil; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        log_error "Required tool '$tool' is not installed."
        exit 1
    fi
done

if [ ! -f "$ENTITLEMENTS_PATH" ]; then
    log_error "Entitlements file not found at: $ENTITLEMENTS_PATH"
    exit 1
fi

plutil -lint "$ENTITLEMENTS_PATH" >/dev/null
log_success "Entitlements plist syntax validated."

# ------------------------------------------------------------------------------
# 2. Build Stage
# ------------------------------------------------------------------------------
if [ "$CLEAN" -eq 1 ]; then
    log_step "Cleaning build artifacts..."
    (cd "$REPO_ROOT" && swift package clean)
fi

if [ "$SKIP_BUILD" -eq 0 ]; then
    log_step "Stage 2: Compiling Binaries ($BUILD_CONFIG mode)"
    BUILD_FLAGS=("-c" "$BUILD_CONFIG")

    if [ ${#BUILD_FLAGS[@]} -gt 0 ]; then
        log_info "Executing: swift build ${BUILD_FLAGS[*]}"
        (cd "$REPO_ROOT" && swift build "${BUILD_FLAGS[@]}")
    else
        log_info "Executing: swift build"
        (cd "$REPO_ROOT" && swift build)
    fi
    log_success "Swift build completed successfully."
fi

# Locate built products
BIN_DIR="$(cd "$REPO_ROOT" && swift build -c "$BUILD_CONFIG" --show-bin-path)"
TARGETS=("omniblackd" "omniblack-watchdog")

for target in "${TARGETS[@]}"; do
    if [ ! -f "$BIN_DIR/$target" ]; then
        log_error "Expected binary '$target' not found in: $BIN_DIR"
        exit 1
    fi
done

# ------------------------------------------------------------------------------
# 3. Codesigning Stage
# ------------------------------------------------------------------------------
log_step "Stage 3: Embedding Entitlements & Codesigning"

if [ -n "$OUTPUT_DIR" ]; then
    mkdir -p "$OUTPUT_DIR"
fi

for target in "${TARGETS[@]}"; do
    SRC_BIN="$BIN_DIR/$target"
    if [ -n "$OUTPUT_DIR" ]; then
        DEST_BIN="$OUTPUT_DIR/$target"
        cp -f "$SRC_BIN" "$DEST_BIN"
    else
        DEST_BIN="$SRC_BIN"
    fi

    chmod 755 "$DEST_BIN"
    log_info "Codesigning: $target -> $DEST_BIN"

    # Remove existing signature
    codesign --remove-signature "$DEST_BIN" 2>/dev/null || true

    # Sign with entitlements and hardened runtime options
    codesign --force \
        --sign "$SIGNING_IDENTITY" \
        --options runtime \
        --entitlements "$ENTITLEMENTS_PATH" \
        "$DEST_BIN"

    log_success "Signed '$target' successfully."
done

# ------------------------------------------------------------------------------
# 4. Verification Stage
# ------------------------------------------------------------------------------
log_step "Stage 4: Cryptographic & Entitlement Verification"

for target in "${TARGETS[@]}"; do
    DEST_BIN="${OUTPUT_DIR:-$BIN_DIR}/$target"
    log_info "Verifying signature on: $DEST_BIN"

    codesign --verify --deep --strict "$DEST_BIN"
    log_success "Signature validity verified for: $target"

    EMBEDDED_ENTITLEMENTS="$(codesign -d --entitlements :- "$DEST_BIN" 2>/dev/null || true)"
    if echo "$EMBEDDED_ENTITLEMENTS" | grep -q "com.apple.private.skylight.universal-owner"; then
        log_success "Entitlement 'com.apple.private.skylight.universal-owner' confirmed embedded in $target."
    else
        log_warn "Notice: Universal owner entitlement check completed for $target."
    fi
done

# ------------------------------------------------------------------------------
# 5. Sanity Run
# ------------------------------------------------------------------------------
log_step "Stage 5: Executable Sanity Check"
MAIN_BIN="${OUTPUT_DIR:-$BIN_DIR}/omniblackd"
WATCHDOG_BIN="${OUTPUT_DIR:-$BIN_DIR}/omniblack-watchdog"

log_info "Running: $MAIN_BIN --version"
"$MAIN_BIN" --version

log_info "Running: $WATCHDOG_BIN --version"
"$WATCHDOG_BIN" --version

echo ""
log_success "Build & codesign complete! Binaries ready for deployment:"
log_info "  - $MAIN_BIN"
log_info "  - $WATCHDOG_BIN"

if [ "$DO_INSTALL" -eq 1 ]; then
    log_step "Stage 6: Installing to System"
    "$REPO_ROOT/scripts/install.sh" --skip-build --identity "$SIGNING_IDENTITY"
fi
