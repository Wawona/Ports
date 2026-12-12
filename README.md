# Ports

Native Darwin ports of Wayland and X11 libraries, graphical toolkits, frameworks, and applications.

This repository pins source. It does not vendor upstream history. Toolkit forks stay in their own repositories and are linked as submodules. Unmodified libraries are tarball records in `manifests/sources.toml`. The Darwin Wayland 1.23.1 changes are the patch series `patches/wayland-1.23.1-darwin.patch` until a Wayland fork is published.

A registered fork is not a finished port.

| Project | State |
|---|---|
| zlib, PCRE2, libffi, FreeType | Compiled from upstream source into a local prefix. Not runtime-verified except where noted. |
| GLib 2.89.4 | Compiled. A small native program ran. |
| Wayland 1.23.1 | Local Darwin patch. Protocol client ran against Wawona. No visible window yet. Not a published fork. |
| GTK `7099121` | Fork submodule. Wayland is no longer disabled on Darwin. Configure stops on missing Pango. Not compiled. |
| Qt Base, Qt Wayland | Fork submodules pinned for audit. Not configured. |
| Qt Declarative | Pinned. Blocked until Qt Base and Qt Wayland exist. |

```bash
./scripts/ports list
./scripts/ports info gtk
./scripts/ports graph gtk
./scripts/ports status
```

`fetch` checks out one submodule, or downloads one tarball and checks its SHA-256. `build`, `verify`, and `test` exit with an error until that project is wired. They do not report success for work they did not run.

`git clone` without `--recurse-submodules` does not download GTK or Qt.

Generated `build/`, `prefix/`, `staging/`, `host-tools/`, `cache/`, and `logs/` stay untracked. So do extracted source trees under `src/`.
