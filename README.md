# Ports

Native Darwin ports of Wayland and X11 libraries, graphical toolkits, frameworks, and applications.

This repository pins source. It does not vendor upstream history. GTK and Qt come from canonical upstream revisions. Wawona source changes live in `patches/`. Unmodified libraries are tarball records in `manifests/sources.toml`. The Darwin Wayland 1.23.1 changes are the patch series `patches/wayland-1.23.1-darwin.patch`.

A registered fork is not a finished port.

| Project | State |
|---|---|
| zlib, PCRE2, libffi, FreeType | Compiled from upstream source into a local prefix. Not runtime-verified except where noted. |
| GLib 2.89.4 | Compiled. A small native program ran. |
| Wayland 1.23.1 | Local Darwin patch. A protocol client ran against Wawona. The later GTK window was Wawona 90df54a3, not this client's revision. Not a published fork. |
| GTK upstream `98775b` plus `patches/gtk` | Staged Wayland client compiles and submits wl_shm. One rootless window was visible. Presentation feedback, pointer delivery, decoration mode, and a prefix install are not accepted. Not production-ready. |
| Qt Base `401669f`, Qt Wayland `fedaa3aa` | Canonical upstream. No Wawona source patch. Not configured. |
| Qt Declarative `131e9a6b` | Canonical upstream. Blocked until Qt Base and Qt Wayland exist. |

```bash
./scripts/ports list
./scripts/ports info gtk
./scripts/ports graph gtk
./scripts/ports status
```

`fetch` downloads one tarball and checks its SHA-256, or fetches one pinned upstream commit and applies `patches/<id>/*.patch`. `build` and `test` exit with an error until that project is wired. `verify` runs only for projects that have a check. They do not report success for work they did not run.

Generated `build/`, `prefix/`, `staging/`, `host-tools/`, `cache/`, and `logs/` stay untracked. So do extracted source trees under `src/`.
