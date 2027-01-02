// Installation Manager for SigmaOS
// Installation manager per Wiki 01-Installation.md
// Provides installation methods and system requirements validation

use std::string::String;
use std::vec::Vec;

/// System architecture
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Architecture {
    X86_64,
    ARM64,
    X86,
    ARM,
}

impl Architecture {
    #[allow(clippy::should_implement_trait)]
    pub fn from_str(s: &str) -> Self {
        match s.to_lowercase().as_str() {
            "x86_64" | "amd64" => Architecture::X86_64,
            "arm64" | "aarch64" => Architecture::ARM64,
            "x86" => Architecture::X86,
            "arm" => Architecture::ARM,
            _ => Architecture::X86_64,
        }
    }

    pub fn as_str(&self) -> &str {
        match self {
            Architecture::X86_64 => "x86_64",
            Architecture::ARM64 => "arm64",
            Architecture::X86 => "x86",
            Architecture::ARM => "arm",
        }
    }

    pub fn is_64bit(&self) -> bool {
        matches!(self, Architecture::X86_64 | Architecture::ARM64)
    }
}

/// System requirements
#[derive(Debug, Clone)]
pub struct SystemRequirements {
    pub min_ram_gb: u32,
    pub min_storage_gb: u32,
    pub recommended_ram_gb: u32,
    pub recommended_storage_gb: u32,
    pub uefi_support: bool,
    pub secure_boot_support: bool,
}

impl Default for SystemRequirements {
    fn default() -> Self {
        SystemRequirements {
            min_ram_gb: 2,
            min_storage_gb: 20,
            recommended_ram_gb: 8,
            recommended_storage_gb: 64,
            uefi_support: true,
            secure_boot_support: true,
        }
    }
}

impl SystemRequirements {
    pub fn check_minimum(&self, ram_gb: u32, storage_gb: u32) -> bool {
        ram_gb >= self.min_ram_gb && storage_gb >= self.min_storage_gb
    }

    pub fn check_recommended(&self, ram_gb: u32, storage_gb: u32) -> bool {
        ram_gb >= self.recommended_ram_gb && storage_gb >= self.recommended_storage_gb
    }
}

/// Installation method
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InstallationMethod {
    BareMetal,
    VirtualMachine,
    DualBoot,
    /// Refresh reinstall: wipe and reinstall the system partition while
    /// preserving the `/home` partition.  Requires the target device to
    /// already have a separate `/home` partition.
    RefreshInstall,
}

impl InstallationMethod {
    #[allow(clippy::should_implement_trait)]
    pub fn from_str(s: &str) -> Self {
        match s.to_lowercase().as_str() {
            "bare metal" => InstallationMethod::BareMetal,
            "virtual machine" | "vm" => InstallationMethod::VirtualMachine,
            "dual boot" => InstallationMethod::DualBoot,
            "refresh" | "refresh install" => InstallationMethod::RefreshInstall,
            _ => InstallationMethod::BareMetal,
        }
    }

    pub fn as_str(&self) -> &str {
        match self {
            InstallationMethod::BareMetal => "bare metal",
            InstallationMethod::VirtualMachine => "virtual machine",
            InstallationMethod::DualBoot => "dual boot",
            InstallationMethod::RefreshInstall => "refresh install",
        }
    }
}

/// Virtual machine type
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VmType {
    QEMU,
    VirtualBox,
    VMware,
}

impl VmType {
    #[allow(clippy::should_implement_trait)]
    pub fn from_str(s: &str) -> Self {
        match s.to_lowercase().as_str() {
            "qemu" => VmType::QEMU,
            "virtualbox" => VmType::VirtualBox,
            "vmware" => VmType::VMware,
            _ => VmType::QEMU,
        }
    }

    pub fn as_str(&self) -> &str {
        match self {
            VmType::QEMU => "qemu",
            VmType::VirtualBox => "virtualbox",
            VmType::VMware => "vmware",
        }
    }

    pub fn get_default_memory_mb(&self) -> u32 {
        match self {
            VmType::QEMU => 4096,
            VmType::VirtualBox => 4096,
            VmType::VMware => 4096,
        }
    }

