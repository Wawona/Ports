#!/usr/bin/env python3
"""Compare Pages deployment metadata with engineering progress.json.

publication in the metadata file means the artifact was generated.
It does not mean GitHub Pages has finished publishing it.
"""
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path


def progress_sha256(raw):
    return hashlib.sha256(raw).hexdigest()


def build_deployment(raw, source_sha, run_id, generated_at=None):
    doc = json.loads(raw)
    return {
        "publication": "artifact_generated",
        "publication_confirmed": False,
        "engineering_source_sha": source_sha,
        "workflow_run_id": str(run_id),
        "artifact_generated_at": generated_at or datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "evidence_digest": doc["evidence_digest"],
        "progress_sha256": progress_sha256(raw),
    }


def compare_deployment(progress, deployment, progress_hash):
    """Return matching, mismatched, missing, or stale. Never current from the file alone."""
    if deployment is None:
        return {"state": "missing", "current": False}
    if deployment.get("progress_sha256") != progress_hash or deployment.get("evidence_digest") != progress.get("evidence_digest"):
        return {"state": "mismatched", "current": False}
    if deployment.get("engineering_source_sha") != progress.get("engineering_source_revision"):
        return {"state": "stale", "current": False}
    return {
        "state": "matching",
        "current": False,
        "publication": deployment.get("publication"),
        "publication_confirmed": False,
    }


def write_deployment(progress_path, out_path, source_sha, run_id):
    raw = Path(progress_path).read_bytes()
    payload = build_deployment(raw, source_sha, run_id)
    Path(out_path).write_text(json.dumps(payload, indent=2) + "\n")
    return payload
