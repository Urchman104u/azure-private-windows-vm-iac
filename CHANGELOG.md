# Changelog

All notable changes to this project are documented here. Format based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow [SemVer](https://semver.org/).

## [1.0.0] - 2026-12-18

### Added
- Root module `private-windows-vm`: private Windows Server 2022 VM (Trusted Launch, managed identity, boot diagnostics), NIC-level NSG, generated admin password, WinRM HTTPS bootstrap extension and daily auto-shutdown.
- `enable_deployment` safety switch and create-or-reuse toggles for the resource group and network.
- Reusable `network` module (VNet, subnet, optional NAT gateway).
- Ansible playbook and `java_21_config` role with validation, idempotent install, verification and rollback.
- `terraform test` suite with mocked providers (safety switch, defaults, toggles, validation guard rails).
- CI: fmt, validate, tests, TFLint, Checkov (SARIF), ansible-lint; OIDC-based `terraform-plan` workflow.
- pre-commit hooks, terraform-docs config, Dependabot, architecture diagram, MIT license.