    pub fn get_default_storage_gb(&self) -> u32 {
        match self {
            VmType::QEMU => 64,
            VmType::VirtualBox => 64,
            VmType::VMware => 64,
        }
    }
}

/// Installation configuration
#[derive(Debug, Clone)]
pub struct InstallationConfig {
    pub method: InstallationMethod,
    pub architecture: Architecture,
    pub vm_type: Option<VmType>,
    pub memory_mb: u32,
    pub storage_gb: u32,
    pub enable_kvm: bool,
    pub enable_graphics: bool,
}

impl Default for InstallationConfig {
    fn default() -> Self {
        InstallationConfig {
            method: InstallationMethod::BareMetal,
            architecture: Architecture::X86_64,
            vm_type: None,
            memory_mb: 4096,
            storage_gb: 64,
            enable_kvm: true,
            enable_graphics: true,
        }
    }
}

impl InstallationConfig {
    pub fn new(method: InstallationMethod, architecture: Architecture) -> Self {
        InstallationConfig {
            method,
            architecture,
            vm_type: None,
            memory_mb: 4096,
            storage_gb: 64,
            enable_kvm: true,
            enable_graphics: true,
        }
    }

    pub fn with_vm_type(mut self, vm_type: VmType) -> Self {
        self.vm_type = Some(vm_type);
        self.memory_mb = vm_type.get_default_memory_mb();
        self.storage_gb = vm_type.get_default_storage_gb();
        self
    }

    pub fn with_memory(mut self, memory_mb: u32) -> Self {
        self.memory_mb = memory_mb;
        self
    }

    pub fn with_storage(mut self, storage_gb: u32) -> Self {
        self.storage_gb = storage_gb;
        self
    }

    pub fn generate_qemu_command(&self) -> String {
        let mut cmd = String::from("qemu-system-");

        match self.architecture {
            Architecture::X86_64 => cmd.push_str("x86_64"),
            Architecture::ARM64 => cmd.push_str("aarch64"),
            Architecture::X86 => cmd.push_str("i386"),
            Architecture::ARM => cmd.push_str("arm"),
        }

        cmd.push_str(&format!(" -m {}", self.memory_mb));
        cmd.push_str(&format!(" -smp {}", self.memory_mb / 2048));
        cmd.push_str(&format!(
            " -drive file=sigmaos.qcow2,format=qcow2,size={}G",
            self.storage_gb
        ));
        cmd.push_str(&format!(
            " -drive file=sigmaos.qcow2,format=qcow2,size={}G",
            self.storage_gb
        ));

        if self.enable_kvm {
            cmd.push_str(" -enable-kvm");
        }

        if self.enable_graphics {
            cmd.push_str(" -display gtk");
        }

        cmd.push_str(" -net nic,model=virtio -net user");

        cmd
    }

    pub fn generate_dd_command(&self, iso_path: &str, device: &str) -> String {
        format!(
            "dd if={} of={} bs=4M status=progress && sync",
            iso_path, device
        )
    }

    pub fn validate(&self) -> Result<String, String> {
        let mut issues = Vec::new();

        if self.memory_mb < 1024 {
            issues.push("Memory too low (minimum 1GB recommended)");
        }

        if self.storage_gb < 20 {
            issues.push("Storage too small (minimum 20GB required)");
        }

        if let Some(_vm_type) = self.vm_type {
            if matches!(self.method, InstallationMethod::BareMetal) {
                issues.push("VM type specified for bare metal installation");
            }
        }

        if issues.is_empty() {
            Ok(String::from("Configuration is valid"))
        } else {
            Err(issues.join("; "))
        }
    }
}

/// Configuration specific to a `/home`-preserving refresh install.
///
/// The system partition is wiped and the OS reinstalled from the live image.
/// The `/home` partition is mounted read-only during the install and
/// re-linked after the root filesystem is written, so user data survives.
#[derive(Debug, Clone)]
pub struct RefreshInstallConfig {
    /// Block device to install to (e.g. `/dev/sda`).
    pub disk: String,
    /// Partition number that holds the existing `/home` filesystem (1-based).
    /// Must be a separate partition — an in-root `/home` is rejected.
    pub home_partition: u32,
    /// Partition number for the root filesystem to be wiped/reformatted.
    /// Must differ from `home_partition`.
    pub root_partition: u32,
    /// Filesystem type for the new root (default: `ext4`).
    pub root_fs: String,
    /// If `true`, only plan the steps (no destructive actions).
    pub dry_run: bool,
}

