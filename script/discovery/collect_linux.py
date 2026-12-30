#!/usr/bin/env python3

import argparse
import datetime
import ipaddress
import json
import os
import re
import subprocess
import uuid
from pathlib import Path


def timestamp():
    return datetime.datetime.now(
        datetime.timezone.utc
    ).isoformat()


COMMANDS = {
    "hostname": "hostname",
    "fqdn": "hostname -f",
    "machine_id": "cat /etc/machine-id",
    "operating_system": "cat /etc/os-release",
    "kernel": "uname -r",
    "architecture": "uname -m",
    "cpu": "lscpu --json",
    "memory": "cat /proc/meminfo",
    "uptime": "cat /proc/uptime",
    "manufacturer": "cat /sys/class/dmi/id/sys_vendor",
    "hardware_model": "cat /sys/class/dmi/id/product_name",
    "services": (
        "systemctl list-units --type=service "
        "--all --no-pager --no-legend --plain"
    ),
    "installed_services": (
        "systemctl list-unit-files --type=service "
        "--no-pager --no-legend"
    ),
    "block_devices": (
        "lsblk --json --bytes "
        "--output NAME,TYPE,SIZE,FSTYPE,MOUNTPOINT,MODEL,ROTA"
    ),
    "filesystems": "df -P -B1",
    "network_interfaces": "ip -j address show",
    "network_routes": "ip -j route show",
    "ipv6_routes": "ip -6 -j route show",
    "lvm_volumes": (
        "lvs --reportformat json --units b --nosuffix"
    ),
    "lvm_volume_groups": (
        "vgs --reportformat json --units b --nosuffix"
    )
}

JSON_COMPONENTS = {
    "cpu",
    "block_devices",
    "network_interfaces",
    "network_routes",
    "ipv6_routes",
    "lvm_volumes",
    "lvm_volume_groups"
}


def valid_hostname(value):
    try:
        ipaddress.ip_address(value)
        return True
    except ValueError:
        pass

    if not isinstance(value, str) or len(value) > 253:
        return False

    return all(
        re.fullmatch(
            r"[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?",
            label
        )
        for label in value.split(".")
    )


def collect(target, username, identity_file):
    hostname = target["hostname"]
    port = int(target["port"])

    if not valid_hostname(hostname):
        raise ValueError(f"Invalid target hostname: {hostname}")

    if not 1 <= port <= 65535:
        raise ValueError("Invalid SSH port")

    destination = f"{username}@{hostname}"

    base = [
        "ssh",
        "-T",
        "-o", "BatchMode=yes",
        "-o", "StrictHostKeyChecking=yes",
        "-o", "ConnectTimeout=10",
        "-o", "ServerAliveInterval=10",
        "-o", "ServerAliveCountMax=2",
        "-o", "ForwardAgent=no",
        "-o", "ClearAllForwardings=yes",
        "-o", "ControlMaster=no",
        "-p", str(port)
    ]

    if identity_file:
        base.extend([
            "-o", "IdentitiesOnly=yes",
            "-i", identity_file
        ])

    base.append(destination)

    observation = {
        "target_id": target["target_id"],
        "target": hostname,
        "port": port,
        "observed_at": timestamp(),
        "status": "Failed",
        "reported_hostname": None,
        "reported_fqdn": None,
        "components": {},
        "checks": [],
        "errors": []
    }

    print(f"\nDiscovering {hostname}:{port}", flush=True)

    for component, command in COMMANDS.items():
        try:
            result = subprocess.run(
                base + ["LC_ALL=C " + command],
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=45
            )

            if result.returncode != 0:
                raise RuntimeError(
                    result.stderr.strip()[:2000]
                    or f"Exit status {result.returncode}"
                )

            output = result.stdout.strip()

            if len(output.encode("utf-8")) > 2_000_000:
                raise RuntimeError("Component output limit exceeded")

            value = (
                json.loads(output)
                if component in JSON_COMPONENTS
                else output
            )

            observation["components"][component] = value

            observation["checks"].append({
                "component": component,
                "status": "Successful"
            })

            print(f"  {component}: PASS", flush=True)

        except Exception as error:
            observation["errors"].append({
                "component": component,
                "message": str(error)[:2000]
            })

            observation["checks"].append({
                "component": component,
                "status": "Failed"
            })

            print(f"  {component}: FAILED", flush=True)

            if component == "hostname":
                return observation

    components = observation["components"]

    observation["reported_hostname"] = components.get("hostname")
    observation["reported_fqdn"] = components.get("fqdn")

    required = {
        "hostname",
        "machine_id",
        "operating_system",
        "kernel"
    }

    if required.issubset(components):
        observation["status"] = (
            "Partial"
            if observation["errors"]
            else "Successful"
        )
    else:
        observation["status"] = "Failed"

    return observation


def main():
    parser = argparse.ArgumentParser()

    parser.add_argument("--targets", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--username", required=True)
    parser.add_argument("--identity-file")

    args = parser.parse_args()

    if not re.fullmatch(
        r"[a-zA-Z0-9_][a-zA-Z0-9_.-]*",
        args.username
    ):
        raise ValueError("Invalid SSH username")

    targets = json.loads(
        Path(args.targets).read_text(encoding="utf-8")
    )

    if not isinstance(targets, list) or not targets:
        raise ValueError("No explicitly enabled targets")

    if len(targets) > 500:
        raise ValueError("Target limit exceeded")

    identities = [
        (t["hostname"].lower(), int(t["port"]))
        for t in targets
    ]

    if len(set(identities)) != len(identities):
        raise ValueError("Duplicate discovery targets")

    output = Path(args.output)

    if output.exists():
        raise FileExistsError(
            "Output already exists; choose a new evidence file"
        )

    payload = {
        "schema_version": 1,
        "discovery_type": "LinuxInfrastructure",
        "execution_id": str(uuid.uuid4()),
        "started_at": timestamp(),
        "targets": []
    }

    for target in targets:
        observation = collect(
            target,
            args.username,
            args.identity_file
        )

        payload["targets"].append(observation)

        print(
            f"Target result: {observation['status']}",
            flush=True
        )

    payload["completed_at"] = timestamp()

    output.parent.mkdir(parents=True, exist_ok=True)

    descriptor = os.open(
        output,
        os.O_WRONLY | os.O_CREAT | os.O_EXCL,
        0o600
    )

    with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
        json.dump(payload, handle, indent=2)

    print("\n" + "=" * 60)
    print("LINUX DISCOVERY EXECUTION SUMMARY")
    print("=" * 60)
    print("Execution ID:", payload["execution_id"])
    print("Targets:", len(payload["targets"]))

    for status in ("Successful", "Partial", "Failed"):
        print(
            status + ":",
            sum(t["status"] == status for t in payload["targets"])
        )

    print("Evidence:", output)


if __name__ == "__main__":
    main()
