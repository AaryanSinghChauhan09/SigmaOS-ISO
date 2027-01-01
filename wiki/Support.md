# Support & Release Policy

What SigmaOS currently guarantees, what is still experimental, and how to
recover. This page states only what is backed by test evidence; claims
expand only when reproducible evidence exists.

## Release model

SigmaOS is a **rolling release**. There are no numbered point releases or
support windows in the traditional stable-distro sense. Each track
publishes a continuously rebuilt rolling image:

- **Arch flagship edition** — `sigmaos-rolling` release, rebuilt from
  `main` on every push.
- **Debian trixie edition** — `sigmaos-debian-rolling` release, built
  against a **dated `snapshot.debian.org` pin**
  (`SIGMAOS_DEBIAN_SNAPSHOT`, default `20261220T000000Z`) so the image
  contents are reproducible. Installed systems, however, track live
  Debian mirrors (`trixie`, `trixie-updates`, `trixie-security`), not the
  build-time snapshot.

## Updates on installed systems

| Track | Mechanism | Safety nets |
|-------|-----------|-------------|
| Debian trixie | `unattended-upgrades` (security suite), `apt` for the rest | Timeshift pre-upgrade snapshot hook (`80sigmaos-timeshift-snapshot`), `needrestart` reporting (`90sigmaos-needrestart`), trixie-security sources |
| Arch flagship | `sigmaos-update` helper + pacman hooks | Btrfs pre/post-transaction snapshots with retention (`sigmaos-snapshot`), paccache via pacman-contrib |