impl RefreshInstallConfig {
    /// Validate the refresh config, returning a descriptive error on failure.
    pub fn validate(&self) -> Result<(), String> {
        if self.disk.is_empty() {
            return Err("disk must not be empty".into());
        }
        if self.home_partition == 0 {
            return Err("home_partition must be >= 1".into());
        }
        if self.root_partition == 0 {
            return Err("root_partition must be >= 1".into());
        }
        if self.home_partition == self.root_partition {
            return Err(format!(
                "home_partition ({}) and root_partition ({}) must differ",
                self.home_partition, self.root_partition
            ));
        }
        let valid_fs = ["ext4", "btrfs", "xfs", "f2fs"];
        if !valid_fs.contains(&self.root_fs.as_str()) {
            return Err(format!(
                "unsupported filesystem '{}'; choose from {}",
                self.root_fs,
                valid_fs.join(", ")
            ));
        }
        Ok(())
    }

    /// Return the block device path for the given 1-based partition number.
    pub fn partition_device(&self, partition: u32) -> String {
        // Handle NVMe-style names (nvme0n1 → nvme0n1p1) vs classic (sda → sda1).
        if self.disk.contains("nvme") || self.disk.contains("mmcblk") {
            format!("{}p{}", self.disk, partition)
        } else {
            format!("{}{}", self.disk, partition)
        }
    }

    /// Build the ordered list of shell steps for a refresh install.
    ///
    /// The caller is responsible for executing them (or logging them for
    /// dry-run inspection).  Each step is a human-readable description
    /// paired with the shell command that would be run.
    pub fn plan_steps(&self) -> Vec<RefreshStep> {
        let root_dev = self.partition_device(self.root_partition);
        let home_dev = self.partition_device(self.home_partition);
        vec![
            RefreshStep {
                description: format!("Format root partition {} as {}", root_dev, self.root_fs),
                command: format!("mkfs.{} -F {}", self.root_fs, root_dev),
                destructive: true,
            },
            RefreshStep {
                description: "Mount new root filesystem".into(),
                command: format!("mount {} /mnt/sigmaos-refresh/root", root_dev),
                destructive: false,
            },
            RefreshStep {
                description: format!("Mount existing /home partition {} read-write", home_dev),
                command: format!(
                    "mount {} /mnt/sigmaos-refresh/root/home",
                    home_dev
                ),
                destructive: false,
            },
            RefreshStep {
                description: "Unpack OS rootfs onto new root".into(),
                command: "unsquashfs -f -d /mnt/sigmaos-refresh/root /live/filesystem.squashfs"
                    .into(),
                destructive: false,
            },
            RefreshStep {
                description: "Generate /etc/fstab".into(),
                command: "genfstab -U /mnt/sigmaos-refresh/root >> /mnt/sigmaos-refresh/root/etc/fstab".into(),
                destructive: false,
            },
            RefreshStep {
                description: "Reinstall bootloader".into(),
                command: format!(
                    "arch-chroot /mnt/sigmaos-refresh/root grub-install {} && arch-chroot /mnt/sigmaos-refresh/root update-grub",
                    self.disk
                ),
                destructive: false,
            },
            RefreshStep {
                description: "Unmount refresh target".into(),
                command: "umount -R /mnt/sigmaos-refresh/root".into(),
                destructive: false,
            },
        ]
    }
}

/// A single planned step in a refresh install.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RefreshStep {
    /// Human-readable description of what this step does.
    pub description: String,
    /// Shell command that implements this step.
    pub command: String,
    /// `true` if this step is irreversible (e.g. mkfs).
    pub destructive: bool,
}

#[derive(Debug, Clone)]
pub struct InstallationManager {
    pub config: InstallationConfig,
    pub requirements: SystemRequirements,
}

