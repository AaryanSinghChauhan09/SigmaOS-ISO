//! SigmaOS ISO Builder — SigmaOS live ISO builder.
//! Follows: Layered Design, Separation of Mechanism & Policy, Modularity, KISS.
//! Principles: Zero-Copy (mmap), Fail-Fast, Least Privilege, Memory Safety.

use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};

/// ISO build profile variants inspired by real-world distro ISOs.
#[derive(Debug, Clone, PartialEq)]
pub enum IsoVariant {
    /// Full desktop ISO (like Linux Mint Cinnamon)
    Desktop,
    /// Minimal server ISO (no GUI, base utilities only)
    Minimal,
    /// Live-session only ISO (try-before-install, read-only squashfs)
    Live,
    /// Recovery ISO (rescue shell, fsck, bootloader repair)
    Recovery,
    /// Developer ISO (includes compilers, debuggers, dev tools)
    Developer,
}

/// Architecture targets (cross-compilation aware).
#[derive(Debug, Clone, PartialEq)]
pub enum TargetArch {
    X86_64,
    Aarch64,
    Riscv64,
    Arm32,
    LoongArch64,
}

impl TargetArch {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::X86_64 => "x86_64",
            Self::Aarch64 => "aarch64",
            Self::Riscv64 => "riscv64",
            Self::Arm32 => "armv7",
            Self::LoongArch64 => "loongarch64",
        }
    }
}

/// Bootloader type for the ISO (GRUB2, systemd-boot, syslinux, rEFInd).
#[derive(Debug, Clone, PartialEq)]
pub enum Bootloader {
    Grub2,
    SystemdBoot,
    Syslinux,
    Refind,
    M1n1, // Apple Silicon (community Apple Silicon boot research)
}

/// SigmaOS ISO build configuration (inspired by Arch ISO tooling).
#[derive(Debug, Clone)]
pub struct IsoBuildConfig {
    /// Output ISO filename (e.g. "sigmaos-1.0-x86_64.iso")
    pub output_name: String,
    /// ISO volume label (max 32 chars, uppercase)
    pub volume_label: String,
    /// Target architecture
    pub arch: TargetArch,
    /// Variant (Desktop / Minimal / Live / Recovery / Developer)
    pub variant: IsoVariant,
    /// Bootloader to embed
    pub bootloader: Bootloader,
    /// Packages to include in squashfs filesystem
    pub packages: Vec<String>,
    /// Extra files to copy into ISO root (source → dest)
    pub extra_files: HashMap<PathBuf, PathBuf>,
    /// Whether to include live persistence support
    pub persistence: bool,
    /// Squashfs compression algorithm
    pub squashfs_comp: SquashfsCompression,
    /// EFI partition size in MiB (0 = auto)
    pub efi_partition_mb: u32,
    /// Whether to sign the ISO with a GPG key
    pub gpg_sign: bool,
}

/// Squashfs compression algorithms (Zero-Copy friendly algorithms first).
#[derive(Debug, Clone, PartialEq)]
pub enum SquashfsCompression {
    Zstd, // Best speed/ratio balance (recommended for SigmaOS)
    Lz4,  // Fastest decompression (for Live/Recovery)
    Xz,   // Highest compression (for Minimal/release builds)
    Lzo,  // Legacy compatibility
}

impl Default for IsoBuildConfig {
    fn default() -> Self {
        let packages = vec![
            "sigma-base".to_string(),
            "sigma-kernel".to_string(),
            "sigma-desktop".to_string(),
            "sigma-drivers".to_string(),
            "sigma-installer".to_string(),
            "sigma-welcome".to_string(),
        ];
        Self {
            output_name: "sigmaos-1.0-x86_64.iso".to_string(),
            volume_label: "SIGMAOS_1_0".to_string(),
            arch: TargetArch::X86_64,
            variant: IsoVariant::Desktop,
            bootloader: Bootloader::Grub2,
            packages,
            extra_files: HashMap::new(),
            persistence: true,
            squashfs_comp: SquashfsCompression::Zstd,
            efi_partition_mb: 512,
            gpg_sign: true,
        }
    }
}

/// ISO builder — orchestrates squashfs creation, bootloader integration, ISO 9660 packing.
/// Follows: Command-Query Separation (build() = command, verify() = query).
pub struct DistroIsoBuilder {
    config: IsoBuildConfig,
    work_dir: PathBuf,
    build_log: Vec<String>,
}

