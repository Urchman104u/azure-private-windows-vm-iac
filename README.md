# Azure Private Windows VM: Terraform + Ansible

[![ci](https://github.com/Urchman104u/azure-private-windows-vm-iac/actions/workflows/ci.yml/badge.svg)](https://github.com/Urchman104u/azure-private-windows-vm-iac/actions/workflows/ci.yml)
![Terraform](https://img.shields.io/badge/Terraform-%E2%89%A51.13-7B42BC?logo=terraform&logoColor=white)
![AzureRM](https://img.shields.io/badge/azurerm-~%3E%205.16-0078D4?logo=microsoftazure&logoColor=white)
![Ansible](https://img.shields.io/badge/Ansible-ansible.windows-EE0000?logo=ansible&logoColor=white)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

This Infrastructure-as-Code project provisions a **private Windows Server VM on Azure** (it has **no public IP**) with **Terraform**. It then configures the VM with **Ansible over WinRM/HTTPS** to install, verify and **roll back** Java 21.

The project is built to production-style standards: a deploy safety switch, security guard rails, offline unit tests, linting and security scanning in CI, and keyless OIDC authentication to Azure.

![Architecture](docs/images/architecture.svg)

---

## Contents
- [Key features](#key-features)
- [Tech stack](#tech-stack)
- [Repository layout](#repository-layout)
- [Quick start](#quick-start)
- [Testing & quality gates](#testing--quality-gates)
- [Design decisions & trade-offs](#design-decisions--trade-offs)
- [Cost notes](#cost-notes)
- [Proof it runs](#proof-it-runs)
- [Roadmap](#roadmap)
- [Detailed walkthrough](docs/PROJECT_BREAKDOWN.md)

## Key features

| Area | What it does |
|---|---|
| **Safety switch** | `enable_deployment = false` by default, so `terraform plan` shows **zero** changes until you opt in |
| **Create or reuse** | Toggles let you create a new resource group and VNet/subnet, or attach to existing ones (for example in a landing zone) |
| **Private by design** | No public IP. The NIC-level NSG denies VNet-wide inbound traffic. RDP/WinRM are allowed only from listed CIDRs, and `0.0.0.0/0` is rejected at plan time |
| **Hardened VM** | Trusted Launch (Secure Boot + vTPM), managed identity, managed boot diagnostics, generated 24-character admin password |
| **Keyless outbound** | Optional NAT gateway, because new VNets have no default outbound access |
| **Ansible-ready on boot** | A CustomScript extension enables a WinRM **HTTPS** listener (Basic auth off, unencrypted traffic off) |
| **Java 21 role** | Validate → download (optional SHA-256) → install → JAVA_HOME/PATH → verify. `rollback=true` reverses it |
| **Cost control** | Daily auto-shutdown schedule |
| **Quality gates** | `terraform test` (mocked providers), TFLint, Checkov, ansible-lint, pre-commit, Dependabot |
| **Keyless CI auth** | `terraform plan` in GitHub Actions through **OIDC workload identity federation**, with no stored secrets |

## Tech stack

Terraform 1.13+ · AzureRM provider 5.x · Azure (VM, VNet, NSG, NAT Gateway, Managed Identity) · Ansible (`ansible.windows`) · PowerShell · GitHub Actions · TFLint · Checkov · pre-commit · terraform-docs

## Repository layout

```
.
├── .github/
│   ├── workflows/ci.yml                 # fmt · validate · test · tflint · checkov · ansible-lint
│   ├── workflows/terraform-plan.yml     # OIDC plan against Azure (opt-in)
│   └── dependabot.yml
├── docs/
│   ├── PROJECT_BREAKDOWN.md             # full design walkthrough
│   ├── OIDC_SETUP.md                    # keyless CI auth setup
│   ├── images/architecture.svg
│   └── screenshots/
├── terraform/
│   ├── modules/network/                 # reusable VNet + subnet (+ NAT gateway)
│   └── private-windows-vm/              # deployable root module
│       ├── main.tf  variables.tf  outputs.tf
│       ├── tests/main.tftest.hcl        # offline unit tests
│       ├── env/dev.tfvars
│       ├── backend-config/*.example
│       ├── scripts/enable-winrm-https.ps1
│       └── ansible/                     # playbook, inventories, role java_21_config
├── .tflint.hcl  .checkov.yaml  .pre-commit-config.yaml  .terraform-docs.yml
├── CHANGELOG.md
└── LICENSE
```

## Quick start

**Prerequisites:** Terraform ≥ 1.13, Azure CLI, Python 3 with `ansible-core` and `pywinrm`, and network access to the VM's private IP (VPN, Bastion tunnel, jump box or a runner inside the VNet).

```bash
# 1. Authenticate
az login
export ARM_SUBSCRIPTION_ID="<your-subscription-id>"

# 2. Provision (first set enable_deployment = true and your approved CIDRs in env/dev.tfvars)
cd terraform/private-windows-vm
terraform init
terraform plan  -var-file=env/dev.tfvars -out=tfplan
terraform apply tfplan
terraform output ansible_inventory_line      # paste into ansible/hosts-dev.ini

# 3. Configure
export WIN_ADMIN_PASSWORD="$(terraform output -raw admin_password)"
cd ansible
ansible-galaxy collection install -r requirements.yml
ansible -i hosts-dev.ini windows -m ansible.windows.win_ping
ansible-playbook -i hosts-dev.ini ansible-windows-config.yml
ansible-playbook -i hosts-dev.ini ansible-windows-config.yml -e rollback=true   # optional

# 4. Tear down
cd .. && terraform destroy -var-file=env/dev.tfvars
```

## Testing & quality gates

| Check | Runs | Purpose |
|---|---|---|
| `terraform fmt -check` | CI, pre-commit | Consistent style |
| `terraform validate` | CI, pre-commit | Syntax and type checks |
| `terraform test` | CI, locally | **12 unit tests** with mocked providers. They cover the safety switch, default resources, create-or-reuse toggles, password handling, auto-shutdown, and rejection of `0.0.0.0/0`, invalid CIDRs, long hostnames, reserved usernames, short passwords and unknown environments |
| TFLint (+ azurerm ruleset) | CI, pre-commit | Best practices, invalid VM sizes, unused declarations |
| Checkov | CI → GitHub Security tab | IaC security misconfigurations. Skips are documented in `.checkov.yaml` |
| `ansible-playbook --syntax-check`, `ansible-lint` | CI | Playbook and role quality |
| terraform-docs | pre-commit | Auto-generated module input/output tables |
| Dependabot | Weekly | Keeps Actions and providers up to date |

Run the tests locally with no Azure account:

```bash
cd terraform/private-windows-vm
terraform init -backend=false
terraform test
```

## Design decisions & trade-offs

| Decision | Why | Trade-off / production alternative |
|---|---|---|
| Terraform provisions, Ansible configures | Each tool does what it's best at. Configuration can be re-run and rolled back | Two tools to learn. Alternatives: Azure Machine Configuration or Packer golden images |
| `enable_deployment` safety switch | Prevents accidental spend and changes. CI can plan safely | One extra flag to flip |
| NSG on the NIC, plus a deny-VNet rule | Isolates the VM even inside a shared subnet | A subnet-level NSG may also be required by central policy |
| NAT gateway for egress | Private VM, no public IP, predictable outbound IP | Ongoing cost. Alternatives: Azure Firewall/hub egress, or an internal package mirror |
| Self-signed WinRM certificate | Zero dependencies, so the project works out of the box | Production: CA-issued certificate from Key Vault and `cert_validation=validate` |
| Generated password in state | Simple, with no secret ever committed | State holds the secret. Production: Key Vault plus secured remote state, or Entra ID login |
| Local state by default | Anyone can clone and run it | Teams: Azure Blob backend with AAD auth and locking (template included) |
| Mocked-provider tests | Fast, free, no credentials needed | Don't prove Azure accepts the config. Add an integration test stage for that |

## Cost notes

The main cost drivers while deployed are the **VM compute** (billed only while running), the **OS managed disk**, and the **NAT gateway plus its public IP** (billed hourly while they exist). Use the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your region. To keep costs low:
- Leave `enable_deployment = false` unless you're actively testing.
- Keep auto-shutdown on (the default is 19:00 UTC).
- Run `terraform destroy` when you're done. Shutdown stops compute charges, but the disk and NAT gateway still bill.
- Set `create_nat_gateway = false` if you reuse a network that already has egress.

## Proof it runs

Screenshots from a real deployment are in [`docs/screenshots/`](docs/screenshots/).

<!--
![Plan with safety switch](docs/screenshots/01-terraform-plan-safety-switch.png)
![Apply complete](docs/screenshots/02-terraform-apply.png)
![VM in portal - no public IP](docs/screenshots/03-azure-portal-vm.png)
![Ansible second run - changed=0](docs/screenshots/06-ansible-second-run.png)
![java -version](docs/screenshots/07-java-version.png)
-->

## Roadmap

- [ ] Store the admin password in **Azure Key Vault** and issue the WinRM certificate from Key Vault
- [ ] **Azure Monitor Agent** + Data Collection Rule, and Defender for Servers
- [ ] `for_each` over a map of VMs, and an **Ansible dynamic inventory** (`azure.azcollection.azure_rm`) by tag
- [ ] Gated **apply** workflow (GitHub environment with required reviewers)
- [ ] Encryption at host and customer-managed keys
- [ ] Integration test stage (apply → Ansible → assert → destroy) on a schedule

## License

[MIT](LICENSE)
