#!/usr/bin/env python3
"""Generate a timestamped signature without printing the secret."""

import argparse
import hashlib
import hmac
import json
import os
import time

parser = argparse.ArgumentParser()
parser.add_argument("--file", required=True)
parser.add_argument("--collector", required=True)
parser.add_argument("--target-id", required=True, type=int)
parser.add_argument("--secret-env", required=True)
args = parser.parse_args()

secret = os.environ[args.secret_env].encode()

if len(secret) < 32:
    raise ValueError("Collector secret must contain at least 32 bytes")

with open(args.file, "rb") as source:
    raw = source.read(2 * 1024 * 1024 + 1)

if len(raw) > 2 * 1024 * 1024:
    raise ValueError("Evidence exceeds permitted size")

timestamp = str(int(time.time()))
digest = hashlib.sha256(raw).hexdigest()

message = "\n".join([
    args.collector,
    str(args.target_id),
    timestamp,
    digest
]).encode()

signature = hmac.new(
    secret, message, hashlib.sha256
).hexdigest()

print(json.dumps({
    "collector": args.collector,
    "target_id": args.target_id,
    "signed_at": timestamp,
    "signature": signature,
    "source_sha256": digest
}, indent=2))
