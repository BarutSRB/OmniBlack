import subprocess
import sys

suites = [
    "OmniCoreTests.DwindleTests/",
    "OmniCoreTests.HardwareTouchAdversarialTests/",
    "OmniCoreTests.HardwareTouchListenerTests/",
    "OmniCoreTests.LiveWindowManagerConcurrencyTests/",
    "OmniCoreTests.LiveWindowManagerTests/",
    "OmniCoreTests.MachPortDeadNameStressTests/",
    "OmniCoreTests.OmniCoreTests/",
    "OmniCoreTests.OverviewLayoutEngineAdversarialTests/",
    "OmniCoreTests.OverviewLayoutEngineStressTests/",
    "OmniCoreTests.OverviewLayoutEngineTests/",
    "OmniCoreTests.Phase3Tests/",
    "OmniCoreTests.Phase4Tests/",
    "OmniCoreTests.Phase5IntegrationTests/",
    "OmniCoreTests.WatchdogSupervisorAdversarialTests/",
    "OmniCoreTests.WatchdogSupervisorBackoffTests/",
    "OmniCoreTests.WindowFilteringMatrixTests/"
]

header = f"{'Suite':<45} | {'Normal':<8} | {'Normal Time':<14} | {'ASan':<8} | {'ASan Time':<14}"
print(header)
print("-" * len(header))

for s in suites:
    # Normal run
    cmd_normal = ["swift", "test", "--filter", s]
    p_norm = subprocess.run(cmd_normal, capture_output=True, text=True, cwd="/Users/barut/OmniBlack")
    status_norm = "PASS" if p_norm.returncode == 0 else "FAIL"
    t_norm = "N/A"
    for line in p_norm.stdout.splitlines():
        if "passed after" in line or "failed after" in line:
            t_norm = line.split("after")[-1].strip().rstrip(".")

    # ASan run
    cmd_asan = ["swift", "test", "--sanitize=address", "--filter", s]
    p_asan = subprocess.run(cmd_asan, capture_output=True, text=True, cwd="/Users/barut/OmniBlack")
    status_asan = "PASS" if p_asan.returncode == 0 else "FAIL"
    t_asan = "N/A"
    for line in p_asan.stdout.splitlines():
        if "passed after" in line or "failed after" in line:
            t_asan = line.split("after")[-1].strip().rstrip(".")

    display_name = s.replace("OmniCoreTests.", "").rstrip("/")
    print(f"{display_name:<45} | {status_norm:<8} | {t_norm:<14} | {status_asan:<8} | {t_asan:<14}", flush=True)
