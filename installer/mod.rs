pub mod arch_install_scripts;
pub mod gui_wizard;
pub mod installation;
pub mod recovery;
pub mod unattended_cidata;

pub use crate::installer::gui_wizard::{
    DetectedOperatingSystem, GuiInstallerWizard, InstallerStep, PartitionStrategy, PrivacySettings,
    UserAccountConfig,
};
pub use crate::installer::installation::{
    Architecture, InstallationConfig, InstallationManager, InstallationMethod,
    RefreshInstallConfig, RefreshStep, SystemRequirements, VmType,
};
