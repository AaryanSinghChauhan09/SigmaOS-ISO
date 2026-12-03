//! Release sign-off records — arch-signoff-style ISO QA tracking.
//!
//! Before an ISO release, testers record pass/fail results for a defined
//! set of checks (boot, install, secure boot, …). A release is considered
//! signed off once enough distinct testers report all-pass.

use std::collections::BTreeMap;

/// Result of a single test check.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TestResult {
    /// Check passed.
    Pass,
    /// Check failed.
    Fail,
    /// Check not performed.
    Untested,
}

impl TestResult {
    /// Short label for reports.
    pub fn label(self) -> &'static str {
        match self {
            Self::Pass => "PASS",
            Self::Fail => "FAIL",
            Self::Untested => "untested",
        }
    }
}

/// One tester's sign-off for an ISO build.
#[derive(Debug, Clone)]
pub struct Signoff {
    /// Tester identifier (username or alias).
    pub tester: String,
    /// ISO version string (e.g. `2025.01.01`).
    pub iso_version: String,
    /// Edition/arch label (e.g. `x86_64`, `aarch64`).
    pub edition: String,
    /// ISO image sha256 the tester verified, if recorded.
    pub image_sha256: Option<String>,
    /// Check name → result.
    pub checks: BTreeMap<String, TestResult>,
    /// Free-form notes.
    pub notes: String,
}

impl Signoff {
    /// Create a blank sign-off for `tester` on `iso_version`/`edition`.
    pub fn new(tester: &str, iso_version: &str, edition: &str) -> Self {
        Self {
            tester: tester.to_string(),
            iso_version: iso_version.to_string(),
            edition: edition.to_string(),
            image_sha256: None,
            checks: BTreeMap::new(),
            notes: String::new(),
        }
    }

    /// Record a check result.
    pub fn record(&mut self, check: &str, result: TestResult) {
        self.checks.insert(check.to_string(), result);
    }

    /// True when every recorded check passed and at least one exists.
    pub fn all_passed(&self) -> bool {
        !self.checks.is_empty() && self.checks.values().all(|r| *r == TestResult::Pass)
    }

    /// True when every check passed AND the image checksum was verified.
    pub fn fully_verified(&self) -> bool {
        self.all_passed() && self.image_sha256.is_some()
    }
}

/// The set of checks required before a release may ship.
#[derive(Debug, Clone)]
pub struct ReleaseGate {
    /// Required check names.
    pub required: Vec<String>,
    /// Number of distinct fully-verified sign-offs needed.
    pub signoffs_needed: usize,
}

impl Default for ReleaseGate {
    fn default() -> Self {
        Self {
            required: vec![
                "boot-iso".into(),
                "install-to-disk".into(),
                "secure-boot".into(),
                "first-boot".into(),
            ],
            signoffs_needed: 2,
        }
    }
}

/// Aggregate sign-off state for one ISO build.
#[derive(Debug, Default)]
pub struct SignoffReport {
    /// All submitted sign-offs.
    pub signoffs: Vec<Signoff>,
}

impl SignoffReport {
    /// Add a sign-off (replaces any prior sign-off by the same tester).
    pub fn add(&mut self, s: Signoff) {
        self.signoffs.retain(|x| x.tester != s.tester);
        self.signoffs.push(s);
    }

