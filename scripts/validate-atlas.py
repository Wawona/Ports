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
        graphic = next((g for g in p["gates"] if g["id"] == "graphical_verified"), None)
        if graphic and graphic["state"] == "passed":
            evidence = ROOT / "evidence" / "graphical.jsonl"
            body = evidence.read_text() if evidence.exists() else ""
            if p["id"] not in body:
                raise SystemExit(f"{p['id']} graphical claim lacks evidence")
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
    if "compositor_revision" in doc:
        raise SystemExit("single compositor_revision mixes observations")
    observations = doc.get("compositor_observations") or []
    revs = {o.get("revision") for o in observations}
    if "4f664d1b" not in revs or "90df54a318907508635a816ec83aa4b328264826" not in revs:
        raise SystemExit("compositor observations must keep 4f664d1b and 90df54a3 apart")
    deltas = doc.get("current_deltas") or {}
    for key in ("newly_passed", "newly_failed", "newly_stale", "resolved_blockers", "open_blockers"):
        if not deltas.get(key):
            raise SystemExit(f"missing current delta {key}")
    if "no NSWindow" in deltas["newly_passed"] or "no NSWindow" in deltas["open_blockers"]:
        raise SystemExit("current summary still says no NSWindow")
    if "4f664d1b" in deltas["newly_passed"] and "Not on 4f664d1b" not in deltas["newly_passed"]:
        raise SystemExit("newly passed attributes the window to 4f664d1b")
    gtk = next(p for p in doc["projects"] if p["id"] == "gtk")
    if gtk["runtime_status"] != "protocol":
        raise SystemExit("gtk runtime is not protocol")
    socket = next(g for g in gtk["gates"] if g["id"] == "wayland_socket")
    if socket["state"] != "passed":
        raise SystemExit("gtk socket gate")
    shm = next(e for e in gtk["evidence"] if e["capability"] == "shm_present")
    if shm.get("compositor_revision", "").startswith("4f664d1b"):
        raise SystemExit("gtk shm evidence uses the headless revision")
    for b in doc["blockers"]:
        if b["state"] == "confirmed" and "no NSWindow" in b["summary"] and "4f664d1b" not in b["summary"]:
            raise SystemExit(f"confirmed blocker {b['id']} says no NSWindow without the headless revision")
        if b["id"] == "gtk-gdesktopappinfo" and b["state"] != "resolved":
            raise SystemExit("gdesktop blocker still current")
        if b["id"] == "qt-not-installed" and "Partial" not in b["summary"] and "partial" not in b["summary"]:
            raise SystemExit("qt blocker omits partial compile")
    qt = next(p for p in doc["projects"] if p["id"] == "qtbase")
    if qt["build_status"] == "compiled":
        raise SystemExit("qtbase marked fully compiled")
    built = next(p for p in doc["projects"] if p["id"] == "libxkbcommon-1.13.2")
    if built.get("revision") != "1.13.2":
        raise SystemExit("1.13.2 row missing")
    if not any("Not the 1.8.1 build" in (e.get("note") or "") for e in built["evidence"]):
        raise SystemExit("1.13.2 evidence claims the 1.8.1 result")
    xkc = next(p for p in doc["projects"] if p["id"] == "xkeyboard-config")
    if xkc.get("revision") != "2.48":
        raise SystemExit("xkeyboard-config revision")
    xkb = next(p for p in doc["projects"] if p["id"] == "libxkbcommon")
    if not any("1.8.1" in (e.get("note") or "") and "1.13.2" in (e.get("note") or "") for e in xkb["evidence"]):
        raise SystemExit("libxkbcommon evidence does not separate Ports 1.8.1 from Wawona 1.13.2")
    if doc.get("deployment_is_current") and doc.get("deployment_revision") != doc.get("engineering_source_revision"):
        raise SystemExit("current deployment does not match the engineering source")
    if doc.get("deployment_revision") == doc.get("engineering_source_revision") and not doc.get("deployment_is_current"):
        raise SystemExit("deployment revision equals the source but is not marked verified")
    if not doc.get("deployment_note"):
        raise SystemExit("deployment note missing")
    names = [row["path"] for row in doc.get("evidence_files") or []]
    if "evidence/r006-rootless-gtk.json" not in names:
        raise SystemExit("evidence inventory omits the rootless record")
    if "evidence/xkb-1.13.2.json" not in names:
        raise SystemExit("evidence inventory omits the 1.13.2 record")
    import importlib.util
    spec = importlib.util.spec_from_file_location("generate_atlas", ROOT / "scripts" / "generate-atlas.py")
    gen = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(gen)
    fresh_files, fresh_digest = gen.evidence_inventory()
    if fresh_digest != doc.get("evidence_digest"):
        raise SystemExit("stale evidence digest")
    if fresh_files != doc.get("evidence_files"):
        raise SystemExit("stale evidence file hashes")
    if xkc.get("artifact_class") != "resource_database":
        raise SystemExit("xkeyboard-config counted as a native binary")
    if doc["summary"]["compiled"] != doc["summary"]["compiled_native_libraries"] + doc["summary"]["compiled_native_executables"]:
        raise SystemExit("compiled counter mixes classes")
    if doc["summary"]["bit_identical_builds"] != 0 or doc["summary"]["reproducible_builds"] != 0:
        raise SystemExit("unsupported bit-identical claim")
    rebuild = next(g for g in built["gates"] if g["id"] == "clean_rebuild")
    if rebuild["state"] == "passed":
        raise SystemExit("clean rebuild awarded without bit-identical artifacts")
    for obs in doc["compositor_observations"]:
        if obs.get("artifact", "").startswith("42885cbb") and "dirty" not in (obs.get("tree") or "") and "dirty" not in (obs.get("note") or ""):
            raise SystemExit("executable 42885cbb attributed to a clean source revision")
    recon = doc["denominator_reconciliation"]
    if any(row["reason"] == "unexplained" for row in recon["rows"]):
        raise SystemExit("unexplained denominator change")
    delta = sum(row["delta"] for row in recon["rows"])
    if recon["baseline_applicable"] + delta != den:
        raise SystemExit("denominator deltas do not add up")
    hist = sum(row["delta"] for row in recon["historical_rows"])
    if recon["earlier_applicable"] + hist != recon["baseline_applicable"]:
        raise SystemExit("10435 to 10415 reconciliation does not add up")
    print(f"ok projects={len(ids)} weight={num}/{den}")


if __name__ == "__main__":
    main()
