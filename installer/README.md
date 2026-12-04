# installer/ — experimental, not shipped

**Status: quarantined experimental code. Do not treat as canonical.**

The installer that ships in the SigmaOS ISO is:

```
iso/archiso/airootfs/usr/local/bin/sigmaos-install
```

It is a POSIX shell script wired into the archiso profile, exercised by the
CI installer dry-run (`scripts/ci/qemu_installer_dryrun.sh`), and is the only
installer path the build consumes.

Everything in this directory (`*.rs`, `*.nim`, `*.zig`, `*.sh` prototypes)
is exploratory work-in-progress. None of it is compiled, packaged, or
referenced by `iso/archiso/`, `scripts/build_archiso.sh`, or any workflow.
It is kept for research only.

Rules for this directory:

- No file here may be referenced by the ISO build, CI, or release assets
  without first being promoted to the canonical path above (or to a real
  packaged component) and covered by the QEMU installer test matrix.
- Do not add `unsafe` Rust, privileged execution, or disk-write code paths
  that bypass the dry-run/confirmation model of `sigmaos-install`.
- If a prototype proves out, port the *behavior* into
  `airootfs/usr/local/bin/sigmaos-install` (or a dedicated `sigmaos-*`
  tool) rather than wiring this tree into the image.
