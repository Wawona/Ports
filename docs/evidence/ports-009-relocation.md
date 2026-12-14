# PORTS-009 relocation policy (source checks)

Recorded against Ports `development` before this change: `f0e4c72558eb745de3fa29bb6283d1ca7a128130`.
`origin/development` was `bfde47b54ed2f1c7bc5424bd4335c54ae687f2cb`.

Command: `scripts/test-relocation-policy.sh`
Exit: 0

What passed:

- Two prefixes (`…/a` and `…/b`) with separate build and source-work directories.
- Deployment target in the context is `26.0`. SDK observed was MacOSX 27.2. Mach-O minos is not updated until a rebuild.
- `Ports/staging` is refused unless `PORTS_ALLOW_STAGING=1`.
- Verifier `--dump` rejects `/nix/store` and accepts `@rpath` when the sibling file exists.
- Installed `staging/lib/libwayland-client.0.dylib` is rejected. Its `LC_ID_DYLIB` and loads are absolute paths under `/Users/8amps/Wawona/Ports/staging`.
- A `.pc` `prefix=` line rewrites to `${pcfiledir}/../..`.
- A series entry whose integrity is not a sha256 is rejected. `patches/wayland/series.toml` still lists `0002` with integrity `pending-after-upstream-test-run`, so the next Wayland build stops before applying that patch.

Not run: fresh Wayland prefix, relocation copy, SHM, GTK, Qt. Host load stayed above a safe compile threshold. Weighted atlas completion stays 2.64%.