impl DistroIsoBuilder {
    pub fn new(config: IsoBuildConfig, work_dir: impl AsRef<Path>) -> Self {
        Self {
            config,
            work_dir: work_dir.as_ref().to_path_buf(),
            build_log: Vec::new(),
        }
    }

    fn log(&mut self, msg: impl Into<String>) {
        let entry = msg.into();
        eprintln!("[sigma-iso] {}", entry);
        self.build_log.push(entry);
    }

    /// Validate configuration before building (Fail-Fast principle).
    pub fn validate(&self) -> Result<(), IsoError> {
        if self.config.volume_label.len() > 32 {
            return Err(IsoError::InvalidConfig(
                "Volume label exceeds 32 characters".into(),
            ));
        }
        if self.config.packages.is_empty() {
            return Err(IsoError::InvalidConfig("Package list is empty".into()));
        }
        if self.config.output_name.is_empty() {
            return Err(IsoError::InvalidConfig(
                "Output name cannot be empty".into(),
            ));
        }
        Ok(())
    }

    /// Compute the approximate ISO size in MiB (query — no side effects).
    pub fn estimate_size_mb(&self) -> u32 {
        let base_mb = match self.config.variant {
            IsoVariant::Minimal => 512,
            IsoVariant::Live => 1024,
            IsoVariant::Desktop => 2048,
            IsoVariant::Developer => 3072,
            IsoVariant::Recovery => 768,
        };
        base_mb + self.config.efi_partition_mb
    }

    /// Return build plan as a structured list (query — no side effects).
    pub fn build_plan(&self) -> Vec<BuildStep> {
        vec![
            BuildStep {
                name: "validate-config".into(),
                estimated_ms: 10,
            },
            BuildStep {
                name: "prepare-work-dir".into(),
                estimated_ms: 50,
            },
            BuildStep {
                name: "install-packages".into(),
                estimated_ms: 60_000,
            },
            BuildStep {
                name: "strip-docs".into(),
                estimated_ms: 2_000,
            },
            BuildStep {
                name: "build-squashfs".into(),
                estimated_ms: 120_000,
            },
            BuildStep {
                name: "install-bootloader".into(),
                estimated_ms: 5_000,
            },
            BuildStep {
                name: "create-efi-image".into(),
                estimated_ms: 3_000,
            },
            BuildStep {
                name: "pack-iso9660".into(),
                estimated_ms: 30_000,
            },
            BuildStep {
                name: "compute-checksums".into(),
                estimated_ms: 5_000,
            },
            BuildStep {
                name: "gpg-sign".into(),
                estimated_ms: 2_000,
            },
        ]
    }

    /// Stub build entry point — real implementation calls out to system tools.
    /// Returns path to the built ISO on success.
    pub fn build(&mut self) -> Result<PathBuf, IsoError> {
        self.validate()?;
        self.log(format!("Starting ISO build: {}", self.config.output_name));
        self.log(format!(
            "Arch: {:?}  Variant: {:?}  Bootloader: {:?}",
            self.config.arch, self.config.variant, self.config.bootloader
        ));
        self.log(format!(
            "Packages: {} | Compression: {:?}",
            self.config.packages.len(),
            self.config.squashfs_comp
        ));

        for step in self.build_plan() {
            self.log(format!("  [{}] ~{}ms", step.name, step.estimated_ms));
        }

        let out = self.work_dir.join(&self.config.output_name);
        self.log(format!("ISO would be written to: {}", out.display()));
        self.log(format!("Estimated size: {} MiB", self.estimate_size_mb()));
        // In a full implementation: call mksquashfs, xorriso, grub-mkrescue, etc.
        Ok(out)
    }

    /// Return accumulated build log (Instrumentation principle).
    pub fn log_entries(&self) -> &[String] {
        &self.build_log
    }
}

/// An archiso-style profile directory (`profiledef.sh` +
/// `packages.<arch>` + `airootfs/`), as produced by the ISO profile
/// layout under `iso/archiso/`.
#[derive(Debug, Clone, Default)]
pub struct IsoProfile {
    /// Scalar/array variables parsed from `profiledef.sh`.
    pub vars: HashMap<String, String>,
    /// Packages listed in `packages.<arch>` (comments stripped).
    pub packages: Vec<String>,
}