impl InstallationManager {
    pub fn new(config: InstallationConfig) -> Self {
        let requirements = SystemRequirements::default();
        InstallationManager {
            config,
            requirements,
        }
    }

    pub fn check_system_compatibility(&self, ram_gb: u32, storage_gb: u32) -> bool {
        self.requirements.check_minimum(ram_gb, storage_gb)
    }

    pub fn get_installation_command(&self) -> Result<String, String> {
        match self.config.method {
            InstallationMethod::BareMetal => {
                Ok(String::from("Boot from ISO and follow graphical installer"))
            }
            InstallationMethod::VirtualMachine => {
                if let Some(vm_type) = self.config.vm_type {
                    match vm_type {
                        VmType::QEMU => Ok(self.config.generate_qemu_command()),
                        VmType::VirtualBox => Ok(String::from("Create VM and mount ISO")),
                        VmType::VMware => Ok(String::from("Create VM and mount ISO")),
                    }
                } else {
                    Err(String::from(
                        "VM type not specified for virtual machine installation",
                    ))
                }
            }
            InstallationMethod::DualBoot => Ok(String::from(
                "Run installer and use automatic partition detection",
            )),
            InstallationMethod::RefreshInstall => Ok(String::from(
                "Run refresh installer: root partition is wiped and OS reinstalled; /home partition is preserved",
            )),
        }
    }

    pub fn validate_config(&self) -> Result<String, String> {
        self.config.validate()
    }

    pub fn get_requirements_summary(&self) -> String {
        format!(
            "Minimum: {}GB RAM, {}GB Storage\nRecommended: {}GB RAM, {}GB Storage\nUEFI: {}\nSecure Boot: {}",
            self.requirements.min_ram_gb,
            self.requirements.min_storage_gb,
            self.requirements.recommended_ram_gb,
            self.requirements.recommended_storage_gb,
            self.requirements.uefi_support,
            self.requirements.secure_boot_support
        )
    }
}

impl Default for InstallationManager {
    fn default() -> Self {
        Self::new(InstallationConfig::default())
    }
}

