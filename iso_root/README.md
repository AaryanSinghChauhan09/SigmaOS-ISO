# iso_root/ — legacy, not consumed by the build

**Status: legacy. Not part of the shipped ISO.**

The archiso build only reads `iso/archiso/`. Nothing under `iso_root/` is
copied into the image, referenced by `scripts/build_archiso.sh`, or exercised
by CI. `installer/install.sh` here is an early experimental script
("OOP Edition") that predates the canonical installer.

Canonical installer:
`iso/archiso/airootfs/usr/local/bin/sigmaos-install`

This tree is retained for reference only. Do not extend it; new installer
work belongs in the canonical path or in `installer/` prototypes pending
promotion (see `installer/README.md`).
