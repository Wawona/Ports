#!/usr/bin/env python3
"""Regression fixtures for atlas evidence accounting."""
import hashlib
import importlib.util
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("generate_atlas", ROOT / "scripts" / "generate-atlas.py")
gen = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gen)


def digest_of(directory):
    rows = []
    for path in sorted(directory.glob("*")):
        if path.is_file():
            rows.append(hashlib.sha256(path.read_bytes()).hexdigest() + path.name)
    return hashlib.sha256("".join(rows).encode()).hexdigest()


def main():
    with tempfile.TemporaryDirectory() as raw:
        root = Path(raw)
        evidence = root / "evidence"
        evidence.mkdir()
        (evidence / "a.json").write_text('{"a":1}\n')
        (evidence / "b.json").write_text('{"b":2}\n')
        # Use the generator's own inventory by pointing ROOT through a copy of the function.
        saved = gen.ROOT
        gen.ROOT = root
        try:
            files, digest = gen.evidence_inventory(root)
            if len(files) != 2:
                raise SystemExit("missing evidence inputs were not all listed")
            (evidence / "a.json").write_text('{"a":2}\n')
            _, changed = gen.evidence_inventory(root)
            if changed == digest:
                raise SystemExit("stale digest accepted a modified evidence file")
            (evidence / "c.json").write_text('{"c":3}\n')
            _, added = gen.evidence_inventory(root)
            if added == changed:
                raise SystemExit("adding an evidence file did not change the digest")
            (evidence / "b.json").unlink()
            _, removed = gen.evidence_inventory(root)
            if removed == added:
                raise SystemExit("removing an evidence file did not change the digest")
        finally:
            gen.ROOT = saved
    sample = {
        "artifact_class": "resource_database",
        "build_status": "compiled",
    }
    if gen.artifact_class("xkeyboard-config", {"artifact_class": "resource_database", "build_status": "compiled"}, {"language": "data"}) == "native_library":
        raise SystemExit("resource database classified as a native library")
    if sample["artifact_class"] == "native_library":
        raise SystemExit("contradictory classification")
    print("ok atlas accounting fixtures")


if __name__ == "__main__":
    main()
