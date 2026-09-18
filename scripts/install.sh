#!/usr/bin/env bash
# ==============================================================================
# scripts/install.sh
#
# Production installer for OmniBlack standalone window manager & shell.
# Installs:
#   - omniblackd           -> /usr/local/bin/omniblackd
#   - omniblack-watchdog   -> /usr/local/bin/omniblack-watchdog
#   - dock_unload.sh       -> /usr/local/share/omniblack/dock_unload.sh
#   - entitlements.plist   -> /usr/local/share/omniblack/entitlements.plist
#
# Options:
#   --prefix <dir>         Target binary directory (default: /usr/local/bin).
#   --skip-build           Use existing release binaries without rebuilding.
#   --identity <name>      Codesigning identity to use during build (default: "-").
#   --uninstall            Uninstall OmniBlack binaries and support files.
#   -h, --help             Display this help message.
# ==============================================================================

set -euo pipefail

# Formatting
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

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

PREFIX="/usr/local/bin"
SHARE_DIR="/usr/local/share/omniblack"
SKIP_BUILD=0
SIGNING_IDENTITY="-"
UNINSTALL=0

show_help() {
    cat << EOF
Usage: $(basename "$0") [OPTIONS]

Installs OmniBlack release binaries and fail-safe watchdog tools.

Options:
  --prefix DIR           Target installation directory (default: /usr/local/bin).
  --share-dir DIR        Directory for shared helper scripts (default: /usr/local/share/omniblack).
  --skip-build           Install existing pre-built release binaries.
  --identity NAME        Codesigning certificate name/identity (default: "-").
  --uninstall            Remove OmniBlack binaries and support files.
  -h, --help             Display this help text and exit.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --prefix)
            PREFIX="$2"
            shift 2
            ;;
        --share-dir)
            SHARE_DIR="$2"
            shift 2
            ;;
        --skip-build)
            SKIP_BUILD=1
            shift
            ;;
        --identity)
            SIGNING_IDENTITY="$2"
            shift 2
            ;;
        --uninstall)
            UNINSTALL=1
            shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            show_help >&2
            exit 1
            ;;
    esac
done

# ------------------------------------------------------------------------------
# Uninstallation Mode
# ------------------------------------------------------------------------------
if [ "$UNINSTALL" -eq 1 ]; then
    log_step "Uninstalling OmniBlack..."

    SUDO=""
    if [ ! -w "$PREFIX" ] && [ -d "$PREFIX" ]; then
        SUDO="sudo"
    fi

    for bin in omniblackd omniblack-watchdog; do
        if [ -f "$PREFIX/$bin" ]; then
            log_info "Removing $PREFIX/$bin..."
            $SUDO rm -f "$PREFIX/$bin"
        fi
    done

    if [ -d "$SHARE_DIR" ]; then
        log_info "Removing $SHARE_DIR..."
        $SUDO rm -rf "$SHARE_DIR"
    fi

    log_success "OmniBlack uninstalled cleanly."
    exit 0
fi

# ------------------------------------------------------------------------------
# 1. Build & Codesign Stage
# ------------------------------------------------------------------------------
if [ "$SKIP_BUILD" -eq 0 ]; then
    log_step "Building and Signing Release Binaries..."
    "$REPO_ROOT/scripts/build_and_sign.sh" --release "$SIGNING_IDENTITY"
fi

BIN_DIR="$(cd "$REPO_ROOT" && swift build -c release --show-bin-path)"

if [ ! -f "$BIN_DIR/omniblackd" ] || [ ! -f "$BIN_DIR/omniblack-watchdog" ]; then
    log_error "Binaries not found in $BIN_DIR. Run without --skip-build to compile first."
    exit 1
fi

# ------------------------------------------------------------------------------
# 2. Destination Preparation & Privileges
# ------------------------------------------------------------------------------
log_step "Preparing Installation Target: $PREFIX"

SUDO=""
if [ ! -d "$PREFIX" ]; then
    if mkdir -p "$PREFIX" 2>/dev/null; then
        :
    else
        SUDO="sudo"
        sudo mkdir -p "$PREFIX"
    fi
elif [ ! -w "$PREFIX" ]; then
    SUDO="sudo"
fi

if [ ! -d "$SHARE_DIR" ]; then
    if mkdir -p "$SHARE_DIR" 2>/dev/null; then
        :
    else
        $SUDO mkdir -p "$SHARE_DIR"
    fi
fi

# ------------------------------------------------------------------------------
# 3. Installing Executables
# ------------------------------------------------------------------------------
log_step "Deploying Binaries"

for bin in omniblackd omniblack-watchdog; do
    log_info "Installing $bin -> $PREFIX/$bin"
    $SUDO install -m 755 "$BIN_DIR/$bin" "$PREFIX/$bin"
done

# Copy helper scripts and entitlements
if [ -f "$REPO_ROOT/scripts/dock_unload.sh" ]; then
    $SUDO install -m 755 "$REPO_ROOT/scripts/dock_unload.sh" "$SHARE_DIR/dock_unload.sh"
    log_info "Installed dock_unload.sh -> $SHARE_DIR/dock_unload.sh"
fi

if [ -f "$REPO_ROOT/entitlements.plist" ]; then
    $SUDO install -m 644 "$REPO_ROOT/entitlements.plist" "$SHARE_DIR/entitlements.plist"
    log_info "Installed entitlements.plist -> $SHARE_DIR/entitlements.plist"
fi

# ------------------------------------------------------------------------------
# 4. Post-Install Verification
# ------------------------------------------------------------------------------
log_step "Verifying Installed Binaries"

"$PREFIX/omniblackd" --version
"$PREFIX/omniblack-watchdog" --version

echo ""
log_success "OmniBlack installation completed successfully!"
echo ""
echo "Quick Start:"
echo "  1. Run environment diagnostics:"
echo "     omniblackd --check-env"
echo ""
echo "  2. Start OmniBlack under watchdog supervision:"
echo "     omniblack-watchdog -- --status-bar --desktop-shell"
echo ""
echo "  3. To restore Apple's native Dock if needed:"
echo "     omniblack-watchdog --restore-dock"
echo ""
