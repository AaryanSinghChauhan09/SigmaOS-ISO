# Security

The security posture of the live image and of systems it installs.

## Firewall

`/etc/nftables.conf` ships a default-deny inbound ruleset: the input chain
drops by default, loopback and established/related return traffic are
accepted, outbound traffic is allowed, and `nftables.service` is enabled both
in the live image and by `sigmaos-install` on the installed system
(`systemctl enable nftables`). Extend per-service rules in that file rather
than disabling the table; the `sigmaos-doctor` firewall check reports the
active ruleset and warns when none is detected.

## Disk encryption

`SIGMAOS_ENCRYPT=luks` opts into LUKS2 full-disk encryption on the root
partition: `cryptsetup luksFormat --type luks2`, the Btrfs root filesystem
lives inside the mapper device, `/etc/crypttab` (mode 0600) and the
initramfs `encrypt` hook make boot request the passphrase. The default stays
unencrypted so virtual-machine and CI installs remain reproducible; physical
installs should select `luks`. The live image root itself is unencrypted.

## Secure Boot

Rolling builds publish a signed `*-secureboot.iso` variant whose EFI binaries
are signed with the project's Secure Boot CA; the standard image remains
unsigned. Enrol `SigmaOS-SecureBoot-CA.crt` once per machine (firmware db or
MOK) before booting the signed variant with Secure Boot enabled. CI verifies
the signing pipeline and firmware enforcement under QEMU/OVMF with test
keys; enforcement on real enrolled hardware is a known gap (see
[Development](Development.md)).

## Live-session credentials

The live image ships no default password:

- `liveuser` starts with a locked password; `root` is locked in the live
  image.
- Before login targets start, `sigmaos-live-credentials.service` generates a
  fresh random password, applies it to `liveuser`, and writes a mode-0600
  copy into a `liveuser`-private mode-0700 directory under volatile `/run`.
- The first-run welcome terminal runs `sigmaos-live-password`, which
  atomically claims the copy, prints it once, and removes it. If the welcome
  terminal was closed first, run `sigmaos-live-password` once manually.
- SSH password authentication is disabled in the live image; local virtual
  consoles, including the serial console, autolog in as `liveuser` while
  privileged commands still require the per-boot password.
- The live account is never copied to an installed system; the installer
  prompts for new root and daily-user credentials during install.

## Hardening defaults on installed systems

- Kernel hardening sysctls (`/etc/sysctl.d/99-sigmaos-hardening.conf`):
  restricted `dmesg`/`kptr`, ptrace scope, symlink/hardlink and BPF
  protections.
- AppArmor enabled on the live kernel command line; the `apparmor` and
  `audit` tooling is installed.
- Service enablement is least-privilege by default: CUPS stays disabled
  until needed, Bluetooth is enabled for desktop expectation and can be
  disabled, and timers (`fstrim`, `logrotate`, weekly `sigmaos-paccache`
  keeping the last three package versions) are enabled non-interactively.
- Sudo requires a password: the shipped sudoers drop-ins contain no
  `NOPASSWD` rules, and repository hygiene checks enforce that invariant.
