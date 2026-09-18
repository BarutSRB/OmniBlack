#!/usr/bin/env bash
# ==============================================================================
# scripts/dock_unload.sh
#
# Helper script to safely unload, disable, or restore Apple's Dock.app service.
#
# Context:
#   Apple's Dock.app runs as a per-user launchd job under `gui/<UID>/com.apple.Dock.agent`.
#   To allow OmniBlack to register as the primary Universal Owner without collision,
#   Dock.app must be removed from the user session.
#
# Usage:
#   ./scripts/dock_unload.sh unload   # Unload Dock for current session
#   ./scripts/dock_unload.sh disable  # Permanently disable Dock (survives reboot)
#   ./scripts/dock_unload.sh restore  # Re-enable and boot Dock back up
#   ./scripts/dock_unload.sh status   # Check current Dock service status
# ==============================================================================

set -euo pipefail

UID_NUM="$(id -u)"
SERVICE_NAME="gui/${UID_NUM}/com.apple.Dock.agent"
DOCK_PLIST="/System/Library/LaunchAgents/com.apple.Dock.plist"

case "${1:-status}" in
    unload)
        echo "==> Unloading Dock.app for GUI session ${UID_NUM}..."
        # If Dock is running, bootout terminates it without relaunching if KeepAlive is overridden
        launchctl bootout "$SERVICE_NAME" 2>/dev/null || true
        killall Dock 2>/dev/null || true
        echo "✓ Dock.app unloaded. Current session is free for OmniBlack."
        ;;
    disable)
        echo "==> Permanently disabling Dock.app for GUI session ${UID_NUM}..."
        launchctl bootout "$SERVICE_NAME" 2>/dev/null || true
        killall Dock 2>/dev/null || true
        launchctl disable "$SERVICE_NAME"
        echo "✓ Dock.app permanently disabled in launchd. It will not restart on reboot."
        ;;
    restore)
        echo "==> Re-enabling and restoring Apple Dock.app..."
        launchctl enable "$SERVICE_NAME" || true
        launchctl bootstrap "gui/${UID_NUM}" "$DOCK_PLIST" 2>/dev/null || true
        open -a "/System/Library/CoreServices/Dock.app" 2>/dev/null || true
        echo "✓ Apple Dock.app restored."
        ;;
    status)
        echo "==> Checking Dock service status in launchd:"
        if launchctl print "$SERVICE_NAME" 2>&1 | grep -E "(state =|pid =)"; then
            echo "Status: Dock service is loaded."
        else
            echo "Status: Dock service is NOT loaded / disabled."
        fi
        if pgrep -x Dock >/dev/null 2>&1; then
            echo "Process: Dock process is running (PID: $(pgrep -x Dock))."
        else
            echo "Process: No active Dock process found."
        fi
        ;;
    *)
        echo "Usage: $(basename "$0") {unload|disable|restore|status}"
        exit 1
        ;;
esac
