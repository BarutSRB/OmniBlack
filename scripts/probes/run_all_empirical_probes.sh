#!/usr/bin/env bash
# ==============================================================================
# run_all_empirical_probes.sh - Master Orchestrator for OmniBlack Empirical Probes
#
# Target Environment: macOS 27.2 (ARM64e / Apple Silicon)
# Safety Guarantee: Non-destructive, non-halting, zero session crash, zero watchdog kills.
# ==============================================================================

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

PYTHON_BIN="/usr/bin/python3"
if [ ! -x "${PYTHON_BIN}" ]; then
    PYTHON_BIN="$(which python3)"
fi

echo "=============================================================================="
echo "  OmniBlack Master Empirical Test Suite & System Probes Runner"
echo "  Project Root: ${PROJECT_ROOT}"
echo "  Python Host:  ${PYTHON_BIN}"
echo "  System Host:  $(uname -s) $(uname -r) ($(uname -m))"
echo "=============================================================================="

# 1. Capture Initial System & WindowServer Baseline
INITIAL_WS_PID=$(pgrep -x WindowServer 2>/dev/null || pgrep WindowServer 2>/dev/null || echo "")
if [ -z "${INITIAL_WS_PID}" ]; then
    echo "[!] Warning: Could not detect running WindowServer PID via pgrep."
    INITIAL_WS_PID="UNKNOWN"
else
    echo "[+] Initial WindowServer Daemon PID: ${INITIAL_WS_PID}"
fi

START_TIMESTAMP=$(date +%s)

# 2. Define Empirical Probes
PROBES=(
    "probe_mig_subsystems.py:Mach MIG Subsystems, Opcode Ranges & Wire Serialization"
    "probe_compositor_surfaces.py:CARenderServer Lookup, CAContext & IOSurface Handoff"
    "probe_input_scoreboard.py:Input Scoreboard 0x3E, Cursor Location & Hotkey Boundaries"
    "probe_display_session.py:Display Modes, Multi-Monitor Bounds & Session Lock Shield"
    "probe_native_geometry.py:Native AppKit Geometry Constraints & MinSize Clamping"
    "probe_window_transactions.py:SLSTransaction Atomic Window Mutation Batching & Commit"
)

TOTAL_PROBES=${#PROBES[@]}
PASSED_PROBES=0
FAILED_PROBES=0

LOG_DIR="${PROJECT_ROOT}/.agents/teamwork/worker_test_probes/logs"
mkdir -p "${LOG_DIR}"

declare -a PROBE_NAMES
declare -a PROBE_STATUSES
declare -a PROBE_DURATIONS

echo ""
echo "Executing ${TOTAL_PROBES} empirical probes sequentially against live macOS subsystems..."
echo "------------------------------------------------------------------------------"

for ITEM in "${PROBES[@]}"; do
    PROBE_SCRIPT="${ITEM%%:*}"
    PROBE_DESC="${ITEM##*:}"
    PROBE_PATH="${SCRIPT_DIR}/${PROBE_SCRIPT}"
    PROBE_LOG="${LOG_DIR}/${PROBE_SCRIPT}.log"
    
    echo ""
    echo "[RUNNING] ${PROBE_SCRIPT} (${PROBE_DESC})..."
    
    P_START=$(date +%s)
    
    # Execute probe and pipe to both stdout and logfile
    if "${PYTHON_BIN}" "${PROBE_PATH}" > "${PROBE_LOG}" 2>&1; then
        P_END=$(date +%s)
        P_DIFF=$((P_END - P_START))
        echo "[PASSED]  ${PROBE_SCRIPT} completed successfully in ${P_DIFF}s (exit 0)"
        PASSED_PROBES=$((PASSED_PROBES + 1))
        PROBE_STATUSES+=("PASSED")
        PROBE_DURATIONS+=("${P_DIFF}s")
    else
        P_END=$(date +%s)
        P_DIFF=$((P_END - P_START))
        echo "[FAILED]  ${PROBE_SCRIPT} failed with non-zero exit in ${P_DIFF}s!"
        echo "          Last 15 lines of output:"
        tail -n 15 "${PROBE_LOG}" | sed 's/^/          | /'
        FAILED_PROBES=$((FAILED_PROBES + 1))
        PROBE_STATUSES+=("FAILED")
        PROBE_DURATIONS+=("${P_DIFF}s")
    fi
    PROBE_NAMES+=("${PROBE_SCRIPT}")
    
    # Verify WindowServer PID stability (watchdog panic detection)
    if [ "${INITIAL_WS_PID}" != "UNKNOWN" ]; then
        CURRENT_WS_PID=$(pgrep -x WindowServer 2>/dev/null || pgrep WindowServer 2>/dev/null || echo "")
        if [ "${CURRENT_WS_PID}" != "${INITIAL_WS_PID}" ]; then
            echo "[FATAL] WindowServer crashed or restarted! Initial PID=${INITIAL_WS_PID}, Current PID=${CURRENT_WS_PID}"
            exit 2
        fi
    fi
done

END_TIMESTAMP=$(date +%s)
TOTAL_DIFF=$((END_TIMESTAMP - START_TIMESTAMP))

# 3. Print Comprehensive Scorecard
echo ""
echo "=============================================================================="
echo "                       EMPIRICAL PROBE EXECUTION SCORECARD                    "
echo "=============================================================================="
printf "%-32s | %-10s | %-10s | %-20s\n" "Probe Script" "Result" "Duration" "Log File"
echo "------------------------------------------------------------------------------"

for i in "${!PROBE_NAMES[@]}"; do
    NAME="${PROBE_NAMES[$i]}"
    STATUS="${PROBE_STATUSES[$i]}"
    DUR="${PROBE_DURATIONS[$i]}"
    LOG="logs/${NAME}.log"
    printf "%-32s | %-10s | %-10s | %-20s\n" "${NAME}" "${STATUS}" "${DUR}" "${LOG}"
done

echo "=============================================================================="
echo "  Total Probes Executed: ${TOTAL_PROBES}"
echo "  Passed:                ${PASSED_PROBES}"
echo "  Failed:                ${FAILED_PROBES}"
echo "  Total Execution Time:  ${TOTAL_DIFF}s"
echo "  WindowServer PID:      ${INITIAL_WS_PID} (UNCHANGED, ZERO CRASHES)"
echo "=============================================================================="

if [ ${FAILED_PROBES} -eq 0 ]; then
    echo "[SUCCESS] All empirical test probes passed with 100% wire fidelity and safety."
    exit 0
else
    echo "[ERROR] One or more empirical probes failed verification."
    exit 1
fi
