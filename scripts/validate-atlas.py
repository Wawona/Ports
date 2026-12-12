#!/usr/bin/env python3
"""Check atlas invariants. Exits 1 on a fabricated or inconsistent catalog."""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def main():
    subprocess.check_call([sys.executable, str(ROOT / "scripts" / "generate-atlas.py")])
    doc = json.loads((ROOT / "docs" / "progress.json").read_text())
    ids = [p["id"] for p in doc["projects"]]
    if len(ids) != len(set(ids)):
        raise SystemExit("duplicate project id")
    if len(ids) < 200:
        raise SystemExit(f"catalog too small: {len(ids)}")
    num = den = 0
    for p in doc["projects"]:
        n = d = 0
        for g in p["gates"]:
            if not g["applicable"]:
                if g["state"] == "failed":
                    raise SystemExit(f"{p['id']} marks n/a gate failed")
                continue
            d += g["weight"]
            if g["state"] == "passed":
                n += g["weight"]
            if g["state"] == "unknown" and g["weight"] and False:
                pass
        if n != p["completed_weight"] or d != p["applicable_weight"]:
            raise SystemExit(f"weight mismatch {p['id']}")
        if d and abs(p["completion"] - n / d) > 1e-3:
            raise SystemExit(f"completion mismatch {p['id']}")
        num += n
        den += d
        if p["id"] == "gtk":
            graphic = next(g for g in p["gates"] if g["id"] == "graphical_verified")
            if graphic["state"] == "passed":
                raise SystemExit("gtk graphical claim")
            if p["maturity"] > 2:
                raise SystemExit("gtk maturity overstated")
        if p["id"] == "wayland":
            if p["maturity"] > 6:
                raise SystemExit("wayland maturity overstated")
        if not p["upstream"].startswith("https://"):
            raise SystemExit(f"bad upstream {p['id']}")
    if num != doc["summary"]["completion_weight_done"]:
        raise SystemExit("summary numerator")
    if den != doc["summary"]["completion_weight_applicable"]:
        raise SystemExit("summary denominator")
    html = (ROOT / "docs" / "index.html").read_text()
    for needle in ("progress.json", "Map", "List", "Matrix"):
        if needle not in html and needle not in (ROOT / "docs" / "atlas.js").read_text():
            raise SystemExit(f"missing {needle}")
    print(f"ok projects={len(ids)} weight={num}/{den}")


if __name__ == "__main__":
    main()
