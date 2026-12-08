pub mod arch_install_scripts;
pub mod gui_wizard;
pub mod recovery;
pub mod unattended_cidata;

pub use crate::installer::gui_wizard::{
    DetectedOperatingSystem, GuiInstallerWizard, InstallerStep, PartitionStrategy, PrivacySettings,
    UserAccountConfig,
};
