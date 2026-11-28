"""Select the newest available iOS 26 iPhone from simctl JSON."""

import json
import re
import sys
from pathlib import Path


def choose(runtimes):
    candidates = []
    for runtime, devices in runtimes.items():
        match = re.search(r"\.iOS-(26(?:-\d+)*)$", runtime)
        if not match:
            continue
        version = tuple(int(part) for part in match[1].split("-"))
        for device in devices:
            if device["isAvailable"] and device["name"].startswith("iPhone"):
                candidates.append((version, device["state"] == "Booted", device["name"], device["udid"]))
    if not candidates:
        raise SystemExit("No available iOS 26 iPhone simulator")
    return max(candidates)[3]


if __name__ == "__main__":
    metadata = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    print(f"id={choose(metadata['devices'])}")