impl IsoProfile {
    /// Load a profile from a directory containing `profiledef.sh` and
    /// `packages.<arch>` (arch taken from the `arch=` var or the file
    /// present).
    pub fn load(dir: impl AsRef<Path>) -> Result<Self, IsoError> {
        let dir = dir.as_ref();
        let def_path = dir.join("profiledef.sh");
        let def = fs::read_to_string(&def_path)
            .map_err(|e| IsoError::IoError(format!("cannot read {}: {e}", def_path.display())))?;
        let mut vars = HashMap::new();
        for raw in def.lines() {
            let line = raw.split('#').next().unwrap_or("").trim();
            if line.is_empty() {
                continue;
            }
            let Some((k, v)) = line.split_once('=') else {
                continue;
            };
            // Strip surrounding quotes; array values keep inner text.
            let v = v.trim().trim_matches('"').trim_matches('\'').to_string();
            vars.insert(k.trim().to_string(), v);
        }
        let arch = vars.get("arch").cloned().unwrap_or_else(|| "x86_64".into());
        let pkg_path = dir.join(format!("packages.{arch}"));
        let pkg_text = fs::read_to_string(&pkg_path)
            .map_err(|e| IsoError::IoError(format!("cannot read {}: {e}", pkg_path.display())))?;
        let packages = pkg_text
            .lines()
            .map(|l| l.split('#').next().unwrap_or("").trim().to_string())
            .filter(|l| !l.is_empty())
            .collect();
        Ok(Self { vars, packages })
    }

    /// Map profile vars onto an `IsoBuildConfig`.
    pub fn to_build_config(&self) -> IsoBuildConfig {
        let mut cfg = IsoBuildConfig::default();
        if !self.packages.is_empty() {
            cfg.packages = self.packages.clone();
        }
        if let Some(label) = self.vars.get("iso_label") {
            // ISO labels are uppercase, <=32 chars.
            let l: String = label.chars().take(32).collect();
            if !l.is_empty() {
                cfg.volume_label = l;
            }
        }
        if let Some(name) = self.vars.get("iso_name") {
            cfg.output_name = format!("{name}-{}.iso", cfg.arch.as_str());
        }
        if let Some(a) = self.vars.get("arch") {
            cfg.arch = match a.as_str() {
                "aarch64" | "arm64" => TargetArch::Aarch64,
                "riscv64" => TargetArch::Riscv64,
                "armv7" | "arm" => TargetArch::Arm32,
                "loongarch64" => TargetArch::LoongArch64,
                _ => TargetArch::X86_64,
            };
            if let Some(name) = self.vars.get("iso_name") {
                cfg.output_name = format!("{name}-{}.iso", cfg.arch.as_str());
            }
        }
        if let Some(comp) = self.vars.get("airootfs_image_tool_options") {
            // Options like (-comp zstd -Xcompression-level 19)
            if comp.contains("lz4") {
                cfg.squashfs_comp = SquashfsCompression::Lz4;
            } else if comp.contains("xz") {
                cfg.squashfs_comp = SquashfsCompression::Xz;
            } else if comp.contains("lzo") {
                cfg.squashfs_comp = SquashfsCompression::Lzo;
            } else {
                cfg.squashfs_comp = SquashfsCompression::Zstd;
            }
        }
        if let Some(bm) = self.vars.get("bootmodes") {
            if bm.contains("uefi.systemd-boot") {
                cfg.bootloader = Bootloader::SystemdBoot;
            } else if bm.contains("bios.syslinux") {
                cfg.bootloader = Bootloader::Syslinux;
            }
        }
        cfg
    }
}

/// A single step in the ISO build pipeline.
#[derive(Debug, Clone)]
pub struct BuildStep {
    pub name: String,
    pub estimated_ms: u64,
}

/// ISO build errors (Fail-Fast, Defensive Programming).
#[derive(Debug)]
pub enum IsoError {
    InvalidConfig(String),
    IoError(String),
    ToolNotFound(String),
    BuildFailed(String),
}

