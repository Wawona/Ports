#!/usr/bin/env python3
"""Write docs/deployment.json for the Pages artifact. Do not commit that file."""
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from deployment_identity import write_deployment

ROOT = Path(__file__).resolve().parents[1]


def main():
    source = os.environ.get("GITHUB_SHA") or ""
    run_id = os.environ.get("GITHUB_RUN_ID") or ""
    if not source or not run_id:
        raise SystemExit("GITHUB_SHA and GITHUB_RUN_ID are required")
    payload = write_deployment(
        ROOT / "docs" / "progress.json",
        ROOT / "docs" / "deployment.json",
        source,
        run_id,
    )
    if payload["publication_confirmed"]:
        raise SystemExit("artifact generation must not claim confirmed publication")
    print(f"wrote deployment.json source={source} run={run_id}")


if __name__ == "__main__":
    main()
