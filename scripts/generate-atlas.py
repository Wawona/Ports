#!/usr/bin/env python3
"""Generate docs/progress.json from the catalog and manifests/sources.toml.

Completion uses only applicable gates. Unknown and failed gates add weight
to the denominator and nothing to the numerator. not_applicable is omitted.
"""
import hashlib
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "atlas" / "catalog" / "projects.tsv"
SOURCES = ROOT / "manifests" / "sources.toml"
OUT = ROOT / "docs" / "progress.json"

# Applicable gate weights. not_applicable rows are dropped per project.
GATES = [
    ("source_pinned", "source", 1),
    ("darwin_audited", "source", 1),
    ("patches_reviewed", "source", 1),
    ("configures", "build", 2),
    ("compiles_arm64", "build", 3),
    ("mach_o", "build", 2),
    ("closure_verified", "build", 2),
    ("clean_rebuild", "build", 2),
    ("wayland_compiles", "wayland", 2),
    ("wayland_default", "wayland", 2),
    ("wayland_socket", "wayland", 2),
    ("xdg_shell", "wayland", 2),
    ("shm_present", "wayland", 3),
    ("wayland_input", "wayland", 2),
    ("x11_compiles", "x11", 2),
    ("x11_window", "x11", 3),
    ("cocoa_optional", "quartz", 2),
    ("wayland_only_config", "quartz", 2),
    ("wayland_only_run", "quartz", 3),
    ("no_cocoa_fallback", "quartz", 2),
    ("graphical_verified", "quality", 3),
    ("tests_automated", "quality", 1),
]

# Libraries that are not window-system backends.
NOT_A_WINDOW_SYSTEM = {
    "zlib", "pcre2", "libffi", "freetype", "pixman", "harfbuzz", "fontconfig",
    "libpng", "libjpeg", "libtiff", "fribidi", "expat", "graphene", "epoxy",
    "cairo", "pango", "gdkpixbuf", "wayland-protocols", "xkbcommon", "libxkbcommon",
    "libxkbcommon-1.13.2", "xkeyboard-config", "libepoxy",
    "bison", "xorgproto", "sassc", "glib", "libxau", "epoll-shim",
}

BUILD_RANK = {
    "compiled": "passed",
    "smoke": "passed",
    "configure_failed": "failed",
    "not_built": "not_started",
    "blocked": "blocked",
    "not_tested": "unknown",
    "protocol": "passed",
}


def parse_sources(text):
    projects = []
    cur = None
    for line in text.splitlines():
        line = line.strip()
        if line == "[[project]]":
            if cur:
                projects.append(cur)
            cur = {}
            continue
        if not line or line.startswith("#") or cur is None or "=" not in line:
            continue
        key, val = line.split("=", 1)
        cur[key.strip()] = val.strip().strip('"')
    if cur:
        projects.append(cur)
    return {p["id"]: p for p in projects if "id" in p}


def load_catalog():
    rows = []
    seen = set()
    for lineno, line in enumerate(CATALOG.read_text().splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) != 6:
            raise SystemExit(f"{CATALOG}:{lineno}: expected 6 fields, got {len(parts)}")
        pid, name, cat, family, url, lang = parts
        if pid in seen:
            raise SystemExit(f"duplicate id {pid}")
        if not url.startswith("https://"):
            raise SystemExit(f"{pid}: upstream must be https")
        seen.add(pid)
        rows.append({
            "id": pid,
            "name": name,
            "category": cat,
            "family": family,
            "upstream": url,
            "language": lang,
        })
    return rows