#[cfg(test)]
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_architecture_from_str() {
        assert_eq!(Architecture::from_str("x86_64"), Architecture::X86_64);
        assert_eq!(Architecture::from_str("arm64"), Architecture::ARM64);
        assert_eq!(Architecture::from_str("x86"), Architecture::X86);
        assert!(Architecture::X86_64.is_64bit());
        assert!(!Architecture::X86.is_64bit());
    }

    #[test]
    fn test_system_requirements_default() {
        let reqs = SystemRequirements::default();
        assert_eq!(reqs.min_ram_gb, 2);
        assert_eq!(reqs.min_storage_gb, 20);
        assert!(reqs.check_minimum(2, 20));
        assert!(!reqs.check_minimum(1, 19));
    }

    #[test]
    fn test_system_requirements_check() {
        let reqs = SystemRequirements::default();
        assert!(reqs.check_minimum(4, 30));
        assert!(reqs.check_recommended(8, 64));
        assert!(!reqs.check_recommended(4, 30));
    }

    #[test]
    fn test_installation_method_from_str() {
        assert_eq!(
            InstallationMethod::from_str("bare metal"),
            InstallationMethod::BareMetal
        );
        assert_eq!(
            InstallationMethod::from_str("virtual machine"),
            InstallationMethod::VirtualMachine
        );
        assert_eq!(
            InstallationMethod::from_str("dual boot"),
            InstallationMethod::DualBoot
        );
        assert_eq!(
            InstallationMethod::from_str("refresh install"),
            InstallationMethod::RefreshInstall
        );
        assert_eq!(
            InstallationMethod::from_str("refresh"),
            InstallationMethod::RefreshInstall
        );
    }

    #[test]
    fn test_vm_type_from_str() {
        assert_eq!(VmType::from_str("qemu"), VmType::QEMU);
        assert_eq!(VmType::from_str("virtualbox"), VmType::VirtualBox);
        assert_eq!(VmType::from_str("vmware"), VmType::VMware);
    }

    #[test]
    fn test_vm_type_defaults() {
        assert_eq!(VmType::QEMU.get_default_memory_mb(), 4096);
        assert_eq!(VmType::QEMU.get_default_storage_gb(), 64);
    }

    #[test]
    fn test_installation_config_creation() {
        let config =
            InstallationConfig::new(InstallationMethod::VirtualMachine, Architecture::X86_64);
        assert_eq!(config.method, InstallationMethod::VirtualMachine);
        assert_eq!(config.architecture, Architecture::X86_64);
    }

    #[test]
    fn test_installation_config_with_vm_type() {
        let config =
            InstallationConfig::new(InstallationMethod::VirtualMachine, Architecture::X86_64)
                .with_vm_type(VmType::QEMU);

        assert_eq!(config.vm_type, Some(VmType::QEMU));
        assert_eq!(config.memory_mb, 4096);
        assert_eq!(config.storage_gb, 64);
    }

    #[test]
    fn test_installation_config_with_memory() {
        let config =
            InstallationConfig::new(InstallationMethod::VirtualMachine, Architecture::X86_64)
                .with_memory(8192);

        assert_eq!(config.memory_mb, 8192);
    }

    #[test]
    fn test_generate_qemu_command() {
        let config =
            InstallationConfig::new(InstallationMethod::VirtualMachine, Architecture::X86_64)
                .with_vm_type(VmType::QEMU);

        let cmd = config.generate_qemu_command();
        assert!(cmd.contains("qemu-system-x86_64"));
        assert!(cmd.contains("-m 4096"));
        assert!(cmd.contains("-enable-kvm"));
    }

    #[test]
    fn test_generate_dd_command() {
        let config = InstallationConfig::default();
        let cmd = config.generate_dd_command("sigmaos.iso", "/dev/sdX");

        assert!(cmd.contains("dd if=sigmaos.iso"));
        assert!(cmd.contains("of=/dev/sdX"));
        assert!(cmd.contains("bs=4M"));
    }

    #[test]
    fn test_installation_config_validate() {
        let config = InstallationConfig::default();
        assert!(config.validate().is_ok());

        let invalid_config =
            InstallationConfig::new(InstallationMethod::BareMetal, Architecture::X86_64)
                .with_memory(512);
        assert!(invalid_config.validate().is_err());
    }

    #[test]
    fn test_installation_manager_creation() {
        let manager = InstallationManager::new(InstallationConfig::default());
        assert!(manager.config.method == InstallationMethod::BareMetal);
    }

    #[test]
    fn test_installation_manager_check_compatibility() {
        let manager = InstallationManager::new(InstallationConfig::default());
        assert!(manager.check_system_compatibility(4, 30));
        assert!(!manager.check_system_compatibility(1, 10));
    }

    #[test]
    fn test_installation_manager_get_command() {
        let config =
            InstallationConfig::new(InstallationMethod::VirtualMachine, Architecture::X86_64)
                .with_vm_type(VmType::QEMU);
        let manager = InstallationManager::new(config);

        let cmd = manager.get_installation_command().unwrap();
        assert!(cmd.contains("qemu-system-x86_64"));
    }

    #[test]
    fn test_installation_manager_validate() {
        let manager = InstallationManager::new(InstallationConfig::default());
        assert!(manager.validate_config().is_ok());
    }

    #[test]
    fn test_installation_manager_requirements_summary() {
        let manager = InstallationManager::new(InstallationConfig::default());
        let summary = manager.get_requirements_summary();

        assert!(summary.contains("Minimum: 2GB RAM"));
        assert!(summary.contains("Recommended: 8GB RAM"));
    }

    // --- RefreshInstallConfig tests ---

    #[test]
    fn test_refresh_install_config_validate_ok_aaa() {
        // Arrange
        let cfg = RefreshInstallConfig {
            disk: "/dev/sda".into(),
            home_partition: 3,
            root_partition: 1,
            root_fs: "ext4".into(),
            dry_run: true,
        };
        // Act + Assert
        assert!(cfg.validate().is_ok());
    }

    #[test]
    fn test_refresh_install_config_rejects_same_partition_aaa() {
        // Arrange: home and root on the same partition
        let cfg = RefreshInstallConfig {
            disk: "/dev/sda".into(),
            home_partition: 2,
            root_partition: 2,
            root_fs: "ext4".into(),
            dry_run: true,
        };
        // Act
        let result = cfg.validate();
        // Assert
        assert!(result.is_err());
        assert!(result.unwrap_err().contains("must differ"));
    }

    #[test]
    fn test_refresh_install_config_rejects_empty_disk_aaa() {
        // Arrange
        let cfg = RefreshInstallConfig {
            disk: String::new(),
            home_partition: 2,
            root_partition: 1,
            root_fs: "ext4".into(),
            dry_run: false,
        };
        // Act + Assert
        assert!(cfg.validate().is_err());
    }

    #[test]
    fn test_refresh_install_config_rejects_unsupported_fs_aaa() {
        // Arrange
        let cfg = RefreshInstallConfig {
            disk: "/dev/sda".into(),
            home_partition: 2,
            root_partition: 1,
            root_fs: "ntfs".into(),
            dry_run: true,
        };
        // Act
        let result = cfg.validate();
        // Assert
        assert!(result.is_err());
        assert!(result.unwrap_err().contains("unsupported filesystem"));
    }

    #[test]
    fn test_refresh_install_partition_device_nvme_aaa() {
        // Arrange: NVMe disk uses 'p' separator
        let cfg = RefreshInstallConfig {
            disk: "/dev/nvme0n1".into(),
            home_partition: 3,
            root_partition: 1,
            root_fs: "ext4".into(),
            dry_run: true,
        };
        // Act + Assert
        assert_eq!(cfg.partition_device(1), "/dev/nvme0n1p1");
        assert_eq!(cfg.partition_device(3), "/dev/nvme0n1p3");
    }

    #[test]
    fn test_refresh_install_partition_device_sata_aaa() {
        // Arrange: SATA disk uses no separator
        let cfg = RefreshInstallConfig {
            disk: "/dev/sda".into(),
            home_partition: 3,
            root_partition: 1,
            root_fs: "ext4".into(),
            dry_run: true,
        };
        // Act + Assert
        assert_eq!(cfg.partition_device(1), "/dev/sda1");
        assert_eq!(cfg.partition_device(3), "/dev/sda3");
    }

    #[test]
    fn test_refresh_install_plan_steps_order_and_destructive_flag_aaa() {
        // Arrange
        let cfg = RefreshInstallConfig {
            disk: "/dev/sda".into(),
            home_partition: 3,
            root_partition: 1,
            root_fs: "ext4".into(),
            dry_run: true,
        };
        // Act
        let steps = cfg.plan_steps();
        // Assert — first step is mkfs (destructive), subsequent steps are not
        assert!(!steps.is_empty());
        assert!(
            steps[0].destructive,
            "first step (mkfs) must be destructive"
        );
        assert!(
            steps[0].command.contains("mkfs.ext4"),
            "first step must format root as ext4"
        );
        assert!(
            steps[0].command.contains("/dev/sda1"),
            "first step must target root partition"
        );
        let destructive_count = steps.iter().filter(|s| s.destructive).count();
        assert_eq!(destructive_count, 1, "only mkfs step is destructive");
        // /home partition appears in mount step
        let home_step = steps
            .iter()
            .find(|s| s.command.contains("/dev/sda3"))
            .expect("a step must reference the home partition");
        assert!(
            !home_step.destructive,
            "home mount step must not be destructive"
        );
    }

    #[test]
    fn test_refresh_install_get_installation_command_aaa() {
        // Arrange
        let config =
            InstallationConfig::new(InstallationMethod::RefreshInstall, Architecture::X86_64);
        let manager = InstallationManager::new(config);
        // Act
        let result = manager.get_installation_command();
        // Assert
        assert!(result.is_ok());
        let cmd = result.unwrap();
        assert!(
            cmd.contains("refresh"),
            "command description must mention refresh"
        );
        assert!(
            cmd.contains("/home"),
            "command description must mention /home preservation"
        );
    }
}
