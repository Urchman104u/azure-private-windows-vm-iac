# Azure Private Windows VM – Terraform + Ansible

Infrastructure-as-Code reference project that provisions a **private (no public IP) Windows Server VM on Azure with Terraform**, then configures it with **Ansible over WinRM/HTTPS** to install and manage **Java 21 (Eclipse Temurin)** – including a controlled **rollback** path.

```
.
├── .github/workflows/ci.yml            # fmt / validate / lint on every push & PR
├── docs/PROJECT_BREAKDOWN.md           # full design walkthrough
└── terraform
    ├── modules
    │   └── network                     # reusable VNet + subnet (+ optional NAT gateway)
    └── private-windows-vm              # root module (the deployable example)
        ├── main.tf  variables.tf  outputs.tf
        ├── env/dev.tfvars              # per-environment inputs (safe placeholders)
        ├── backend-config/             # remote state config template
        ├── scripts/enable-winrm-https.ps1
        └── ansible                     # post-provisioning configuration
            ├── ansible-windows-config.yml
            ├── ansible.cfg  requirements.yml
            ├── hosts-{dev,uat,prod}.ini
            ├── vars/vars.yml
            └── roles/java_21_config/{defaults,handlers,meta,tasks}
```

## Highlights

| Area | What it does |
|---|---|
| Safety switch | `enable_deployment = false` by default – `terraform plan` shows **zero** changes until you opt in |
| Bring-your-own or create | Toggles to create **or** reuse an existing resource group and VNet/subnet |
| Private by design | No public IP on the VM; NSG denies VNet-wide inbound; RDP/WinRM only from explicit CIDRs |
| Hardened VM | Trusted Launch (Secure Boot + vTPM), managed identity, managed boot diagnostics, generated admin password |
| Cost control | Optional daily auto-shutdown schedule |
| Ansible bootstrap | VM extension enables a WinRM **HTTPS** listener so Ansible can connect immediately |
| Java 21 role | Validate → download → install → JAVA_HOME/PATH → verify; `rollback=true` reverses it |
| CI | GitHub Actions runs `terraform fmt`, `terraform validate` and `ansible-lint` |

## Quick start

```bash
# 1. Authenticate
az login
export ARM_SUBSCRIPTION_ID="<your-subscription-id>"

# 2. Plan / apply (set enable_deployment = true in env/dev.tfvars first)
cd terraform/private-windows-vm
terraform init                      # or: terraform init -backend-config=backend-config/dev.azurerm.tfbackend
terraform plan  -var-file=env/dev.tfvars -out=tfplan
terraform apply tfplan

# 3. Configure the VM (from a host that can reach the private IP)
terraform output -raw admin_password   # keep this secret
export WIN_ADMIN_PASSWORD='<password>'
cd ansible
ansible-galaxy collection install -r requirements.yml
ansible-playbook -i hosts-dev.ini ansible-windows-config.yml

# Roll Java 21 back
ansible-playbook -i hosts-dev.ini ansible-windows-config.yml -e rollback=true

# 4. Tear down
cd .. && terraform destroy -var-file=env/dev.tfvars
```

See **[docs/PROJECT_BREAKDOWN.md](docs/PROJECT_BREAKDOWN.md)** for the full explanation.

## Prerequisites

- Terraform `>= 1.13, < 2.0`, Azure CLI, an Azure subscription
- Python 3 with `ansible-core` and `pywinrm` (`pip install ansible-core pywinrm`)
- Network line-of-sight to the VM's private IP (VPN, Azure Bastion tunnel, jump box or a runner inside the VNet)

## License

MIT