def denominator_reconciliation(projects):
    """Compare this generation with the f49a8b applicable weights."""
    base_path = ROOT / "atlas" / "accounting" / "f49a8b-applicable.json"
    base = json.loads(base_path.read_text())
    reasons = {
        "libxkbcommon": "corrected_applicability",
        "gdkpixbuf": "corrected_applicability",
        "libepoxy": "corrected_applicability",
    }
    current = {p["id"]: p["applicable_weight"] for p in projects}
    rows = []
    for pid in sorted(set(base) | set(current)):
        before = base.get(pid)
        after = current.get(pid)
        if before == after:
            continue
        reason = reasons.get(pid)
        if reason is None and before is None:
            reason = "newly_catalogued"
        if reason is None:
            reason = "unexplained"
        rows.append({
            "id": pid,
            "reason": reason,
            "before": before,
            "after": after,
            "delta": (after or 0) - (before or 0),
        })
    return {
        "baseline": "f49a8b371ed82227c3c754bc142651e91955ab40",
        "baseline_applicable": 10415,
        "earlier_revision": "0da392cc55fe9094016a6e085abb75f8249dfa4c",
        "earlier_applicable": 10435,
        "earlier_note": "xkeyboard-config fell from 45 to 10 when Mach-O and window gates stopped applying. libxkbcommon-1.13.2 added 15. Net -20. No gate weight changed.",
        "historical_rows": [
            {"id": "xkeyboard-config", "reason": "corrected_applicability", "before": 45, "after": 10, "delta": -35},
            {"id": "libxkbcommon-1.13.2", "reason": "newly_catalogued", "before": None, "after": 15, "delta": 15},
        ],
        "rows": rows,
    }


def evidence_inventory(root=ROOT):
    """SHA-256 of every evidence file, then a digest of those rows."""
    rows = []
    for path in sorted((root / "evidence").glob("*")):
        if not path.is_file():
            continue
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        rows.append({"path": f"evidence/{path.name}", "sha256": digest})
    payload = "".join(f"{row['path']}\n{row['sha256']}\n" for row in rows).encode()
    return rows, hashlib.sha256(payload).hexdigest()


def artifact_class(pid, src, row):
    src = src or {}
    explicit = src.get("artifact_class")
    if explicit:
        return explicit
    status = src.get("build_status", "not_started")
    if status == "installed_headers":
        return "installed_headers"
    if status == "artifact_untracked":
        return "untracked_artifact"
    if status == "partial":
        return "partial_build"
    if src.get("role") == "host":
        return "host_tool"
    if row.get("language") == "xml":
        return "protocol_data"
    if status == "compiled" and row.get("language") in ("c", "cpp", "rust"):
        return "native_library"
    return "unclassified"


def gate_state(pid, gate, src):
    """Return (state, applicable)."""
    if gate in ("wayland_compiles", "wayland_default", "wayland_socket", "xdg_shell",
                "shm_present", "wayland_input", "x11_compiles", "x11_window",
                "cocoa_optional", "wayland_only_config", "wayland_only_run",
                "no_cocoa_fallback", "graphical_verified"):
        if pid in NOT_A_WINDOW_SYSTEM:
            return "not_applicable", False
    src = src or {}
    status = src.get("build_status", "")
    runtime = src.get("runtime_status", "")
    if gate == "source_pinned":
        if src.get("revision") or src.get("integrity"):
            return "passed", True
        return "not_started", True
    if gate == "darwin_audited":
        if pid in ("gtk", "qtbase", "qtwayland", "qtdeclarative", "wayland"):
            return "passed", True
        if status == "compiled":
            return "passed", True
        return "not_started", True
    if gate == "patches_reviewed":
        if pid == "wayland":
            return "in_progress", True
        if pid == "gtk":
            return "in_progress", True
        return "not_started", True
    if gate == "configures":
        if status in ("compiled", "compile_failed", "installed_headers", "artifact_untracked", "configured", "partial"):
            return "passed", True
        if status == "configure_failed":
            return "failed", True
        if status == "blocked":
            return "blocked", True
        return "not_started", True
    if gate in ("compiles_arm64", "mach_o"):
        if status == "installed_headers":
            return "not_applicable", False
        if status == "artifact_untracked":
            return "stale", True
        if status == "partial":
            return "in_progress", True
        if pid == "xkeyboard-config":
            return "not_applicable", False
        if status == "compiled":
            return "passed", True
        if status == "compile_failed":
            return "failed", True
        if status == "configure_failed":
            return "not_started", True
        return "not_started", True
    if gate == "closure_verified":
        if pid == "glib":
            return "passed", True
        return "not_started", True
    if gate == "clean_rebuild":
        return "not_started", True
    if runtime == "stale" and gate in (
        "wayland_socket", "xdg_shell", "shm_present", "graphical_verified", "wayland_input"):
        return "stale", True
    if gate == "wayland_socket":
        if pid == "wayland" and runtime == "protocol":
            return "passed", True
        if pid == "gtk" and runtime == "protocol":
            return "passed", True
        return "unknown", True
    if gate == "xdg_shell":
        if pid == "wayland" and runtime == "protocol":
            return "passed", True
        if pid == "gtk" and runtime == "protocol":
            return "passed", True
        return "unknown", True
    if gate == "shm_present":
        if pid == "gtk" and status == "compiled":
            return "passed", True
        return "unknown", True
    if gate == "wayland_input":
        if pid == "gtk" and status == "compiled":
            return "failed", True
        return "unknown", True
    if gate == "graphical_verified":
        return "unknown", True
    if gate == "wayland_only_config":
        if pid == "gtk" and status in ("compile_failed", "compiled"):
            return "passed", True
        return "unknown", True
    if gate == "wayland_compiles":
        if pid == "wayland" and status == "compiled":
            return "passed", True
        if pid == "wayland" and status == "artifact_untracked":
            return "stale", True
        if pid == "gtk" and status == "compiled":
            return "passed", True
        if pid == "gtk":
            return "in_progress", True
        return "unknown", True
    if gate == "tests_automated":
        if runtime == "smoke":
            return "passed", True
        return "not_started", True
    return "unknown", True