    /// Sign-offs matching `iso_version`/`edition`.
    pub fn for_build<'a>(&'a self, iso_version: &str, edition: &str) -> Vec<&'a Signoff> {
        self.signoffs
            .iter()
            .filter(|s| s.iso_version == iso_version && s.edition == edition)
            .collect()
    }

    /// Evaluate the release gate: returns (ready, reasons).
    pub fn evaluate(
        &self,
        gate: &ReleaseGate,
        iso_version: &str,
        edition: &str,
    ) -> (bool, Vec<String>) {
        let mut reasons = Vec::new();
        let matching = self.for_build(iso_version, edition);

        let verified: Vec<_> = matching.iter().filter(|s| s.fully_verified()).collect();
        if verified.len() < gate.signoffs_needed {
            reasons.push(format!(
                "need {} fully-verified sign-offs, have {}",
                gate.signoffs_needed,
                verified.len()
            ));
        }
        for check in &gate.required {
            let covered = verified
                .iter()
                .any(|s| s.checks.get(check) == Some(&TestResult::Pass));
            if !covered {
                reasons.push(format!(
                    "required check {check:?} lacks a passing verified sign-off"
                ));
            }
        }
        (reasons.is_empty(), reasons)
    }

    /// Render a markdown sign-off template for testers to fill in.
    pub fn render_template(gate: &ReleaseGate, iso_version: &str, edition: &str) -> String {
        let mut s = String::new();
        s.push_str(&format!(
            "# SigmaOS ISO Sign-off — {iso_version} ({edition})\n\n"
        ));
        s.push_str("| Check | Result (PASS/FAIL/untested) | Notes |\n|---|---|---|\n");
        for c in &gate.required {
            s.push_str(&format!("| {c} |  |  |\n"));
        }
        s.push_str("\nTester: ____  Date: ____  Image sha256: ____\n");
        s
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn good_signoff(tester: &str) -> Signoff {
        let mut s = Signoff::new(tester, "2025.01.01", "x86_64");
        s.image_sha256 = Some("ab".repeat(32));
        for c in ["boot-iso", "install-to-disk", "secure-boot", "first-boot"] {
            s.record(c, TestResult::Pass);
        }
        s
    }

    #[test]
    fn test_all_passed_requires_checks() {
        let mut s = Signoff::new("alice", "1.0", "x86_64");
        assert!(!s.all_passed());
        s.record("boot-iso", TestResult::Pass);
        assert!(s.all_passed());
        s.record("boot-iso", TestResult::Fail);
        assert!(!s.all_passed());
    }

    #[test]
    fn test_fully_verified_needs_sha() {
        let mut s = good_signoff("alice");
        assert!(s.fully_verified());
        s.image_sha256 = None;
        assert!(!s.fully_verified());
    }

    #[test]
    fn test_report_dedupes_testers() {
        let mut r = SignoffReport::default();
        r.add(good_signoff("alice"));
        r.add(good_signoff("alice"));
        assert_eq!(r.signoffs.len(), 1);
    }

    #[test]
    fn test_gate_requires_two_signoffs() {
        let mut r = SignoffReport::default();
        let gate = ReleaseGate::default();
        r.add(good_signoff("alice"));
        let (ready, reasons) = r.evaluate(&gate, "2025.01.01", "x86_64");
        assert!(!ready);
        assert!(reasons.iter().any(|x| x.contains("fully-verified")));
        r.add(good_signoff("bob"));
        let (ready, _) = r.evaluate(&gate, "2025.01.01", "x86_64");
        assert!(ready);
    }

    #[test]
    fn test_gate_fails_on_missing_check() {
        let mut r = SignoffReport::default();
        let gate = ReleaseGate::default();
        let mut s1 = good_signoff("alice");
        s1.checks.remove("secure-boot");
        r.add(s1);
        r.add(good_signoff("bob"));
        // alice not fully covering; bob covers all — still 2 verified? alice has sha+pass on others.
        // secure-boot covered by bob's pass → ready.
        let (ready, _) = r.evaluate(&gate, "2025.01.01", "x86_64");
        assert!(ready);
        // Remove coverage entirely:
        let mut r2 = SignoffReport::default();
        let mut a = good_signoff("a");
        let mut b = good_signoff("b");
        a.checks.remove("secure-boot");
        b.checks.remove("secure-boot");
        r2.add(a);
        r2.add(b);
        let (ready, reasons) = r2.evaluate(&gate, "2025.01.01", "x86_64");
        assert!(!ready);
        assert!(reasons.iter().any(|x| x.contains("secure-boot")));
    }

    #[test]
    fn test_template_render() {
        let t = SignoffReport::render_template(&ReleaseGate::default(), "2025.01.01", "aarch64");
        assert!(t.contains("boot-iso"));
        assert!(t.contains("2025.01.01"));
    }
}