Expanded overlay publish run
[`53015641196`](https://github.com/AaryanSinghChauhan09/SigmaOS-pkgs-deb/actions/runs/53015641196)
(2026-12-31) deployed 101 binary package outputs. The workflow's all-package
install passed before deployment, and the served `InRelease` and `Release.gpg`
verified with `gpg --verify` against `sigmaos-archive-keyring`. Earlier run
`52115057146` verified `signed-by` apt consumption for the smaller package
set. Follow-up run `53030437441` cross-built the full
set for arm64; `sigmaos-base` install verified on an arm64 trixie
container. The Debian image embeds the archive keyring and apt source;
first-boot `sigmaos-base` installation and installed-system `apt dist-upgrade`
passed on BIOS and UEFI in run `52775096006`. Offline primary-key custody
remains a separate audit item. The pinned-snapshot co-install of all 101
published packages passed on snapshot `20261220T000000Z` (2026-12-31).
## Upgrade policy — current state

- **Fresh installs are the supported path today.** The overlay suite is
  a curated set (`sigmaos-base`, `sigmaos-desktop-xfce`,
  `sigmaos-changelog`, `sigmaos-doctor`, `sigmaos-welcome`,
  `sigmaos-live-credentials`, `sigmaos-archive-keyring`), not the full
  component fleet.
- **Installed-system upgrades verified 2026-12-30.** Debian installer e2e
  run `52775096006` passed Phase E `apt-get dist-upgrade` with rc=0 after
  the installed system booted on both BIOS and UEFI. Overlay package
  upgrades are additionally
  covered by `SigmaOS-pkgs-deb` `repo-install.sh` (`0.1.0-1`→`0.1.0-2`).
  Debian point-release → current upgrades follow normal Debian
  semantics; the next point-release jump will be exercised when one
  exists (trixie is current today). Treat installed-system upgrades as
  supported for the documented scope; a fresh install remains the
  fastest recovery path.
- Debian base packages themselves follow normal Debian trixie
  security/updates cadence via `unattended-upgrades`.

## Recovery path

- **Timeshift snapshots** are created automatically before apt
  transactions on installed Debian systems (when Timeshift is
  configured). Restore via the Timeshift live/boot entry or
  `sigmaos-rescue`.
- **Live ISO**: the Debian live image and Arch live image both boot to
  a usable desktop for repair; the Debian live image ships
  `sigmaos-forensic-mode` and credential tooling.
- **Reinstall**: the Debian installer path is unattended-preseed based
  and idempotent; reinstalling over a broken system is the documented
  fallback alongside Timeshift restore.

## Installer experience — explicit decision

- **Debian track**: installs go through **Debian Installer (d-i) with
  `preseed.cfg`** — guided LVM partitioning, trixie mirror,
  `xfce-desktop` task, `unattended-upgrades`. It is a competent
  automated/preseeded installer, **not** the guided SigmaOS installer.
  Interactive customization beyond the preseed's scope is a known
  limitation; the Arch track's `sigmaos-install` is the guided
  experience today.
- **Arch track**: `sigmaos-install` with dry-run default, destructive
  guards, and firmware-aware GRUB/systemd-boot selection
  (`SIGMAOS_FIRMWARE`).

## Feature-parity baseline — Debian edition (current scope)

In scope and shipped in the image: XFCE desktop, NetworkManager,
PipeWire/WirePlumber audio, CUPS printing, Bluetooth + Orca
accessibility, `sigmaos-base` overlay tools, `unattended-upgrades`,
Timeshift integration, live-credentials first-boot flow.

Out of scope for the Debian edition today: the Hyprland/Wayland
flagship desktop, the guided `sigmaos-install` flow, and the full
component fleet. x86_64 only; ARM is a separate explicit decision not
yet made.

## Edition component matrix

What each edition actually ships today, derived from the package
manifests (`iso/debian-live/config/package-lists/sigmaos.list.chroot`,
`iso/archiso/packages.x86_64`) and the published overlay suite. "Shipped"
means present in the image/package set — not a claim of hardware-verified
function; see the tested-hardware matrix for evidence level.

| Area | Debian trixie edition | Arch flagship edition |
|------|----------------------|----------------------|
| Desktop shell | XFCE (`task-xfce-desktop`, Thunar, Mousepad, Ristretto, Engrampa, xfce4-terminal) | Hyprland (Wayland) + waybar, rofi-wayland, foot, dunst, swaybg |
| Session/login | live-config autologin; display manager per preseed task | uwsm session launcher; tty1 autologin live, SDDM opt-in on install |
| Networking | NetworkManager + applet, wpasupplicant, `nmtui`-class applet | NetworkManager + applet, iwd, nm-connection-editor, OpenVPN plugin |
| Audio | PipeWire + WirePlumber, pipewire-pulse/alsa, pavucontrol, xfce4-pulseaudio-plugin | PipeWire + WirePlumber, pipewire-pulse/jack/alsa, pavucontrol, playerctl |
| Printing | CUPS + system-config-printer | CUPS + system-config-printer |
| Bluetooth | bluez + blueman | bluez + blueman + bluez-utils |
| Accessibility | Orca + at-spi2-core | Not shipped — no Orca/AT-SPI2 packages in manifest |
| Hardware extras | firmware-linux*/nonfree set, TLP | fwupd, bolt, fprintd, sbctl, tpm2-tools, smartmontools, nvme-cli, sof-firmware, amd/intel ucode |
| Security | apparmor + profiles, ufw, auditd-class tooling via Debian, needrestart | apparmor, audit, nftables, earlyoom, GPG tooling via base-devel |
| Updates | unattended-upgrades (security), apt + trixie-security, Timeshift pre-upgrade hook | sigmaos-update (full -Syu), pacman hooks, btrfs pre/post snapshots, paccache |
| Installer | Debian Installer (d-i) + preseed.cfg — automated, not the guided SigmaOS installer | sigmaos-install guided flow, dry-run default, firmware-aware |
| SigmaOS overlay | `sigmaos-base` metapackage → changelog, doctor, welcome, live-credentials, archive-keyring (+sigmaos-desktop-xfce) via trixie-sigmaos suite; signed 101-output-per-arch archive verified (`53015641196` amd64, `53030437441` arm64); `sigmaos-base` installed in arm64 trixie; pinned-snapshot co-install of all 101 packages passed on `20261220T000000Z` | sigmaos scripts in airootfs (sigmaos-install/update/snapshot/secureboot/provision-owner); no SigmaOS-* component packages shipped |
| CLI/dev tools | Debian base set (git, curl, htop, man-db) — minimal | Large set: eza, bat, fd, ripgrep, jq, fzf, zoxide, starship, btop, procs, dua-cli, duf, dust, bandwhich, doggo, gping, hyperfine, inxi, sd, tldr, tree, xh, ouch, lazygit, yazi, cliphist, wl-clipboard, rust, base-devel, flatpak |
| Verification level | QEMU: live boot + unattended install + first-boot extras + installed-component smoke check + `apt dist-upgrade` green on BIOS+UEFI (`debian-installer-e2e` run `52775096006`); physical HW untested | QEMU: live boot BIOS+UEFI + full install + first boot + snapshot rollback + pacman -Syu green on BOTH firmware paths — `installer-e2e.yml` run `52516130424` matrixed `uefi` (OVMF) and `bios` (SeaBIOS, i386-pc GRUB) legs; physical HW untested |

**Honest scope:** neither edition ships the ~4,000-entry component
registry. The Debian overlay is a curated ~7-package suite; the Arch
image ships stock Arch packages plus SigmaOS shell tooling. Per-component
verification status lives in each repo's `STATUS.md` — components not
listed above are catalog entries, not shipped features.

## Tested-hardware matrix

| Environment | Status | Evidence |
|-------------|--------|----------|
| QEMU BIOS boot (live + install) | Verified | installer e2e run `50845221369`; matrixed BIOS leg run `52516130424`; Debian d-i BIOS leg run `52775096006` |
| QEMU UEFI/OVMF boot (live + install) | Verified | run `51259805934`, matrix run `51264858658`; matrixed UEFI leg run `52516130424`; Debian d-i UEFI leg run `52775096006` |
| Debian unattended install → first-boot extras → smoke check | Verified | `debian-installer-e2e.yml` run `52775096006` (both legs) |
| Installed-system `apt dist-upgrade` (snapshot→current) | Verified | `debian-installer-e2e.yml` run `52775096006`, Phase E returned rc=0 on both firmware legs (2026-12-30) |
| Reproducible ISO builds | Verified | run `51010218156` byte-identical SHA-256 |
| Debian amd64 live image boot to credential-ready | Verified | `qemu_debian_live_boot.sh`, re-verified 2026-12-24 |
| Debian arm64 live image boot to credential-ready | Partial | QEMU reached the credential-ready marker on 2026-12-31; installer, first-boot package installation, and physical-hardware coverage remain open |
| Apt overlay consumption and current archive | Partial | Installer e2e run `52775096006` resolved `sigmaos-base` and passed `apt dist-upgrade` on BIOS and UEFI before the expanded publish. Runs `53015641196` and `53030437441` deployed 101 package outputs per architecture and served signature verification passed; `sigmaos-base` installed in arm64 trixie. The pinned-snapshot co-install of all 101 packages passed; offline primary-key custody audit remains open. |
| Release ISO detached signature | Verified | `sigmaos-debian-rolling` `.sig` — good signature, key `5D84C58B…F8871302` |
| Physical hardware (any) | **Untested** | no physical install/boot evidence yet — required before "ready to use" claims |
| Secure Boot with release keys on user hardware | **Untested** | QEMU test-key signing and firmware enforcement are covered by `secureboot-e2e.yml`; release-key enrollment and physical hardware are untested |
| NVIDIA / suspend-resume / real Wi-Fi/BT adapters | **Untested** | QEMU uses virtio/virtual devices only |

Claims in this table expand only with reproducible evidence; see
[Development](Development.md) for how tests are run.