def maturity(states):
    """Highest level whose prerequisites passed. Wayland graphical failure caps at L6 if socket passed."""
    def ok(keys):
        return all(states.get(k) == "passed" for k in keys)

    if states.get("shm_present") == "passed" and states.get("wayland_input") == "passed":
        level = 8
    elif states.get("shm_present") == "passed":
        level = 7
    elif states.get("wayland_socket") == "passed":
        level = 6
    elif ok(("compiles_arm64", "mach_o", "closure_verified")):
        level = 5
    elif ok(("compiles_arm64", "mach_o")):
        level = 4
    elif states.get("configures") == "passed":
        level = 3
    elif states.get("patches_reviewed") in ("passed", "in_progress") and states.get("darwin_audited") == "passed":
        level = 2
    elif states.get("darwin_audited") == "passed":
        level = 1
    else:
        level = 0
    if states.get("shm_present") == "failed" and level > 6:
        level = 6
    return level


def completion(gates):
    num = den = 0
    for g in gates:
        if not g["applicable"]:
            continue
        den += g["weight"]
        if g["state"] == "passed":
            num += g["weight"]
    return (num / den) if den else 0.0, num, den


def main():
    catalog = load_catalog()
    sources = parse_sources(SOURCES.read_text())
    projects = []
    for row in catalog:
        aliases = {
            "gdkpixbuf": "gdk-pixbuf",
            "libepoxy": "epoxy",
            "libxkbcommon": "xkbcommon",
        }
        src = sources.get(row["id"]) or sources.get(aliases.get(row["id"], ""))
        gates = []
        states = {}
        for gid, group, weight in GATES:
            state, applicable = gate_state(row["id"], gid, src)
            states[gid] = state
            gates.append({
                "id": gid,
                "group": group,
                "weight": weight,
                "state": state,
                "applicable": applicable,
                "na_reason": None if applicable else "not a window-system backend",
            })
        frac, num, den = completion(gates)
        level = maturity(states) if src or states.get("darwin_audited") == "passed" else 0
        if not src and states.get("darwin_audited") != "passed":
            level = 0
        projects.append({
            **row,
            "fork": (src or {}).get("fork") or None,
            "patches": (src or {}).get("patches") or None,
            "role": (src or {}).get("role") or None,
            "revision": (src or {}).get("revision"),
            "artifact_class": artifact_class(row["id"], src, row),
            "build_status": (src or {}).get("build_status", "not_started"),
            "runtime_status": (src or {}).get("runtime_status", "unknown"),
            "depends": [d for d in ((src or {}).get("depends") or "").split() if d],
            "maturity": level,
            "completion": round(frac, 4),
            "completed_weight": num,
            "applicable_weight": den,
            "gates": gates,
            "evidence": evidence_for(row["id"], src),
        })
    by_cat = {}
    for p in projects:
        by_cat.setdefault(p["category"], {"id": p["category"], "projects": 0})
        by_cat[p["category"]]["projects"] += 1
    num = sum(p["completed_weight"] for p in projects)
    den = sum(p["applicable_weight"] for p in projects)
    summary = {
        "projects": len(projects),
        "audited": sum(1 for p in projects if p["maturity"] >= 1),
        "compiled": sum(1 for p in projects if p["artifact_class"] in ("native_library", "native_executable") and p["build_status"] == "compiled"),
        "compiled_native_libraries": sum(1 for p in projects if p["artifact_class"] == "native_library" and p["build_status"] == "compiled"),
        "compiled_native_executables": sum(1 for p in projects if p["artifact_class"] == "native_executable" and p["build_status"] == "compiled"),
        "resource_databases": sum(1 for p in projects if p["artifact_class"] == "resource_database"),
        "protocol_data": sum(1 for p in projects if p["artifact_class"] == "protocol_data"),
        "partial_builds": sum(1 for p in projects if p["artifact_class"] == "partial_build"),
        "untracked_artifacts": sum(1 for p in projects if p["artifact_class"] == "untracked_artifact"),
        "configured": sum(1 for p in projects if p["build_status"] in ("compiled", "compile_failed", "configured", "installed_headers", "artifact_untracked", "partial")),
        "headers_installed": sum(1 for p in projects if p["build_status"] == "installed_headers"),
        "host_tools_verified": sum(1 for p in projects if p.get("role") == "host" and p["build_status"] == "compiled"),
        "reproducible_builds": 0,
        "repeatable_recipe_builds": sum(1 for p in projects if p["id"] == "libxkbcommon-1.13.2"),
        "bit_identical_builds": 0,
        "repeatable_note": "libxkbcommon 1.13.2 ran the recipe twice. The dylib hashes differ, so bit-identical reproducibility stays 0.",
        "wayland_infrastructure_compiled": sum(1 for p in projects if p["id"] == "wayland" and any(
            g["id"] == "wayland_compiles" and g["state"] == "passed" for g in p["gates"])),
        "wayland_backend_compiled": sum(1 for p in projects if p["id"] not in ("wayland", "wayland-protocols") and any(
            g["id"] == "wayland_compiles" and g["state"] == "passed" for g in p["gates"])),
        "graphically_verified": sum(1 for p in projects if any(
            g["id"] == "graphical_verified" and g["state"] == "passed" for g in p["gates"])),
        "blocked": sum(1 for p in projects if p["build_status"] == "blocked" or any(
            g["state"] in ("blocked", "failed") and g["applicable"] for g in p["gates"])),
        "completion_weight_done": num,
        "completion_weight_applicable": den,
        "completion": round(num / den, 4) if den else 0,
        "note": "Aggregate completion is summed applicable gate weight. A denominator change is listed in denominator_reconciliation.",
    }
    files, digest = evidence_inventory()
    summary["evidence_file_count"] = len(files)
    reconciliation = denominator_reconciliation(projects)
    head = ""
    git = ROOT / ".git"
    if (git / "HEAD").exists():
        ref = (git / "HEAD").read_text().strip()
        if ref.startswith("ref:"):
            head = (git / ref.split()[1]).read_text().strip()
    doc = {
        "schema_version": 1,
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "engineering_source_revision": head,
        "integration_revision": head,
        "evidence_files": files,
        "evidence_digest": digest,
        "last_verified_pages_revision": "1e0030ff27c2f70473cf95fd719a5da231431727",
        "deployment_revision": "1e0030ff27c2f70473cf95fd719a5da231431727",
        "deployment_is_current": False,
        "deployment_note": "last_verified_pages_revision is the last Pages success. It is not engineering_source_revision and it is not current.",
        "build_profile": "wayland-shm",
        "compositor_observations": [
            {"revision": "4f664d1b", "role": "headless SHM lifecycle", "window": "none", "evidence": "engineering round 006, historical"},
            {"revision": "90df54a318907508635a816ec83aa4b328264826", "tree": "dirty working tree", "artifact": "42885cbb3490a2177903eb9e025262159697de60d9d9726f297d28c9ce0f06c7", "role": "rootless GTK window, AX resize, pointer miss, presentation miss", "evidence": "evidence/r006-rootless-gtk.json", "note": "Executable 42885cbb was observed on a dirty working tree recorded at 90df54a3. It is not a clean build of that published commit."},
        ],
        "summary": summary,
        "denominator_reconciliation": reconciliation,
        "categories": list(by_cat.values()),
        "projects": projects,
        "dependencies": [
            {"from": p["id"], "to": d} for p in projects for d in p["depends"]
        ],
        "blockers": [
            {
                "id": "gtk-gdesktopappinfo",
                "project": "gtk",
                "state": "resolved",
                "summary": "Historical Class B: GLib 2.89.4 Cocoa omitted gdesktopappinfo.h. Resolved in Ports 32b6efe, which builds GDesktopAppInfo beside Cocoa. The staged GTK client later linked.",
                "downstream": ["gtk"],
            },
            {
                "id": "wayland-repro",
                "project": "wayland",
                "state": "confirmed",
                "summary": "A staging rebuild of Wayland 1.24 from the tracked patch exists. The controlled prefix still has the older untracked dylibs. The SHM regression has not been re-run against a prefix install.",
                "downstream": ["gtk", "qtwayland"],
            },
            {
                "id": "graphical-presenter",
                "project": "wawona",
                "state": "confirmed",
                "summary": "Two compositor revisions. 4f664d1b: headless SHM copy, two frame callbacks, two releases, client exit 0, no NSWindow. 90df54a3 (executable 42885cbb): one AX window, shm submission, no wp_presentation terminal event, no wl_pointer. Do not treat the window as evidence for 4f664d1b. GTK is not production-ready.",
                "downstream": ["gtk", "qtwayland"],
            },
            {
                "id": "qt-not-installed",
                "project": "qtbase",
                "state": "confirmed",
                "summary": "Partial compile of Qt Base 401669f8: QtCore.framework linked at /private/tmp/qtbase-r6. The project is not fully compiled and is not installed. No Qt application has been run.",
                "downstream": ["qtwayland", "qtdeclarative"],
            },
        ],
        "engineering_rounds": [
            {"id": "001", "summary": "Darwin libwayland built. GTK Darwin Wayland ban removed. Configure stopped on glib."},
            {"id": "002", "summary": "Wayland patch committed locally. shm client spoke xdg-shell. No visible window."},
            {"id": "003", "summary": "GLib 2.89.4 and FreeType 2.13.3 compiled. GTK configure advanced to pangoft2."},
            {"id": "004", "summary": "PangoFT2 1.59.0, Cairo 1.18.4, and Wayland 1.24.0 compiled. GTK configure stopped on xkbcommon. Wayland 1.23 protocol evidence is stale."},
            {"id": "005", "summary": "Bison 3.8.2 and libxkbcommon 1.8.1 compiled. GTK Wayland-only configure succeeded and compile failed on epoxy/egl.h. xorgproto 2024.1 installed. QtBase configure succeeded and was not compiled. No graphical window. Wayland 1.24 patch is tracked and not rebuilt."},
            {"id": "006", "summary": "4f664d1b: headless SHM lifecycle, no window. Later and separately, 90df54a3 executable 42885cbb: /tmp/gtk-shm-hello submitted wl_shm and one AX window was visible (348x241). Three AX resizes are not mouse resizes. presented stayed 0. Clean-env dlopen failed on the Nix install name of Wawona libxkbcommon 1.13.2, which is not Ports libxkbcommon 1.8.1. Decoration unverified. GTK is not production-ready."},
        ],
        "current_deltas": {
            "newly_passed": "GTK shm submission and one AX window on Wawona 90df54a3 (executable 42885cbb). Not on 4f664d1b. Separate Ports prefix built libxkbcommon 1.13.2 and xkeyboard-config 2.48. That prefix is not the Wawona slice.",
            "newly_failed": "wl_pointer on 90df54a3. Wawona still links the historical Nix libxkbcommon 1.13.2 slice. Ports 1.8.1 evidence is unchanged.",
            "newly_stale": "Prefix Wayland 1.24 dylibs are still the older untracked build.",
            "resolved_blockers": "shm-not-registered on 4f664d1b. gtk-gdesktopappinfo in Ports 32b6efe.",
            "open_blockers": "Presentation feedback and pointer on 90df54a3. Wayland prefix repro. Qt Base partial (401669f8), not a full compile.",
        },
        "gate_audit": gate_audit(projects),
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(doc, indent=2) + "\n")
    print(f"wrote {OUT} projects={len(projects)} completion={summary['completion']}")