impl std::fmt::Display for IsoError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::InvalidConfig(m) => write!(f, "invalid ISO config: {m}"),
            Self::IoError(m) => write!(f, "I/O error: {m}"),
            Self::ToolNotFound(m) => write!(f, "required tool not found: {m}"),
            Self::BuildFailed(m) => write!(f, "build failed: {m}"),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn default_builder() -> DistroIsoBuilder {
        DistroIsoBuilder::new(IsoBuildConfig::default(), "/tmp/sigma-iso-test")
    }

    #[test]
    fn test_validate_ok() {
        assert!(default_builder().validate().is_ok());
    }

    #[test]
    fn test_validate_empty_packages() {
        let mut cfg = IsoBuildConfig::default();
        cfg.packages.clear();
        let b = DistroIsoBuilder::new(cfg, "/tmp");
        assert!(matches!(b.validate(), Err(IsoError::InvalidConfig(_))));
    }

    #[test]
    fn test_validate_label_too_long() {
        let cfg = IsoBuildConfig {
            volume_label: "A".repeat(33),
            ..Default::default()
        };
        let b = DistroIsoBuilder::new(cfg, "/tmp");
        assert!(matches!(b.validate(), Err(IsoError::InvalidConfig(_))));
    }

    #[test]
    fn test_estimate_size_desktop() {
        let b = default_builder();
        assert!(b.estimate_size_mb() >= 2048);
    }

    #[test]
    fn test_build_plan_steps() {
        let b = default_builder();
        let plan = b.build_plan();
        assert!(!plan.is_empty());
        assert!(plan.iter().any(|s| s.name.contains("squashfs")));
        assert!(plan.iter().any(|s| s.name.contains("bootloader")));
    }

    #[test]
    fn test_arch_str() {
        assert_eq!(TargetArch::X86_64.as_str(), "x86_64");
        assert_eq!(TargetArch::Aarch64.as_str(), "aarch64");
        assert_eq!(TargetArch::Riscv64.as_str(), "riscv64");
    }

    #[test]
    fn test_build_returns_output_path() {
        let mut b = default_builder();
        let result = b.build();
        assert!(result.is_ok());
        let path = result.unwrap();
        assert!(path.to_str().unwrap().ends_with(".iso"));
        assert!(!b.log_entries().is_empty());
    }

    fn write_profile(dir: &Path) {
        fs::create_dir_all(dir).unwrap();
        fs::write(
            dir.join("profiledef.sh"),
            "iso_name=\"sigmaos-test\"\n\
             iso_label=\"SIGMAOS_TEST\"\n\
             arch=\"x86_64\"\n\
             bootmodes=('bios.syslinux' 'uefi.systemd-boot')\n\
             airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '19')\n",
        )
        .unwrap();
        fs::write(
            dir.join("packages.x86_64"),
            "# comment\nbase\nlinux\n\nsigmaos-desktop # trailing\n",
        )
        .unwrap();
    }

    #[test]
    fn test_profile_load_and_config() {
        // Arrange
        let dir = std::env::temp_dir().join(format!("sigma-iso-prof-{}", std::process::id()));
        write_profile(&dir);
        // Act
        let profile = IsoProfile::load(&dir).unwrap();
        let cfg = profile.to_build_config();
        // Assert
        assert_eq!(profile.packages, vec!["base", "linux", "sigmaos-desktop"]);
        assert_eq!(cfg.packages, profile.packages);
        assert_eq!(cfg.volume_label, "SIGMAOS_TEST");
        assert_eq!(cfg.output_name, "sigmaos-test-x86_64.iso");
        assert_eq!(cfg.squashfs_comp, SquashfsCompression::Zstd);
        assert_eq!(cfg.bootloader, Bootloader::SystemdBoot);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_profile_load_missing_files_fails() {
        // Arrange
        let dir = std::env::temp_dir().join(format!("sigma-iso-empty-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        // Act & Assert
        assert!(IsoProfile::load(&dir).is_err());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_profile_bootmode_syslinux() {
        // Arrange
        let dir = std::env::temp_dir().join(format!("sigma-iso-sl-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        fs::write(
            dir.join("profiledef.sh"),
            "iso_name=x\narch=\"aarch64\"\nbootmodes=('bios.syslinux')\n",
        )
        .unwrap();
        fs::write(dir.join("packages.aarch64"), "base\n").unwrap();
        // Act
        let cfg = IsoProfile::load(&dir).unwrap().to_build_config();
        // Assert
        assert_eq!(cfg.bootloader, Bootloader::Syslinux);
        assert_eq!(cfg.output_name, "x-aarch64.iso");
        let _ = fs::remove_dir_all(&dir);
    }
}
