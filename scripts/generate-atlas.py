#!/usr/bin/env python3
"""Generate docs/progress.json from the catalog and manifests/sources.toml.

Completion uses only applicable gates. Unknown and failed gates add weight
to the denominator and nothing to the numerator. not_applicable is omitted.
"""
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
    "cairo", "pango", "gdk-pixbuf", "wayland-protocols", "xkbcommon",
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
        if status in ("compiled", "compile_failed", "installed_headers", "artifact_untracked", "configured"):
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
        return "unknown", True
    if gate == "xdg_shell":
        if pid == "wayland" and runtime == "protocol":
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
        "compiled": sum(1 for p in projects if p["build_status"] == "compiled"),
        "configured": sum(1 for p in projects if p["build_status"] in ("compiled", "compile_failed", "configured", "installed_headers", "artifact_untracked")),
        "headers_installed": sum(1 for p in projects if p["build_status"] == "installed_headers"),
        "host_tools_verified": sum(1 for p in projects if p.get("role") == "host" and p["build_status"] == "compiled"),
        "reproducible_builds": 0,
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
        "note": "Aggregate completion is summed applicable gate weight. Catalog growth increases the denominator.",
    }
    head = ""
    git = ROOT / ".git"
    if (git / "HEAD").exists():
        ref = (git / "HEAD").read_text().strip()
        if ref.startswith("ref:"):
            head = (git / ref.split()[1]).read_text().strip()
    doc = {
        "schema_version": 1,
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "integration_revision": head,
        "evidence_digest": "headless-shm-lifecycle-4f664d1b",
        "deployment_revision": "not verified",
        "build_profile": "wayland-shm",
        "compositor_revision": "4f664d1b",
        "summary": summary,
        "categories": list(by_cat.values()),
        "projects": projects,
        "dependencies": [
            {"from": p["id"], "to": d} for p in projects for d in p["depends"]
        ],
        "blockers": [
            {
                "id": "gtk-gdesktopappinfo",
                "project": "gtk",
                "state": "confirmed",
                "summary": "Class B. Installed GLib 2.89.4 sets glib_have_cocoa, so gio/meson.build installs gosxappinfo.h and omits gdesktopappinfo.h. GTK Wayland still includes the freedesktop header. No fake header was added.",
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
                "summary": "Headless protocol lifecycle passed on Wawona 4f664d1b: SHM copy, two frame callbacks, two releases, client exit 0. A later rootless session showed one AX window. wp_presentation feedback was not terminated, and posted mouse events did not become wl_pointer. shm-not-registered is closed for the headless revision. GTK is not production-ready.",
                "downstream": ["gtk", "qtwayland"],
            },
            {
                "id": "qt-not-installed",
                "project": "qtbase",
                "state": "confirmed",
                "summary": "QtCore.framework linked at /private/tmp/qtbase-r6 (7.1 MB, arm64). It is not installed under prefix/qt. No Qt application has been run.",
                "downstream": ["qtwayland", "qtdeclarative"],
            },
        ],
        "engineering_rounds": [
            {"id": "001", "summary": "Darwin libwayland built. GTK Darwin Wayland ban removed. Configure stopped on glib."},
            {"id": "002", "summary": "Wayland patch committed locally. shm client spoke xdg-shell. No visible window."},
            {"id": "003", "summary": "GLib 2.89.4 and FreeType 2.13.3 compiled. GTK configure advanced to pangoft2."},
            {"id": "004", "summary": "PangoFT2 1.59.0, Cairo 1.18.4, and Wayland 1.24.0 compiled. GTK configure stopped on xkbcommon. Wayland 1.23 protocol evidence is stale."},
            {"id": "005", "summary": "Bison 3.8.2 and libxkbcommon 1.8.1 compiled. GTK Wayland-only configure succeeded and compile failed on epoxy/egl.h. xorgproto 2024.1 installed. QtBase configure succeeded and was not compiled. No graphical window. Wayland 1.24 patch is tracked and not rebuilt."},
            {"id": "006", "summary": "Headless SHM lifecycle passed. Later, /tmp/gtk-shm-hello submitted shared-memory buffers and an AX window was visible (348x241). Three sustained AX resizes increased frame callbacks. That is not mouse resize. presented events stayed 0. A relocated app process did not map libexact_modules, so its compositor did not start. Decoration mode was not verified. GTK is not production-ready."},
        ],
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(doc, indent=2) + "\n")
    print(f"wrote {OUT} projects={len(projects)} completion={summary['completion']}")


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
            "note": "registry, configure, ack, shm commit. Presentation failed.",
        }]
    if pid == "gtk" and src.get("build_status") == "compiled":
        return [
            {
                "capability": "shm_present",
                "result": "passed",
                "revision": src.get("revision", ""),
                "host": "arm64",
                "sdk": "MacOSX27.2",
                "note": "Client /tmp/gtk-shm-hello attached wl_shm buffers. Not a prefix install.",
            },
            {
                "capability": "wayland_input",
                "result": "failed",
                "revision": src.get("revision", ""),
                "host": "arm64",
                "sdk": "MacOSX27.2",
                "note": "A posted mouse drag produced no wl_pointer event. AX resize is a separate observation.",
            },
            {
                "capability": "graphical_verified",
                "result": "unknown",
                "revision": src.get("revision", ""),
                "host": "arm64",
                "sdk": "MacOSX27.2",
                "note": "One AX window was visible. wp_presentation was not terminated. Pixels were not read back. Not production-ready.",
            },
        ]
    return []


if __name__ == "__main__":
    main()
    sys.exit(0)