def gate_audit(projects):
    """Report window-system gates that still apply outside toolkits. Does not change weights."""
    window = {"wayland_socket", "xdg_shell", "shm_present", "wayland_input", "graphical_verified", "x11_window"}
    rows = []
    for p in projects:
        hit = [g["id"] for g in p["gates"] if g["applicable"] and g["id"] in window]
        if not hit:
            continue
        if p.get("role") == "host" or p.get("category") in ("N", "A"):
            rows.append({"id": p["id"], "category": p.get("category"), "role": p.get("role"), "gates": hit,
                         "note": "Applicable window-system gates on a host tool or general library. Weights were not changed."})
    return rows


def evidence_for(pid, src):
    if not src:
        return []
    if pid == "glib":
        return [{
            "capability": "compiles_arm64",
            "result": "passed",
            "revision": "2.89.4",
            "host": "arm64",
            "sdk": "MacOSX27.2",
            "note": "ninja install and tests/glib-hello exit 0",
        }]
    if pid == "wayland":
        return [{
            "capability": "wayland_socket",
            "result": "passed",
            "revision": "1.23.1",
            "host": "arm64",
            "sdk": "MacOSX27.2",
            "note": "Wayland 1.23.1 client. registry, configure, ack, shm commit. Not the 90df54a3 rootless session.",
        }]
    if pid in ("xkbcommon", "libxkbcommon"):
        return [{
            "capability": "compiles_arm64",
            "result": "passed",
            "revision": "1.8.1",
            "host": "arm64",
            "sdk": "MacOSX27.2",
            "note": "Ports libxkbcommon 1.8.1. Distinct from Wawona libxkbcommon 1.13.2, whose install name is a missing Nix store path. The 1.8.1 result does not apply to 1.13.2.",
        }]
    if pid == "libxkbcommon-1.13.2":
        return [{
            "capability": "compiles_arm64",
            "result": "passed",
            "revision": "1.13.2",
            "host": "arm64",
            "sdk": "MacOSX27.2",
            "note": "Prefix /tmp/ports-xkb-1.13.2. arm64 Mach-O. install name that prefix. closure libSystem.B.dylib. diag loaded that dylib. layouts us de fr. Invalid rules failed. Not the 1.8.1 build and not the Wawona slice.",
        }]
    if pid == "xkeyboard-config":
        return [{
            "capability": "source_pinned",
            "result": "passed",
            "revision": "2.48",
            "host": "arm64",
            "sdk": "MacOSX27.2",
            "note": "Installed under /tmp/ports-xkb-1.13.2/share/X11/xkb. Consumed by the 1.13.2 diagnostic. Data files, not a Mach-O.",
        }]
    if pid == "gtk" and src.get("build_status") == "compiled":
        session = "90df54a318907508635a816ec83aa4b328264826"
        artifact = "42885cbb3490a2177903eb9e025262159697de60d9d9726f297d28c9ce0f06c7"
        return [
            {
                "capability": "wayland_socket",
                "result": "passed",
                "revision": src.get("revision", ""),
                "compositor_revision": session,
                "artifact": artifact,
                "host": "arm64",
                "sdk": "MacOSX27.2",
                "note": "Client /tmp/gtk-shm-hello used a live Wayland socket. Not compositor 4f664d1b.",
            },
            {
                "capability": "shm_present",
                "result": "passed",
                "revision": src.get("revision", ""),
                "compositor_revision": session,
                "artifact": artifact,
                "host": "arm64",
                "sdk": "MacOSX27.2",
                "note": "wl_shm buffers attached. Not a prefix install. Not compositor 4f664d1b.",
            },
            {
                "capability": "wayland_input",
                "result": "failed",
                "revision": src.get("revision", ""),
                "compositor_revision": session,
                "artifact": artifact,
                "host": "arm64",
                "sdk": "MacOSX27.2",
                "note": "Posted mouse drag produced no wl_pointer. AX resize is separate and is not mouse resize.",
            },
            {
                "capability": "graphical_verified",
                "result": "unknown",
                "revision": src.get("revision", ""),
                "compositor_revision": session,
                "artifact": artifact,
                "host": "arm64",
                "sdk": "MacOSX27.2",
                "note": "One AX window on 90df54a3. wp_presentation was not terminated. Pixels were not read back.",
            },
        ]
    return []


if __name__ == "__main__":
    main()
    sys.exit(0)
