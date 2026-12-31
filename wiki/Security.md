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
- **Overlay signing status:** the expanded 55-package `trixie-sigmaos`
  archive was published in run `52801989403`. A 2026-12-31 status update
  reports `InRelease` and `Release.gpg` served from Pages; the latest linked
  signature-verification run (`52115057146`) predates this expansion. Systems
  use `signed-by` keyrings (never `apt-key`); link a successful signature
  check for the expanded archive to close this evidence gap.
- **Component debs:** `sigmaos-live-credentials` and first-boot payloads
  are lintian-clean `.deb`s with `debian/changelog`, conffiles, and
  stripped binaries; live credentials are generated per-boot by a
  systemd service and never baked into the image.
- **Unattended install:** `preseed.cfg` answers are static and reviewed;
  no secrets are embedded — LUKS2 passphrases and user passwords are
  collected at install time.
