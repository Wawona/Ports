#!/usr/bin/env python3
"""Fixtures: matching, mismatched, missing, and stale deployment metadata."""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from deployment_identity import build_deployment, compare_deployment, progress_sha256

PROGRESS = {
    "engineering_source_revision": "abc123",
    "evidence_digest": "digest-1",
}
RAW = json.dumps(PROGRESS).encode()
DIGEST = progress_sha256(RAW)


def expect(name, got, state):
    if got["state"] != state or got["current"]:
        raise SystemExit(f"{name}: {got}")


def main():
    deployment = build_deployment(RAW, "abc123", "99")
    expect("matching", compare_deployment(PROGRESS, deployment, DIGEST), "matching")
    if deployment["publication_confirmed"]:
        raise SystemExit("matching fixture claimed publication")
    expect("mismatched", compare_deployment(PROGRESS, deployment, "0" * 64), "mismatched")
    expect("missing", compare_deployment(PROGRESS, None, DIGEST), "missing")
    stale = build_deployment(RAW, "oldsha", "99")
    stale["progress_sha256"] = DIGEST
    stale["evidence_digest"] = PROGRESS["evidence_digest"]
    expect("stale", compare_deployment(PROGRESS, stale, DIGEST), "stale")
    print("ok deployment identity fixtures")


if __name__ == "__main__":
    main()
