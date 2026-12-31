# Security

## nftables firewall

SigmaOS ships a default-deny nftables firewall managed by the `SigmaOS-security-hardening` component. The default policy:

- **Input**: drop all, accept established/related, accept loopback
- **Forward**: drop all
- **Output**: accept all

To view the active ruleset:

```bash
sudo nft list ruleset
```

To allow an inbound port (example: SSH):

```bash
sudo nft add rule inet filter input tcp dport 22 accept
```

Rules are persisted via `/etc/nftables.conf` and loaded by the `nftables.service` systemd unit.

## LUKS2 full-disk encryption

Set `SIGMAOS_ENCRYPT=luks` and `SIGMAOS_LUKS_PASSPHRASE` before invoking `sigmaos-install`. The installer will:

1. Create a LUKS2 container on the data partition using `cryptsetup luksFormat`.
2. Open the container as `cryptroot`.
3. Format and mount the filesystem inside the container.
4. Write the `cryptdevice` kernel parameter to the boot loader configuration.
5. Add `encrypt` to the `mkinitcpio` HOOKS array and regenerate the initramfs.

The passphrase is never written to disk or logged.

## Secure Boot

SigmaOS supports Secure Boot via a custom CA enrolment workflow:

1. Generate a Platform Key (PK), Key Exchange Key (KEK), and Database key (db).
2. Sign the boot loader and kernel with the db key.
3. Enrol PK, KEK, and db into UEFI firmware.

> **Note**: Secure Boot on hardware with factory-enrolled keys (OEM keys) is a known gap. Automated agents do not handle this path. Manual enrolment is required.

## Per-boot live session password

The `SigmaOS-live-password` component generates a random password for the live `sigma` user on each boot. The password is displayed on the TTY login prompt and in the MOTD. It is not persisted across reboots.

This prevents unauthorised access to the live session when the machine is left unattended at the login screen.

## Debian-edition trust chain

- **Snapshot pinning:** all Debian mirrors resolve to a pinned
  `snapshot.debian.org` timestamp (`SIGMAOS_DEBIAN_SNAPSHOT`), removing
  moving-target supply-chain drift.
- **Overlay signature status:** publish run
  [`53015641196`](https://github.com/AaryanSinghChauhan09/SigmaOS-pkgs-deb/actions/runs/53015641196)
  (2026-12-31) deployed 101 binary package outputs. The served `InRelease`
  and `Release.gpg` verified with `gpg --verify` against
  `sigmaos-archive-keyring`. The archive declares amd64/arm64, but only five
  `Architecture: all` packages have arm64 entries; compiled payload packages
  are amd64-only, so `sigmaos-base` cannot install on arm64.
- **Signing-key custody:** still needs an offline audit. This repo's status
  previously described the offline master key as imported in CI, and an older
  package runbook exported full secret keys. Successful signatures do not
  establish that CI contains only signing subkeys.
- **Component debs:** `sigmaos-live-credentials` and first-boot payloads
  are lintian-clean `.deb`s with `debian/changelog`, conffiles, and
  stripped binaries; live credentials are generated per-boot by a
  systemd service and never baked into the image.
- **Unattended install:** `preseed.cfg` answers are static and reviewed;
  no secrets are embedded — LUKS2 passphrases and user passwords are
  collected at install time.
