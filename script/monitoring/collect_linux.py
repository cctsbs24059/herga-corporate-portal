#!/usr/bin/env python3
"""Read-only local Linux telemetry collector."""

import argparse
import datetime
import json
import os
import subprocess
import time
import uuid

parser = argparse.ArgumentParser()
parser.add_argument("--collector", required=True)
parser.add_argument("--ci-id", required=True, type=int)
parser.add_argument("--output", required=True)
parser.add_argument("--service", action="append", default=[])
args = parser.parse_args()

samples = []

def metric(name, unit, value, dimension=""):
    samples.append({
        "metric_name": name,
        "unit": unit,
        "value": value,
        "dimension": dimension
    })

def cpu():
    with open("/proc/stat") as source:
        values = list(map(int, source.readline().split()[1:9]))
    return sum(values), values[3] + values[4]

total1, idle1 = cpu()
time.sleep(1)
total2, idle2 = cpu()

if total2 > total1:
    metric(
        "cpu.utilisation", "percent",
        round(100 * (1 - (idle2-idle1)/(total2-total1)), 4)
    )

memory = {}

with open("/proc/meminfo") as source:
    for line in source:
        key, value = line.split(":", 1)
        memory[key] = int(value.strip().split()[0])

if memory["MemTotal"] > 0 and "MemAvailable" in memory:
    metric(
        "memory.utilisation", "percent",
        round(
            100 * (1-memory["MemAvailable"]/memory["MemTotal"]),
            4
        )
    )

with open("/proc/uptime") as source:
    metric("system.uptime", "seconds", float(source.read().split()[0]))

metric("system.load_1m", "load", os.getloadavg()[0])

filesystem = os.statvfs("/")

if filesystem.f_blocks > 0:
    metric(
        "filesystem.utilisation", "percent",
        round(100 * (1-filesystem.f_bfree/filesystem.f_blocks), 4),
        "/"
    )

    metric(
        "filesystem.free_bytes", "bytes",
        filesystem.f_bavail * filesystem.f_frsize,
        "/"
    )

for service in sorted(set(args.service)):
    if not service or service.startswith("-"):
        raise ValueError("Invalid service name")

    result = subprocess.run(
        ["systemctl", "show", "--property=ActiveState",
         "--value", "--", service],
        capture_output=True, text=True, timeout=10
    )

    state = result.stdout.strip()

    if result.returncode == 0 and state in ("active", "inactive", "failed"):
        metric(
            "service.running", "boolean",
            int(state == "active"), service
        )

payload = {
    "schema_version": 1,
    "platform": "Linux",
    "collector_code": args.collector,
    "execution_id": str(uuid.uuid4()),
    "configuration_item_id": args.ci_id,
    "observed_at": datetime.datetime.now(
        datetime.timezone.utc
    ).isoformat(),
    "samples": samples,
    "events": []
}

with open(args.output, "x", encoding="utf-8") as destination:
    json.dump(payload, destination, indent=2)

print(f"Collected {len(samples)} Linux telemetry samples")
