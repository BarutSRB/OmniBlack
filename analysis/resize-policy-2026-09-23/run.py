import json
import argparse
import pathlib
import queue
import subprocess
import threading
import time
import tempfile

root = pathlib.Path(__file__).parent
parser = argparse.ArgumentParser(description="Compare installed AppKit with an opt-in disposable-process resize-policy experiment.")
parser.add_argument("--policy-experiment", action="store_true")
parser.add_argument("--output", type=pathlib.Path, required=True)
options = parser.parse_args()
options.output.mkdir(parents=True, exist_ok=True)
build = tempfile.TemporaryDirectory(prefix="omniblack-policy-build-")
build_root = pathlib.Path(build.name)
subprocess.run(["clang", "-fobjc-arc", "-fblocks", "-Wall", "-Wextra", "-Werror", "-framework", "AppKit", "-framework", "QuartzCore", str(root / "fixture.m"), "-o", str(build_root / "fixture")], check=True)
subprocess.run(["clang", "-Wall", "-Wextra", "-Werror", "-framework", "CoreGraphics", "-framework", "CoreFoundation", str(root / "server_probe.c"), "-o", str(build_root / "server-probe")], check=True)
all_lines = []

class Peer:
    def __init__(self, name, args):
        self.name = name
        self.process = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
        self.queue = queue.Queue()
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        for line in self.process.stdout:
            line = line.rstrip()
            all_lines.append(f"{self.name}: {line}")
            self.queue.put(line)
        self.queue.put(None)

    def until(self, marker):
        lines = []
        deadline = time.monotonic() + 10
        while True:
            line = self.queue.get(timeout=max(0, deadline - time.monotonic()))
            if line is None:
                raise RuntimeError(f"{self.name} exited early")
            lines.append(line)
            if line.startswith(marker):
                return lines

    def command(self, value):
        all_lines.append(f"SEND {self.name}: {value}")
        self.process.stdin.write(value + "\n")
        self.process.stdin.flush()
        return self.until("DONE")

    def close(self):
        self.process.stdin.write("quit\n")
        self.process.stdin.flush()
        return self.process.wait(timeout=10)

result = {"mode": "isolated_self_process_OS_receiver_policy_experiment" if options.policy_experiment else "installed_AppKit_control", "external_backend_verified": False, "cases": []}
target = observer = None
try:
    target = Peer("target", [str(build_root / "fixture")] + (["--policy-experiment"] if options.policy_experiment else []))
    result["initial"] = target.until("READY")
    states = [line.split() for line in result["initial"] if line.startswith("STATE ")]
    wid = int(states[0][1])
    sibling = states[1][1:]
    observer = Peer("observer", [str(build_root / "server-probe"), str(wid)])
    observer.until("READY")
    commands = ["ax", "native", "reset", "wmframe", "reset", "wmframefree", "reset", "wmsize", "reset", "wmsize", "reset", "wmframe", "reset", "ax"]
    for command in commands:
        client = target.command(command)
        state = next(line.split() for line in client if line.startswith(f"STATE {wid} "))
        width, height = map(int, state[4:6])
        wanted = (720, 552) if command == "reset" else (300, 200) if command == "native" or (command.startswith("wm") and options.policy_experiment) else (640, 480)
        if (width, height) != wanted or state[8:10] != ["640", "480"]:
            raise RuntimeError(f"Unexpected native/minimum size {state}")
        other = next(line.split()[1:] for line in client if line.startswith(f"STATE {sibling[0]} "))
        if other[:-1] != sibling[:-1]:
            raise RuntimeError(f"Sibling changed {other}")
        if not any(line.startswith(f"DRAW {wid} {width} {height - 32} ") for line in client):
            raise RuntimeError(f"No fresh draw at requested content size: {client}")
        deadline = time.monotonic() + 5
        while True:
            server = observer.command(f"status {wid}")
            query = next((line for line in server if line.startswith("QUERY ")), "")
            if query.endswith(f",{width},{height}"):
                break
            if time.monotonic() >= deadline:
                raise RuntimeError(f"Server did not reach native size {width}x{height}")
        result["cases"].append({"command": command, "client": client, "independent_server": server})
    result["status"] = "passed"
finally:
    for peer in [observer, target]:
        if peer:
            try:
                exit_code = peer.close()
                result[peer.name + "_exit"] = exit_code
                if exit_code:
                    result["status"] = "failed"
            except Exception:
                peer.process.terminate()
                peer.process.wait(timeout=5)
                result["status"] = "failed"
    (options.output / "results.json").write_text(json.dumps(result, indent=2) + "\n")
    (options.output / "transcript.txt").write_text("\n".join(all_lines) + "\n")
    build.cleanup()
print(json.dumps({"status": result.get("status"), "cases": len(result["cases"]), "target_exit": result.get("target_exit"), "external_backend_verified": False}))
if result.get("status") != "passed":
    raise SystemExit(1)
